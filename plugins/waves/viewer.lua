-- The waveform viewer window, part of the waves plugin (init.lua makes it: env = {R =, Plot =, W = <the plugin>,
-- core = <init.lua's state: the results open, the strips>}; returns open() -> the viewer).
--
-- The window: a menu bar, a tool bar, the side panel (hidden and shown with View > Side panel, Ctrl+L, as rigeda's
-- side panel) and the strips, all the room left; the status bar says the x and y under the mouse.
--   Side panel: the results open (each simulation's, a simulation of the same schematic again replacing its own, and
--   those opened with File > Open results), the plot of the results (tran, ac ...), what AC traces show, the signals
--   (tick one to show it in the strip in use), the Lua of the signal selected (its values, and the line that shows it:
--   right click the list to copy them), and the readout of the cursors and the measurements.
--   Strips: plots one above the other; click one to use it (the signals ticked go there). The strips of the same kind
--   of plot share the x axis (zoom and cursors); each has its own y axis.
-- Mouse: click puts cursor 1, Shift+click cursor 2, drag zooms into an x range, the wheel zooms x around the mouse,
-- Ctrl+wheel zooms y, double click shows everything.
return function(env)
local R,Plot,W,core = env.R,env.Plot,env.W,env.core
local Icons = env.Icons
local V = {}

-- A number as typed: 1.5m, 2u, 10k, 1meg, 1e-3 (a unit after it is left: 10kHz, 1ms). nil for empty, false if not one
local SUFFIX = {f = 1e-15,p = 1e-12,n = 1e-9,u = 1e-6,m = 1e-3,k = 1e3,K = 1e3,M = 1e6,g = 1e9,G = 1e9,t = 1e12,T = 1e12}
function V.number(s)
	s = tostring(s or ""):match("^%s*(.-)%s*$")
	if s == "" then return nil end
	local n = tonumber(s)
	if n then return n end
	local num,suf = s:match("^([%+%-]?%d*%.?%d+[eE]?[%+%-]?%d*)(%a+)$")
	n = num and tonumber(num)
	if not n then return false end
	if suf:lower():sub(1,3) == "meg" then return n*1e6 end
	return n*(SUFFIX[suf:sub(1,1)] or 1)
end

local function luaString(s) return string.format("%q",s) end

function V.open()
	local v = {}
	core.initStrips(v)
	local okG,G = pcall(require,"rigeda.wxgui")
	local frame = wx.wxFrame(okG and G.frame or wx.NULL,wx.wxID_ANY,"Waveforms",wx.wxDefaultPosition,
		wx.wxSize(1100,680))
	if okG and G.setAppIcon then G.setAppIcon(frame) end
	v.frame = frame
	local function icon(name)
		return Icons.get(name) or (okG and G.image and G.image(name)) or
			wx.wxArtProvider.GetBitmap("wxART_QUESTION",wx.wxART_TOOLBAR,wx.wxSize(16,16))
	end
	local function guarded(f,...)
		local ok,err = pcall(f,...)
		if not ok then R.report("error","Waveforms: "..tostring(err)) end
	end

	------------------------------------------------------------------------------------------------------------------
	-- The side panel and the strips

	local status = frame:CreateStatusBar(1)
	local split = wx.wxSplitterWindow(frame,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,
		wx.wxSP_LIVE_UPDATE + wx.wxSP_3DSASH)
	local left = wx.wxPanel(split,wx.wxID_ANY)
	local ls = wx.wxBoxSizer(wx.wxVERTICAL)
	local function heading(text) ls:Add(wx.wxStaticText(left,wx.wxID_ANY,text),0,wx.wxLEFT + wx.wxTOP,4) end
	heading("Results")
	local srcList = wx.wxListBox(left,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxSize(-1,70))
	srcList:SetToolTip("The results open: each simulation's (simulating the same schematic again replaces them) and "..
		"those opened (File > Open results). Their signals are listed below")
	ls:Add(srcList,0,wx.wxEXPAND + wx.wxALL,4)
	heading("Plot")
	local kind = wx.wxChoice(left,wx.wxID_ANY)
	ls:Add(kind,0,wx.wxEXPAND + wx.wxALL,4)
	heading("AC values")
	local part = wx.wxChoice(left,wx.wxID_ANY)
	for _,p in ipairs(core.PARTS) do part:Append(p.label) end
	part:SetToolTip("What the traces of an AC plot show")
	ls:Add(part,0,wx.wxEXPAND + wx.wxALL,4)
	heading("Signals (tick to show in the strip in use)")
	local list = wx.wxCheckListBox(left,wx.wxID_ANY)
	list:SetToolTip("Tick a signal to show it in the strip in use. Select one to see its Lua below; right click to copy it")
	ls:Add(list,1,wx.wxEXPAND + wx.wxALL,4)
	heading("Lua of the signal selected")
	local mono = wx.wxFont(9,wx.wxFONTFAMILY_TELETYPE,wx.wxFONTSTYLE_NORMAL,wx.wxFONTWEIGHT_NORMAL)
	local access = wx.wxTextCtrl(left,wx.wxID_ANY,"",wx.wxDefaultPosition,wx.wxSize(-1,52),
		wx.wxTE_MULTILINE + wx.wxTE_READONLY + wx.wxTE_DONTWRAP)
	access:SetFont(mono)
	access:SetToolTip("For the Lua terminal: the signal's values (and its x axis), and the line that shows it here")
	ls:Add(access,0,wx.wxEXPAND + wx.wxALL,4)
	heading("Readout")
	local readout = wx.wxTextCtrl(left,wx.wxID_ANY,"",wx.wxDefaultPosition,wx.wxSize(-1,130),
		wx.wxTE_MULTILINE + wx.wxTE_READONLY + wx.wxTE_DONTWRAP)
	readout:SetFont(mono)
	ls:Add(readout,0,wx.wxEXPAND + wx.wxALL,4)
	left:SetSizer(ls)
	local canvas = wx.wxPanel(split,wx.wxID_ANY)
	canvas:SetBackgroundStyle(wx.wxBG_STYLE_PAINT)
	split:SetMinimumPaneSize(150)
	split:SplitVertically(left,canvas,250)

	local filling = false

	-- the results shown in the panel
	local function results() return v.src and v.src.results end
	local function plotKind()
		local i = kind:GetSelection()
		return i >= 0 and v.kinds and v.kinds[i+1] or nil
	end
	-- a trace is of the results shown in the panel
	local function ofShown(t)
		if t.source ~= nil then return v.src ~= nil and t.source == v.src.key end
		return v.src ~= nil and v.src.results == core.last()
	end
	local function isSignal(t,name,pk)
		local tn,n = t.signal:lower(),name:lower()
		return (tn == n or "v("..tn..")" == n) and (t.kind == nil or pk == nil or t.kind == pk) and ofShown(t)
	end
	local function fillSignals()
		filling = true
		list:Clear()
		access:SetValue("")
		local res = results()
		local pl = res and res.plot and res:plot(plotKind())
		v.signals = {}
		for _,name in ipairs(pl and pl:names() or {}) do
			if name ~= pl.vars[1].name then
				v.signals[#v.signals + 1] = name
				list:Append(name)
				for _,t in ipairs(v.plot:traces()) do
					if isSignal(t,name,pl.kind) then list:Check(#v.signals - 1,true) end
				end
			end
		end
		filling = false
	end
	local function fillKinds()
		local before = plotKind()
		kind:Clear()
		v.kinds = {}
		local res = results()
		local sel
		for _,pl in ipairs(res and res.plots or {}) do
			v.kinds[#v.kinds + 1] = pl.kind
			kind:Append(pl.name or pl.kind)
			if pl.kind == before then sel = #v.kinds end
		end
		if #v.kinds > 0 then kind:SetSelection((sel or #v.kinds) - 1) end
		fillSignals()
	end
	local function fillSources(select)
		if select then v.src = select end
		srcList:Clear()
		local sources = core.sources()
		local at = 0
		for i,s in ipairs(sources) do
			srcList:Append(s.name..(s.results == core.last() and "   (the last)" or ""))
			if s == v.src then at = i end
		end
		if at == 0 then
			at = #sources
			v.src = sources[at]
		end
		if at > 0 then srcList:SetSelection(at - 1) end
		fillKinds()
	end

	local function name(e)
		if type(e) == "table" then return e.label or e.signal end
		return tostring(e)
	end
	local function showReadout()
		local lines = {}
		for si,p in ipairs(v.strips) do
			local pre = #v.strips > 1 and ("Strip "..si..": ") or ""
			for n = 1,2 do
				local vals,x = p:cursorValues(n)
				if vals then
					lines[#lines + 1] = pre.."cursor "..n.." at x = "..W.eng(x)
					for _,e in ipairs(vals) do lines[#lines + 1] = "  "..e.signal.." = "..W.eng(e.value) end
				end
			end
			local a,b = p.cursors[1],p.cursors[2]
			if a and b and (si == 1 or v.strips[si - 1].cursors[1] ~= a or v.strips[si - 1].cursors[2] ~= b) then
				lines[#lines + 1] = "dx = "..W.eng(b - a)..(b ~= a and ("   1/dx = "..W.eng(1/math.abs(b - a))) or "")
			end
			for _,m in ipairs(p:measurements()) do
				lines[#lines + 1] = pre..m.kind.."("..name(m.signal)..(m.a and (", "..W.eng(m.a)) or "")..") = "..
					(m.value and W.eng(m.value) or ("? "..tostring(m.error)))
			end
		end
		readout:SetValue(table.concat(lines,"\n"))
	end

	-- the AC values choice: what the traces show, live when the chosen plot or a trace has complex values
	local function showPart()
		local shown,sel = v.plot:partShown(),wx.wxNOT_FOUND
		for i,p in ipairs(core.PARTS) do if p.part == shown then sel = i - 1 end end
		part:SetSelection(sel)
		local res = results()
		local pl = res and res.plot and res:plot(plotKind())
		local complex = pl and pl.complex
		for _,t in ipairs(v.plot:traces()) do complex = complex or t.complex end
		part:Enable(complex and true or false)
	end

	-- The Lua of a signal of the panel: its values, and the line that shows it
	local function luaOf(sig)
		local s,pk = v.src,plotKind()
		if not s or not sig then return nil end
		local whose = s.results == core.last() and "rigeda.waves.results()" or
			"rigeda.waves.source("..luaString(s.name)..")"
		local get = whose..":plot("..(pk and luaString(pk) or "")..")"..":get("..luaString(sig)..")"
		local show = "rigeda.waves.add("..luaString(sig)..", {plot = "..(pk and luaString(pk) or "nil")..
			(s.results == core.last() and "" or (", source = "..luaString(s.name)))..
			(#v.strips > 1 and (", strip = "..v.active) or "").."})"
		return get,show
	end
	local function selectedSignal()
		local i = list:GetSelection()
		return i and i >= 0 and v.signals and v.signals[i+1] or nil
	end
	local function showAccess()
		local get,show = luaOf(selectedSignal())
		access:SetValue(get and ("y, x = "..get.."\n"..show) or "")
	end
	-- the clipboard (wxLua: wx.wxClipboard.Get(); older ones wx.wxTheClipboard)
	local function clipboard()
		return wx.wxClipboard and wx.wxClipboard.Get and wx.wxClipboard.Get() or wx.wxTheClipboard
	end
	local function copyText(text)
		local cb = text and clipboard()
		if cb and cb:Open() then
			cb:SetData(wx.wxTextDataObject(text))
			cb:Close()
			status:SetStatusText("Copied: "..text,0)
		else
			R.report("warning","Waveforms: the clipboard could not be opened")
		end
	end

	------------------------------------------------------------------------------------------------------------------
	-- Drawing the strips

	local caches = {}		-- per strip: {bmp =, w =, h =, plot =, stale =}
	local drag				-- {x0, x, shift, strip} while dragging a zoom

	local function rects(w,h)
		local n,out,y = #v.strips,{},0
		for i = 1,n do
			local hi = i == n and h - y or math.floor(h/n)
			out[i] = {0,y,w,hi}
			y = y + hi
		end
		return out
	end
	local function stripAt(py)
		local w,h = canvas:GetClientSizeWH()
		local rs = rects(w,h)
		for i,r in ipairs(rs) do
			if py >= r[2] and py < r[2] + r[4] then return i,r end
		end
		return #rs,rs[#rs]
	end

	-- strip i drawn w x h: a wxBitmap, or nil while gnuplot is busy
	local function drawStrip(i,w,h)
		local bmp = wx.wxBitmap(w,h,24)
		local mdc = wx.wxMemoryDC()
		mdc:SelectObject(bmp)
		local ok,err = pcall(v.strips[i].draw,v.strips[i],mdc,w,h,core.theme())
		if not ok then
			-- the strip says why it is not drawn
			R.report("error","Waveforms: strip "..i..": "..tostring(err))
			mdc:SetBackground(wx.wxBrush(wx.wxColour(255,255,255),wx.wxBRUSHSTYLE_SOLID))
			mdc:Clear()
			mdc:SetTextForeground(wx.wxColour(180,0,0))
			mdc:DrawText("Strip "..i.." could not be drawn: "..tostring(err),8,8)
		end
		mdc:SelectObject(wx.wxNullBitmap)
		mdc:delete()
		if ok and err == false then return nil end
		return bmp
	end

	-- the strips' pictures as they are now (drawn again where needed): {{bmp, rect}, ...}, and true if gnuplot was busy
	local function pictures(w,h)
		local out,busy = {},false
		for i,r in ipairs(rects(w,h)) do
			local c = caches[i]
			if r[3] > 40 and r[4] > 30 then
				if not c or c.stale or c.w ~= r[3] or c.h ~= r[4] or c.plot ~= v.strips[i] then
					local bmp = drawStrip(i,r[3],r[4])
					if bmp then
						c = {bmp = bmp,w = r[3],h = r[4],plot = v.strips[i]}
						caches[i] = c
					else
						busy = true
					end
				end
				if c then out[#out + 1] = {c.bmp,r} end
			end
		end
		for i = #v.strips + 1,#caches do caches[i] = nil end
		return out,busy
	end

	local later = wx.wxTimer(canvas)
	canvas:Connect(wx.wxEVT_TIMER,function() canvas:Refresh(false) end)
	canvas:Connect(wx.wxEVT_PAINT,function()
		local dc = wx.wxPaintDC(canvas)
		local w,h = canvas:GetClientSizeWH()
		local th = core.theme()
		local bg = th.background
		dc:SetPen(wx.wxPen(wx.wxColour(bg[1],bg[2],bg[3]),1,wx.wxPENSTYLE_SOLID))
		dc:SetBrush(wx.wxBrush(wx.wxColour(bg[1],bg[2],bg[3]),wx.wxBRUSHSTYLE_SOLID))
		dc:DrawRectangle(0,0,w,h)
		local pics,busy = pictures(w,h)
		-- a paint in the middle of gnuplot (busy with a plot on the schematic): the last pictures stay, and the
		-- strips are drawn again a bit later
		if busy then later:StartOnce(100) end
		for _,p in ipairs(pics) do dc:DrawBitmap(p[1],p[2][1],p[2][2],false) end
		local rs = rects(w,h)
		if #rs > 1 then
			local g,c = th.grid,th.cursor
			dc:SetPen(wx.wxPen(wx.wxColour(g[1],g[2],g[3]),1,wx.wxPENSTYLE_SOLID))
			for i = 2,#rs do dc:DrawLine(0,rs[i][2],w,rs[i][2]) end
			local r = rs[v.active]
			dc:SetPen(wx.wxPen(wx.wxColour(c[1],c[2],c[3]),1,wx.wxPENSTYLE_SOLID))
			dc:SetBrush(wx.wxBrush(wx.wxColour(c[1],c[2],c[3]),wx.wxBRUSHSTYLE_SOLID))
			dc:DrawRectangle(0,r[2] + 2,4,r[4] - 4)
		end
		if drag then
			local r = rs[drag.strip] or rs[1]
			dc:SetPen(wx.wxPen(wx.wxColour(120,120,120),1,wx.wxPENSTYLE_DOT))
			dc:SetBrush(wx.wxTRANSPARENT_BRUSH)
			local x1,x2 = math.min(drag.x0,drag.x),math.max(drag.x0,drag.x)
			dc:DrawRectangle(x1,r[2] + math.floor(r[4]*(1 - Plot.MARGIN.top)),x2 - x1,
				math.floor(r[4]*(Plot.MARGIN.top - Plot.MARGIN.bottom)))
		end
		dc:delete()
	end)

	-- One picture of all the strips (File > Save the picture, Copy the picture), or nil while gnuplot is busy
	function v.picture()
		local w,h = canvas:GetClientSizeWH()
		local pics,busy = pictures(w,h)
		if busy then return nil end
		local bmp = wx.wxBitmap(w,h,24)
		local mdc = wx.wxMemoryDC()
		mdc:SelectObject(bmp)
		local bg = core.theme().background
		mdc:SetBackground(wx.wxBrush(wx.wxColour(bg[1],bg[2],bg[3]),wx.wxBRUSHSTYLE_SOLID))
		mdc:Clear()
		for _,p in ipairs(pics) do mdc:DrawBitmap(p[1],p[2][1],p[2][2],false) end
		mdc:SelectObject(wx.wxNullBitmap)
		mdc:delete()
		return bmp
	end

	------------------------------------------------------------------------------------------------------------------
	-- Refreshing

	local syncChecks		-- (the menu and tool bar checks, below)

	function v.refresh()
		for _,c in pairs(caches) do c.stale = true end
		showPart()
		canvas:Refresh(false)
		showReadout()
		if syncChecks then syncChecks() end
	end

	function v.reload(select)		-- new results (or strips): the lists again, then the plot
		fillSources(select)
		v.refresh()
	end

	-- use strip n (the signals ticked go there)
	local function use(n)
		if n == v.active then return end
		core.setActive(v,n)
		fillSignals()
		v.refresh()
	end

	------------------------------------------------------------------------------------------------------------------
	-- The mouse

	canvas:Connect(wx.wxEVT_SIZE,function(e) canvas:Refresh(false) e:Skip() end)
	canvas:Connect(wx.wxEVT_LEFT_DOWN,function(e)
		local i = stripAt(e:GetY())
		use(i)
		drag = {x0 = e:GetX(),x = e:GetX(),shift = e:ShiftDown(),strip = i}
		canvas:CaptureMouse()
	end)
	canvas:Connect(wx.wxEVT_MOTION,function(e)
		if drag and e:LeftIsDown() then
			drag.x = e:GetX()
			canvas:Refresh(false)
			return
		end
		local i,r = stripAt(e:GetY())
		local p = v.strips[i]
		if r and p:inArea(e:GetX(),e:GetY() - r[2],r[3],r[4]) then
			local x,y = p:fromPixel(e:GetX(),e:GetY() - r[2],r[3],r[4])
			status:SetStatusText("x = "..W.eng(x).."   y = "..W.eng(y)..(#v.strips > 1 and ("   (strip "..i..")") or ""),0)
		end
	end)
	canvas:Connect(wx.wxEVT_LEFT_UP,function(e)
		if canvas:HasCapture() then canvas:ReleaseMouse() end
		if not drag then return end
		local d = drag
		drag = nil
		local w,h = canvas:GetClientSizeWH()
		local r = rects(w,h)[d.strip]
		local p = v.strips[d.strip]
		if not r or not p then return v.refresh() end
		if math.abs(d.x - d.x0) > 5 then
			local xa = p:fromPixel(d.x0,0,r[3],r[4])
			local xb = p:fromPixel(d.x,0,r[3],r[4])
			core.zoomX(v,p,xa,xb)
		else
			local x = p:fromPixel(e:GetX(),e:GetY() - r[2],r[3],r[4])
			core.cursor(v,p,d.shift and 2 or 1,x)
		end
		v.refresh()
	end)
	canvas:Connect(wx.wxEVT_LEFT_DCLICK,function(e)
		local p = v.strips[stripAt(e:GetY())]
		for _,q in ipairs(core.group(v,p)) do q:autoscale() end
		v.refresh()
	end)
	canvas:Connect(wx.wxEVT_MOUSEWHEEL,function(e)
		local i,r = stripAt(e:GetY())
		local p = v.strips[i]
		local x1,x2,y1,y2 = p:ranges()
		local xm,ym = p:fromPixel(e:GetX(),e:GetY() - r[2],r[3],r[4])
		local f = e:GetWheelRotation() > 0 and 0.8 or 1.25
		local function around(a,b,m,log)
			if log then
				local l1,l2,lm = math.log(a,10),math.log(b,10),math.log(m,10)
				return 10^(lm - (lm - l1)*f),10^(lm + (l2 - lm)*f)
			end
			return m - (m - a)*f,m + (b - m)*f
		end
		if e:ControlDown() then
			p:zoomY(around(y1,y2,ym,p:isYlog()))
		else
			core.zoomX(v,p,around(x1,x2,xm,p:isXlog()))
		end
		v.refresh()
	end)

	------------------------------------------------------------------------------------------------------------------
	-- The panel's controls

	srcList:Connect(wx.wxEVT_COMMAND_LISTBOX_SELECTED,function()
		local s = core.sources()[srcList:GetSelection() + 1]
		if s and s ~= v.src then
			v.src = s
			fillKinds()
			showPart()
		end
	end)
	kind:Connect(wx.wxEVT_COMMAND_CHOICE_SELECTED,function() fillSignals() showPart() end)
	part:Connect(wx.wxEVT_COMMAND_CHOICE_SELECTED,function()
		local p = core.PARTS[part:GetSelection() + 1]
		if p then v.plot:setPart(p.part) v.refresh() end
	end)
	list:Connect(wx.wxEVT_COMMAND_LISTBOX_SELECTED,function() showAccess() end)
	list:Connect(wx.wxEVT_COMMAND_CHECKLISTBOX_TOGGLED,function(e)
		if filling then return end
		local i = e:GetInt()
		local sig = v.signals[i+1]
		if not sig then return end
		local pk = plotKind()
		if list:IsChecked(i) then
			local _,err = v.plot:add(sig,{plot = pk,source = v.src and v.src.key})
			if err then R.report("warning","Waveforms: "..tostring(err)) end
		else
			for k = #v.plot.list,1,-1 do
				if isSignal(v.plot.list[k],sig,pk) then table.remove(v.plot.list,k) end
			end
		end
		v.refresh()
	end)

	------------------------------------------------------------------------------------------------------------------
	-- The commands: the menus and the tool bar

	local commands = {}		-- name -> function (v.command(name) runs one)
	v.commands = commands

	commands.open = function()
		local sch = R.schematic()
		local dir = sch and sch.component and R.files.join(sch.component.folder,"sim") or ""
		local dlg = wx.wxFileDialog(frame,"Results to open (the raw files of simulations)",dir,"",
			"ngspice results (*.raw)|*.raw|All files|*.*",wx.wxFD_OPEN + wx.wxFD_FILE_MUST_EXIST + wx.wxFD_MULTIPLE)
		if dlg:ShowModal() == wx.wxID_OK then
			local ok,paths = pcall(dlg.GetPaths,dlg)
			if not ok or type(paths) ~= "table" or #paths == 0 then paths = {dlg:GetPath()} end
			for _,path in ipairs(paths) do
				local nm,err = W.load(path)
				if not nm then R.report("error",tostring(err)) end
			end
		end
		dlg:Destroy()
	end
	commands.closeResults = function()
		if not v.src then return R.report("warning","No results are open") end
		W.closeSource(v.src.key)
	end
	commands.savePicture = function()
		local bmp = v.picture()
		if not bmp then return R.report("warning","The plot is being drawn: try again") end
		local dlg = wx.wxFileDialog(frame,"Save the picture","","waveforms.png","PNG pictures (*.png)|*.png",
			wx.wxFD_SAVE + wx.wxFD_OVERWRITE_PROMPT)
		if dlg:ShowModal() == wx.wxID_OK then
			if not bmp:SaveFile(dlg:GetPath(),wx.wxBITMAP_TYPE_PNG) then
				R.report("error","Cannot write "..dlg:GetPath())
			end
		end
		dlg:Destroy()
	end
	commands.copyPicture = function()
		local bmp = v.picture()
		if not bmp then return R.report("warning","The plot is being drawn: try again") end
		local cb = clipboard()
		if cb and cb:Open() then
			cb:SetData(wx.wxBitmapDataObject(bmp))
			cb:Close()
			status:SetStatusText("The picture is on the clipboard",0)
		else
			R.report("warning","Waveforms: the clipboard could not be opened")
		end
	end
	commands.close = function() frame:Close() end

	commands.panel = function(on)
		if on == nil then on = not split:IsSplit() end
		if on and not split:IsSplit() then
			left:Show(true)
			split:SplitVertically(left,canvas,250)
		elseif not on and split:IsSplit() then
			split:Unsplit(left)
		end
		syncChecks()
	end
	commands.fit = function()
		for _,p in ipairs(v.strips) do p:autoscale() end
		v.refresh()
	end
	local function zoomBy(f)
		local p = v.plot
		local x1,x2 = p:ranges()
		if p:isXlog() and x1 > 0 then
			local l1,l2 = math.log(x1,10),math.log(x2,10)
			local m = (l1 + l2)/2
			core.zoomX(v,p,10^(m - (m - l1)*f),10^(m + (l2 - m)*f))
		else
			local m = (x1 + x2)/2
			core.zoomX(v,p,m - (m - x1)*f,m + (x2 - m)*f)
		end
		v.refresh()
	end
	commands.zoomIn = function() zoomBy(0.5) end
	commands.zoomOut = function() zoomBy(2) end
	commands.logX = function()
		core.scale(v,v.plot,{xlog = not v.plot:isXlog()})
		v.refresh()
	end
	commands.logY = function()
		core.scale(v,v.plot,{ylog = not v.plot:isYlog()})
		v.refresh()
	end
	commands.axes = function()
		local p = v.plot
		local dlg = wx.wxDialog(frame,wx.wxID_ANY,"Axes of the strip in use",wx.wxDefaultPosition,wx.wxDefaultSize)
		local s = wx.wxBoxSizer(wx.wxVERTICAL)
		local g = wx.wxFlexGridSizer(0,3,4,6)
		local function field(val)
			return wx.wxTextCtrl(dlg,wx.wxID_ANY,val and W.eng(val) or "",wx.wxDefaultPosition,wx.wxSize(110,-1))
		end
		local function text(t) return wx.wxStaticText(dlg,wx.wxID_ANY,t) end
		local xr,yr = p.xr,p.yr
		local fx1,fx2,fy1,fy2 = field(xr and xr[1]),field(xr and xr[2]),field(yr and yr[1]),field(yr and yr[2])
		g:Add(text(""),0) g:Add(text("From"),0) g:Add(text("To"),0)
		g:Add(text("x"),0,wx.wxALIGN_CENTER_VERTICAL) g:Add(fx1,0) g:Add(fx2,0)
		g:Add(text("y"),0,wx.wxALIGN_CENTER_VERTICAL) g:Add(fy1,0) g:Add(fy2,0)
		s:Add(g,0,wx.wxALL,8)
		local x1,x2,y1,y2 = p:ranges()
		s:Add(text("Empty: all of x, and y fits what is shown. Numbers as 1.5m, 2u, 10k, 1e-3\n"..
			"Now: x from "..W.eng(x1).." to "..W.eng(x2)..", y from "..W.eng(y1).." to "..W.eng(y2)),0,
			wx.wxLEFT + wx.wxRIGHT,8)
		local lx = wx.wxCheckBox(dlg,wx.wxID_ANY,"Log x axis (the strips of this kind of plot share x)")
		lx:SetValue(p:isXlog())
		local ly = wx.wxCheckBox(dlg,wx.wxID_ANY,"Log y axis")
		ly:SetValue(p:isYlog())
		s:Add(lx,0,wx.wxLEFT + wx.wxRIGHT + wx.wxTOP,8)
		s:Add(ly,0,wx.wxALL,8)
		s:Add(dlg:CreateStdDialogButtonSizer(wx.wxOK + wx.wxCANCEL),0,wx.wxEXPAND + wx.wxALL,8)
		dlg:SetSizerAndFit(s)
		dlg:CentreOnParent()
		if dlg:ShowModal() == wx.wxID_OK then
			local a,b,c,d = V.number(fx1:GetValue()),V.number(fx2:GetValue()),V.number(fy1:GetValue()),
				V.number(fy2:GetValue())
			if a == false or b == false or c == false or d == false then
				R.report("warning","Not a number: the axes are as they were")
			elseif (a == nil) ~= (b == nil) or (c == nil) ~= (d == nil) then
				R.report("warning","Give both ends of an axis, or neither: the axes are as they were")
			elseif (lx:GetValue() and a and math.min(a,b) <= 0) or (ly:GetValue() and c and math.min(c,d) <= 0) then
				R.report("warning","A log axis needs values above 0: the axes are as they were")
			else
				core.scale(v,p,{xlog = lx:GetValue(),ylog = ly:GetValue()})
				core.zoomX(v,p,a,b)
				p:zoomY(c,d)
				v.refresh()
			end
		end
		dlg:Destroy()
	end
	commands.clearCursors = function()
		for _,p in ipairs(v.strips) do p.cursors = {} end
		v.refresh()
	end
	commands.addStrip = function()
		core.addStrip(v)
		fillSignals()
		v.refresh()
	end
	commands.removeStrip = function()
		core.removeStrip(v)
		fillSignals()
		v.refresh()
	end
	commands.clearStrip = function()
		v.plot:clear()
		fillSignals()
		v.refresh()
	end
	commands.addNet = function()
		local n = core.selectedNet()
		if not n then return R.report("warning","Select a wire or a net label in the schematic") end
		v.plot:add(n,{plot = plotKind()})
		fillSignals()
		v.refresh()
	end
	commands.measure = function()
		local traces = v.plot:traces()
		if #traces == 0 then return R.report("warning","Show a signal in the strip first") end
		local names = {}
		for _,t in ipairs(traces) do names[#names + 1] = name(t) end
		local si = wx.wxGetSingleChoiceIndex("Signal","Measure",names,frame)
		if si < 0 then return end
		local kinds = {"max","min","pp","avg","rms","period","freq","at","cross"}
		local ki = wx.wxGetSingleChoiceIndex("Measurement (over the x range shown; at and cross ask a value)","Measure",
			kinds,frame)
		if ki < 0 then return end
		local k,a,b = kinds[ki+1]
		if k == "at" or k == "cross" then
			a = V.number(wx.wxGetTextFromUser(k == "at" and "x" or "Level","Measure","",frame))
			if not a then return end
			b = k == "cross" and "rise" or nil
		end
		v.plot:addMeasure(traces[si+1],k,a,b)
		showReadout()
	end
	commands.clearMeasures = function()
		for _,p in ipairs(v.strips) do p.measures = {} end
		showReadout()
	end
	commands.copyValues = function()
		local get = luaOf(selectedSignal())
		if not get then return R.report("warning","Select a signal in the list") end
		copyText(get)
	end
	commands.copyShow = function()
		local _,show = luaOf(selectedSignal())
		if not show then return R.report("warning","Select a signal in the list") end
		copyText(show)
	end

	function v.command(nm,...)
		local f = commands[nm]
		if not f then return nil,"No command "..tostring(nm) end
		f(...)
		return true
	end

	-- the menus and the tool bar share the ids
	local menuBar = wx.wxMenuBar()
	local tb = frame:CreateToolBar(wx.wxTB_HORIZONTAL + wx.wxTB_FLAT)
	tb:SetToolBitmapSize(wx.wxSize(16,16))
	local ids = {}				-- command -> id
	local checks = {}			-- id -> function() return <checked> end
	local function item(menu,label,cmd,help,opts)
		opts = opts or {}
		local mi
		if opts.check then
			mi = menu:AppendCheckItem(wx.wxID_ANY,label,help or "")
		else
			mi = menu:Append(wx.wxID_ANY,label,help or "")
		end
		local id = mi:GetId()
		ids[cmd] = id
		if opts.check then checks[id] = opts.check end
		frame:Connect(id,wx.wxEVT_COMMAND_MENU_SELECTED,function() guarded(commands[cmd]) end)
		return id
	end
	local function tool(cmd,art,tip,check)
		tb:AddTool(ids[cmd],tip,icon(art),tip,check and wx.wxITEM_CHECK or wx.wxITEM_NORMAL)
	end

	local file = wx.wxMenu()
	item(file,"&Open results...\tCtrl+O","open","Open the results of simulations (raw files) to see beside the others")
	item(file,"C&lose these results","closeResults","Take the results selected in the side panel away, and their traces")
	file:AppendSeparator()
	item(file,"&Save the picture...\tCtrl+S","savePicture","The strips as a PNG picture")
	item(file,"&Copy the picture\tCtrl+Shift+C","copyPicture","The strips as a picture on the clipboard")
	file:AppendSeparator()
	item(file,"Clos&e the viewer\tCtrl+W","close")
	menuBar:Append(file,"&File")

	local view = wx.wxMenu()
	item(view,"Side &panel\tCtrl+L","panel","Show or hide the side panel",{check = function() return split:IsSplit() end})
	view:AppendSeparator()
	item(view,"&Fit\tCtrl+0","fit","Show everything (double click a strip: the strips of its kind)")
	item(view,"Zoom &in x\tCtrl+]","zoomIn","Half the x range, around its middle")
	item(view,"Zoom &out x\tCtrl+[","zoomOut","Twice the x range")
	item(view,"&Axes...\tCtrl+E","axes","The x and y ranges of the strip in use, and log axes")
	item(view,"&Log x axis","logX","A log x axis (for the strips of the kind of plot of the strip in use)",
		{check = function() return v.plot:isXlog() end})
	item(view,"Log &y axis","logY","A log y axis for the strip in use",{check = function() return v.plot:isYlog() end})
	view:AppendSeparator()
	item(view,"&Clear the cursors","clearCursors")
	menuBar:Append(view,"&View")

	local strips = wx.wxMenu()
	item(strips,"&Add a strip\tCtrl+N","addStrip","A new strip under the one in use: the signals ticked go there")
	item(strips,"&Remove the strip","removeStrip","Take the strip in use away (the last one is only emptied)")
	item(strips,"&Clear the strip","clearStrip","Take every trace and measurement out of the strip in use")
	menuBar:Append(strips,"&Strips")

	local signals = wx.wxMenu()
	item(signals,"Add the &selected net","addNet","The net of the wire or net label selected in the schematic")
	item(signals,"&Measure...\tCtrl+M","measure","A measurement of a trace of the strip in use (the readout shows it)")
	item(signals,"&Clear the measurements","clearMeasures")
	signals:AppendSeparator()
	item(signals,"Copy the Lua of its &values","copyValues",
		"The Lua that gives the values of the signal selected in the list (for the Lua terminal)")
	item(signals,"Copy the Lua that &shows it","copyShow","The Lua line that shows the signal selected in the viewer")
	menuBar:Append(signals,"S&ignals")
	frame:SetMenuBar(menuBar)

	tool("open","wxART_FILE_OPEN","Open results (Ctrl+O)")
	tool("savePicture","wxART_FILE_SAVE_AS","Save the picture (Ctrl+S)")
	tb:AddSeparator()
	tool("panel","hide_AccTree","Show or hide the side panel (Ctrl+L)",true)
	tb:AddSeparator()
	tool("addStrip","strip_add","Add a strip (Ctrl+N)")
	tool("removeStrip","strip_remove","Remove the strip in use")
	tb:AddSeparator()
	tool("fit","zoomFit","Fit: show everything (Ctrl+0)")
	tool("zoomIn","zoomIn","Zoom in x (Ctrl+])")
	tool("zoomOut","zoomOut","Zoom out x (Ctrl+[)")
	tool("axes","axes","Axes: the ranges and log axes (Ctrl+E)")
	tb:AddSeparator()
	tool("measure","measure","Measure a trace (Ctrl+M)")
	tool("clearCursors","cursor_clear","Clear the cursors")
	tool("addNet","wire","Add the net selected in the schematic")
	tool("copyValues","lua","Copy the Lua of the values of the signal selected")
	tb:Realize()

	syncChecks = function()
		for id,f in pairs(checks) do
			local ok,on = pcall(f)
			on = ok and on and true or false
			menuBar:Check(id,on)
			if tb:FindById(id) then tb:ToggleTool(id,on) end
		end
	end

	-- right click the signals: copy their Lua
	list:Connect(wx.wxEVT_CONTEXT_MENU,function(e)
		local ok,pt = pcall(function() return list:ScreenToClient(e:GetPosition()) end)
		if ok and pt then
			local okH,i = pcall(list.HitTest,list,pt)
			if okH and type(i) == "number" and i >= 0 then
				list:SetSelection(i)
				showAccess()
			end
		end
		if not selectedSignal() then return end
		local m = wx.wxMenu()
		m:Append(ids.copyValues,"Copy the Lua of its values")
		m:Append(ids.copyShow,"Copy the Lua that shows it")
		list:PopupMenu(m)
		m:delete()
	end)

	function v.close()
		if v.frame then
			local f = v.frame
			v.frame = nil
			later:Stop()
			f:Destroy()
		end
		core.closed(v)
	end
	frame:Connect(wx.wxEVT_CLOSE_WINDOW,function(e)
		later:Stop()
		v.frame = nil
		core.closed(v)
		e:Skip()
	end)
	core.opened(v)
	fillSources()
	if not W.hiddenViewer then frame:Show(true) end
	v.refresh()
	return v
end

return V
end
