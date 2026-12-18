# Add a simulator: Xyce

This tutorial adds a simulator to rigeda: **xyce** runs [Xyce](https://xyce.sandia.gov), the open source circuit
simulator from Sandia National Laboratories, on the open schematic and shows its waveforms in the waveform viewer.
It is the second tutorial; [Your first plugin](bom.md) explains the parts of a plugin (its folder, its table, init,
menus and events), so start there if you have not written a plugin yet.

A simulator plugin does four things:

1. writes the schematic's netlist;
2. runs the simulator in the background, so the window stays live;
3. reads the simulator's results;
4. sends the event `simulationDone`, which the waveform viewer listens to.

Other plugins already do much of this work, and the plugin uses them:

* the **netlister** plugin writes the netlist (`netlist(sch, mode)`);
* the **ngspice** plugin reads raw files (`readRaw(text)`). Xyce writes its results in the same raw file format as
  ngspice (with its option `-r`), so the reader needs no change;
* **rigeda.jobs** runs a program in the background;
* the **waves** plugin shows whatever comes with `simulationDone`.

So the plugin is about 120 lines. It is in rigeda's folder, `doc/tutorials/xyce/init.lua`, and the whole of it is
at the end.

## Before you start: install Xyce

Download Xyce from [xyce.sandia.gov](https://xyce.sandia.gov/downloads/) (the serial version is enough) and install
it. Note the folder it goes to: the plugin needs the program, `Xyce.exe` on Windows, in the `bin` folder of the
installation.

## 1. The plugin's table

As in the first tutorial, the folder `xyce` has `init.lua`, which returns the plugin's table. This time `requires`
names two plugins: rigeda loads them first, and does not load xyce if they are missing.

```lua
local P = {
	_VERSION = "1.0",
	_DESCRIPTION = "Xyce: simulate the schematic with Xyce",
	requires = {"netlister","ngspice"},		-- the netlist, and the raw file reader
}
```

## 2. Find Xyce

The setting `xyce` is the program, or the folder it is in. Without it the plugin runs `Xyce` and the system finds it
on the PATH:

```lua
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
```

## 3. Write the netlist and the command

`R.plugins.get("netlister")` is the netlister plugin's table, and its `netlist` gives the text of the schematic's
netlist and the problems it found (unconnected pins, missing values ...). The analysis (`.tran`, `.ac`, `.dc` ...)
comes from a SPICE directive part on the schematic, as for ngspice.

The files go to the folder `sim` beside the schematic. The command line runs Xyce with three options: `-r` writes
the results to a raw file, `-a` writes that file as text (you can open it in an editor), and `-l` writes Xyce's
messages to a log file.

```lua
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
```

`prepare` is `local`: it is used only inside the plugin and is not part of its API.

## 4. Read the results

When Xyce ends, `finish` reads its log for errors and its raw file for the results. The ngspice plugin's `readRaw`
turns the raw file into plots: one for each analysis, with its signals. `results:plot(kind)` finds a plot of a kind,
the same as in the ngspice plugin's results, so the waveform viewer can use either.

Then `R.events.emit("simulationDone", sch, results)` tells every plugin that listens: the waveform viewer shows the
plots, and your own plugin could check the results too.

```lua
-- The results of a run: Xyce's errors from its log and the plots from its raw file. Sends simulationDone
local function finish(run)
	local res = {deck = run.deck,raw = run.raw,log = run.log,problems = {},plots = {}}
	for _,p in ipairs(run.problems or {}) do res.problems[#res.problems + 1] = "netlist: "..p end
	for line in (R.files.readFile(run.log) or ""):gmatch("[^\r\n]+") do
		local l = line:lower()
		if l:match("^%s*netlist error") or l:match("^%s*error") or l:match("^%s*user fatal") or l:match("^%s*fatal") then
			res.problems[#res.problems + 1] = "Xyce: "..line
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
```

## 5. Run it in the background

A simulation can take a while. `R.jobs.process` runs a program without waiting for it: the window stays live, the
status bar shows the job, and Tools > Stop background jobs stops it. The job follows the log file as Xyce writes it,
so Xyce's messages show in the log panel while it runs. When the program ends, `onDone` is called.

`start` gives the results to its own `onDone` too, so other code (a plugin, the Lua terminal, a test) can run a
simulation and use the results:

```lua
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
```

## 6. init: the menu item

The menu item Tools > Simulate (Xyce), with the key Shift+F9, starts a simulation and reports the problems:

```lua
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
```

## Try it out

1. **Add it.** Plugins > Plugin manager > **Add...**, choose the folder `doc/tutorials/xyce` in rigeda's folder (or
   your own copy of it) and keep the name `xyce`. The netlister, ngspice and waves plugins are in the list already.
2. **Tell it where Xyce is.** Select xyce > **Settings...** and type the folder of the installation (Lua strings take
   `/` in Windows paths):
   ```
   {xyce = "C:/Program Files/Xyce <version>/bin"}
   ```
   Skip this if `Xyce` runs from a command prompt. Then click **Load now**.
3. **Draw a circuit.** For example an RC low pass: a voltage source V1 with `TRAN` = `PULSE(0 1 0 1n 1n 5m 10m)`,
   R1 = 1k from `in` to `out`, C1 = 1u from `out` to ground, and a SPICE directive with `.tran 10u 3m`.
4. **Simulate.** Tools > Simulate (Xyce), or Shift+F9. Xyce's messages show in the log panel and the waveform viewer
   opens with the plots. The files are in the folder `sim` beside the schematic: `<schematic>.xyce.cir`, `.raw` and
   `.log`.
5. **Compare.** Tools > Simulate (ngspice), or F9, simulates the same schematic with ngspice.
6. **From the Lua terminal:**
   ```
   xyce = rigeda.plugins.get("xyce")
   xyce.start(nil, function(res, problems) print(res and #res.plots or problems[1]) end)
   v, t = xyce.last:plot("tran"):get("out")
   print(#t, v[#v])
   ```

If Xyce cannot read the netlist, its error ("Netlist error in file ... at or near line ...") shows as a warning;
open the `.cir` file at that line. The netlist is written in ngspice's form, and Xyce reads most of it. A part whose
line or model is written only for ngspice (a `.control` block, for example) needs a change for Xyce: the netlist
lines come from the library's netlist guidance (see [Libraries](../../README.md#libraries)).

## Where to go from here

* Make a netlist mode for Xyce: the netlister's modes (`P.modes`) and a library's `netlist.<mode>.lua` files let
  each part write its own Xyce line.
* Run Xyce with more options: add them to the command line in `prepare`, from a setting.
* Look at the ngspice plugin, `plugins/ngspice/init.lua`: it is the same shape, with more checks.

## The whole plugin

```lua
-- xyce plugin: simulates the open schematic with Xyce and shows the waveforms, the plugin of the tutorial "Add a
-- simulator" (doc/tutorials/xyce.md). The netlister plugin writes the netlist; Xyce writes its results as a raw file,
-- which the ngspice plugin reads; simulationDone(sch, results) then shows them in the waveform viewer.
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
	for line in (R.files.readFile(run.log) or ""):gmatch("[^\r\n]+") do
		local l = line:lower()
		if l:match("^%s*netlist error") or l:match("^%s*error") or l:match("^%s*user fatal") or l:match("^%s*fatal") then
			res.problems[#res.problems + 1] = "Xyce: "..line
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
```
