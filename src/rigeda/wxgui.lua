-- The wx main window of rigeda: the document (a schematic, or a drawing such as a symbol) on the lua-gl canvas, a side
-- notebook for the plugins' panels (the properties of the selection), menus, tool bars of 16 pixel buttons (as LuaAMS:
-- file, edit and view on top, the drawing tools on the left, the plugins' tools on the right),
-- the drawing functions of the lua-gl Demo, the status bar, the Lua terminal and the plugin manager. Libraries are
-- not here: a plugin (the project manager) opens the documents. It builds the GUI extension points
-- recorded in rigeda.gui.
--
--   local wxgui = require("rigeda.wxgui")
--   wxgui.build()       make the window and the canvas (rigeda.canvas)
--   wxgui.show()        show it
--   wxgui.showRulers([on])   the rulers (rigeda.paper) on or off, or toggled
--   wxgui.askSave()     ask to save the open document when it changed; false if the user cancelled
--   wxgui.result(ok, msg)   report an error in a message box; returns ok
--   wxgui.image(name)   a 16 pixel wxBitmap: a file of src/rigeda/images (without .png) or a wxArtProvider id
--   wxgui.copyText(text)   put text on the clipboard: true if it went there
--   wxgui.appIcons()    the application icon (images/appicon<N>.png, drawn by tools/appicon.lua) as a wxIconBundle
--   wxgui.setAppIcon(window)   gives a frame or dialog the application icon
--   wxgui.zoomIn(), zoomOut(), zoomReset(), zoomFit(), fitView(cnvobj), showTerminal(), showSidePanel(on)
--   wxgui.showLogPanel([on])   the log panel under the drawing (rigeda.log: rigeda's log, print and the
--                       simulators' output) on or off, or toggled; wxgui.logView its controls

local wx = wx
local require = require
local tostring = tostring
local tonumber = tonumber
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local table = table
local string = string
local math = math
local package = package
local _G = _G

local M = {}
package.loaded[...] = M
_ENV = M

local R = require("rigeda")
local gui = R.gui
local editor = require("rigeda.editor")
local pluginmanager = require("rigeda.pluginmanager")
local paper = require("rigeda.paper")

local frame,menuBar,splitter,notebook,canvasPanel,statusBar,termFrame
local vsplit,logPanel			-- the drawing and side panel above, the log panel below
local termPrint					-- the terminal's own print (print also goes to the log)
-- The tool bars: top (file, edit and view), left (drawing tools: modes, wires, shapes), right (plugin tools). Each is
-- {panel=, sizer=, vertical=}; toolButton and separator add to the current one (bar)
local bars = {}
local bar
local cnvobj
local nextId = wx.wxID_HIGHEST + 1
-- The menus as nodes: {menu = wxMenu, subs = {[name] = node}, n = <items>, parent =, item = <its item in the parent>,
-- insertAt = <where new items go, nil: the end>}; the top ones by name (no &, lower case)
local menuNodes = {}
local menuChecks = {}	-- item id -> {fn = function() return on end, radio =}
local modeButtons = {}	-- {button=, mode=, shape=}
local toggles = {}		-- name -> toggle button (grid, snap, blocking rectangles, side panel)

local function newId()
	nextId = nextId + 1
	return nextId
end

-- Run an action and report its error instead of stopping the event handler
local function guarded(f,...)
	local ok,msg = _G.xpcall(f,_G.debug.traceback,...)
	if not ok then
		R.report("error",msg)
	end
	return ok,msg
end

------------------------------------------------------------------------------------------------------------------------
-- Images

local imageDir
do
	local file = package.searchpath("rigeda.wxgui",package.path)
	imageDir = file and R.files.join(R.files.dir(R.files.abs(file)),"images") or "images"
end
local imageCache = {}

function image(name)
	if type(name) ~= "string" then
		return name
	end
	if imageCache[name] then
		return imageCache[name]
	end
	local bmp
	if name:match("^wxART_") then
		bmp = wx.wxArtProvider.GetBitmap(name,wx.wxART_TOOLBAR,wx.wxSize(16,16))
	else
		local file = R.files.isFile(name) and name or R.files.join(imageDir,name..".png")
		if R.files.isFile(file) then
			bmp = wx.wxBitmap(file,wx.wxBITMAP_TYPE_PNG)
		end
	end
	bmp = bmp or wx.wxArtProvider.GetBitmap("wxART_QUESTION",wx.wxART_TOOLBAR,wx.wxSize(16,16))
	imageCache[name] = bmp
	return bmp
end

-- The application icon in all its sizes: the title bars take the small one, the task bar a larger one
local appIconBundle
function appIcons()
	if not appIconBundle then
		appIconBundle = wx.wxIconBundle()
		for _,n in ipairs{16,24,32,48,64,128,256} do
			local file = R.files.join(imageDir,"appicon"..n..".png")
			if R.files.isFile(file) then
				local icon = wx.wxIcon()
				icon:CopyFromBitmap(wx.wxBitmap(file,wx.wxBITMAP_TYPE_PNG))
				appIconBundle:AddIcon(icon)
			end
		end
	end
	return appIconBundle
end

function setAppIcon(win)
	if win then
		win:SetIcons(appIcons())
	end
	return win
end

------------------------------------------------------------------------------------------------------------------------
-- Zoom and view

-- Zoom by f (above 1: in) around the middle of the view, or around the canvas point sx,sy (pixels, as the mouse
-- events give them): the drawing's point there stays under it
local function zoomBy(f,sx,sy)
	local vp = cnvobj.viewPort
	local xm,xmax,ym,ymax = cnvobj:viewportPara(vp)
	local w,h = xmax-xm+1,ymax-ym+1
	local nw,nh = w/f,h/f
	if nw < 20 then
		return
	end
	if sx then
		local px,py = xm+sx*w/cnvobj.width,ym+(cnvobj.height-1-sy)*w/cnvobj.width	-- the point under sx,sy
		local nzoom = nw/cnvobj.width
		vp.xmin = math.floor(px-sx*nzoom)
		vp.xmax = vp.xmin+math.floor(nw)-1
		vp.ymin = math.floor(py-(cnvobj.height-1-sy)*nzoom)
	else
		local cx,cy = xm+w/2,ym+h/2
		vp.xmin = math.floor(cx-nw/2)
		vp.xmax = math.floor(cx+nw/2)-1
		vp.ymin = math.floor(cy-nh/2)
	end
	cnvobj:refresh()
end

function zoomIn()
	zoomBy(1.5)
end

function zoomOut()
	zoomBy(1/1.5)
end

function zoomReset()
	cnvobj.viewPort = {xmin = 0,ymin = 0,xmax = cnvobj.width-1}
	cnvobj:refresh()
end

function zoomFit()
	fitView(cnvobj)
end

-- Show the whole drawing of a lua-gl canvas (also another one than the document's, as a plugin's preview)
function fitView(c)
	local xmin,ymin,xmax,ymax = c:drawingExtent()
	if not xmin then
		c.viewPort = {xmin = 0,ymin = 0,xmax = c.width-1}
		c:refresh()
		return
	end
	local w,h = c.width,c.height
	local zoom = math.max((xmax-xmin+1)/w,(ymax-ymin+1)/h)*1.2
	if zoom*w < 20 then
		zoom = 20/w
	end
	local cx,cy = (xmin+xmax)/2,(ymin+ymax)/2
	local vw = math.floor(zoom*w)
	c.viewPort = {
		xmin = math.floor(cx-vw/2),
		xmax = math.floor(cx-vw/2)+vw-1,
		ymin = math.floor(cy-zoom*h/2),
	}
	c:refresh()
end

local function setGridVisible(on)
	cnvobj.viewOptions.gridVisibility = on
	if toggles.grid then toggles.grid:SetValue(on) end
	cnvobj:refresh()
end

local function setSnap(on)
	cnvobj.grid.snapGrid = on
	if toggles.snap then
		toggles.snap:SetValue(on)
		toggles.snap:SetBitmapLabel(image(on and "ongrid" or "offgrid"))
	end
end

local function setBlockingVisible(on)
	cnvobj.viewOptions.showBlockingRect = on
	if toggles.blocking then
		toggles.blocking:SetValue(on)
		toggles.blocking:SetBitmapLabel(image(on and "blockingRectVisible" or "blockingRectHidden"))
	end
	cnvobj:refresh()
end

-- The port markers (a small square on every port, on screen only): a setting kept in config.lua
local function setPortsVisible(on)
	R.config.ports = R.config.ports or {}
	if R.config.ports.visible ~= on then
		R.config.ports.visible = on
		R.saveConfig({"ports"})
	end
	cnvobj.viewOptions.showPorts = on
	if toggles.ports then
		toggles.ports:SetValue(on)
	end
	cnvobj:refresh()
end

-- The pin graphic dialog: the graphic new pins come with (rigeda.config.pin, kept in config.lua). The selected
-- pins, if there are any, get it too (their names, name texts and wires stay)
local function pinGraphic()
	local selected = #editor.selectedPorts() > 0
	local p = editor.pinSettings()
	local dlg = setAppIcon(wx.wxDialog(frame,wx.wxID_ANY,"Pin graphic"))
	local sizer = wx.wxBoxSizer(wx.wxVERTICAL)
	local grid = wx.wxFlexGridSizer(0,2,4,8)
	local GRAPHICS = {"line","square","box","dot","circle","none"}
	local GNAMES = {"Pin line","Filled square","Square","Dot","Circle","None (put pins on shapes)"}
	local DIRS = {"right","left","up","down"}
	local function label(t) grid:Add(wx.wxStaticText(dlg,wx.wxID_ANY,t),0,wx.wxALIGN_CENTER_VERTICAL) end
	local function indexOf(list,v) for i,x in ipairs(list) do if x == v then return i-1 end end return 0 end
	label("Graphic")
	local gChoice = wx.wxChoice(dlg,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,GNAMES)
	gChoice:SetSelection(indexOf(GRAPHICS,p.graphic))
	grid:Add(gChoice,1,wx.wxEXPAND)
	label("Pin line length")
	local lSpin = wx.wxSpinCtrl(dlg,wx.wxID_ANY,tostring(p.length),wx.wxDefaultPosition,wx.wxDefaultSize,
		wx.wxSP_ARROW_KEYS,1,1000,p.length)
	grid:Add(lSpin,1,wx.wxEXPAND)
	label("Pin line goes from the pin end to the")
	local dChoice = wx.wxChoice(dlg,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,DIRS)
	dChoice:SetSelection(indexOf(DIRS,p.direction))
	grid:Add(dChoice,1,wx.wxEXPAND)
	label("Square or circle size (half the side, radius)")
	local sSpin = wx.wxSpinCtrl(dlg,wx.wxID_ANY,tostring(p.size),wx.wxDefaultPosition,wx.wxDefaultSize,
		wx.wxSP_ARROW_KEYS,1,100,p.size)
	grid:Add(sSpin,1,wx.wxEXPAND)
	sizer:Add(grid,0,wx.wxALL + wx.wxEXPAND,8)
	local onShape = wx.wxCheckBox(dlg,wx.wxID_ANY,"A click on a shape puts the pin on that shape (no graphic)")
	onShape:SetValue(p.onShape)
	sizer:Add(onShape,0,wx.wxLEFT + wx.wxRIGHT,8)
	local showName = wx.wxCheckBox(dlg,wx.wxID_ANY,"Show the pin name (it can be hidden per pin: Edit > Pin)")
	showName:SetValue(p.showName)
	sizer:Add(showName,0,wx.wxLEFT + wx.wxRIGHT + wx.wxTOP,8)
	sizer:Add(wx.wxStaticText(dlg,wx.wxID_ANY,"The next pins of every drawing and schematic come with this graphic "..
		"(R turns the pin line while putting pins)."..(selected and "\nThe selected pins get it now too; they keep "..
		"their names and wires." or "")),0,wx.wxALL,8)
	sizer:Add(dlg:CreateButtonSizer(wx.wxOK + wx.wxCANCEL),0,wx.wxALL + wx.wxALIGN_RIGHT,8)
	dlg:SetSizerAndFit(sizer)
	if dlg:ShowModal() == wx.wxID_OK then
		local spec = {
			graphic = GRAPHICS[gChoice:GetSelection() + 1],
			length = lSpin:GetValue(),
			direction = DIRS[dChoice:GetSelection() + 1],
			size = sSpin:GetValue(),
		}
		spec.onShape = onShape:GetValue()
		spec.showName = showName:GetValue()
		R.config.pin = spec
		result(R.saveConfig({"pin"}))
		if selected and spec.graphic ~= "none" then
			result(editor.changePinGraphic(spec))
		end
		if editor.mode == "pin" then
			R.events.emit("editorMode","pin",editor.pinName and editor.pinName() or "")
		end
	end
	dlg:Destroy()
end

local function gridSize()
	local s = wx.wxGetTextFromUser("Grid size: x y",'Grid',cnvobj.grid.grid_x.." "..cnvobj.grid.grid_y,frame)
	local x,y = s:match("^%s*(%d+)%s+(%d+)%s*$")
	x,y = tonumber(x),tonumber(y)
	if x and y and x > 0 and y > 0 then
		cnvobj.grid.grid_x,cnvobj.grid.grid_y = x,y
		cnvobj:refresh()
	elseif s ~= "" then
		R.report("warning","The grid size is two numbers above 0: x y")
	end
end

function showSidePanel(on)
	if on == nil then
		on = not splitter:IsSplit()
	end
	if on and not splitter:IsSplit() then
		notebook:Show(true)
		splitter:SplitVertically(canvasPanel,notebook,-300)
	elseif not on and splitter:IsSplit() then
		splitter:Unsplit(notebook)
	end
	if toggles.side then toggles.side:SetValue(on) end
end

------------------------------------------------------------------------------------------------------------------------
-- Terminal

local function makeTerminal()
	local LT = require("LuaTerminal")
	LT.USESCINTILLA = true
	termFrame = wx.wxFrame(wx.NULL,wx.wxID_ANY,"rigeda Lua terminal",wx.wxDefaultPosition,wx.wxSize(700,400))
	termFrame:SetIcon((function() local i = wx.wxIcon() i:CopyFromBitmap(image("term")) return i end)())
	local term
	term,termPrint,_G.io.write,_G.io.read = LT.newTerm(termFrame,_G,true)
	-- print shows in the terminal and goes to the log
	_G.print = function(...)
		termPrint(...)
		local n = _G.select("#",...)
		local parts = {}
		for i = 1,n do parts[i] = tostring((_G.select(i,...))) end
		R.log.add("INFO",table.concat(parts,"\t"),"print")
	end
	-- API help in the terminal: help(x) and find(text) (rigeda.help)
	_G.help = function(x) termPrint(require("rigeda.help").text(x)) end
	_G.find = function(text) termPrint(require("rigeda.help").find(text)) end
	local sizer = wx.wxBoxSizer(wx.wxVERTICAL)
	sizer:Add(term.term,1,wx.wxEXPAND)
	termFrame:SetSizer(sizer)
	termFrame:Connect(wx.wxEVT_CLOSE_WINDOW,function(event)
		if event:CanVeto() then
			termFrame:Show(false)
			event:Veto()
		else
			event:Skip()
		end
	end)
end

function showTerminal()
	termFrame:Show(true)
	termFrame:Raise()
end

------------------------------------------------------------------------------------------------------------------------
-- The log panel: rigeda.log's lines, colored by level, with a filter by level and text, the level recorded, and
-- clear, copy and save

local LEVEL_COLORS = {ERROR = {200,30,30},WARN = {185,105,0},DEBUG = {125,125,125}}
logView = {}		-- the log panel's controls: text =, checks = {level = checkbox}, search =, levelChoice =, shown = <lines>

local function logFilter()
	local levels = {}
	for _,l in ipairs(R.log.LEVELS) do
		levels[l] = logView.checks[l]:GetValue()
	end
	return {levels = levels,text = logView.search:GetValue()}
end

-- Append lines to the view: runs of one level are one append
local function appendLog(entries)
	local t = logView.text
	local i = 1
	while i <= #entries do
		local level = entries[i].level
		local parts = {}
		while i <= #entries and entries[i].level == level do
			parts[#parts + 1] = R.log.format(entries[i])
			i = i + 1
		end
		local c = LEVEL_COLORS[level]
		local attr = wx.wxTextAttr(c and wx.wxColour(c[1],c[2],c[3]) or wx.wxSystemSettings.GetColour(wx.wxSYS_COLOUR_WINDOWTEXT))
		t:SetDefaultStyle(attr)
		t:AppendText(table.concat(parts,"\n").."\n")
		logView.shown = logView.shown + #parts
	end
end

local function refillLog()
	if not logView.text then return end
	logView.text:Freeze()
	logView.text:Clear()
	logView.shown = 0
	appendLog(R.log.entries(logFilter()))
	logView.text:Thaw()
	logView.text:ShowPosition(logView.text:GetLastPosition())
end

-- The lines shown (a filter applied to what is kept)
local function shownLog()
	return R.log.entries(logFilter())
end

-- Put text on the clipboard: true if it went there (wxLua has wx.wxClipboard.Get(); older ones wx.wxTheClipboard)
function copyText(text)
	local cb = wx.wxClipboard and wx.wxClipboard.Get and wx.wxClipboard.Get() or wx.wxTheClipboard
	if not cb or not cb:Open() then return false end
	local ok = cb:SetData(wx.wxTextDataObject(tostring(text)))
	cb:Close()
	return ok and true or false
end

local function copyLog()
	local text = logView.text:GetStringSelection()
	if text == "" then
		local lines = {}
		for _,e in ipairs(shownLog()) do lines[#lines + 1] = R.log.format(e) end
		text = table.concat(lines,"\n")
	end
	copyText(text)
end

local function saveLog()
	local dlg = wx.wxFileDialog(frame,"Save the log lines shown","","rigeda-log.txt","Text files (*.txt)|*.txt|All files|*",
		wx.wxFD_SAVE + wx.wxFD_OVERWRITE_PROMPT)
	if dlg:ShowModal() == wx.wxID_OK then
		result(R.log.save(dlg:GetPath(),shownLog()))
	end
	dlg:Destroy()
end

local function makeLogPanel(parent)
	local panel = wx.wxPanel(parent,wx.wxID_ANY)
	local sizer = wx.wxBoxSizer(wx.wxVERTICAL)
	local row = wx.wxBoxSizer(wx.wxHORIZONTAL)
	logView.checks = {}
	local labels = {ERROR = "Errors",WARN = "Warnings",INFO = "Info",DEBUG = "Debug"}
	for _,l in ipairs{"ERROR","WARN","INFO","DEBUG"} do
		local c = wx.wxCheckBox(panel,wx.wxID_ANY,labels[l])
		c:SetValue(true)
		c:SetToolTip("Show the "..labels[l]:lower().." lines")
		panel:Connect(c:GetId(),wx.wxEVT_COMMAND_CHECKBOX_CLICKED,function() guarded(refillLog) end)
		logView.checks[l] = c
		row:Add(c,0,wx.wxALIGN_CENTER_VERTICAL + wx.wxRIGHT,8)
	end
	row:Add(wx.wxStaticText(panel,wx.wxID_ANY,"Find:"),0,wx.wxALIGN_CENTER_VERTICAL + wx.wxLEFT + wx.wxRIGHT,4)
	logView.search = wx.wxTextCtrl(panel,wx.wxID_ANY,"",wx.wxDefaultPosition,wx.wxSize(180,-1))
	logView.search:SetToolTip("Show only the lines with this text (any case; the source counts)")
	panel:Connect(logView.search:GetId(),wx.wxEVT_COMMAND_TEXT_UPDATED,function() guarded(refillLog) end)
	row:Add(logView.search,0,wx.wxALIGN_CENTER_VERTICAL + wx.wxRIGHT,12)
	row:Add(wx.wxStaticText(panel,wx.wxID_ANY,"Record:"),0,wx.wxALIGN_CENTER_VERTICAL + wx.wxRIGHT,4)
	logView.levelChoice = wx.wxChoice(panel,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,R.log.LEVELS)
	logView.levelChoice:SetStringSelection(R.log.level())
	logView.levelChoice:SetToolTip("The lowest level recorded, here and in rigeda.log (saved in your configuration)")
	panel:Connect(logView.levelChoice:GetId(),wx.wxEVT_COMMAND_CHOICE_SELECTED,function()
		guarded(function()
			local l = logView.levelChoice:GetStringSelection()
			R.log.setLevel(l)
			R.config.log = R.config.log or {}
			R.config.log.level = l
			R.saveConfig({"log"})
			R.log.add("INFO","The log records "..l.." and above")
		end)
	end)
	row:Add(logView.levelChoice,0,wx.wxALIGN_CENTER_VERTICAL + wx.wxRIGHT,12)
	row:AddStretchSpacer(1)
	for _,b in ipairs{{"Clear","Forget the lines shown here (rigeda.log keeps them)",function() R.log.clear() end},
			{"Copy","Copy the selected text, or every line shown",copyLog},
			{"Save...","Save the lines shown to a text file",saveLog}} do
		local btn = wx.wxButton(panel,wx.wxID_ANY,b[1],wx.wxDefaultPosition,wx.wxDefaultSize,wx.wxBU_EXACTFIT)
		btn:SetToolTip(b[2])
		panel:Connect(btn:GetId(),wx.wxEVT_COMMAND_BUTTON_CLICKED,function() guarded(b[3]) end)
		row:Add(btn,0,wx.wxALIGN_CENTER_VERTICAL + wx.wxLEFT,4)
	end
	sizer:Add(row,0,wx.wxEXPAND + wx.wxALL,3)
	logView.text = wx.wxTextCtrl(panel,wx.wxID_ANY,"",wx.wxDefaultPosition,wx.wxDefaultSize,
		wx.wxTE_MULTILINE + wx.wxTE_READONLY + wx.wxTE_RICH2 + wx.wxTE_DONTWRAP + wx.wxTE_NOHIDESEL)
	logView.text:SetFont(wx.wxFont(9,wx.wxFONTFAMILY_TELETYPE,wx.wxFONTSTYLE_NORMAL,wx.wxFONTWEIGHT_NORMAL))
	sizer:Add(logView.text,1,wx.wxEXPAND)
	panel:SetSizer(sizer)
	logView.shown = 0
	-- New lines: appended when they pass the filter; the view is filled again when it holds far more than is kept
	R.events.subscribe("logged",function(entry)
		if not logView.text then return end
		if not R.log.matches(entry,logFilter()) then return end
		local max = (R.config.log or {}).lines or 5000
		if logView.shown > max + 500 then
			refillLog()
		else
			appendLog({entry})
		end
	end,"wxgui")
	R.events.subscribe("logCleared",function() refillLog() end,"wxgui")
	refillLog()
	return panel
end

function showLogPanel(on)
	if on == nil then
		on = not vsplit:IsSplit()
	end
	if on and not vsplit:IsSplit() then
		logPanel:Show(true)
		vsplit:SplitHorizontally(splitter,logPanel,-(((R.config.log or {}).height) or 160))
	elseif not on and vsplit:IsSplit() then
		vsplit:Unsplit(logPanel)
	end
	R.config.log = R.config.log or {}
	if R.config.log.panel ~= on then
		R.config.log.panel = on
		R.saveConfig({"log"})
	end
	if toggles.log then toggles.log:SetValue(on) end
end

------------------------------------------------------------------------------------------------------------------------
-- Menus and toolbar

local function plainName(name)
	return (tostring(name):gsub("&",""):match("^%s*(.-)%s*$"):lower())
end

-- A new item where the node takes them: id, text, then a submenu (wxMenu) or the kind; id wxID_SEPARATOR a separator.
-- Only wxMenu's Append and Insert make the items (they give the menu the item and the submenu: a wxMenuItem or a
-- wxMenu made in Lua and handed over otherwise stays Lua's, and its collection crashes the menu later)
local function insertItem(node,id,text,subOrKind)
	local m,item = node.menu
	local sub = type(subOrKind) == "userdata" and subOrKind
	if node.insertAt then
		if id == wx.wxID_SEPARATOR then
			item = m:InsertSeparator(node.insertAt)
		elseif sub then
			item = m:Insert(node.insertAt,id,text,sub,"")
		else
			item = m:Insert(node.insertAt,id,text,"",subOrKind or wx.wxITEM_NORMAL)
		end
		node.insertAt = node.insertAt + 1
	else
		if id == wx.wxID_SEPARATOR then
			item = m:AppendSeparator()
		elseif sub then
			item = m:Append(id,text,sub,"")
		else
			item = m:Append(id,text,"",subOrKind or wx.wxITEM_NORMAL)
		end
	end
	node.n = node.n + 1
	return item
end

-- A top menu (made before Help when it is new)
local function topNode(title)
	local key = plainName(title)
	if menuNodes[key] then return menuNodes[key] end
	local label = tostring(title):find("&",1,true) and title or ("&"..title)
	local m = wx.wxMenu()
	local node = {menu = m,subs = {},n = 0,title = label,key = key}
	menuNodes[key] = node
	local pos = menuBar:FindMenu("Help")
	if pos == wx.wxNOT_FOUND then
		menuBar:Append(m,label)
	else
		menuBar:Insert(pos,m,label)
	end
	return node
end

local function subNode(parent,name)
	local key = plainName(name)
	if parent.subs[key] then return parent.subs[key] end
	local m = wx.wxMenu()
	local node = {menu = m,subs = {},n = 0,parent = parent,key = key}
	node.item = insertItem(parent,newId(),name,m)
	parent.subs[key] = node
	return node
end

-- The node of a path (an array of names, the top menu first)
local function nodeOf(parts)
	local node = topNode(parts[1] or "Tools")
	for i = 2,#parts do node = subNode(node,parts[i]) end
	return node
end

-- An item in a node: spec = {label =, action =, shortcut =, checked = function() end, radio =}; label "-" a
-- separator. Returns the wxMenuItem
local function addItem(node,spec)
	if spec.label == "-" then
		return insertItem(node,wx.wxID_SEPARATOR)
	end
	local id = newId()
	local kind = spec.radio and wx.wxITEM_RADIO or spec.checked and wx.wxITEM_CHECK or wx.wxITEM_NORMAL
	local item = insertItem(node,id,spec.shortcut and (spec.label.."\t"..spec.shortcut) or spec.label,kind)
	local action = spec.action
	frame:Connect(id,wx.wxEVT_COMMAND_MENU_SELECTED,function() guarded(action) end)
	if spec.checked then menuChecks[id] = {fn = spec.checked,radio = spec.radio} end
	return item
end

-- The check marks follow their state each time a menu opens
local function updateChecks()
	for id,c in pairs(menuChecks) do
		local ok,on = pcall(c.fn)
		if ok and menuBar:FindItem(id) then
			if on then
				menuBar:Check(id,true)
			elseif not c.radio then
				menuBar:Check(id,false)
			end
		end
	end
end

-- Take an item away; a submenu left empty goes too (a top menu only when it is not the core's)
local function removeItem(node,item)
	local id = item:GetId()
	if id ~= wx.wxID_SEPARATOR then
		frame:Disconnect(id,wx.wxEVT_COMMAND_MENU_SELECTED)
		menuChecks[id] = nil
	end
	node.menu:Destroy(item)
	node.n = node.n - 1
	if node.insertAt then node.insertAt = node.insertAt - 1 end
	if node.n <= 0 and not node.core then
		if node.parent then
			node.parent.subs[node.key] = nil
			removeItem(node.parent,node.item)
		else
			local pos = menuBar:FindMenu(node.title)
			if pos ~= wx.wxNOT_FOUND then
				local m = menuBar:Remove(pos)
				if m then m:delete() end
			end
			menuNodes[node.key] = nil
		end
	end
end

-- A menu item of a plugin (rigeda.gui.addMenu): where rigeda.gui.placeOf puts it
local function pluginMenuItem(s)
	local node = nodeOf(gui.placeOf(s))
	s._node,s._item = node,addItem(node,s)
end

-- A tool bar: a panel of the frame with a row (or a column: vertical) of buttons
local function newBar(vertical)
	local b = {vertical = vertical}
	b.panel = wx.wxPanel(frame,wx.wxID_ANY)
	b.sizer = wx.wxBoxSizer(vertical and wx.wxVERTICAL or wx.wxHORIZONTAL)
	b.panel:SetSizer(b.sizer)
	return b
end

local function separator()
	local line = wx.wxStaticLine(bar.panel,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,
		bar.vertical and wx.wxLI_HORIZONTAL or wx.wxLI_VERTICAL)
	bar.sizer:Add(line,0,wx.wxEXPAND + (bar.vertical and (wx.wxTOP + wx.wxBOTTOM) or (wx.wxLEFT + wx.wxRIGHT)),3)
end

-- A flat button of the toolbar (as LuaAMS). toggle: a toggle button, action(on)
local function toolButton(art,tip,action,toggle)
	local b
	local panel = bar.panel
	if toggle then
		b = wx.wxBitmapToggleButton(panel,wx.wxID_ANY,image(art),wx.wxDefaultPosition,wx.wxDefaultSize,
			wx.wxBU_EXACTFIT)
		panel:Connect(b:GetId(),wx.wxEVT_TOGGLEBUTTON,function() guarded(action,b:GetValue()) end)
	else
		b = wx.wxBitmapButton(panel,wx.wxID_ANY,image(art),wx.wxDefaultPosition,wx.wxDefaultSize,wx.wxBU_EXACTFIT)
		panel:Connect(b:GetId(),wx.wxEVT_COMMAND_BUTTON_CLICKED,function() guarded(action) end)
	end
	b:SetToolTip(wx.wxToolTip(tip))
	bar.sizer:Add(b,0,bar.vertical and wx.wxALIGN_CENTER_HORIZONTAL or wx.wxALIGN_CENTER_VERTICAL)
	panel:Layout()
	return b
end

-- A tool of a plugin: in the right bar
local function pluginTool(s)
	local before = bar
	bar = bars.right
	s._button = toolButton(s.art or "wxART_QUESTION",s.tip or s.label,s.action)
	bar = before
	if frame:GetSizer() then
		frame:Layout()
	end
end

-- A button of an editor mode: pressed while the mode is on
local function modeButton(art,tip,mode,shape,start)
	local b = toolButton(art,tip,function(on)
		if on then
			start()
			canvasFocus()
		else
			editor.setMode("select")
		end
		syncModes()
	end,true)
	modeButtons[#modeButtons + 1] = {button = b,mode = mode,shape = shape}
	return b
end

-- Set the mode buttons of the left bar to the editor's mode
function syncModes()
	for _,m in ipairs(modeButtons) do
		local on = editor.mode == m.mode and (m.shape == nil or m.shape == editor.drawShape)
		if m.mode == "label" then
			on = on and editor.labelKind() == m.shape
		end
		m.button:SetValue(on)
	end
end

-- Give the canvas the keyboard
function canvasFocus()
	if cnvobj then
		cnvobj.cnv:SetFocus()
	end
end

local pageSlots = {}	-- the place of a side page a plugin took away: its page comes back there when it is reloaded

local function addPanel(spec)
	local ok,win = guarded(spec.create,notebook)
	if ok and win then
		local slot = pageSlots[spec.title]
		if slot and slot <= notebook:GetPageCount() then
			notebook:InsertPage(slot,win,spec.title)
		else
			notebook:AddPage(win,spec.title)
		end
		pageSlots[spec.title] = nil
		spec._page = win
	end
end

-- Take away what a plugin added (it was unloaded or is reloaded)
local function removePluginItem(kind,spec)
	if kind == "menu" and spec._node and spec._item then
		removeItem(spec._node,spec._item)
	elseif kind == "tool" and spec._button then
		spec._button:Destroy()
		bars.right.panel:Layout()
		frame:Layout()
	elseif kind == "panel" and spec._page then
		for i = 0,notebook:GetPageCount()-1 do
			if notebook:GetPage(i):GetId() == spec._page:GetId() then
				notebook:DeletePage(i)
				pageSlots[spec.title] = i
				break
			end
		end
	end
	spec._node,spec._item,spec._button,spec._page = nil,nil,nil,nil
end

------------------------------------------------------------------------------------------------------------------------
-- Document actions

function result(ok,msg)
	if not ok then
		R.report("error",msg)
		wx.wxMessageBox(tostring(msg),"rigeda",wx.wxOK + wx.wxICON_ERROR,frame)
	end
	return ok
end

local function docName(sch)
	local name = sch.component.name.." / "..sch.representation.name
	local p = sch.path
	if p and p.ids and #p.ids > 0 then
		-- inside a block: where (the top schematic and the instances on the way)
		local top = R.representationOf(p.top)
		local refs = {}
		for i,id in ipairs(p.ids) do refs[i] = p.refs and p.refs[i] or id end
		name = name.."   (in "..(top and top.component.name or R.files.name(p.top)).." > "..table.concat(refs," > ")..")"
	end
	return name
end



-- Asked by the core before a library's code (its library.lua) runs the first time
-- Going up or down the hierarchy from a schematic with changes: save them, drop them, or stay
R.leaveAsker = function() return askSave() end

R.trustAsker = function(lib)
	local ans = wx.wxMessageBox("The library "..lib.name.." has code (library.lua) that gives its components their "..
		"meaning:\n\n"..lib.folder.."\n\nRun it? Answer No for a library you do not trust: its components can still be "..
		"placed, but without what its code adds.\nYes is remembered in config.lua.",
		"rigeda: run library code?",wx.wxYES_NO + wx.wxICON_QUESTION,frame)
	return ans == wx.wxYES
end

function askSave()
	local sch = R.schematic()
	if sch and sch.dirty then
		local ans = wx.wxMessageBox("Save the changes to "..docName(sch).."?","rigeda",
			wx.wxYES_NO + wx.wxCANCEL + wx.wxICON_QUESTION,frame)
		if ans == wx.wxCANCEL then
			return false
		end
		if ans == wx.wxYES then
			local ok,msg = sch:save()
			if not ok then
				R.report("error","Cannot save: "..tostring(msg))
				return false
			end
		end
	end
	return true
end

local function save()
	local sch = R.schematic()
	if sch then
		if result(sch:save()) then
			R.report("info","Saved "..sch.representation.file)
		end
	end
end

local function closeDocument()
	if askSave() then
		R.closeDocument()
	end
end

------------------------------------------------------------------------------------------------------------------------
-- Rulers: the top and left edges of the canvas show the position on paper (rigeda.paper) from the ruler origin

local RULER = 22
local rulerTop,rulerLeft,rulerCorner,rulerRow
local rulerState = ""
local rulerFont

local function rulerUnit()
	local u = R.config.rulers and R.config.rulers.unit
	if u == "inch" then
		return 25.4,"in"
	end
	return 1,"mm"
end

local function canvasSize()
	local s = cnvobj.cnv:GetClientSize()
	return s:GetWidth(),s:GetHeight()
end

local function paintRuler(win,horizontal)
	local dc = wx.wxPaintDC(win)
	local ws = win:GetClientSize()
	local w,h = ws:GetWidth(),ws:GetHeight()
	dc:SetBackground(wx.wxBrush(wx.wxColour(236,236,236),wx.wxBRUSHSTYLE_SOLID))
	dc:Clear()
	local vp = cnvobj.viewPort
	local cw,ch = canvasSize()
	if not vp or cw <= 0 then
		dc:delete()
		return
	end
	local zoom = (vp.xmax-vp.xmin+1)/cw
	local s = paper.scale()
	local sch = R.schematic()
	local ox,oy = paper.origin(sch)
	local unitMM = rulerUnit()
	local minor,lab = paper.steps(zoom*s,unitMM)
	rulerFont = rulerFont or wx.wxFont(7,wx.wxFONTFAMILY_SWISS,wx.wxFONTSTYLE_NORMAL,wx.wxFONTWEIGHT_NORMAL)
	dc:SetFont(rulerFont)
	dc:SetTextForeground(wx.wxColour(60,60,60))
	dc:SetPen(wx.wxPen(wx.wxColour(110,110,110),1,wx.wxPENSTYLE_SOLID))
	-- pixel along the ruler of a paper position p (mm from the origin), and the visible range of p
	local px,p0,p1
	if horizontal then
		px = function(p) return (ox + p/s - vp.xmin)/zoom end
		p0 = (vp.xmin - ox)*s
		p1 = p0 + cw*zoom*s
		dc:DrawLine(0,h-1,w,h-1)
	else
		px = function(p) return ch - 1 - (oy - p/s - vp.ymin)/zoom end
		p0 = (oy - (vp.ymin + (ch-1)*zoom))*s
		p1 = (oy - vp.ymin)*s
		dc:DrawLine(w-1,0,w-1,h)
	end
	for k = math.floor(p0/minor),math.ceil(p1/minor) do
		local p = k*minor
		local x = math.floor(px(p)+0.5)
		local q = p/lab
		local labelled = math.abs(q - math.floor(q+0.5)) < 1e-6
		local half = not labelled and math.abs(2*q - math.floor(2*q+0.5)) < 1e-6
		local len = labelled and 10 or half and 6 or 3
		if horizontal then
			dc:DrawLine(x,h-1-len,x,h-1)
			if labelled then dc:DrawText(paper.label(p/unitMM),x+2,1) end
		else
			dc:DrawLine(w-1-len,x,w-1,x)
			if labelled then dc:DrawRotatedText(paper.label(p/unitMM),1,x-2,90) end
		end
	end
	-- The mouse position
	local mx,my = cnvobj:getMouseOnCanvas()
	if mx and mx >= 0 and my >= 0 and mx < cw and my < ch then
		dc:SetPen(wx.wxPen(wx.wxColour(220,0,0),1,wx.wxPENSTYLE_SOLID))
		if horizontal then
			dc:DrawLine(mx,0,mx,h)
		else
			dc:DrawLine(0,my,w,my)
		end
	end
	dc:delete()
end

-- Repaint the rulers when the view, the origin, the unit or the mouse changed
-- The rulers are shown: their row's own flag (rulerTop, inside the row, keeps its own as shown when the row hides)
local function rulersShown()
	return rulerRow ~= nil and rulerRow:IsShown()
end

local function updateRulers(force)
	if not rulersShown() then return end
	local vp = cnvobj.viewPort
	local mx,my = cnvobj:getMouseOnCanvas()
	local cw,ch = canvasSize()
	local ox,oy = paper.origin(R.schematic())
	local key = table.concat({vp.xmin,vp.ymin,vp.xmax,cw,ch,ox,oy,mx or "",my or "",rulerUnit(),paper.scale()},",")
	if force or key ~= rulerState then
		rulerState = key
		rulerTop:Refresh(false)
		rulerLeft:Refresh(false)
	end
end

function showRulers(on)
	if on == nil then
		on = not rulersShown()
	end
	on = on and true or false
	R.config.rulers = R.config.rulers or {}
	R.config.rulers.visible = on
	rulerRow:Show(on)
	rulerLeft:Show(on)
	canvasPanel:Layout()
	updateRulers(true)
end

local function setRulerUnit(u)
	R.config.rulers = R.config.rulers or {}
	R.config.rulers.unit = u
	updateRulers(true)
end

-- The ruler origin at the top left corner of the selection (a sheet frame), or back at 0,0
local function originAtSelection()
	local sch = R.schematic()
	if not sch then return end
	local xmin,_,_,ymax = paper.bounds(editor.selection)
	if not xmin then
		return result(nil,"Select the item whose top left corner is to be the ruler origin (a sheet frame)")
	end
	paper.setOrigin(sch,xmin,ymax)
	updateRulers(true)
end

local function originReset()
	local sch = R.schematic()
	if not sch then return end
	paper.setOrigin(sch,nil)
	updateRulers(true)
end

local function makeRulers()
	rulerRow = wx.wxPanel(canvasPanel,wx.wxID_ANY)
	local rs = wx.wxBoxSizer(wx.wxHORIZONTAL)
	rulerCorner = wx.wxPanel(rulerRow,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxSize(RULER,RULER))
	rulerCorner:SetBackgroundColour(wx.wxColour(236,236,236))
	rulerCorner:SetToolTip("Rulers: the position on paper from the ruler origin (View menu). Click: change the unit")
	rulerTop = wx.wxPanel(rulerRow,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxSize(-1,RULER))
	rs:Add(rulerCorner,0)
	rs:Add(rulerTop,1,wx.wxEXPAND)
	rulerRow:SetSizer(rs)
	rulerLeft = wx.wxPanel(canvasPanel,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxSize(RULER,-1))
	rulerTop:SetBackgroundStyle(wx.wxBG_STYLE_PAINT)
	rulerLeft:SetBackgroundStyle(wx.wxBG_STYLE_PAINT)
	rulerTop:Connect(wx.wxEVT_PAINT,function() paintRuler(rulerTop,true) end)
	rulerLeft:Connect(wx.wxEVT_PAINT,function() paintRuler(rulerLeft,false) end)
	rulerCorner:Connect(wx.wxEVT_PAINT,function()
		local dc = wx.wxPaintDC(rulerCorner)
		rulerFont = rulerFont or wx.wxFont(7,wx.wxFONTFAMILY_SWISS,wx.wxFONTSTYLE_NORMAL,wx.wxFONTWEIGHT_NORMAL)
		dc:SetFont(rulerFont)
		local _,name = rulerUnit()
		dc:DrawText(name,4,5)
		dc:delete()
	end)
	rulerCorner:Connect(wx.wxEVT_LEFT_DOWN,function()
		setRulerUnit(rulerUnit() == 1 and "inch" or "mm")
		rulerCorner:Refresh()
	end)
end

local function printToScale()
	local sch = R.schematic()
	if not sch then return end
	local opts,warning = paper.printOptions(sch,cnvobj)
	if warning then
		local ans = wx.wxMessageBox(warning.."\n\nPrint anyway?","Print to scale",wx.wxYES_NO + wx.wxICON_WARNING,frame)
		if ans ~= wx.wxYES then return end
	end
	guarded(R.withPrintColors,cnvobj,cnvobj.doprint,cnvobj,"rigeda "..docName(sch),opts)
end

local function printDocument()
	if not R.schematic() then return end
	local s = wx.wxGetTextFromUser("Margins in mm: left right top bottom","Print fit to page","10 10 10 10",frame)
	if s == "" then return end
	local m = {}
	for n in s:gmatch("%d+") do m[#m + 1] = tonumber(n) end
	if #m ~= 4 then
		return result(nil,"Give the four margins: left right top bottom")
	end
	R.withPrintColors(cnvobj,cnvobj.doprint,cnvobj,"rigeda "..docName(R.schematic()),m[1],m[2],m[3],m[4])
end

-- Ask a name and let the next click put a net label
function addLabel()
	if not R.schematic() then
		return result(nil,"Open a schematic first")
	end
	local name = wx.wxGetTextFromUser("Net name","Add label","",frame)
	if name ~= "" then
		editor.startLabel(name)
		canvasFocus()
	end
	syncModes()
end

local function addText()
	if not R.schematic() then
		return result(nil,"Open a document first")
	end
	local hint = R.schematic().kind == "drawing" and " ($(NAME) shows the property NAME)" or ""
	local text = wx.wxGetTextFromUser("Text"..hint,"Add text","",frame)
	if text ~= "" then
		editor.startText(text)
		canvasFocus()
	end
	syncModes()
end

-- An annotation slot in a symbol: of the part, or of a pin (what annotators fill: rigeda.annotators)
local function addSlot()
	local sch = R.schematic()
	if not sch or sch.kind ~= "drawing" then
		return result(nil,"Annotation slots are put in a symbol: open its drawing")
	end
	local pins = {"(the part)"}
	for _,p in ipairs(sch.cnvobj.drawn.port) do pins[#pins + 1] = p.name end
	local which = wx.wxGetSingleChoice("An annotation slot of the part, or of a pin (two per pin: a voltage and a "..
		"current). Annotators fill them; they show nothing until then","Annotation slot",pins,frame)
	if which == "" then return end
	result(editor.startSlot(which ~= "(the part)" and which or nil))
	canvasFocus()
	syncModes()
end

-- Ports (pins): the same in symbols and schematics (the ports of a schematic are the pins of its symbols)
local function addPin()
	if not R.schematic() then
		return result(nil,"Open a document first")
	end
	local name = wx.wxGetTextFromUser("Port (pin) name (a number at the end counts up for the next ones)",
		"Add ports",R.schematic().kind == "drawing" and "1" or "",frame)
	if name ~= "" then
		result(editor.startPin(name))
		canvasFocus()
	end
	syncModes()
end

local function draw(shape)
	if not R.schematic() then
		return result(nil,"Open a document first")
	end
	editor.startDraw(shape)
	canvasFocus()
	syncModes()
end

-- The look of the selected shapes, texts, labels and wires: color, line width and style, fill, text size
local function attributes()
	local sch = R.schematic()
	local items = editor.attributeItems()
	if not sch or #items == 0 then
		return result(nil,"Select shapes, texts, labels or wires first")
	end
	local G = cnvobj.GRAPHICS
	local dlg = setAppIcon(wx.wxDialog(frame,wx.wxID_ANY,"Attributes of "..#items.." item(s)"))
	local grid = wx.wxFlexGridSizer(0,2,4,8)
	local color
	local colorB = wx.wxButton(dlg,wx.wxID_ANY,"Keep")
	colorB:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		local cd = wx.wxColourDialog(dlg)
		if cd:ShowModal() == wx.wxID_OK then
			local c = cd:GetColourData():GetColour()
			color = {c:Red(),c:Green(),c:Blue()}
			colorB:SetLabel(string.format("%d, %d, %d",color[1],color[2],color[3]))
			colorB:SetBackgroundColour(c)
		end
		cd:Destroy()
	end)
	local width = wx.wxSpinCtrl(dlg,wx.wxID_ANY,"0",wx.wxDefaultPosition,wx.wxDefaultSize,wx.wxSP_ARROW_KEYS,0,20,0)
	local LINES = {{"Keep"},{"Solid",G.CONTINUOUS},{"Dashed",G.DASHED},{"Dotted",G.DOTTED},{"Dash dot",G.DASH_DOT}}
	local FILLS = {{"Keep"},{"Solid",G.SOLID},{"Hollow",G.HOLLOW}}
	local function choice(list)
		local labels = {}
		for i,e in ipairs(list) do labels[i] = e[1] end
		local ch = wx.wxChoice(dlg,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,labels)
		ch:SetSelection(0)
		return ch
	end
	local lineStyle,fillStyle = choice(LINES),choice(FILLS)
	local size = wx.wxSpinCtrl(dlg,wx.wxID_ANY,"0",wx.wxDefaultPosition,wx.wxDefaultSize,wx.wxSP_ARROW_KEYS,0,200,0)
	local reset = wx.wxCheckBox(dlg,wx.wxID_ANY,"Back to the default look")
	for _,row in ipairs{{"Color",colorB},{"Line width (0: keep)",width},{"Line style",lineStyle},{"Fill",fillStyle},
			{"Text size (0: keep)",size}} do
		grid:Add(wx.wxStaticText(dlg,wx.wxID_ANY,row[1]),0,wx.wxALIGN_CENTER_VERTICAL)
		grid:Add(row[2],0,wx.wxEXPAND)
	end
	local s = wx.wxBoxSizer(wx.wxVERTICAL)
	s:Add(grid,0,wx.wxALL,8)
	s:Add(reset,0,wx.wxLEFT + wx.wxRIGHT,8)
	s:Add(dlg:CreateButtonSizer(wx.wxOK + wx.wxCANCEL),0,wx.wxEXPAND + wx.wxALL,8)
	dlg:SetSizerAndFit(s)
	if dlg:ShowModal() == wx.wxID_OK then
		local changes = {color = color}
		if reset:GetValue() then
			changes = {reset = true}
		else
			if width:GetValue() > 0 then changes.width = width:GetValue() end
			if size:GetValue() > 0 then changes.size = size:GetValue() end
			changes.lineStyle = LINES[lineStyle:GetSelection()+1][2]
			changes.fillStyle = FILLS[fillStyle:GetSelection()+1][2]
		end
		result(sch:setAttributes(items,changes))
	end
	dlg:Destroy()
end

-- Preferences: a notebook of pages, each {name=, panel=, apply=function()}; OK applies every page.
--   Colors: the drawing's colors (config.colors, saved in config.lua), with Light and Dark schemes
--   Net styles: the rules of the library worked on (library.data.lua) or of the application (config.lua)
local COLORNAMES = {{"background","Background"},{"grid","Grid"},{"wire","Wires"},{"component","Component lines"},
	{"componentFill","Component fill"},{"port","Port markers"},{"text","Texts"},{"selection","Selection"}}
local SCHEMES = {
	{"Dark",nil},		-- nil: the defaults
	{"Light",R.settings.lightColors},
}

local function copyColor(c)
	return c and {c[1],c[2],c[3]}
end

-- A button showing a color; pick() opens the color dialog. Returns the button and functions get() and set(color)
local function colorButton(parent,color,onChange)
	local b = wx.wxButton(parent,wx.wxID_ANY,"",wx.wxDefaultPosition,wx.wxSize(110,-1))
	local function set(c)
		color = copyColor(c)
		if color then
			b:SetLabel(string.format("%d, %d, %d",color[1],color[2],color[3]))
			b:SetBackgroundColour(wx.wxColour(color[1],color[2],color[3]))
			local light = color[1]*0.3 + color[2]*0.59 + color[3]*0.11 > 128
			b:SetForegroundColour(light and wx.wxBLACK or wx.wxWHITE)
		else
			b:SetLabel("Choose...")
			b:SetBackgroundColour(wx.wxNullColour)
			b:SetForegroundColour(wx.wxNullColour)
		end
	end
	b:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		local cd = wx.wxColourDialog(parent)
		if cd:ShowModal() == wx.wxID_OK then
			local c = cd:GetColourData():GetColour()
			set({c:Red(),c:Green(),c:Blue()})
			if onChange then onChange() end
		end
		cd:Destroy()
	end)
	set(color)
	return b,function() return copyColor(color) end,set
end

local function colorsPage(book)
	local panel = wx.wxPanel(book,wx.wxID_ANY)
	local grid = wx.wxFlexGridSizer(0,2,4,8)
	local getters,setters = {},{}
	local current = R.config.colors or {}
	for _,e in ipairs(COLORNAMES) do
		local b,get,set = colorButton(panel,current[e[1]] or R.settings.defaults.colors[e[1]])
		getters[e[1]],setters[e[1]] = get,set
		grid:Add(wx.wxStaticText(panel,wx.wxID_ANY,e[2]),0,wx.wxALIGN_CENTER_VERTICAL)
		grid:Add(b,0)
	end
	local schemes = wx.wxBoxSizer(wx.wxHORIZONTAL)
	schemes:Add(wx.wxStaticText(panel,wx.wxID_ANY,"Scheme:"),0,wx.wxALIGN_CENTER_VERTICAL + wx.wxRIGHT,8)
	for _,sc in ipairs(SCHEMES) do
		local b = wx.wxButton(panel,wx.wxID_ANY,sc[1])
		b:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
			local colors = sc[2] or R.settings.defaults.colors
			for _,e in ipairs(COLORNAMES) do
				setters[e[1]](colors[e[1]])
			end
		end)
		schemes:Add(b,0,wx.wxRIGHT,4)
	end
	local s = wx.wxBoxSizer(wx.wxVERTICAL)
	s:Add(schemes,0,wx.wxALL,8)
	s:Add(grid,0,wx.wxALL,8)
	s:Add(wx.wxStaticText(panel,wx.wxID_ANY,"The colors are the application's, for all libraries. Shapes and wires "..
		"with their own\nattributes (Edit > Attributes) and net styles keep theirs."),0,wx.wxALL,8)
	panel:SetSizer(s)
	return {name = "Colors",panel = panel,apply = function()
		local old = R.data.serialize(R.config.colors or {})
		R.config.colors = R.config.colors or {}
		for _,e in ipairs(COLORNAMES) do
			R.config.colors[e[1]] = getters[e[1]]()
		end
		if R.data.serialize(R.config.colors) ~= old then
			local ok,msg = R.saveConfig({"colors"})
			if not ok then
				result(nil,"Colors not saved: "..tostring(msg))
			end
			R.applyColors(cnvobj)
		end
	end}
end

-- Nets: the name of the nets nothing names (config.netPrefix and the net's number)
local function netsPage(book)
	local panel = wx.wxPanel(book,wx.wxID_ANY)
	local s = wx.wxBoxSizer(wx.wxVERTICAL)
	local row = wx.wxBoxSizer(wx.wxHORIZONTAL)
	row:Add(wx.wxStaticText(panel,wx.wxID_ANY,"Prefix of automatic net names:"),0,wx.wxALIGN_CENTER_VERTICAL + wx.wxRIGHT,8)
	local prefix = wx.wxTextCtrl(panel,wx.wxID_ANY,R.config.netPrefix or R.settings.defaults.netPrefix)
	row:Add(prefix,1)
	s:Add(row,0,wx.wxEXPAND + wx.wxALL,8)
	s:Add(wx.wxStaticText(panel,wx.wxID_ANY,"A net that no label, port or part names is called this prefix and its "..
		"number\n(as _autoN2). The number can change when the schematic changes: give a net a label to keep\n"..
		"its name. Choose a prefix unlike the names you give."),0,wx.wxALL,8)
	panel:SetSizer(s)
	return {name = "Nets",panel = panel,prefix = prefix,apply = function()
		local v = prefix:GetValue():match("^%s*(.-)%s*$")
		if v == "" then
			v = R.settings.defaults.netPrefix
		end
		if v ~= R.config.netPrefix then
			R.config.netPrefix = v
			local ok,msg = R.saveConfig({"netPrefix"})
			if not ok then
				result(nil,"The net prefix is not saved: "..tostring(msg))
			end
		end
	end}
end

local function netStylesPage(book)
	local prj = R.library()
	local panel = wx.wxPanel(book,wx.wxID_ANY)
	local STYLES = {{"None"},{"Solid","CONTINUOUS"},{"Dashed","DASHED"},{"Dotted","DOTTED"},{"Dash dot","DASH_DOT"},
		{"Dash dot dot","DASH_DOT_DOT"}}
	local KINDS = {{"Nets and buses",nil},{"Buses only",true},{"Plain nets only",false}}
	local function copyRules(list)
		local out = {}
		for i,r in ipairs(list or {}) do
			local m = r.match
			if type(m) == "table" then
				m = {_G.table.unpack(m)}
			end
			out[i] = {match = m,bus = r.bus,color = copyColor(r.color),width = r.width,style = r.style}
		end
		return out
	end
	-- the two lists being edited; the library's only when it has its own rules
	local appRules = copyRules(R.config.netStyles)
	local prjRules = copyRules(prj and prj.netStyles)
	local prjOwn = prj and prj.netStyles ~= nil
	local scope = prj and "library" or "application"
	-- the list shown: a library without rules of its own shows the application's (they apply), not editable
	local function rules()
		if scope == "library" then
			return prjOwn and prjRules or appRules
		end
		return appRules
	end
	local function matchText(r)
		local m = r.match
		if type(m) == "table" then
			return table.concat(m," ")
		end
		return m or ""
	end
	local function summary(i,r)
		local parts = {}
		if r.bus == true then parts[#parts + 1] = "buses" elseif r.bus == false then parts[#parts + 1] = "nets" end
		if r.color then parts[#parts + 1] = string.format("color %d,%d,%d",r.color[1],r.color[2],r.color[3]) end
		if r.width then parts[#parts + 1] = "width "..r.width end
		if r.style then parts[#parts + 1] = r.style:lower() end
		local m = matchText(r)
		return i..". "..(m ~= "" and m or "(every name)").."  -  "..table.concat(parts,", ")
	end

	local scopeBox = wx.wxRadioBox(panel,wx.wxID_ANY,"Rules of",wx.wxDefaultPosition,wx.wxDefaultSize,
		{prj and ("this library ("..prj.name..", saved in library.data.lua)") or "this library (none is open)",
		"the application (all libraries without rules of their own)"},1,wx.wxRA_SPECIFY_COLS)
	local ownBox = wx.wxCheckBox(panel,wx.wxID_ANY,"The library has rules of its own (they come before the application's)")
	local list = wx.wxListBox(panel,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxSize(360,150))
	local addB = wx.wxButton(panel,wx.wxID_ANY,"Add")
	local updateB = wx.wxButton(panel,wx.wxID_ANY,"Update")
	local removeB = wx.wxButton(panel,wx.wxID_ANY,"Remove")
	local upB = wx.wxButton(panel,wx.wxID_ANY,"Up")
	local downB = wx.wxButton(panel,wx.wxID_ANY,"Down")
	addB:SetToolTip("Add the rule in the fields below")
	updateB:SetToolTip("Put the fields below into the selected rule")
	local names = wx.wxTextCtrl(panel,wx.wxID_ANY,"")
	local kindLabels,styleLabels = {},{}
	for i,k in ipairs(KINDS) do kindLabels[i] = k[1] end
	for i,s in ipairs(STYLES) do styleLabels[i] = s[1] end
	local kind = wx.wxChoice(panel,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,kindLabels)
	local colorOn = wx.wxCheckBox(panel,wx.wxID_ANY,"Color")
	local colorB,getColor,setColor = colorButton(panel,nil,function() colorOn:SetValue(true) end)
	local width = wx.wxSpinCtrl(panel,wx.wxID_ANY,"0",wx.wxDefaultPosition,wx.wxDefaultSize,wx.wxSP_ARROW_KEYS,0,20,0)
	local style = wx.wxChoice(panel,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,styleLabels)
	kind:SetSelection(0)
	style:SetSelection(0)

	local function selected()
		local i = list:GetSelection()
		return i >= 0 and i + 1 or nil
	end
	local function fill(sel)
		list:Clear()
		for i,r in ipairs(rules()) do
			list:Append(summary(i,r))
		end
		if sel and sel >= 1 and sel <= #rules() then
			list:SetSelection(sel-1)
		end
	end
	-- the fields from a rule, and a rule from the fields
	local function load(r)
		names:SetValue(matchText(r))
		kind:SetSelection(r.bus == true and 1 or r.bus == false and 2 or 0)
		colorOn:SetValue(r.color ~= nil)
		setColor(r.color)
		width:SetValue(r.width or 0)
		local si = 0
		for i,s in ipairs(STYLES) do
			if s[2] == r.style then si = i - 1 end
		end
		style:SetSelection(si)
	end
	local function fromFields()
		local m = {}
		for g in names:GetValue():gmatch("%S+") do m[#m + 1] = g end
		return {
			match = #m == 1 and m[1] or (#m > 1 and m or nil),
			bus = KINDS[kind:GetSelection()+1][2],
			color = colorOn:GetValue() and getColor() or nil,
			width = width:GetValue() > 0 and width:GetValue() or nil,
			style = STYLES[style:GetSelection()+1][2],
		}
	end
	-- what can be used: the library's list only with its own rules
	local function enable()
		local editable = scope == "application" or prjOwn
		ownBox:Show(scope == "library")
		ownBox:SetValue(prjOwn and true or false)
		for _,w in ipairs{list,addB,updateB,removeB,upB,downB,names,kind,colorOn,colorB,width,style} do
			w:Enable(editable)
		end
		local sel = selected()
		updateB:Enable(editable and sel ~= nil)
		removeB:Enable(editable and sel ~= nil)
		upB:Enable(editable and sel ~= nil and sel > 1)
		downB:Enable(editable and sel ~= nil and sel < #rules())
		panel:Layout()
	end

	list:Connect(wx.wxEVT_COMMAND_LISTBOX_SELECTED,function()
		local i = selected()
		if i then load(rules()[i]) end
		enable()
	end)
	addB:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		local rs = rules()
		rs[#rs + 1] = fromFields()
		fill(#rs)
		enable()
	end)
	updateB:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		local i = selected()
		if not i then return end
		rules()[i] = fromFields()
		fill(i)
		enable()
	end)
	removeB:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		local i = selected()
		if not i then return end
		local rs = rules()
		table.remove(rs,i)
		fill(math.min(i,#rs))
		local j = selected()
		if j then load(rs[j]) end
		enable()
	end)
	local function move(d)
		local i = selected()
		local rs = rules()
		local j = i and i + d
		if not j or j < 1 or j > #rs then return end
		rs[i],rs[j] = rs[j],rs[i]
		fill(j)
		enable()
	end
	upB:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function() move(-1) end)
	downB:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function() move(1) end)
	scopeBox:Connect(wx.wxEVT_COMMAND_RADIOBOX_SELECTED,function()
		scope = scopeBox:GetSelection() == 0 and "library" or "application"
		fill(1)
		local i = selected()
		if i then load(rules()[i]) end
		enable()
	end)
	ownBox:Connect(wx.wxEVT_COMMAND_CHECKBOX_CLICKED,function()
		prjOwn = ownBox:GetValue()
		fill(1)
		local i = selected()
		if i then load(rules()[i]) end
		enable()
	end)

	local buttons = wx.wxBoxSizer(wx.wxVERTICAL)
	for _,b in ipairs{addB,updateB,removeB,upB,downB} do
		buttons:Add(b,0,wx.wxEXPAND + wx.wxBOTTOM,4)
	end
	local top = wx.wxBoxSizer(wx.wxHORIZONTAL)
	top:Add(list,1,wx.wxEXPAND)
	top:Add(buttons,0,wx.wxLEFT,8)
	local grid = wx.wxFlexGridSizer(0,2,4,8)
	grid:AddGrowableCol(1)
	local colorRow = wx.wxBoxSizer(wx.wxHORIZONTAL)
	colorRow:Add(colorOn,0,wx.wxALIGN_CENTER_VERTICAL + wx.wxRIGHT,8)
	colorRow:Add(colorB,0)
	for _,row in ipairs{{"Names",names},{"Applies to",kind},{"",colorRow},{"Line width (0: none)",width},
			{"Line style",style}} do
		grid:Add(wx.wxStaticText(panel,wx.wxID_ANY,row[1]),0,wx.wxALIGN_CENTER_VERTICAL)
		grid:Add(row[2],0,wx.wxEXPAND)
	end
	local s = wx.wxBoxSizer(wx.wxVERTICAL)
	s:Add(scopeBox,0,wx.wxEXPAND + wx.wxALL,8)
	s:Add(ownBox,0,wx.wxLEFT + wx.wxRIGHT,8)
	s:Add(top,1,wx.wxEXPAND + wx.wxALL,8)
	s:Add(grid,0,wx.wxEXPAND + wx.wxLEFT + wx.wxRIGHT,8)
	s:Add(wx.wxStaticText(panel,wx.wxID_ANY,"Click a rule to edit it in the fields, then Update; Add adds the fields "..
		"as a new rule.\nNames: globs separated by spaces (* any text, ? one character; empty: every name).\n"..
		"Each of color, width and style comes from the first rule that matches and gives it.\n"..
		"A wire's own attributes (Edit > Attributes) come before its net style."),0,wx.wxALL,8)
	panel:SetSizer(s)
	scopeBox:SetSelection(scope == "library" and 0 or 1)
	scopeBox:Enable(0,prj ~= nil)
	fill(1)
	if selected() then load(rules()[selected()]) end
	enable()
	return {name = "Net styles",panel = panel,apply = function()
		local ok,msg
		if R.data.serialize(appRules) ~= R.data.serialize(copyRules(R.config.netStyles)) then
			R.config.netStyles = appRules
			ok,msg = R.saveConfig({"netStyles"})
			if not ok then
				result(nil,"The application's net styles not saved: "..tostring(msg))
			end
		end
		if prj and R.data.serialize(prjOwn and prjRules or false) ~=
				R.data.serialize(prj.netStyles and copyRules(prj.netStyles) or false) then
			local old = prj.netStyles
			prj.netStyles = prjOwn and prjRules or nil
			ok,msg = prj:save()
			if not ok then
				prj.netStyles = old
				result(nil,"Could not save the library: "..tostring(msg))
			end
		end
	end,
	-- for scripts and tests: the state of the page
	state = function() return {scope = scope,own = prjOwn,app = appRules,library = prjRules,
		widgets = {list = list,names = names,width = width,ownBox = ownBox,scopeBox = scopeBox,add = addB,
		update = updateB,remove = removeB}} end}
end

-- The preferences dialog, opened on the page named page (default the first). Returns the pages (while open, for
-- scripts: preferencesPages)
local function preferences(page)
	local dlg = setAppIcon(wx.wxDialog(frame,wx.wxID_ANY,"Preferences",wx.wxDefaultPosition,wx.wxDefaultSize,
		wx.wxDEFAULT_DIALOG_STYLE + wx.wxRESIZE_BORDER))
	local book = wx.wxNotebook(dlg,wx.wxID_ANY)
	local pages = {colorsPage(book),netStylesPage(book),netsPage(book)}
	for i,p in ipairs(pages) do
		book:AddPage(p.panel,p.name,page == p.name or (page == nil and i == 1))
	end
	M.preferencesPages = pages
	local s = wx.wxBoxSizer(wx.wxVERTICAL)
	s:Add(book,1,wx.wxEXPAND + wx.wxALL,8)
	s:Add(dlg:CreateButtonSizer(wx.wxOK + wx.wxCANCEL),0,wx.wxEXPAND + wx.wxALL,8)
	dlg:SetSizerAndFit(s)
	if dlg:ShowModal() == wx.wxID_OK then
		for _,p in ipairs(pages) do
			guarded(p.apply)
		end
		local sch = R.schematic()
		if sch and sch.kind ~= "drawing" then
			sch:applyNetStyles()
		end
		cnvobj:refresh()
	end
	M.preferencesPages = nil
	dlg:Destroy()
end

local function setJunctions(shape,size)
	R.config.junction = {shape = shape,size = size}
	R.applyColors(cnvobj)
	cnvobj:refresh()
end

------------------------------------------------------------------------------------------------------------------------
-- Right click menu of instances

-- The right click menu of an instance or another item (editor.showContextMenu): items = {{label =, action =}, ...};
-- an action is called with what was clicked
-- The wxMenu of a right click menu and its actions (id -> function)
function contextMenuOf(inst,items)
	local actions = {}
	-- a menu from a tree of rigeda.gui.contextItems: no separator first, last or twice; one before the submenus
	local function fill(menu,list)
		local last = "start"
		for _,e in ipairs(list) do
			if e.sub then
				local m = wx.wxMenu()
				fill(m,e.sub)
				if m:GetMenuItemCount() > 0 then
					if last == "item" then menu:AppendSeparator() end
					menu:Append(newId(),e.label,m,"")
					last = "sub"
				else
					m:delete()
				end
			elseif e.label == "-" then
				if last ~= "start" and last ~= "sep" then last = "pending" end
			else
				if last == "pending" then menu:AppendSeparator() end
				local it = e.item
				local id = newId()
				local on = it.checked
				if type(on) == "function" then
					local ok,v = pcall(on,inst)
					on = ok and v
				end
				local kind = it.radio and wx.wxITEM_RADIO or it.checked ~= nil and wx.wxITEM_CHECK or wx.wxITEM_NORMAL
				menu:Append(id,it.label,"",kind)
				if it.checked ~= nil and (on or not it.radio) then menu:Check(id,on and true or false) end
				actions[id] = it.action
				last = "item"
			end
		end
	end
	local menu = wx.wxMenu()
	fill(menu,gui.contextItems(items))
	return menu,actions
end

local function contextMenu(inst,items)
	if #items == 0 then return end
	local menu,actions = contextMenuOf(inst,items)
	menu:Connect(wx.wxEVT_COMMAND_MENU_SELECTED,function(event)
		local a = actions[event:GetId()]
		if a then
			guarded(a,inst)
		end
	end)
	cnvobj.cnv:PopupMenu(menu)
	menu:delete()
end

------------------------------------------------------------------------------------------------------------------------

local function updateTitle()
	local prj,sch = R.library(),R.schematic()
	local t = "rigeda"
	if prj then
		t = t.." - "..prj.name
	end
	if sch then
		t = t.." - "..docName(sch)..(sch.kind == "drawing" and " (drawing)" or "")..(sch.dirty and " *" or "")
	end
	if frame:GetTitle() ~= t then
		frame:SetTitle(t)
	end
end

-- The status bar text of an editor mode
local HELP = {
	select = "",
	wire = "Wire: click to start, click to bend, click on a port or wire (or right click) to end. Esc stops",
	move = "Move: click an item, it follows the mouse (its wires stay where they are), click to put it down. Esc stops",
	drag = "Drag: click an item, it follows the mouse with its wires, click to put it down. Esc stops",
	label = "Click to put the label",
	text = "Click to put the text",
	pin = "Click to put port (pin) %s (%s). Esc stops",
	draw = "%s: click to start, click to finish (an arc takes 4 clicks). Esc stops",
}

local SHAPENAMES = {LINE = "Line",RECT = "Rectangle",FILLEDRECT = "Filled rectangle",BLOCKINGRECT = "Blocking rectangle",
	ELLIPSE = "Ellipse",FILLEDELLIPSE = "Filled ellipse",ARC = "Arc",FILLEDARC = "Sector"}

local function buildMenus()
	menuBar = wx.wxMenuBar()
	frame:SetMenuBar(menuBar)
	local function top(name)
		local n = topNode(name)
		n.core = true
		return n
	end
	local function sub(node,name)
		local n = subNode(node,name)
		n.core = true
		return n
	end
	local function item(node,label,action,opts)
		opts = opts or {}
		return addItem(node,{label = label,action = action,shortcut = opts.shortcut,checked = opts.checked,
			radio = opts.radio})
	end
	local function sep(node) addItem(node,{label = "-"}) end

	local file = top("&File")
	item(file,"&Save",save,{shortcut = "Ctrl+S"})
	local pr = sub(file,"&Print")
	item(pr,"To &scale...",printToScale,{shortcut = "Ctrl+P"})
	item(pr,"&Fit to page...",printDocument)
	item(file,"&Close document",closeDocument)
	file.insertAt = file.menu:GetMenuItemCount()	-- plugins' File items go here
	file.menu:AppendSeparator()
	local exitId = newId()
	file.menu:Append(exitId,"E&xit")
	frame:Connect(exitId,wx.wxEVT_COMMAND_MENU_SELECTED,function() frame:Close() end)

	local edit = top("&Edit")
	item(edit,"&Undo   (Ctrl+Z)",function() editor.key("undo") end)
	item(edit,"&Redo   (Ctrl+Y)",function() editor.key("redo") end)
	sep(edit)
	item(edit,"Cu&t   (Ctrl+X)",function() editor.key("cut") end)
	item(edit,"&Copy   (Ctrl+C)",function() editor.key("copy") end)
	item(edit,"&Paste   (Ctrl+V)",function() editor.key("paste") canvasFocus() end)
	item(edit,"&Delete   (Del)",function() editor.key("delete") end)
	sep(edit)
	item(edit,"&Move   (M)",function() result(editor.startMove("move")) canvasFocus() syncModes() end)
	item(edit,"Dra&g   (D)",function() result(editor.startMove("drag")) canvasFocus() syncModes() end)
	item(edit,"R&otate   (R, Shift+R back)",function() editor.key("rotate") end)
	local flip = sub(edit,"&Flip")
	item(flip,"&Horizontally   (H)",function() editor.key("flipH") end)
	item(flip,"&Vertically   (V)",function() editor.key("flipV") end)
	sep(edit)
	item(edit,"&Select   (Esc)",function() editor.setMode("select") syncModes() end)
	item(edit,"&Group shapes   (Ctrl+G)",function() editor.key("group") end)
	item(edit,"&Ungroup   (Ctrl+Shift+G)",function() editor.key("ungroup") end)
	sep(edit)
	item(edit,"&Attributes...   (Ctrl+E)",attributes)
	local pin = sub(edit,"P&in")
	item(pin,"Show or hide the &name",function() result(editor.showPinNames()) end)
	item(pin,"Re&name...",function()
		local ports = editor.selectedPorts()
		if #ports ~= 1 then
			return result(nil,"Select one pin (its graphic or its name) first")
		end
		local n = wx.wxGetTextFromUser("Pin name","Rename pin",ports[1].name or "",frame)
		if n ~= "" then result(editor.renamePin(n)) end
	end)
	item(pin,"Change the &graphic...",function() pinGraphic() end)
	sep(edit)
	item(edit,"Pre&ferences...",function() preferences() end)

	local drawMenu = top("&Draw")
	item(drawMenu,"&Wire (connector)   (W)",function() editor.key("wire") canvasFocus() syncModes() end)
	item(drawMenu,"Net &label...   (L)",function() addLabel("label") end)
	item(drawMenu,"&Port (pin)...   (P)",addPin)
	item(drawMenu,"&Text...   (T)",addText)
	item(drawMenu,"Annotation &slot... (symbols)",addSlot)
	sep(drawMenu)
	local shapes = sub(drawMenu,"&Shapes")
	for _,shape in ipairs{"LINE","RECT","FILLEDRECT","ELLIPSE","FILLEDELLIPSE","ARC","FILLEDARC","BLOCKINGRECT"} do
		item(shapes,SHAPENAMES[shape],function() draw(shape) end)
	end

	local view = top("&View")
	local zoom = sub(view,"&Zoom")
	item(zoom,"Zoom &in   (])",zoomIn)
	item(zoom,"Zoom &out   ([)",zoomOut)
	item(zoom,"Zoom &1:1",zoomReset)
	item(zoom,"Zoom to &fit   (F)",zoomFit)
	local grid = sub(view,"&Grid")
	item(grid,"&Show",function() setGridVisible(not cnvobj.viewOptions.gridVisibility) end,
		{checked = function() return cnvobj.viewOptions.gridVisibility end})
	item(grid,"S&nap to the grid",function() setSnap(not cnvobj.grid.snapGrid) end,
		{checked = function() return cnvobj.grid.snapGrid end})
	item(grid,"Si&ze...",gridSize)
	local show = sub(view,"&Show")
	item(show,"&Blocking rectangles",function() setBlockingVisible(not cnvobj.viewOptions.showBlockingRect) end,
		{checked = function() return cnvobj.viewOptions.showBlockingRect end})
	item(show,"&Ports (pins)",function() setPortsVisible(not cnvobj.viewOptions.showPorts) end,
		{checked = function() return cnvobj.viewOptions.showPorts end})
	local junction = sub(view,"&Junctions")
	local function jn() local j = R.config.junction or {} return j.shape == "RECT" and "RECT" or "ELLIPSE",tonumber(j.size) or 3 end
	item(junction,"&Dots",function() setJunctions("ELLIPSE",3) end,
		{radio = true,checked = function() local sh,sz = jn() return sh == "ELLIPSE" and sz > 0 end})
	item(junction,"S&quares",function() setJunctions("RECT",3) end,
		{radio = true,checked = function() local sh,sz = jn() return sh == "RECT" and sz > 0 end})
	item(junction,"&None",function() setJunctions("ELLIPSE",0) end,
		{radio = true,checked = function() local _,sz = jn() return sz <= 0 end})
	local rulers = sub(view,"&Rulers")
	item(rulers,"&Show",function() showRulers() end,{checked = function() return rulersShown() end})
	sep(rulers)
	item(rulers,"Unit: &mm",function() setRulerUnit("mm") end,{radio = true,checked = function() return rulerUnit() == 1 end})
	item(rulers,"Unit: &inch",function() setRulerUnit("inch") end,{radio = true,checked = function() return rulerUnit() ~= 1 end})
	sep(rulers)
	item(rulers,"&Origin at the selection's top left",originAtSelection)
	item(rulers,"Origin &back to 0,0",originReset)
	sep(view)
	local panels = sub(view,"&Panels")
	item(panels,"&Side panel",function() showSidePanel() end,{checked = function() return splitter:IsSplit() end})
	item(panels,"&Log panel",function() showLogPanel() end,{checked = function() return vsplit:IsSplit() end})

	-- Tools: the plugin manager and the Lua terminal, then a submenu for each plugin (rigeda.gui.placeOf), then
	-- stopping the jobs
	local tools = top("&Tools")
	item(tools,"Plugin &manager...",function() pluginmanager.show(frame) end)
	item(tools,"Lua &terminal",showTerminal,{shortcut = "Ctrl+T"})
	sep(tools)
	tools.insertAt = tools.menu:GetMenuItemCount()
	tools.menu:AppendSeparator()
	local stopId = newId()
	tools.menu:Append(stopId,"&Stop background jobs (simulations)")
	frame:Connect(stopId,wx.wxEVT_COMMAND_MENU_SELECTED,function()
		guarded(function()
			if #R.jobs.running() == 0 then
				R.report("info","Nothing runs in the background")
			end
			R.jobs.stopAll()
		end)
	end)

	local help = top("&Help")
	item(help,"&About rigeda",function()
		local lines = {"rigeda "..R._VERSION,"A schematic editor in Lua, built on lua-gl, extended by plugins",
			"https://rigeda.org","MIT license","","Plugins:"}
		for _,p in ipairs(R.plugins.describe()) do
			lines[#lines + 1] = "  "..p.name.." "..p.version.." "..p.state..(p.error and (": "..p.error:match("[^\n]*")) or "")
		end
		wx.wxMessageBox(table.concat(lines,"\n"),"About rigeda",wx.wxOK,frame)
	end)
	frame:Connect(wx.wxEVT_MENU_OPEN,function(event)
		updateChecks()
		event:Skip()
	end)
end

local ROUTERS = {
	{key = "manual",short = "Man",label = "Manual: the wire goes straight to each click"},
	{key = "orthogonal",short = "Orth",label = "Manual orthogonal: horizontal and vertical pieces to each click"},
	{key = "guided",short = "Guid",label = "Guided orthogonal: routed around obstacles to each click"},
	{key = "auto",short = "Auto",label = "Auto router: routed around obstacles from start to end"},
}

-- The button of the wire router: shows the router in use, a click gives the menu of them
local function routerButton()
	local b = wx.wxButton(bar.panel,wx.wxID_ANY,"Man",wx.wxDefaultPosition,wx.wxDefaultSize,wx.wxBU_EXACTFIT)
	local function show()
		for _,r in ipairs(ROUTERS) do
			if r.key == editor.router then
				b:SetLabel(r.short)
				b:SetToolTip(wx.wxToolTip("How wires are routed (click to change): "..r.label))
			end
		end
		bar.panel:Layout()
	end
	bar.panel:Connect(b:GetId(),wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		local menu = wx.wxMenu()
		local ids = {}
		for _,r in ipairs(ROUTERS) do
			local id = newId()
			ids[id] = r.key
			menu:AppendRadioItem(id,r.label)
			if r.key == editor.router then
				menu:Check(id,true)
			end
		end
		menu:Connect(wx.wxEVT_COMMAND_MENU_SELECTED,function(event)
			if ids[event:GetId()] then
				editor.router = ids[event:GetId()]
				show()
			end
		end)
		b:PopupMenu(menu)
		menu:delete()
		show()
		canvasFocus()
	end)
	bar.sizer:Add(b,0,wx.wxALIGN_CENTER_HORIZONTAL)
	show()
	return b
end

-- The left bar: the drawing tools
local function buildDrawBar()
	bars.left = newBar(true)
	bar = bars.left
	modeButton("select","Select (Esc)","select",nil,function() editor.setMode("select") end)
	modeButton("move","Move (M): the selection or the items clicked follow the mouse; their wires stay (connections "..
		"break)","move",nil,function() result(editor.startMove("move")) end)
	modeButton("drag","Drag (D): the selection or the items clicked follow the mouse with their wires","drag",nil,
		function() result(editor.startMove("drag")) end)
	separator()
	modeButton("wire","Draw a wire (connector) (W)","wire",nil,function() editor.key("wire") end)
	routerButton()
	modeButton("label","Net label (L)","label","label",function() addLabel("label") end)
	modeButton("port","Port (pin) (P): a named port with the pin graphic, in symbols and schematics","pin",nil,addPin)
	separator()
	for _,s in ipairs{{"line","LINE"},{"rectangle","RECT"},{"filledrectangle","FILLEDRECT"},{"ellipse","ELLIPSE"},
			{"filledellipse","FILLEDELLIPSE"},{"arc","ARC"},{"filledarc","FILLEDARC"},{"blockingrectangle","BLOCKINGRECT"}} do
		modeButton(s[1],"Draw: "..SHAPENAMES[s[2]],"draw",s[2],function() draw(s[2]) end)
	end
	modeButton("T","Text (T)","text",nil,addText)
end

-- The right bar: the plugin manager and the plugins' tools
local function buildPluginBar()
	bars.right = newBar(true)
	bar = bars.right
	toolButton("plugin","Plugin manager",function() pluginmanager.show(frame) end)
	separator()
	-- plugin tools follow
end

-- The top bar: file, edit and view
local function buildToolbar()
	bars.top = newBar(false)
	bar = bars.top
	toolButton("wxART_FILE_SAVE","Save the document (Ctrl+S)",save)
	toolButton("wxART_PRINT","Print to scale (Ctrl+P): the rulers' size on paper",printToScale)
	separator()
	toolButton("wxART_UNDO","Undo (Ctrl+Z)",function() editor.key("undo") end)
	toolButton("wxART_REDO","Redo (Ctrl+Y)",function() editor.key("redo") end)
	separator()
	toolButton("wxART_CUT","Cut (Ctrl+X)",function() editor.key("cut") end)
	toolButton("wxART_COPY","Copy (Ctrl+C)",function() editor.key("copy") end)
	toolButton("wxART_PASTE","Paste (Ctrl+V)",function() editor.key("paste") canvasFocus() end)
	toolButton("wxART_DELETE","Delete (Del)",function() editor.key("delete") end)
	toolButton("group","Group the selected shapes (Ctrl+G)",function() editor.key("group") end)
	toolButton("wxART_LIST_VIEW","Attributes of the selected items: color, line, fill, text size (Ctrl+E)",attributes)
	separator()
	toggles.snap = toolButton("ongrid","Snap to the grid",setSnap,true)
	toggles.grid = toolButton("grid","Show the grid",setGridVisible,true)
	toolButton("xygrid","Grid size",gridSize)
	toggles.blocking = toolButton("blockingRectVisible","Show blocking rectangles",setBlockingVisible,true)
	toggles.ports = toolButton("showports","Show the ports (pins): a small square on each",setPortsVisible,true)
	separator()
	toolButton("zoomIn","Zoom in (])",zoomIn)
	toolButton("zoomOut","Zoom out ([)",zoomOut)
	toolButton("zoomReset","Zoom 1:1",zoomReset)
	toolButton("zoomFit","Zoom to fit (F)",zoomFit)
	separator()
	toggles.side = toolButton("hide_AccTree","Show or hide the side panel",function(on) showSidePanel(on) end,true)
	toggles.log = toolButton("details","Show or hide the log panel",function(on) showLogPanel(on) end,true)
	toolButton("term","Lua terminal (Ctrl+T)",showTerminal)
end

function build()
	-- wxLua adds the image handlers when it loads; adding them again makes wxWidgets log each one as a duplicate
	if not wx.wxImage.FindHandler("PNG file") then
		wx.wxInitAllImageHandlers()
	end
	frame = setAppIcon(wx.wxFrame(wx.NULL,wx.wxID_ANY,"rigeda",wx.wxDefaultPosition,wx.wxSize(1200,800)))
	makeTerminal()
	buildMenus()

	local main = wx.wxBoxSizer(wx.wxVERTICAL)
	buildToolbar()
	buildDrawBar()
	buildPluginBar()
	main:Add(bars.top.panel,0,wx.wxEXPAND + wx.wxALL,1)
	local middle = wx.wxBoxSizer(wx.wxHORIZONTAL)

	-- Canvas and the side notebook of the plugins' panels, above the log panel
	vsplit = wx.wxSplitterWindow(frame,wx.wxID_ANY)
	splitter = wx.wxSplitterWindow(vsplit,wx.wxID_ANY)
	canvasPanel = wx.wxPanel(splitter,wx.wxID_ANY)
	canvasPanel:SetSizer(wx.wxBoxSizer(wx.wxVERTICAL))
	notebook = wx.wxNotebook(splitter,wx.wxID_ANY)
	local LGL = require("lua-gl")
	local para = R.canvasParameters()
	para.parent = canvasPanel
	cnvobj = _G.assert(LGL.new(para))
	R.applyColors(cnvobj)
	R.setCanvas(cnvobj)
	editor.attach()
	editor.showContextMenu = contextMenu
	makeRulers()
	local below = wx.wxBoxSizer(wx.wxHORIZONTAL)
	below:Add(rulerLeft,0,wx.wxEXPAND)
	below:Add(cnvobj.cnv,1,wx.wxEXPAND)
	canvasPanel:GetSizer():Add(rulerRow,0,wx.wxEXPAND)
	canvasPanel:GetSizer():Add(below,1,wx.wxEXPAND)
	if R.config.rulers and R.config.rulers.visible == false then
		rulerRow:Show(false)
		rulerLeft:Show(false)
	end
	splitter:SetMinimumPaneSize(100)
	splitter:SetSashGravity(1)
	splitter:SplitVertically(canvasPanel,notebook,-300)
	logPanel = makeLogPanel(vsplit)
	vsplit:SetMinimumPaneSize(60)
	vsplit:SetSashGravity(1)
	local logConfig = R.config.log or {}
	if logConfig.panel == false then
		vsplit:Initialize(splitter)
		logPanel:Show(false)
	else
		vsplit:SplitHorizontally(splitter,logPanel,-(logConfig.height or 160))
	end
	middle:Add(bars.left.panel,0,wx.wxEXPAND + wx.wxALL,1)
	middle:Add(vsplit,1,wx.wxEXPAND)
	middle:Add(bars.right.panel,0,wx.wxEXPAND + wx.wxALL,1)
	main:Add(middle,1,wx.wxEXPAND)
	frame:SetSizer(main)
	toggles.side:SetValue(true)
	toggles.log:SetValue(logConfig.panel ~= false)
	setSnap(R.config.grid.snap ~= false)
	setGridVisible(R.config.grid.visible ~= false)
	setBlockingVisible(cnvobj.viewOptions.showBlockingRect and true or false)
	setPortsVisible((R.config.ports or {}).visible and true or false)

	-- the message, the mouse position, the background jobs (shown while one runs)
	statusBar = frame:CreateStatusBar(3)
	frame:SetStatusWidths({-1,300,0})

	-- Clicking the canvas gives it the keyboard
	R.addCanvasHook("MOUSECLICKPRE",function()
		cnvobj.cnv:SetFocus()
	end,"rigeda focus")

	-- Ctrl+wheel zooms around the mouse (1.25 times a notch); the wheel alone does what it did
	cnvobj.cnv:Connect(wx.wxEVT_MOUSEWHEEL,function(event)
		if not event:ControlDown() then
			event:Skip()
			return
		end
		local notches = event:GetWheelRotation()/math.max(event:GetWheelDelta(),1)
		if notches ~= 0 then
			zoomBy(1.25^notches,event:GetX(),event:GetY())
		end
	end)

	-- Keys on the canvas
	local KEYS = {
		[wx.WXK_DELETE] = "delete",[wx.WXK_BACK] = "delete",[wx.WXK_ESCAPE] = "escape",
		[string.byte("R")] = "rotate",[string.byte("H")] = "flipH",[string.byte("V")] = "flipV",
		[string.byte("W")] = "wire",
	}
	-- The arrow keys pan the view (Shift: by half of it)
	local ARROWS = {
		[wx.WXK_LEFT] = "panLeft",[wx.WXK_RIGHT] = "panRight",[wx.WXK_UP] = "panUp",[wx.WXK_DOWN] = "panDown",
		[wx.WXK_NUMPAD_LEFT] = "panLeft",[wx.WXK_NUMPAD_RIGHT] = "panRight",[wx.WXK_NUMPAD_UP] = "panUp",
		[wx.WXK_NUMPAD_DOWN] = "panDown",
	}
	local CTRLKEYS = {
		[string.byte("Z")] = "undo",[string.byte("Y")] = "redo",[string.byte("C")] = "copy",[string.byte("X")] = "cut",
		[string.byte("V")] = "paste",[string.byte("G")] = "group",
	}
	frame:Connect(wx.wxEVT_CHAR_HOOK,function(event)
		local focus = wx.wxWindow.FindFocus()
		if not focus or focus:GetId() ~= cnvobj.cnv:GetId() then
			event:Skip()
			return
		end
		local k = event:GetKeyCode()
		local name
		if event:ControlDown() then
			if k == string.byte("E") then
				attributes()
				return
			end
			name = CTRLKEYS[k]
			if name == "group" and event:ShiftDown() then
				name = "ungroup"
			end
		elseif k == string.byte("R") and event:ShiftDown() then
			name = "rotateBack"
		elseif k == string.byte("L") then
			addLabel("label")
			return
		elseif k == string.byte("P") then
			addPin()
			return
		elseif k == string.byte("M") or k == string.byte("D") then
			result(editor.startMove(k == string.byte("M") and "move" or "drag"))
			syncModes()
			return
		elseif k == string.byte("T") then
			addText()
			return
		elseif k == string.byte("]") then
			zoomIn()
			return
		elseif k == string.byte("[") then
			zoomOut()
			return
		elseif k == string.byte("F") then
			zoomFit()
			return
		elseif ARROWS[k] then
			name = ARROWS[k]..(event:ShiftDown() and "Big" or "")
		else
			name = KEYS[k]
		end
		local ok,used = guarded(editor.key,name)
		syncModes()
		if not (name and ok and used) then
			event:Skip()
		end
	end)
	R.events.subscribe("editorMode",function(m,extra)
		local h = HELP[m] or ""
		if m == "draw" then
			h = h:format(SHAPENAMES[extra or editor.drawShape] or "Shape")
		elseif m == "pin" then
			local p = editor.pinSettings()
			local g = p.graphic == "line" and ("with a pin line going "..p.direction..": R turns it") or
				p.graphic == "none" and "on the shape clicked" or ("with a "..p.graphic)
			if p.onShape and p.graphic ~= "none" then g = g..", or on the shape clicked" end
			h = h:format(tostring(extra or ""),g)
		end
		statusBar:SetStatusText(h,0)
		syncModes()
	end,"wxgui")

	-- Core events
	R.events.subscribe("libraryOpened",updateTitle,"wxgui")
	R.events.subscribe("libraryClosed",updateTitle,"wxgui")
	R.events.subscribe("schematicOpened",function() zoomFit() updateTitle() end,"wxgui")
	R.events.subscribe("message",function(level,text)
		statusBar:SetStatusText((level == "info" and "" or (level..": "))..tostring(text):match("[^\n]*"),0)
		if level ~= "info" then
			-- in the terminal only: it is in the log already
			termPrint(level..": "..tostring(text))
		end
	end,"wxgui")

	-- The extension points: what plugins added before the window, and from now on
	for _,s in ipairs(gui.menus) do pluginMenuItem(s) end
	for _,s in ipairs(gui.tools) do pluginTool(s) end
	for _,s in ipairs(gui.panels) do addPanel(s) end
	gui.builder = {
		menu = pluginMenuItem,
		tool = pluginTool,
		panel = addPanel,
		remove = removePluginItem,
		message = function(text) statusBar:SetStatusText(text,0) end,
	}

	-- Background jobs (rigeda.jobs): their progress in the status bar, Tools > Stop to end them
	local jobsShown = false
	local function showJobs()
		local list = R.jobs.running()
		if #list == 0 then
			if jobsShown then
				-- the text first: a field of width 0 has a negative area on GTK, and setting its text then makes
				-- GTK refresh an invalid rectangle (pixman logs "Invalid rectangle passed")
				statusBar:SetStatusText("",2)
				frame:SetStatusWidths({-1,300,0})
				jobsShown = false
			end
			return
		end
		local parts = {}
		for _,j in ipairs(list) do
			local secs = math.floor(R.jobs.now() - j.started)
			parts[#parts + 1] = j.name..(j.text ~= "" and (": "..j.text) or "").." ("..secs.." s)"
		end
		if not jobsShown then
			frame:SetStatusWidths({-1,300,420})
			jobsShown = true
		end
		statusBar:SetStatusText(table.concat(parts,"; ").."   Tools > Stop",2)
	end
	R.events.subscribe("jobStarted",showJobs,"wxgui")
	R.events.subscribe("jobDone",function(job)
		if job.state == "stopped" then
			R.report("info",job.name.." stopped")
		end
		showJobs()
	end,"wxgui")

	-- Mouse position and title; the background jobs
	local timer = wx.wxTimer(frame)
	local lastJobs = 0
	frame:Connect(wx.wxEVT_TIMER,function()
		R.jobs.poll()
		if R.jobs.now() - lastJobs > 0.5 then
			lastJobs = R.jobs.now()
			showJobs()
		end
		local x,y = cnvobj:sCoor2dCoor(cnvobj:getMouseOnCanvas())
		local px,py = paper.toPaper(R.schematic(),x,y)
		local unitMM,unit = rulerUnit()
		statusBar:SetStatusText("X="..x..", Y="..y.."   ("..paper.label(math.floor(px/unitMM*100+0.5)/100)..", "..
			paper.label(math.floor(py/unitMM*100+0.5)/100).." "..unit..")",1)
		updateTitle()
		updateRulers()
	end)
	timer:Start(100)

	frame:Connect(wx.wxEVT_CLOSE_WINDOW,function(event)
		if event:CanVeto() and not askSave() then
			event:Veto()
			return
		end
		timer:Stop()
		R.jobs.stopAll()
		R.events.emit("appClosing")
		pluginmanager.close()
		termFrame:Destroy()
		event:Skip()
	end)
	M.frame = frame
	M.notebook = notebook
	M.canvas = cnvobj
	return frame
end

function show()
	frame:Centre(wx.wxBOTH)
	frame:Show(true)
	canvasFocus()
	R.events.emit("appShown",frame)
end

return M
