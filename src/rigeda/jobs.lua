-- Background jobs: long work (simulations) runs away from the GUI's thread, so the window stays live, shows the
-- progress and can stop the work.
--
--   jobs.start(spec)        a Lua job in a Lanes thread; returns the job, or nil and the reason
--       spec = {name = <shown>, key = <optional: one running job per key>, body = <Lua source> or file = <a Lua
--               file>, args = {...}, onProgress = function(job, text), onDone = function(job, ok, ...)}
--       The body (the source text, or the file's chunk) runs in a new Lua state with the standard libraries and the
--       application's package paths, called with (progress, args...): it sees its arguments (copies: plain data, no
--       rigeda objects, no functions) and what it requires, nothing else. progress(text) shows text and, when the
--       job was stopped, raises an error that ends it. Its results come to onDone(job, true, ...);
--       an error to onDone(job, false, message); a stopped job to onDone(job, false, "stopped") with job.state
--       "stopped". Without Lanes the body runs at once, in the GUI's thread (jobs.threads() is false)
--   jobs.process(spec)      a program run without waiting for it (the wx GUI); stop kills it
--       spec = {name =, key =, command = <command line>, onDone = function(job, ok, exitCode),
--               output = <optional: a file the program writes as it runs>, onOutput = function(job, line)}
--       The output file is read as it grows: each new line goes to onOutput and the jobOutput event (a file that
--       starts again shorter is read from its start). Without wx the program runs at once (os.execute) and its
--       output file is read when it ends
--   job:stop()              stop the job; jobs.stopAll() stops every job
--   jobs.running()          the running jobs
--   jobs.poll()             passes on the progress and ends finished jobs: the GUI's timer calls it
--   jobs.wait(job[, secs])  poll until the job ends (no GUI: scripts and tests); true when it ended
--   jobs.threads()          true when jobs run in threads (Lanes)
--   jobs.now()              seconds on the wall clock (job.started is one)
-- Events (rigeda.events): jobStarted(job), jobProgress(job, text), jobOutput(job, line), jobDone(job, ok).
-- A job: {name =, key =, kind = "lua"|"process", state = "running"|"done"|"error"|"stopped", text = <last progress>,
--         started = <now() of the start>, error = <message>}

-- The thread's code: source text, so nothing of the GUI's Lua state is copied into the thread (a function would
-- bring its globals). Arguments: the linda, "body" or "file", the source or the file, then the job's arguments
local RUNNER = [[
local linda,kind,code = ...
local args = table.pack(select(4,...))
pcall(require,"submodsearcher")
local function progress(text)
	linda:send("progress",tostring(text))
	if cancel_test() then
		error("rigeda job stopped",0)
	end
end
local chunk,msg
if kind == "file" then
	chunk,msg = loadfile(code)
else
	chunk,msg = load(code,"=job")
end
if not chunk then error(msg,0) end
return chunk(progress,table.unpack(args,1,args.n))
]]

local require = require
local pcall = pcall
local load = load
local loadfile = loadfile
local setmetatable = setmetatable
local package = package
local type = type
local tostring = tostring
local table = table
local os = os
local io = io
local ipairs = ipairs
local rawget = rawget
local _G = _G

local events = require("rigeda.events")

local M = {}
package.loaded[...] = M
_ENV = M

local STOPPED = "rigeda job stopped"

local lanes
local tried
local function getLanes()
	if not tried then
		tried = true
		local ok,l = pcall(require,"lanes")
		if ok and type(l) == "table" then
			local ok2,c = pcall(l.configure,{shutdown_timeout = 2})
			if not ok2 then
				-- configured before (with other settings): use it as it is
				ok2,c = pcall(l.configure)
			end
			lanes = ok2 and c or nil
		end
	end
	return lanes
end

-- Seconds on the wall clock (os.clock is the CPU time on Linux)
function now()
	local l = getLanes()
	return l and l.now_secs() or os.time()
end

function threads()
	return getLanes() ~= nil
end

local list = {}		-- the running jobs

function running()
	local out = {}
	for _,j in ipairs(list) do out[#out + 1] = j end
	return out
end

local function busy(key)
	if not key then return false end
	for _,j in ipairs(list) do
		if j.key == key then return true end
	end
	return false
end

local Job = {}
Job.__index = Job

-- The new lines of a process job's output file (final: also the last line without its end)
local function readOutput(job,final)
	if not job.output then return end
	local f = io.open(job.output,"rb")
	if f then
		local size = f:seek("end")
		if size < job.outPos then		-- written again from its start
			job.outPos,job.partial = 0,""
		end
		if size > job.outPos then
			f:seek("set",job.outPos)
			local data = f:read(size - job.outPos)
			job.outPos = size
			job.partial = job.partial..data:gsub("\r","")
		end
		f:close()
	end
	local text = job.partial
	local lines = {}
	local pos = 1
	while true do
		local nl = text:find("\n",pos,true)
		if not nl then break end
		lines[#lines + 1] = text:sub(pos,nl - 1)
		pos = nl + 1
	end
	job.partial = text:sub(pos)
	if final and job.partial ~= "" then
		lines[#lines + 1] = job.partial
		job.partial = ""
	end
	for _,line in ipairs(lines) do
		events.emit("jobOutput",job,line)
		if job.onOutput then job.onOutput(job,line) end
	end
end

local function finish(job,ok,...)
	readOutput(job,true)
	for i,j in ipairs(list) do
		if j == job then
			table.remove(list,i)
			break
		end
	end
	if job.stopRequested and not ok then
		job.state = "stopped"
	elseif ok then
		job.state = "done"
	else
		job.state = "error"
		job.error = tostring((...))
	end
	events.emit("jobDone",job,ok)
	if job.onDone then
		if job.state == "stopped" then
			job.onDone(job,false,"stopped")
		else
			job.onDone(job,ok,...)
		end
	end
end

local function setText(job,text)
	job.text = text
	events.emit("jobProgress",job,text)
	if job.onProgress then
		job.onProgress(job,text)
	end
end


local function newJob(spec,kind)
	local job = setmetatable({name = spec.name or "job",key = spec.key,kind = kind,state = "running",text = "",
		started = now(),onDone = spec.onDone,onProgress = spec.onProgress,output = spec.output,onOutput = spec.onOutput,
		outPos = 0,partial = ""},Job)
	return job
end

function start(spec)
	if busy(spec.key) then
		return nil,(spec.name or spec.key).." is running already"
	end
	if not spec.body and not spec.file then
		return nil,"a job needs a body (Lua source) or a file"
	end
	local job = newJob(spec,"lua")
	local args = spec.args or {}
	local l = getLanes()
	if not l then
		-- no threads: run it now
		local chunk,msg
		if spec.file then chunk,msg = loadfile(spec.file) else chunk,msg = load(spec.body,"=job") end
		if not chunk then return nil,msg end
		list[#list + 1] = job
		events.emit("jobStarted",job)
		local function progress(text) setText(job,tostring(text)) end
		local res = table.pack(pcall(chunk,progress,table.unpack(args,1,args.n or #args)))
		job.result = res
		job.ended = true
		return job
	end
	job.linda = l.linda()
	local kind,code = spec.file and "file" or "body",spec.file or spec.body
	local ok,h = pcall(function()
		return l.gen("*",{name = job.name},RUNNER)(job.linda,kind,code,table.unpack(args,1,args.n or #args))
	end)
	if not ok then
		return nil,"the job could not start: "..tostring(h)
	end
	job.lane = h
	list[#list + 1] = job
	events.emit("jobStarted",job)
	return job
end

function process(spec)
	if busy(spec.key) then
		return nil,(spec.name or spec.key).." is running already"
	end
	local job = newJob(spec,"process")
	local wx = rawget(_G,"wx")
	if not (wx and wx.wxExecute and spec.gui ~= false) then
		list[#list + 1] = job
		events.emit("jobStarted",job)
		local windows = package.config:sub(1,1) == "\\"
		local cmd = spec.command..(windows and " >nul 2>&1" or " >/dev/null 2>&1")
		if windows then cmd = '"'..cmd..'"' end		-- cmd /c takes away the outer quotes
		local ok,_,code = os.execute(cmd)
		job.result = table.pack(ok and true or false,code)
		job.ended = true
		return job
	end
	local proc = wx.wxProcess()
	job.proc = proc
	proc:Connect(wx.wxEVT_END_PROCESS,function(event)
		job.exitCode = event:GetExitCode()
		job.ended = true
	end)
	local pid = wx.wxExecute(spec.command,wx.wxEXEC_ASYNC + (wx.wxEXEC_HIDE_CONSOLE or 0),proc)
	if not pid or pid == 0 then
		return nil,"the program did not start: "..spec.command
	end
	job.pid = pid
	list[#list + 1] = job
	events.emit("jobStarted",job)
	return job
end

function Job:stop()
	if self.state ~= "running" then return end
	self.stopRequested = true
	if self.lane then
		pcall(self.lane.cancel,self.lane,"soft",0)
	elseif self.pid then
		local wx = rawget(_G,"wx")
		pcall(wx.wxProcess.Kill,self.pid,wx.wxSIGKILL,wx.wxKILL_CHILDREN)
	end
end

function stopAll()
	for _,j in ipairs(running()) do
		j:stop()
	end
end

-- The progress lines the thread sent: the last one is shown
local function drain(job)
	local last
	while true do
		local k,v = job.linda:receive(0,"progress")
		if k == nil then break end
		last = v
	end
	if last then setText(job,last) end
end

function poll()
	for _,job in ipairs(running()) do
		if job.lane then
			drain(job)
			local st = job.lane.status
			if st == "done" then
				local res = table.pack(job.lane:join(0))
				-- join gives true and the results
				finish(job,true,table.unpack(res,2,res.n))
			elseif st == "error" then
				local res = table.pack(job.lane:join(0))
				local msg = res[2]
				if msg == nil then msg = res[1] end
				if tostring(msg):find(STOPPED,1,true) then job.stopRequested = true end
				finish(job,false,tostring(msg))
			elseif st == "cancelled" then
				job.stopRequested = true
				finish(job,false,"stopped")
			end
		elseif job.ended then
			readOutput(job)
			if job.result then
				-- ran at once (no threads or no GUI): the pcall results, or the os.execute result
				local r = job.result
				if job.kind == "process" then
					finish(job,r[1],r[2])
				elseif r[1] then
					finish(job,true,table.unpack(r,2,r.n))
				else
					finish(job,false,tostring(r[2]))
				end
			else
				finish(job,not job.stopRequested,job.exitCode)
			end
		elseif job.pid then
			readOutput(job)
			-- no end event (yet): the process is gone
			local wx = rawget(_G,"wx")
			if not wx.wxProcess.Exists(job.pid) then
				job.goneSince = job.goneSince or now()
				if now() - job.goneSince > 1 then
					finish(job,not job.stopRequested,job.exitCode)
				end
			end
		end
	end
end

function wait(job,secs)
	local t0 = os.time()
	local l = getLanes()
	while job.state == "running" do
		poll()
		if job.state ~= "running" then break end
		if secs and os.time() - t0 > secs then return false end
		if l then l.sleep(0.01) end
		local wx = rawget(_G,"wx")
		if job.pid and wx then wx.wxGetApp():Yield(true) end
	end
	return true
end

return M
