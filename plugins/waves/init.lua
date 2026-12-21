-- Waveform viewer plugin (doc/Plan.md 20): plots of simulation results, scriptable from the Lua terminal.
-- The plot itself is an object (plot.lua: traces, ranges, cursors, measurements, drawn on any DC by gnuplot through
-- luagnuplot); the viewer window is one host of it. After every simulation (the ngspice plugin's simulationDone) the
-- open viewers show the new results, and the first simulation opens one (setting autoOpen). Selecting a wire or a
-- net label adds its net's signal to the viewer (setting followSelection).
--
-- The viewer: the signals of the results on the left (tick to show; the plot kind to choose; for AC what to show: dB,
-- phase, magnitude, real or imaginary part), the plot, and the readout of the cursors and the measurements. Mouse: click puts cursor 1, Shift+click cursor 2, drag zooms into an x
-- range, the wheel zooms x around the mouse, double click shows everything.
--
-- The API, rigeda.waves (also rigeda.plugins.get("waves")):
--   waves.results()                 the last simulation's results
--   waves.viewer()                  the viewer (opened when needed): {plot=, frame=, refresh(), close()}
--   waves.add(signal[, opts]), waves.remove(signal), waves.clear()   the viewer's traces (opts as plot:add)
--   waves.part(part)                what the AC traces show: db, phase, mag, real or imag (plot:setPart)
--   waves.zoom(x1, x2[, y1, y2]), waves.autoscale(), waves.cursor(n, x)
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
-- Back annotation (annotate.lua): the waves annotator fills the parts' annotation slots (rigeda.annotators) with
-- results: by the device letter (M: vth, gm, vdsat; Q: ic, gm; D: id; R, C, L, V: the current), a pin's slots its
-- voltage and current.
--   waves.annotate(on)              the waves annotator on (it fills the slots) or off
--   waves.annotating()              whether it is the active annotator
--   waves.annotationText(inst, slot)   what it shows in a slot ({n =, pin =}), or nil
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

local function openViewer()
	if viewerObj then
		viewerObj.frame:Raise()
		return viewerObj
	end
	local v = {plot = Plot.new()}
	if lastResults then v.plot:setData(lastResults) end
	local okG,G = pcall(require,"rigeda.wxgui")
	local frame = wx.wxFrame(okG and G.frame or wx.NULL,wx.wxID_ANY,"Waveforms",wx.wxDefaultPosition,
		wx.wxSize(980,620))
	if okG and G.setAppIcon then G.setAppIcon(frame) end
	v.frame = frame
	local split = wx.wxSplitterWindow(frame,wx.wxID_ANY)
	local left = wx.wxPanel(split,wx.wxID_ANY)
	local ls = wx.wxBoxSizer(wx.wxVERTICAL)
	local kind = wx.wxChoice(left,wx.wxID_ANY)
	local list = wx.wxCheckListBox(left,wx.wxID_ANY)
	ls:Add(wx.wxStaticText(left,wx.wxID_ANY,"Plot"),0,wx.wxLEFT + wx.wxTOP,4)
	ls:Add(kind,0,wx.wxEXPAND + wx.wxALL,4)
	local part = wx.wxChoice(left,wx.wxID_ANY)
	for _,p in ipairs(PARTS) do part:Append(p.label) end
	part:SetToolTip("What the traces of an AC plot show")
	ls:Add(wx.wxStaticText(left,wx.wxID_ANY,"AC values"),0,wx.wxLEFT,4)
	ls:Add(part,0,wx.wxEXPAND + wx.wxALL,4)
	ls:Add(wx.wxStaticText(left,wx.wxID_ANY,"Signals"),0,wx.wxLEFT,4)
	ls:Add(list,1,wx.wxEXPAND + wx.wxALL,4)
	left:SetSizer(ls)
	local right = wx.wxPanel(split,wx.wxID_ANY)
	local rs = wx.wxBoxSizer(wx.wxVERTICAL)
	local bar = wx.wxBoxSizer(wx.wxHORIZONTAL)
	local function button(label,tip,f)
		local b = wx.wxButton(right,wx.wxID_ANY,label,wx.wxDefaultPosition,wx.wxDefaultSize,wx.wxBU_EXACTFIT)
		b:SetToolTip(tip)
		b:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
			local ok,err = pcall(f)
			if not ok then R.report("error",err) end
		end)
		bar:Add(b,0,wx.wxRIGHT,4)
	end
	local canvas = wx.wxPanel(right,wx.wxID_ANY)
	canvas:SetBackgroundStyle(wx.wxBG_STYLE_PAINT)
	local readout = wx.wxTextCtrl(right,wx.wxID_ANY,"",wx.wxDefaultPosition,wx.wxSize(-1,110),
		wx.wxTE_MULTILINE + wx.wxTE_READONLY + wx.wxTE_DONTWRAP)
	readout:SetFont(wx.wxFont(9,wx.wxFONTFAMILY_TELETYPE,wx.wxFONTSTYLE_NORMAL,wx.wxFONTWEIGHT_NORMAL))
	rs:Add(bar,0,wx.wxALL,4)
	rs:Add(canvas,1,wx.wxEXPAND)
	rs:Add(readout,0,wx.wxEXPAND + wx.wxTOP,4)
	right:SetSizer(rs)
	split:SplitVertically(left,right,200)
	split:SetMinimumPaneSize(120)

	local cache,cw,ch			-- the plot drawn (gnuplot is asked again only when the plot changed)
	local fresh = false			-- the picture is of the plot as it is (else it is drawn again, kept till then)
	local drag					-- {x0, x} while dragging a zoom
	local filling = false

	-- the plot kinds of the results and the signals of the chosen one
	local function plotKind()
		local i = kind:GetSelection()
		return i >= 0 and v.kinds and v.kinds[i+1] or nil
	end
	local function fillSignals()
		filling = true
		list:Clear()
		local res = v.plot.data
		local pl = res and res.plot and res:plot(plotKind())
		v.signals = {}
		for _,name in ipairs(pl and pl:names() or {}) do
			if name ~= pl.vars[1].name then
				v.signals[#v.signals + 1] = name
				list:Append(name)
				for _,t in ipairs(v.plot:traces()) do
					local tn = t.signal:lower()
					if (tn == name:lower() or "v("..tn..")" == name:lower()) and (t.plot == nil or t.plot == pl.kind) then
						list:Check(#v.signals - 1,true)
					end
				end
			end
		end
		filling = false
	end
	local function fillKinds()
		kind:Clear()
		v.kinds = {}
		local res = v.plot.data
		for _,pl in ipairs(res and res.plots or {}) do
			v.kinds[#v.kinds + 1] = pl.kind
			kind:Append(pl.name or pl.kind)
		end
		if #v.kinds > 0 then kind:SetSelection(#v.kinds - 1) end
		fillSignals()
	end

	local function showReadout()
		local lines = {}
		for n = 1,2 do
			local vals,x = v.plot:cursorValues(n)
			if vals then
				local parts = {}
				for _,e in ipairs(vals) do parts[#parts + 1] = e.signal.." = "..P.eng(e.value) end
				lines[#lines + 1] = "Cursor "..n..": x = "..P.eng(x).."   "..table.concat(parts,"   ")
			end
		end
		local a,b = v.plot.cursors[1],v.plot.cursors[2]
		if a and b then
			lines[#lines + 1] = "Delta: dx = "..P.eng(b - a)..(b ~= a and ("   1/dx = "..P.eng(1/math.abs(b - a))) or "")
		end
		for _,m in ipairs(v.plot:measurements()) do
			lines[#lines + 1] = m.kind.."("..m.signal..(m.a and (", "..P.eng(m.a)) or "")..") = "..
				(m.value and P.eng(m.value) or ("? "..tostring(m.error)))
		end
		readout:SetValue(table.concat(lines,"\n"))
	end

	-- the AC values choice: what the traces show, live when the chosen plot or a trace has complex values
	local function showPart()
		local shown,sel = v.plot:partShown(),wx.wxNOT_FOUND
		for i,p in ipairs(PARTS) do if p.part == shown then sel = i - 1 end end
		part:SetSelection(sel)
		local res = v.plot.data
		local pl = res and res.plot and res:plot(plotKind())
		local complex = pl and pl.complex
		for _,t in ipairs(v.plot:traces()) do complex = complex or t.complex end
		part:Enable(complex and true or false)
	end

	function v.refresh()
		fresh = false
		showPart()
		canvas:Refresh(false)
		showReadout()
	end

	function v.reload()		-- new results: the lists again, then the plot
		fillKinds()
		v.refresh()
	end

	local later = wx.wxTimer(canvas)
	canvas:Connect(wx.wxEVT_TIMER,function() canvas:Refresh(false) end)
	canvas:Connect(wx.wxEVT_PAINT,function()
		local dc = wx.wxPaintDC(canvas)
		local w,h = canvas:GetClientSizeWH()
		if w > 40 and h > 40 then
			if not fresh or cw ~= w or ch ~= h then
				local bmp = wx.wxBitmap(w,h,24)
				local mdc = wx.wxMemoryDC()
				mdc:SelectObject(bmp)
				local ok,err = pcall(v.plot.draw,v.plot,mdc,w,h,theme())
				mdc:SelectObject(wx.wxNullBitmap)
				mdc:delete()
				if not ok then R.report("error","Waveforms: "..tostring(err)) end
				if ok and err == false then
					-- a paint in the middle of gnuplot (busy with a plot on the schematic): the last picture
					-- stays, and the plot is drawn again a bit later
					later:StartOnce(100)
				else
					cache,cw,ch,fresh = bmp,w,h,true
				end
			end
			if cache then dc:DrawBitmap(cache,0,0,false) end
			if drag then
				dc:SetPen(wx.wxPen(wx.wxColour(120,120,120),1,wx.wxPENSTYLE_DOT))
				dc:SetBrush(wx.wxTRANSPARENT_BRUSH)
				local x1,x2 = math.min(drag.x0,drag.x),math.max(drag.x0,drag.x)
				dc:DrawRectangle(x1,math.floor(h*(1 - Plot.MARGIN.top)),x2 - x1,
					math.floor(h*(Plot.MARGIN.top - Plot.MARGIN.bottom)))
			end
		end
		dc:delete()
	end)
	canvas:Connect(wx.wxEVT_SIZE,function(e) canvas:Refresh(false) e:Skip() end)
	canvas:Connect(wx.wxEVT_LEFT_DOWN,function(e)
		drag = {x0 = e:GetX(),x = e:GetX(),shift = e:ShiftDown()}
		canvas:CaptureMouse()
	end)
	canvas:Connect(wx.wxEVT_MOTION,function(e)
		if drag and e:LeftIsDown() then
			drag.x = e:GetX()
			canvas:Refresh(false)
		end
	end)
	canvas:Connect(wx.wxEVT_LEFT_UP,function(e)
		if canvas:HasCapture() then canvas:ReleaseMouse() end
		if not drag then return end
		local d = drag
		drag = nil
		local w,h = canvas:GetClientSizeWH()
		if math.abs(d.x - d.x0) > 5 then
			local xa = v.plot:fromPixel(d.x0,0,w,h)
			local xb = v.plot:fromPixel(d.x,0,w,h)
			v.plot:zoom(xa,xb)
		else
			local x = v.plot:fromPixel(e:GetX(),e:GetY(),w,h)
			v.plot:setCursor(d.shift and 2 or 1,x)
			cursorMoved(v,d.shift and 2 or 1,x)
		end
		v.refresh()
	end)
	canvas:Connect(wx.wxEVT_LEFT_DCLICK,function()
		v.plot:autoscale()
		v.refresh()
	end)
	canvas:Connect(wx.wxEVT_MOUSEWHEEL,function(e)
		local w,h = canvas:GetClientSizeWH()
		local x1,x2 = v.plot:ranges()
		local xm = v.plot:fromPixel(e:GetX(),0,w,h)
		local f = e:GetWheelRotation() > 0 and 0.8 or 1.25
		if v.plot:isXlog() then
			local l1,l2,lm = math.log(x1,10),math.log(x2,10),math.log(xm,10)
			v.plot:zoom(10^(lm - (lm - l1)*f),10^(lm + (l2 - lm)*f))
		else
			v.plot:zoom(xm - (xm - x1)*f,xm + (x2 - xm)*f)
		end
		v.refresh()
	end)

	kind:Connect(wx.wxEVT_COMMAND_CHOICE_SELECTED,function() fillSignals() showPart() end)
	part:Connect(wx.wxEVT_COMMAND_CHOICE_SELECTED,function()
		local p = PARTS[part:GetSelection() + 1]
		if p then v.plot:setPart(p.part) v.refresh() end
	end)
	list:Connect(wx.wxEVT_COMMAND_CHECKLISTBOX_TOGGLED,function(e)
		if filling then return end
		local i = e:GetInt()
		local name = v.signals[i+1]
		if not name then return end
		if list:IsChecked(i) then
			v.plot:add(name,{plot = plotKind()})
		else
			v.plot:remove(name)
		end
		v.refresh()
	end)

	button("Measure...","Add a measurement of a trace",function()
		local traces = v.plot:traces()
		if #traces == 0 then return R.report("warning","Show a signal first") end
		local names = {}
		for _,t in ipairs(traces) do names[#names + 1] = t.signal end
		local si = wx.wxGetSingleChoiceIndex("Signal","Measure",names,frame)
		if si < 0 then return end
		local kinds = {"max","min","pp","avg","rms","period","freq","at","cross"}
		local ki = wx.wxGetSingleChoiceIndex("Measurement (over the x range shown; at and cross ask a value)","Measure",
			kinds,frame)
		if ki < 0 then return end
		local k,a,b = kinds[ki+1]
		if k == "at" or k == "cross" then
			a = tonumber(wx.wxGetTextFromUser(k == "at" and "x" or "Level","Measure","",frame))
			if not a then return end
			b = k == "cross" and "rise" or nil
		end
		v.plot:addMeasure(names[si+1],k,a,b)
		showReadout()
	end)
	button("Fit","Show everything (double click)",function() v.plot:autoscale() v.refresh() end)
	button("Clear cursors","",function() v.plot.cursors = {} v.refresh() end)
	button("Add the selected net","The net of the selected wire or label",function()
		local n = selectedNet()
		if not n then return R.report("warning","Select a wire or a net label in the schematic") end
		v.plot:add(n,{plot = plotKind()})
		fillSignals()
		v.refresh()
	end)

	function v.close()
		if v.frame then
			local f = v.frame
			v.frame = nil
			f:Destroy()
		end
		if viewerObj == v then viewerObj = nil end
	end
	frame:Connect(wx.wxEVT_CLOSE_WINDOW,function(e)
		v.frame = nil
		if viewerObj == v then viewerObj = nil end
		e:Skip()
	end)
	viewerObj = v
	fillKinds()
	frame:Show(true)
	v.refresh()
	return v
end

------------------------------------------------------------------------------------------------------------------------
-- The API

local headless		-- without wx: a viewer that is only its plot (tests and scripts)

-- The last simulation's results (the ngspice plugin's: results:plot(kind):get(signal)), or nil
function P.results()
	return lastResults
end

-- The waveform viewer, opened when needed: {plot = <its plot object>, frame =, refresh(), reload(), close()}.
-- Without a window (headless) a viewer that is only its plot
function P.viewer()
	if wx and not P.headless then return openViewer() end
	if not headless then
		headless = {plot = Plot.new(),refresh = function() end,reload = function() end,
			close = function() headless = nil end}
		if lastResults then headless.plot:setData(lastResults) end
	end
	return headless
end

local function viewer() return P.viewer() end

-- Show a trace in the viewer: a signal of the results ("out" is v(out), "i(v1)") or a curve of one's own. opts:
--   plot = "tran", "ac", "dc" ... (default the last plot of the results), part = "db", "phase", "mag", "real" or
--   "imag" (complex values), color = {r, g, b}, label = <the name shown>,
--   style = "lines" (default), "points" (a dot on each point, no line) or "linespoints",
--   data = {x = {...}, y = {...}}: a fixed curve, signal its name,
--   compute = function(get, results) return x, y end: a curve worked out from the results, again after every
--     simulation; get(name) gives a signal's values and the x axis (of opts.plot's plot). y may be complex {re, im}.
-- A curve of one's own replaces the trace of its name. Returns the trace, or nil and why
function P.add(signal,opts)
	local v = viewer()
	local t,err = v.plot:add(signal,opts)
	v.reload()
	return t,err
end

-- Take a trace (by its signal or name) out of the viewer
function P.remove(signal) local v = viewer() v.plot:remove(signal) v.reload() end
-- Take every trace and measurement out of the viewer
function P.clear() local v = viewer() v.plot:clear() v.reload() end
-- What the AC traces show: "db", "phase", "mag", "real" or "imag". Returns true, or nil and why
function P.part(part)
	local v = viewer()
	local ok,err = v.plot:setPart(part)
	v.refresh()
	return ok,err
end
-- Show x from x1 to x2 (and y from y1 to y2 if given) in the viewer
function P.zoom(...) local v = viewer() v.plot:zoom(...) v.refresh() end
-- Show everything in the viewer (the traces' whole range)
function P.autoscale() local v = viewer() v.plot:autoscale() v.refresh() end
-- Put cursor n (1 or 2) at x; returns each trace's value there ({{signal =, value =}, ...}) and x
function P.cursor(n,x)
	local v = viewer()
	v.plot:setCursor(n,x)
	v.refresh()
	cursorMoved(v,n,x)
	return v.plot:cursorValues(n)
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
		Sheet.updatePictures(R.schematic())
		Annot.simulationDone()
		local v = viewerObj or headless
		if not v and wx and not P.headless and settings.autoOpen ~= false then
			v = openViewer()
		end
		if v then
			v.plot:setData(res)
			v.reload()
		end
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
