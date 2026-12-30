-- Waveform viewer plugin (doc/Plan.md 20): plots of simulation results, scriptable from the Lua terminal.
-- The plot itself is an object (plot.lua: traces, ranges, cursors, measurements, drawn on any DC by gnuplot through
-- luagnuplot); the viewer window is one host of it. After every simulation (the ngspice plugin's simulationDone) the
-- open viewers show the new results, and the first simulation opens one (setting autoOpen). Selecting a wire or a
-- net label adds its net's signal to the viewer (setting followSelection).
--
-- The viewer (viewer.lua): a menu bar, a tool bar, a side panel that hides (Ctrl+L) and strips of plots one above the
-- other. The side panel: the results open (each simulation's and those opened), the plot of the results and what AC
-- traces show, the signals (tick to show in the strip in use), the Lua of the signal selected, the readout of the
-- cursors and the measurements. Mouse: click puts cursor 1, Shift+click cursor 2, drag zooms into an x range, the
-- wheel zooms x around the mouse, Ctrl+wheel zooms y, double click shows everything. View > Axes: the ranges, log axes.
--
-- The API, rigeda.waves (also rigeda.plugins.get("waves")):
--   waves.results()                 the last simulation's results
--   waves.viewer()                  the viewer (opened when needed): {plot = <the strip in use>, strips =, frame =,
--                                   refresh(), close(), command(name)}
--   waves.add(signal[, opts]), waves.remove(signal[, n]), waves.clear([n])   the traces of strip n, default the
--                                   strip in use (opts as plot:add, and source = <the name of results open>,
--                                   strip = n)
--   waves.addStrip(), waves.removeStrip([n]), waves.strip([n]), waves.strips()   the strips
--   waves.sources(), waves.source(name), waves.load(file), waves.closeSource(name)   the results open in the viewer
--   waves.part(part)                what the AC traces show: db, phase, mag, real or imag (plot:setPart)
--   waves.zoom(x1, x2[, y1, y2]), waves.autoscale(), waves.scale{xlog =, ylog =}, waves.cursor(n, x)
--   waves.measure(signal, kind[, a, b[, level]])   a measurement shown in the viewer; returns its value now
--   waves.value(signal, kind[, a, b[, level]])     a value without adding it (kinds: plot.lua's measure)
--   waves.new([opts])               a plot object of one's own (waves.Plot is plot.lua)
-- Plots on the schematic (sheet.lua): drawn from the last results, kept as a picture in the schematic too.
--   waves.placePlot{x1=, y1=, x2=, y2=, signals = {...}, kind =, title =}   a plot on the open schematic
--   waves.probe(x, y[, w, h])       a probe: a plot of the net of the wire through x,y, beside it, following the wire
--   waves.plots([sch])              the plots of a schematic (lua-gl IMAGE objects with data.plot)
--   waves.setPlot(obj, {signals =, kind =, title =})   change a plot (can be undone); false removes a key
--   waves.plotSignals(obj)          the signals a plot shows (a probe's net now)
--   waves.updatePictures([sch])     keep each plot's picture from the last results (done after every simulation)
-- Back annotation (annotate.lua): the waves annotator fills the annotation slots (rigeda.annotators) with results: a
-- part's by the device letter (M: vth, gm, vdsat; Q: ic, gm; D: id; R, C, L, V: the current), a pin's its voltage and
-- current, a net's (or a port's) its voltage, the schematic's own the annotation point.
--   waves.annotate(on)              the waves annotator on (it fills the slots) or off
--   waves.annotating()              whether it is the active annotator
--   waves.annotationText(target, slot)   what it shows in a slot (target: Schematic:slotTarget's), or nil
--   waves.annotateAt(point)         the annotation point: {kind = "op"} or {kind = "tran", x = 1e-3};
--                                   nil: auto (the operating point, else the end of the last analysis)
--   waves.annotationPoint()         the point in use (nil: none)
--   waves.followCursor(on)          the annotation point follows cursor 1 of the viewer
--   waves.resetAnnotation()         empty the slots until the next simulation
--   waves.openResults(file)         the results of an earlier simulation (its raw file; the ngspice plugin's open)
-- GUI (in the Waveforms submenus): Tools > Waveforms > Waveform viewer, Plot on the schematic (the signals, then drag
-- its box), Open simulation results...; right click a wire > Waveforms > Probe; right click a plot > Waveforms >
-- Signals, Analysis, Title, Open in the waveform viewer. Tools > Waveforms > Back annotation > Annotate (on or off),
-- At the operating point, At..., Follow the cursor (a check mark), Reset.
-- Settings: autoOpen (true), followSelection (true), saveAnnotated (false: the simulation saves what the slots would
-- show, the open schematic's and those inside its blocks), annotateKinds ({<device letter> = {<keys of the part's
-- slots>}}), annotatePins ({<key of a pin's first slot>, <second>}: default {"v", "i"}).
local pluginName,folder = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Waveforms: plots of simulation results, cursors and measurements, from the Lua terminal too",
	requires = {},
}

local R
local settings = {}
local Plot = dofile((folder or "plugins/waves").."/plot.lua")
P.Plot = Plot

local lastResults
local viewerObj		-- the open viewer
local Sheet			-- the plots on the schematic (sheet.lua), made by init
local Annot			-- back annotation (annotate.lua), made by init

-- The kind of plot (tran, dc ...) a viewer shows: its first trace's, else the last of the results
local function viewerKind(v)
	local t = v and v.plot and v.plot.list and v.plot.list[1]
	if t and t.kind then return t.kind end
	local pl = lastResults and lastResults.plots and lastResults.plots[#lastResults.plots]
	return pl and pl.kind
end
local function cursorMoved(v,n,x)
	if Annot then Annot.cursorMoved(n,x,viewerKind(v)) end
end

------------------------------------------------------------------------------------------------------------------------
-- Numbers

P.eng = Plot.eng		-- an engineering number: 1.5m, 500u, 2.2k

------------------------------------------------------------------------------------------------------------------------
-- The viewer window

local function theme()
	local c = R.config.colors or {}
	local bg = c.background or {255,255,255}
	local light = bg[1]*0.3 + bg[2]*0.59 + bg[3]*0.11 > 128
	return {background = bg,text = c.text or (light and {0,0,0} or {230,230,230}),
		grid = light and {215,215,215} or {60,64,72},cursor = light and {184,120,0} or {242,177,52}}
end

-- The net of the selected wire or net label, or nil
local function selectedNet()
	local ok,editor = pcall(require,"rigeda.editor")
	local sch = R.schematic()
	if not ok or not sch or sch.kind == "drawing" then return nil end
	for _,s in ipairs(editor.selection) do
		if s.kind == "label" and s.obj and s.obj.data then
			return s.obj.data.text
		elseif s.kind == "wire" and s.conn then
			local seg = type(s.seg) == "number" and s.conn.segments[s.seg] or s.seg
			for _,n in ipairs(sch:nets()) do
				for _,sg in ipairs(n.segments or {}) do
					if sg == seg then return n:name() end
				end
			end
		end
	end
end

-- What the viewer offers for complex values (an AC plot)
local PARTS = {{part = "db",label = "dB"},{part = "phase",label = "Phase (degrees)"},{part = "mag",label = "Magnitude"},
	{part = "real",label = "Real part"},{part = "imag",label = "Imaginary part"}}

------------------------------------------------------------------------------------------------------------------------
-- The results open: each simulation's (a simulation writing the same raw file again replaces its results: the same
-- schematic simulated again) and those opened (waves.load). {key = <the raw file>, name =, results =}, in the order
-- they came
local sources = {}

local function sourceByKey(key)
	for i,s in ipairs(sources) do
		if s.key == key then return s,i end
	end
end

-- a source by its name, raw file (key) or results
local function findSource(which)
	for i,s in ipairs(sources) do
		if s.key == which or s.name == which or s.results == which then return s,i end
	end
end

local function addSource(res)
	local key = res.raw or tostring(res)
	local s = sourceByKey(key)
	if s then
		s.results = res
		return s
	end
	local base = res.raw and tostring(res.raw):match("([^/\\]+)$"):gsub("%.[Rr][Aa][Ww]$","") or "results"
	local nm,n = base,1
	while findSource(nm) do
		n = n + 1
		nm = base.." ("..n..")"
	end
	s = {key = key,name = nm,results = res}
	sources[#sources + 1] = s
	return s
end

-- The strips of a viewer: plot objects one above the other; v.plot is the one in use (v.active)
local function newStrip()
	local p = Plot.new()
	if lastResults then p:setData(lastResults) end
	for _,s in ipairs(sources) do p:setSource(s.key,s.results,s.name) end
	return p
end

local function initStrips(v)
	v.strips = {newStrip()}
	v.active = 1
	v.plot = v.strips[1]
end

local function setActive(v,n)
	n = math.max(1,math.min(#v.strips,math.floor(tonumber(n) or v.active)))
	v.active = n
	v.plot = v.strips[n]
end

local function addStrip(v)
	local p = newStrip()
	table.insert(v.strips,v.active + 1,p)
	setActive(v,v.active + 1)
	return p
end

-- Strip n of a viewer (nil: the one in use), the strips down to n added when there are fewer (the one in use
-- stays): its plot, or nil and why
local function stripOf(v,n)
	if n == nil then return v.plot end
	if type(n) ~= "number" or n < 1 or n ~= math.floor(n) then
		return nil,"A strip is a number from 1: "..tostring(n)
	end
	while #v.strips < n do v.strips[#v.strips + 1] = newStrip() end
	return v.strips[n]
end

local function removeStrip(v,n)
	n = n or v.active
	if not v.strips[n] then return end
	if #v.strips == 1 then
		v.strips[1]:clear()
		return
	end
	table.remove(v.strips,n)
	setActive(v,n < v.active and v.active - 1 or v.active)
end

-- The kind of plot a strip shows (its first trace's), or nil
local function stripKind(p)
	local t = p.list[1]
	return t and (t.kind or t.plot)
end

-- The strips that share p's x axis: those of the same kind of plot (and the empty ones)
local function group(v,p)
	local k,out = stripKind(p),{}
	for _,q in ipairs(v.strips) do
		local kq = stripKind(q)
		if q == p or k == nil or kq == nil or kq == k then out[#out + 1] = q end
	end
	return out
end

local function zoomX(v,p,x1,x2)
	for _,q in ipairs(group(v,p)) do q:zoomX(x1,x2) end
end

local function cursorAll(v,p,n,x)
	for _,q in ipairs(group(v,p)) do q:setCursor(n,x) end
	cursorMoved(v,n,x)
end

-- log axes: x for p's group, y for p
local function scale(v,p,opts)
	if opts.xlog ~= nil or opts.xauto then
		for _,q in ipairs(group(v,p)) do q:setScale{xlog = opts.xlog,xauto = opts.xauto} end
	end
	if opts.ylog ~= nil then p:setScale{ylog = opts.ylog} end
end

local headless		-- without wx: a viewer that is only its strips (tests and scripts)

local function eachViewer(f)
	if viewerObj then f(viewerObj) end
	if headless then f(headless) end
end

local Viewer		-- the window (viewer.lua), made when first opened

local function openViewer()
	if viewerObj then
		viewerObj.frame:Raise()
		return viewerObj
	end
	Viewer = Viewer or dofile((folder or "plugins/waves").."/viewer.lua"){R = R,Plot = Plot,W = P,
		Icons = dofile((folder or "plugins/waves").."/icons.lua"),core = {
		PARTS = PARTS,theme = theme,selectedNet = selectedNet,
		sources = function() return sources end,last = function() return lastResults end,
		initStrips = initStrips,setActive = setActive,addStrip = addStrip,removeStrip = removeStrip,group = group,
		zoomX = zoomX,cursor = cursorAll,scale = scale,
		opened = function(v) viewerObj = v end,
		closed = function(v) if viewerObj == v then viewerObj = nil end end,
	}}
	return Viewer.open()
end

------------------------------------------------------------------------------------------------------------------------
-- The API

-- The last simulation's results (the ngspice plugin's: results:plot(kind):get(signal)), or nil
function P.results()
	return lastResults
end

-- The waveform viewer, opened when needed: {plot = <the strip in use>, strips = {<plot objects>}, active = <n>,
-- frame =, refresh(), reload(), close(), command(name), picture()}. Without a window (headless) a viewer that is
-- only its strips
function P.viewer()
	if wx and not P.headless then return openViewer() end
	if not headless then
		headless = {refresh = function() end,reload = function() end,close = function() headless = nil end}
		initStrips(headless)
	end
	return headless
end

local function viewer() return P.viewer() end

-- Show a trace in the viewer: a signal of the results ("out" is v(out), "i(v1)") or a curve of one's own (opts.data
-- or opts.compute, signal its name; it replaces the trace of its name). It goes in the strip in use unless
-- opts.strip says another. Returns the trace, or nil and why. opts, each optional:
--   * plot: the plot of the results, "tran", "ac", "dc" ... (default the last one)
--   * part: what complex (AC) values show: "db", "phase", "mag", "real" or "imag" (default the viewer's)
--   * color: {r, g, b} (default the next of the palette)
--   * label: the name the legend shows (default the signal)
--   * style: "lines" (the default), "points" (a dot on each point, no line) or "linespoints"
--   * strip: the strip it goes in, 1 the top one (default the strip in use, which stays in use); the strips down to
--     it are added if there are fewer
--   * source: the name of results open in the viewer (waves.sources()): the signal of those results (default the
--     last results)
--   * data: {x = {...}, y = {...}}: a fixed curve of one's own
--   * compute: function(get, results) return x, y end: a curve of one's own worked out from the results, again
--     after every simulation; get(name) gives a signal's values and the x axis (of opts.plot's plot); y may be
--     complex, {re, im}
function P.add(signal,opts)
	local v = viewer()
	local p,perr = stripOf(v,opts and opts.strip)
	if not p then return nil,perr end
	if opts and opts.source ~= nil then
		local s = findSource(opts.source)
		if not s then return nil,"No results "..tostring(opts.source).." are open (waves.sources())" end
		local o = {}
		for k,val in pairs(opts) do o[k] = val end
		o.source = s.key
		opts = o
	end
	local t,err = p:add(signal,opts)
	if not t then R.report("warning","waves.add "..tostring(signal)..": "..tostring(err)) end
	v.reload()
	return t,err
end

-- Take a trace (by its signal or name) out of strip n (default the strip in use)
function P.remove(signal,n)
	local v = viewer()
	local p = n == nil and v.plot or v.strips[n]
	if not p then return nil,"No strip "..tostring(n) end
	p:remove(signal)
	v.reload()
	return true
end
-- Take every trace and measurement out of strip n (default the strip in use)
function P.clear(n)
	local v = viewer()
	local p = n == nil and v.plot or v.strips[n]
	if not p then return nil,"No strip "..tostring(n) end
	p:clear()
	v.reload()
	return true
end
-- What the AC traces show: "db", "phase", "mag", "real" or "imag". Returns true, or nil and why
function P.part(part)
	local v = viewer()
	local ok,err = v.plot:setPart(part)
	v.refresh()
	return ok,err
end
-- Show x from x1 to x2 (in the strips sharing the x axis of the one in use) and y from y1 to y2 (the strip in use;
-- not given: y fits what is shown)
function P.zoom(x1,x2,y1,y2)
	local v = viewer()
	zoomX(v,v.plot,x1,x2)
	v.plot:zoomY(y1,y2)
	v.refresh()
end
-- Show everything in the viewer (the traces' whole range, every strip)
function P.autoscale()
	local v = viewer()
	for _,p in ipairs(v.strips) do p:autoscale() end
	v.refresh()
end
-- Log axes of the strip in use: opts = {xlog = true/false, ylog = true/false} (the keys given; xlog for the strips
-- sharing its x axis too; xauto = true: log x for an AC plot, linear otherwise)
function P.scale(opts)
	local v = viewer()
	scale(v,v.plot,opts or {})
	v.refresh()
end
-- Put cursor n (1 or 2) at x (in the strips sharing the x axis of the one in use); returns each trace's value
-- there in the strip in use ({{signal =, value =}, ...}) and x
function P.cursor(n,x)
	local v = viewer()
	cursorAll(v,v.plot,n,x)
	v.refresh()
	return v.plot:cursorValues(n)
end

-- A new strip under the one in use, and it is in use (the traces added go there): its plot object
function P.addStrip()
	local v = viewer()
	local p = addStrip(v)
	v.reload()
	return p
end
-- Take strip n (default the one in use) away; the last one is only emptied
function P.removeStrip(n)
	local v = viewer()
	removeStrip(v,n)
	v.reload()
end
-- Use strip n (the traces added go there; default the one in use): its plot object
function P.strip(n)
	local v = viewer()
	if n then setActive(v,n) v.reload() end
	return v.plot
end
-- The strips of the viewer: {<plot object>, ...} (top to bottom), and the number of the one in use
function P.strips()
	local v = viewer()
	return v.strips,v.active
end

-- The results open in the viewer: {{name =, raw =, results =}, ...} (each simulation's, a simulation of the same
-- raw file replacing its results, and those opened with waves.load)
function P.sources()
	local out = {}
	for _,s in ipairs(sources) do out[#out + 1] = {name = s.name,raw = s.results.raw,results = s.results} end
	return out
end
-- Results open in the viewer, by their name (as the viewer lists them) or raw file: results, or nil
function P.source(which)
	local s = findSource(which)
	return s and s.results
end
-- Open the results in a raw file beside the others (the ngspice plugin's load: not the last results, no back
-- annotation from them; signals by ngspice's names). Returns the name the viewer gives them, or nil and why
function P.load(file)
	local NG = R.plugins.get("ngspice")
	if not NG or not NG.load then return nil,"Opening results needs the ngspice plugin" end
	local res,err = NG.load(file)
	if not res then return nil,err end
	local old = sourceByKey(res.raw)
	if old and old.results then res.names,res.top = old.results.names,old.results.top end
	local s = addSource(res)
	eachViewer(function(v)
		for _,p in ipairs(v.strips) do p:setSource(s.key,s.results,s.name) end
		v.reload(s)
	end)
	return s.name
end
-- Take results out of the viewer (by name or raw file), and the traces of them
function P.closeSource(which)
	local s,i = findSource(which)
	if not s then return nil,"No results "..tostring(which).." are open" end
	table.remove(sources,i)
	eachViewer(function(v)
		for _,p in ipairs(v.strips) do
			p:setSource(s.key,nil)
			for k = #p.list,1,-1 do
				if p.list[k].source == s.key then table.remove(p.list,k) end
			end
		end
		v.reload()
	end)
	return true
end

-- A measurement shown in the viewer's readout, and its value now (or nil and why). kind: max, min, pp, avg, rms
-- (over the x range shown, or a..b), at (the value at x = a), cross (the first x where it crosses a; b = "rise" or
-- "fall"), period, freq (from its crossings of level, default the average of the second half)
function P.measure(signal,kind,a,b,level)
	local v = viewer()
	v.plot:addMeasure(signal,kind,a,b,level)
	v.refresh()
	return v.plot:measure(signal,kind,a,b,level)
end

-- A measurement's value (as measure) without adding it to the viewer
function P.value(signal,kind,a,b,level)
	return viewer().plot:measure(signal,kind,a,b,level)
end

-- A plot object of one's own, with the last results: opts = {title =, xlog =, ylog =}. It has the viewer's
-- methods (plot:add, plot:zoom, plot:measure ...: help("waves.Plot.Object")) and draws on any wx DC: plot:draw(dc,
-- w, h, theme)
function P.new(opts)
	local p = Plot.new(opts)
	if lastResults then p:setData(lastResults) end
	return p
end

------------------------------------------------------------------------------------------------------------------------

-- The plugin's end (rigeda calls it when it is unloaded or reloaded): closes the viewer
function P.unload()
	if viewerObj then viewerObj.close() end
	local sch = R and R.schematic()
	if sch and sch.cnvobj and sch.cnvobj.options then sch.cnvobj.options.imageDraw = nil end
	if Sheet then Sheet.stopSettling() end
	if R and R.annotators and Annot then R.annotators.unregister(Annot.NAME) end
	headless = nil
	sources = {}
	if R and R.waves == P then R.waves = nil end
end

-- The plugin's start: rigeda calls it when the plugin loads, with its settings. Sets rigeda.waves and opens
-- the viewer after each simulation (unless settings.autoOpen is false)
function P.init(rigeda,s)
	R = rigeda
	settings = s or {}
	R.waves = P
	Sheet = dofile((folder or "plugins/waves").."/sheet.lua"){R = R,Plot = Plot,theme = theme,
		results = function() return lastResults end,
		show = function(signals,kind)
			if not wx then return end
			local v = openViewer()
			if lastResults then v.plot:setData(lastResults) end
			v.plot:clear()
			for _,sg in ipairs(signals) do v.plot:add(sg,{plot = kind}) end
			v.reload()
		end}
	P.placePlot,P.probe,P.plots,P.setPlot = Sheet.place,Sheet.probe,Sheet.plots,Sheet.set
	P.plotSignals,P.updatePictures = Sheet.signals,Sheet.updatePictures
	Sheet.attach(R.schematic())
	Annot = dofile((folder or "plugins/waves").."/annotate.lua"){R = R,
		results = function() return lastResults end,settings = function() return settings end}
	P.annotate,P.annotating,P.annotationText = Annot.annotate,Annot.active,Annot.text
	P.annotateAt,P.followCursor,P.resetAnnotation = Annot.setPoint,Annot.follow,Annot.reset
	-- The annotation point in use ({kind = "op"} or {kind =, x =}), or nil (reset, or nothing to annotate at)
	function P.annotationPoint() return Annot.point() end
	-- Open the results of an earlier simulation (its raw file; the ngspice plugin's open): they become the last
	-- results (simulationDone). The design should be as it was simulated
	function P.openResults(file)
		local NG = R.plugins.get("ngspice")
		if not NG or not NG.open then return nil,"Opening results needs the ngspice plugin" end
		return NG.open(file)
	end
	R.annotators.register(Annot.NAME,{label = "Back annotation (waveforms)",text = Annot.text})
	R.events.subscribe("schematicOpened",function() if Annot.active() then R.annotators.refresh() end end,pluginName)
	R.events.subscribe("simulationPrepare",Annot.prepare,pluginName)
	R.events.subscribe("schematicOpened",Sheet.attach,pluginName)
	R.events.subscribe("itemMenu",Sheet.itemMenu,pluginName)
	R.events.subscribe("simulationDone",function(_,res)
		lastResults = res
		local src = addSource(res)
		Sheet.updatePictures(R.schematic())
		Annot.simulationDone()
		if not viewerObj and not headless and wx and not P.headless and settings.autoOpen ~= false then
			openViewer()
		end
		eachViewer(function(v)
			for _,p in ipairs(v.strips) do
				p:setSource(src.key,res,src.name)
				p:setData(res)
			end
			v.reload(src)
		end)
	end,pluginName)
	R.events.subscribe("selectionChanged",function()
		if settings.followSelection == false or not viewerObj then return end
		local n = selectedNet()
		if n then
			viewerObj.plot:add(n)
			viewerObj.reload()
		end
	end,pluginName)
	R.gui.addMenu(nil,"&Waveform viewer",function()
		if wx then openViewer() end
	end)
	R.gui.addMenu(nil,"&Plot on the schematic",Sheet.startPlace)
	R.gui.addMenu(nil,"&Open simulation results...",function()
		if not wx then return end
		local okG,G = pcall(require,"rigeda.wxgui")
		local sch = R.schematic()
		local dir = sch and sch.component and R.files.join(sch.component.folder,"sim") or ""
		local dlg = wx.wxFileDialog(okG and G.frame or wx.NULL,"The results of an earlier simulation (its raw file)",dir,
			"","ngspice results (*.raw)|*.raw|All files|*.*",wx.wxFD_OPEN + wx.wxFD_FILE_MUST_EXIST)
		if dlg:ShowModal() == wx.wxID_OK then
			local res,msg = P.openResults(dlg:GetPath())
			if not res then R.report("error",tostring(msg)) end
		end
		dlg:Destroy()
	end)
	-- back annotation: on or off, the point, following the cursor
	local function hint(what) return Annot.hintNoSlots(what) end
	R.gui.addMenu("Tools/&Back annotation","A&nnotate",function()
		local on = not Annot.active()
		Annot.annotate(on)
		if on and not hint("Annotating, but") then
			R.gui.message("Annotating at "..Annot.describe(Annot.point()))
		elseif not on then
			R.gui.message("Back annotation is off")
		end
	end,{checked = function() return Annot.active() end})
	R.gui.addMenu("Tools/&Back annotation","At the &operating point",function()
		P.annotateAt({kind = "op"})
		R.gui.message("Annotating at the operating point"..(Annot.active() and "" or " (turn Annotate on to see it)"))
	end)
	R.gui.addMenu("Tools/&Back annotation","&At...",function() if wx then Annot.askPoint() end end)
	R.gui.addMenu("Tools/&Back annotation","Follow the &cursor",function()
		local on = not Annot.state().follow
		Annot.follow(on)
		R.gui.message(on and "The annotation follows cursor 1 of the waveform viewer" or
			"The annotation stays at "..Annot.describe(Annot.point()))
	end,{checked = function() return Annot.state().follow and true or false end})
	R.gui.addMenu("Tools/&Back annotation","&Reset",function()
		P.resetAnnotation()
		R.gui.message("The annotation was reset")
	end)
end

return P
