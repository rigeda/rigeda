-- ngspice plugin: simulates the open schematic with ngspice and reads the results (doc/Plan.md 20).
-- Simulate writes the netlist (the netlister plugin; the analyses, .tran, .ac, .dc, .op ..., come from SPICE directive
-- parts), runs ngspice in batch mode (ngspice_con -b -r <raw> -o <log> <deck>), reads the raw file and sends
-- simulationDone(sch, results). The files go to the schematic's folder: sim/<name>.cir, .raw and .log. ngspice's
-- errors and warnings (it ends without an error code even then) are reported from its log.
--
-- Settings: ngspice = the ngspice_con program, or its folder (default: ngspice_con found on the PATH). A relative path
-- is relative to the configuration's folder, else to rigeda's folder (the installed rigeda's config.lua has
-- ngspice = "ngspice": the ngspice that comes with it).
--
-- Results: {deck=, raw=, log=, problems = {...}, plots = {plot, ...}} and results:plot([kind]) (the last plot, or the
-- last of a kind: "tran", "ac", "dc", "op", "noise"). A plot: {title=, name=, kind=, complex=, points=,
-- vars = {{name=, type=}, ...}, values = {[i] = the values of vars[i]}} with plot:get(signal) the values of a variable
-- by its name or a net's name (out finds v(out); case does not matter; complex values are {re, im}) and the values
-- of the x axis (the first variable).
--
-- Back annotation (devices.lua): results:annotation(path, key, at) the value of a device (gm, vth ...) or of a pin
-- (v.<pin>, i.<pin>) at the operating point or at an x of an analysis, results:deviceName(path), results:node(path,
-- pin), results:vectors(path, key), results:deviceValues(path). Before writing the deck it sends
-- simulationPrepare(sch, request): request:save(path, key) adds what a key needs to the deck's .save lines (with
-- .save all when the deck has no .save of its own, so the rest is still saved).
--
-- Plugin functions (rigeda.plugins.get("ngspice")):
--   simulate([sch])        runs a simulation and waits for it: the results, or nil and the problems
--   start([sch][, onDone]) runs a simulation in the background (a rigeda.jobs program job: the window stays live,
--                          Tools > Stop background jobs kills ngspice): the job, or nil and the problems.
--                          onDone(results) or onDone(nil, problems) when it ends. Tools > ngspice > Simulate (F9) uses it
--   readRaw(text)          the plots of a raw file's text (ASCII or binary)
--   open(raw[, sch])       the results of an earlier simulation: its raw file, with the names of the design's netlist
--                          made again (the design should be as it was simulated); sends simulationDone like a
--                          simulation. sch: the open schematic by default (a block descended into: its top's design)
--   load(raw)              the results in a raw file, only read: no schematic needed (so no net names of the
--                          design: signals by ngspice's names, v(out)), and no simulationDone
--   program()              the ngspice program used, or nil
--   last                   the last results
--   commonValues(letter)   the values a device of a kind usually has (by the first letter of its name: m, q, d, r ...)
local _,folder = ...		-- the plugin name and folder
folder = folder or debug.getinfo(1,"S").source:match("^@(.*)[/\\]")

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "ngspice: simulate the schematic and read the results",
	requires = {"netlister"},
}

local R
local settings = {}

------------------------------------------------------------------------------------------------------------------------
-- Raw files

local KINDS = {
	["transient analysis"] = "tran",
	["ac analysis"] = "ac",
	["dc transfer characteristic"] = "dc",
	["operating point"] = "op",
	["noise spectral density curves"] = "noise",
}

local Plot = {}
Plot.__index = Plot

-- The values of a variable by its name, or of the net's voltage v(<name>); then the x axis values
function Plot:get(name)
	name = tostring(name):lower()
	for _,try in ipairs{name,"v("..name..")"} do
		for i,v in ipairs(self.vars) do
			if v.name:lower() == try then
				return self.values[i],self.values[1]
			end
		end
	end
	return nil
end

function Plot:names()
	local out = {}
	for _,v in ipairs(self.vars) do out[#out + 1] = v.name end
	return out
end

-- Read one plot from text at position pos. Returns the plot and the position after it, or nil
local function readPlot(text,pos)
	local plot = setmetatable({vars = {},values = {}},Plot)
	local nvars,npoints
	local dataStart,binary
	while true do
		local e = text:find("\n",pos,true)
		if not e then return nil end
		local line = text:sub(pos,e-1):gsub("\r$","")
		pos = e + 1
		local key,val = line:match("^([^:]+):%s*(.-)%s*$")
		if line:match("^Binary:") then
			binary,dataStart = true,pos
			break
		elseif line:match("^Values:") then
			binary,dataStart = false,pos
			break
		elseif key == "Title" then plot.title = val
		elseif key == "Plotname" then
			plot.name = val
			plot.kind = KINDS[val:lower()] or val:lower()
		elseif key == "Flags" then plot.complex = val:lower():find("complex",1,true) ~= nil
		elseif key == "No. Variables" then nvars = tonumber(val)
		elseif key == "No. Points" then npoints = tonumber(val)
		elseif key == "Variables" then
			for _ = 1,nvars or 0 do
				local e2 = text:find("\n",pos,true)
				local vl = text:sub(pos,(e2 or #text+1)-1)
				pos = (e2 or #text) + 1
				local _,vname,vtype = vl:match("^%s*(%d+)%s+(%S+)%s+(%S+)")
				plot.vars[#plot.vars + 1] = {name = vname or "?",type = vtype or ""}
			end
		end
	end
	nvars,npoints = nvars or #plot.vars,npoints or 0
	for i = 1,nvars do plot.values[i] = {} end
	plot.points = npoints
	if binary then
		local size = plot.complex and 16 or 8
		for p = 1,npoints do
			for i = 1,nvars do
				if plot.complex then
					local re,im = string.unpack("<d<d",text,dataStart)
					plot.values[i][p] = {re,im}
				else
					plot.values[i][p] = (string.unpack("<d",text,dataStart))
				end
				dataStart = dataStart + size
			end
		end
		return plot,dataStart
	end
	-- ASCII: each point: its index and the first value, then a value a line; complex values are re,im. Empty lines
	-- between the points (Xyce writes them) are skipped
	pos = dataStart
	local function nextValue()
		while text:sub(pos,pos):match("[\r\n]") do pos = pos + 1 end
		local s,e,v = text:find("^[ \t]*[^\n]-([^%s]+)[ \t\r]*\n",pos)
		if not s then return nil end
		pos = e + 1
		return v
	end
	for p = 1,npoints do
		for i = 1,nvars do
			local v = nextValue()
			if not v then return plot,pos end
			if plot.complex then
				local re,im = v:match("^([^,]+),([^,]+)$")
				plot.values[i][p] = {tonumber(re) or 0,tonumber(im) or 0}
			else
				plot.values[i][p] = tonumber(v)
			end
		end
	end
	-- an empty line may separate the plots
	while text:sub(pos,pos):match("[\r\n]") do pos = pos + 1 end
	return plot,pos
end

function P.readRaw(text)
	local plots = {}
	local pos = 1
	while pos <= #text do
		local s = text:find("Title:",pos,true)
		if not s then break end
		local plot,nextPos = readPlot(text,s)
		if not plot then break end
		plots[#plots + 1] = plot
		pos = nextPos
	end
	return plots
end

------------------------------------------------------------------------------------------------------------------------
-- Running ngspice

local Results = {}
Results.__index = Results
local Devices = dofile((folder or "plugins/ngspice").."/devices.lua"){}
Devices.attach(Results)

function P.commonValues(letter)
	local list = Devices.COMMON[tostring(letter):sub(1,1):lower()] or {}
	local out = {}
	for i,v in ipairs(list) do out[i] = v end
	return out
end

function Results:plot(kind)
	for i = #self.plots,1,-1 do
		if not kind or self.plots[i].kind == kind then
			return self.plots[i]
		end
	end
end

function P.program()
	local p = settings.ngspice
	if type(p) == "string" and p ~= "" then
		p = R.resolvePath(p)
		if R.files.isFile(p) then return p end
		for _,n in ipairs{"ngspice_con.exe","ngspice_con","bin/ngspice_con.exe","bin/ngspice_con","ngspice"} do
			local f = R.files.join(p,n)
			if R.files.isFile(f) then return f end
		end
		return nil
	end
	-- on the PATH
	local cmd = package.config:sub(1,1) == "\\" and "where ngspice_con 2>nul" or "command -v ngspice_con ngspice 2>/dev/null"
	local h = io.popen(cmd)
	if h then
		local first = h:read("*l")
		h:close()
		if first and first ~= "" then return first end
	end
end

local ANALYSES = {"tran","ac","dc","op","noise","tf","disto","pz","sens","sp"}

-- The netlist and the files of a simulation: {sch=, deck=, raw=, log=, command=, problems=}, or nil and the problems
local function prepare(sch)
	sch = sch or R.schematic()
	if not sch then return nil,{"No schematic is open"} end
	local NL = R.plugins.get("netlister")
	if not NL then return nil,{"The netlister plugin is not loaded"} end
	local prog = P.program()
	if not prog then
		return nil,{"ngspice not found: set the ngspice plugin's setting ngspice to ngspice_con (or its folder) in the "..
			"plugin manager"}
	end
	local text,problems,names = NL.netlist(sch,"ngspice")
	if not text then return nil,problems end
	-- what the plugins ask to save (back annotation): .save lines before .end
	local wanted,seen = {},{}
	local probe = setmetatable({names = names,plots = {}},Results)
	local request = {save = function(_,path,key)
		for _,v in ipairs(probe:vectors(path,key)) do
			if not seen[v] then
				seen[v] = true
				wanted[#wanted + 1] = v
			end
		end
	end,
	-- the name an instance has in the netlist (m1, m.xu3.m1: its letter is its kind), or nil
	deviceName = function(_,path) return probe:deviceName(path) end}
	R.events.emit("simulationPrepare",sch,request)
	if #wanted > 0 then
		local own = false
		for line in text:gmatch("[^\n]+") do
			if line:lower():match("^%s*%.save") then own = true end
		end
		local add = {}
		if not own then add[1] = ".save all" end
		for i = 1,#wanted,8 do
			add[#add + 1] = ".save "..table.concat(wanted," ",i,math.min(i + 7,#wanted))
		end
		local before,last = text:match("^(.*\n)(%.end%s*)$")
		if before then
			text = before..table.concat(add,"\n").."\n"..last
		else
			text = text..table.concat(add,"\n").."\n"
		end
	end
	local found
	for line in text:gmatch("[^\n]+") do
		local a = line:lower():match("^%.(%a+)")
		for _,k in ipairs(ANALYSES) do
			if a == k then found = true end
		end
	end
	if not found then
		return nil,{"The netlist has no analysis: place a SPICE directive (basic library) with one, e.g. .tran 1u 1m"}
	end
	local dir = R.files.join(sch.component.folder,"sim")
	R.files.mkdirs(dir)
	local base = R.files.join(dir,sch.component.name)
	local deck,raw,log = base..".cir",base..".raw",base..".log"
	local ok,err = R.files.writeFile(deck,text)
	if not ok then return nil,{err} end
	os.remove(raw)
	os.remove(log)
	return {sch = sch,deck = deck,raw = raw,log = log,problems = problems,names = names,
		command = string.format('"%s" -b -r "%s" -o "%s" "%s"',prog,raw,log,deck)}
end

-- The results in a raw file, only read (no net names of a design, no simulationDone): results, or nil and why
function P.load(raw)
	local text = R.files.readFile(raw)
	if not text or text == "" then return nil,"Cannot read "..tostring(raw) end
	local ok,plots = pcall(P.readRaw,text)
	if not ok or type(plots) ~= "table" or #plots == 0 then return nil,"No results in "..tostring(raw) end
	return setmetatable({raw = raw,problems = {},plots = plots},Results)
end

function P.open(raw,sch)
	sch = sch or R.schematic()
	if not sch or sch.kind == "drawing" then return nil,"Open the schematic that was simulated first" end
	local top = sch
	if sch.path and sch.path.top then
		local rep = R.representationOf(sch.path.top)
		local t = rep and R.readSchematic(rep)
		if t then top = t end
	end
	local NL = R.plugins.get("netlister")
	if not NL then return nil,"The netlister plugin is not loaded" end
	local _,_,names = NL.netlist(top,"ngspice")
	local text = R.files.readFile(raw)
	if not text or text == "" then return nil,"Cannot read "..tostring(raw) end
	local ok,plots = pcall(P.readRaw,text)
	if not ok or type(plots) ~= "table" or #plots == 0 then return nil,"No results in "..tostring(raw) end
	local res = setmetatable({raw = raw,problems = {},plots = plots,names = names,top = names and names.top},Results)
	P.last = res
	R.events.emit("simulationDone",sch,res)
	return res
end

-- The results of a simulation that ran (ngspice's log and raw file); sends simulationDone
local function finish(run)
	local sch,deck,raw,log,problems = run.sch,run.deck,run.raw,run.log,run.problems
	local res = setmetatable({deck = deck,raw = raw,log = log,problems = {},plots = {},names = run.names,
		top = run.names and run.names.top},Results)
	for _,p in ipairs(problems or {}) do res.problems[#res.problems + 1] = "netlist: "..p end
	local logText = R.files.readFile(log) or ""
	for line in logText:gmatch("[^\r\n]+") do
		if line:match("^%s*[Ee]rror") or line:match("^%s*[Ww]arning") then
			res.problems[#res.problems + 1] = "ngspice: "..line:gsub("^%s+","")
		end
	end
	local rawText = R.files.readFile(raw)
	if not rawText or rawText == "" then
		res.problems[#res.problems + 1] = "ngspice wrote no results (see "..log..")"
		return nil,res.problems
	end
	res.plots = P.readRaw(rawText)
	P.last = res
	R.events.emit("simulationDone",sch,res)
	return res
end

function P.simulate(sch)
	local run,problems = prepare(sch)
	if not run then return nil,problems end
	-- what ngspice prints goes nowhere (its messages are in the log)
	local windows = package.config:sub(1,1) == "\\"
	local cmd = run.command..(windows and " >nul 2>&1" or " >/dev/null 2>&1")
	if windows then
		cmd = '"'..cmd..'"'		-- cmd /c takes away the outer quotes
	end
	os.execute(cmd)
	return finish(run)
end

function P.start(sch,onDone)
	local run,problems = prepare(sch)
	if not run then
		if onDone then onDone(nil,problems) end
		return nil,problems
	end
	local job,msg = R.jobs.process{name = "ngspice",key = "ngspice",command = run.command,output = run.log,
		onDone = function(job)
		if job.state == "stopped" then
			if onDone then onDone(nil,{"The simulation was stopped",stopped = true}) end
			return
		end
		local res,pr = finish(run)
		if onDone then onDone(res,pr) end
	end}
	if not job then
		if onDone then onDone(nil,{msg}) end
		return nil,{msg}
	end
	return job
end

------------------------------------------------------------------------------------------------------------------------

local function report(res,problems)
	for i,p in ipairs(problems or {}) do
		if i > 20 then break end
		R.report("warning",p)
	end
	if res then
		local parts = {}
		for _,pl in ipairs(res.plots) do
			parts[#parts + 1] = (pl.name or "?").." ("..#pl.vars.." signals, "..pl.points.." points)"
		end
		R.report(#problems > 0 and "warning" or "info","Simulated: "..table.concat(parts,"; ")..
			(#problems > 0 and (" with "..#problems.." problems") or ""))
	end
end

-- The plugin's start: rigeda calls it when the plugin loads, with its settings. Adds Tools > ngspice > Simulate (F9)
function P.init(rigeda,s)
	R = rigeda
	settings = s or {}
	R.gui.addMenu(nil,"&Simulate",function()
		P.start(nil,function(res,problems)
			if problems and problems.stopped then return end	-- the status bar says it
			report(res,res and res.problems or problems)
		end)
	end,"F9")
end

return P
