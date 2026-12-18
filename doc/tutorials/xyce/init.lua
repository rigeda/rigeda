-- xyce plugin: simulates the open schematic with Xyce and shows the waveforms, the plugin of the tutorial "Add a
-- simulator" (https://rigeda.org/docs/Add_a_simulator.html). The netlister plugin writes the netlist; Xyce writes its
-- results as a raw file, which the ngspice plugin reads; simulationDone(sch, results) then shows them in the waveform
-- viewer.
-- The files go to the schematic's folder: sim/<name>.xyce.cir, .xyce.raw and .xyce.log.
--
-- Settings: xyce = the Xyce program, or its folder (default: Xyce on the PATH).
--
-- Plugin functions (rigeda.plugins.get("xyce")):
--   program()             the Xyce program used
--   start([sch][, onDone]) runs a simulation in the background: the job, or nil and the problems. onDone(results)
--                          or onDone(nil, problems) when it ends
--   last                  the last results
local _ = ...		-- the plugin name

local P = {
	_VERSION = "1.0",
	_DESCRIPTION = "Xyce: simulate the schematic with Xyce",
	requires = {"netlister","ngspice"},		-- the netlist, and the raw file reader
}

local R			-- rigeda, given to init
local settings	-- this plugin's settings, given to init

-- The Xyce program: the setting (the program or its folder), else Xyce on the PATH
function P.program()
	local p = settings.xyce
	if type(p) ~= "string" or p == "" then
		return "Xyce"
	end
	for _,f in ipairs{p,R.files.join(p,"Xyce.exe"),R.files.join(p,"bin/Xyce.exe"),R.files.join(p,"Xyce"),
		R.files.join(p,"bin/Xyce")} do
		if R.files.isFile(f) then return f end
	end
	return p
end

-- Write the netlist and make the command line: {sch=, deck=, raw=, log=, command=, problems=}, or nil and problems
local function prepare(sch)
	sch = sch or R.schematic()
	if not sch then return nil,{"No schematic is open"} end
	local text,problems = R.plugins.get("netlister").netlist(sch,"ngspice")
	if not text then return nil,problems end
	local base = R.files.join(sch.component.folder,"sim",sch.component.name..".xyce")
	R.files.mkdirs(R.files.join(sch.component.folder,"sim"))
	local run = {sch = sch,deck = base..".cir",raw = base..".raw",log = base..".log",problems = problems}
	local ok,err = R.files.writeFile(run.deck,text)
	if not ok then return nil,{err} end
	os.remove(run.raw)
	os.remove(run.log)
	-- Xyce <deck> -r <raw file> -a (the raw file as text) -l <log file>
	run.command = string.format('"%s" -r "%s" -a -l "%s" "%s"',P.program(),run.raw,run.log,run.deck)
	return run
end

-- The results of a run: Xyce's errors from its log and the plots from its raw file. Sends simulationDone
local function finish(run)
	local res = {deck = run.deck,raw = run.raw,log = run.log,problems = {},plots = {}}
	for _,p in ipairs(run.problems or {}) do res.problems[#res.problems + 1] = "netlist: "..p end
	-- Xyce's messages in its log: a line that starts with a space goes on from the line before
	local msgs = {}
	for line in (R.files.readFile(run.log) or ""):gmatch("[^\r\n]+") do
		if line:match("^%s") and #msgs > 0 then
			msgs[#msgs] = msgs[#msgs].." "..line:match("^%s*(.-)$")
		else
			msgs[#msgs + 1] = line
		end
	end
	for _,m in ipairs(msgs) do
		local l = m:lower()
		if l:match("^netlist error") or l:match("^error") or l:match("^user fatal") or l:match("^fatal") then
			res.problems[#res.problems + 1] = "Xyce: "..m
		end
	end
	local raw = R.files.readFile(run.raw)
	if not raw or raw == "" then
		res.problems[#res.problems + 1] = "Xyce wrote no results (see "..run.log..")"
		return nil,res.problems
	end
	res.plots = R.plugins.get("ngspice").readRaw(raw)
	-- results:plot([kind]): the last plot, or the last of a kind ("tran", "ac", "dc" ...)
	function res:plot(kind)
		for i = #self.plots,1,-1 do
			if not kind or self.plots[i].kind == kind then return self.plots[i] end
		end
	end
	P.last = res
	R.events.emit("simulationDone",run.sch,res)
	return res
end

-- Run a simulation in the background (the window stays live; Tools > Stop background jobs stops it)
function P.start(sch,onDone)
	onDone = onDone or function() end
	local run,problems = prepare(sch)
	if not run then
		onDone(nil,problems)
		return nil,problems
	end
	local job,msg = R.jobs.process{name = "Xyce",key = "xyce",command = run.command,output = run.log,
		onDone = function(job)
			if job.state == "stopped" then
				onDone(nil,{"The simulation was stopped"})
			else
				onDone(finish(run))
			end
		end}
	if not job then
		onDone(nil,{msg})
		return nil,{msg}
	end
	return job
end

-- The plugin's start: rigeda calls it when the plugin loads, with its settings. Adds Tools > Simulate (Xyce)
function P.init(rigeda,s)
	R = rigeda
	settings = s or {}
	R.gui.addMenu("&Tools","Simulate (&Xyce)",function()
		P.start(nil,function(res,problems)
			problems = res and res.problems or problems
			for _,p in ipairs(problems) do R.report("warning",p) end
			if res then
				R.report("info","Xyce: "..#res.plots.." plots, "..#problems.." problems")
			end
		end)
	end,"Shift+F9")
end

return P
