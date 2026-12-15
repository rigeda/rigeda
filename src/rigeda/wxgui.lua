-- The wx main window of rigeda: menus, toolbar, side notebook (project tree and plugin panels), the lua-gl canvas,
-- status bar and the Lua terminal. It builds the GUI extension points recorded in rigeda.gui.
--
--   local wxgui = require("rigeda.wxgui")
--   wxgui.build()       make the window and the canvas (rigeda.canvas)
--   wxgui.show()        show it
--   wxgui.zoomIn(), zoomOut(), zoomFit(), showTerminal(), refreshTree()

local wx = wx
local require = require
local tostring = tostring
local ipairs = ipairs
local pairs = pairs
local type = type
local table = table
local string = string
local math = math
local print = print
local _G = _G

local M = {}
package.loaded[...] = M
_ENV = M

local R = require("rigeda")
local gui = R.gui
local editor = require("rigeda.editor")

local frame,menuBar,toolBar,notebook,tree,canvasPanel,statusBar,termFrame
local cnvobj
local nextId = wx.wxID_HIGHEST + 1
local treeData = {}	-- tree item value -> {kind=, ...}
local menus = {}	-- title -> wxMenu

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
-- Zoom

local function zoomBy(f)
	local vp = cnvobj.viewPort
	local xm,xmax,ym,ymax = cnvobj:viewportPara(vp)
	local w,h = xmax-xm+1,ymax-ym+1
	local nw,nh = w/f,h/f
	if nw < 20 then
		return
	end
	local cx,cy = xm+w/2,ym+h/2
	vp.xmin = math.floor(cx-nw/2)
	vp.xmax = math.floor(cx+nw/2)-1
	vp.ymin = math.floor(cy-nh/2)
	cnvobj:refresh()
end

function zoomIn()
	zoomBy(1.5)
end

function zoomOut()
	zoomBy(1/1.5)
end

function zoomFit()
	fitView(cnvobj)
end

-- Show the whole drawing of a lua-gl canvas (also another one than the schematic's, as a plugin's preview)
function fitView(cnvobj)
	local xmin,ymin,xmax,ymax = cnvobj:drawingExtent()
	if not xmin then
		cnvobj.viewPort = {xmin = 0,ymin = 0,xmax = cnvobj.width-1}
		cnvobj:refresh()
		return
	end
	local w,h = cnvobj.width,cnvobj.height
	local zoom = math.max((xmax-xmin+1)/w,(ymax-ymin+1)/h)*1.2
	if zoom*w < 20 then
		zoom = 20/w
	end
	local cx,cy = (xmin+xmax)/2,(ymin+ymax)/2
	local vw = math.floor(zoom*w)
	cnvobj.viewPort = {
		xmin = math.floor(cx-vw/2),
		xmax = math.floor(cx-vw/2)+vw-1,
		ymin = math.floor(cy-zoom*h/2),
	}
	cnvobj:refresh()
end

------------------------------------------------------------------------------------------------------------------------
-- Terminal

local function makeTerminal()
	local LT = require("LuaTerminal")
	LT.USESCINTILLA = true
	termFrame = wx.wxFrame(wx.NULL,wx.wxID_ANY,"rigeda Lua terminal",wx.wxDefaultPosition,wx.wxSize(700,400))
	local term
	term,_G.print,_G.io.write,_G.io.read = LT.newTerm(termFrame,_G,true)
	print = _G.print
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
-- Menus and tools

local function menuNamed(title)
	if menus[title] then
		return menus[title]
	end
	local m = wx.wxMenu()
	menus[title] = m
	-- Plugin menus go before Help
	local pos = menuBar:FindMenu("&Help")
	if pos == wx.wxNOT_FOUND then
		menuBar:Append(m,title)
	else
		menuBar:Insert(pos,m,title)
	end
	return m
end

local function addMenuItem(menu,label,action,shortcut)
	local id = newId()
	menu:Append(id,shortcut and (label.."\t"..shortcut) or label)
	frame:Connect(id,wx.wxEVT_COMMAND_MENU_SELECTED,function()
		guarded(action)
	end)
	return id
end

local function artBitmap(art)
	if type(art) == "string" then
		return wx.wxArtProvider.GetBitmap(art,wx.wxART_TOOLBAR,wx.wxSize(24,24))
	end
	return art or wx.wxArtProvider.GetBitmap("wxART_QUESTION",wx.wxART_TOOLBAR,wx.wxSize(24,24))
end

local function addTool(label,art,tip,action)
	local id = newId()
	toolBar:AddTool(id,label,artBitmap(art),tip or label)
	toolBar:Realize()
	frame:Connect(id,wx.wxEVT_COMMAND_TOOL_CLICKED,function()
		guarded(action)
	end)
	return id
end

local function addPanel(spec)
	local ok,win = guarded(spec.create,notebook)
	if ok and win then
		notebook:AddPage(win,spec.title)
	end
end

------------------------------------------------------------------------------------------------------------------------
-- File actions

local function askSave()
	local sch = R.schematic()
	if sch and sch.dirty then
		local ans = wx.wxMessageBox("Save the changes to "..sch.component.name.."?","rigeda",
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

local function chooseFolder(title)
	local dlg = wx.wxDirDialog(frame,title,"",wx.wxDD_DEFAULT_STYLE)
	local path
	if dlg:ShowModal() == wx.wxID_OK then
		path = dlg:GetPath()
	end
	dlg:Destroy()
	return path
end

local function result(ok,msg)
	if not ok then
		R.report("error",msg)
		wx.wxMessageBox(tostring(msg),"rigeda",wx.wxOK + wx.wxICON_ERROR,frame)
	end
	return ok
end

local function newProject()
	if not askSave() then return end
	local folder = chooseFolder("Folder of the new project")
	if not folder then return end
	local name = wx.wxGetTextFromUser("Project name","New project",R.files.name(folder),frame)
	if name == "" then return end
	result(R.newProject(folder,name))
end

local function openProject()
	if not askSave() then return end
	local folder = chooseFolder("Project folder")
	if folder then
		result(R.openProject(folder))
	end
end

local function addLibrary()
	local prj = R.project()
	if not prj then
		return result(nil,"Open a project first")
	end
	local folder = chooseFolder("Library folder")
	if not folder then return end
	local name = wx.wxGetTextFromUser("Library name","Add library",R.files.name(folder),frame)
	if name == "" then return end
	local def = R.config.defaults
	local pm = wx.wxGetSingleChoice("Store the library path","Add library",{"relative","absolute"},frame)
	if pm == "" then return end
	local cm = wx.wxGetSingleChoice("Components of this library are","Add library",{"linked","embedded"},frame)
	if cm == "" then return end
	local lib,msg = prj:addLibrary{name = name,path = folder,pathMode = pm or def.pathMode,componentMode = cm or def.componentMode}
	if result(lib,msg) then
		if msg then
			R.report("warning",msg)
		end
		result(prj:save())
		refreshTree()
	end
end

local function newSchematic()
	local prj = R.project()
	if not prj then
		return result(nil,"Open a project first")
	end
	local name = wx.wxGetTextFromUser("Schematic name","New schematic","",frame)
	if name == "" then return end
	if not askSave() then return end
	local comp,msg = prj:newSchematic(name)
	if result(comp,msg) then
		refreshTree()
		result(R.openSchematic(comp))
	end
end

-- Ask a name and let the next click put a label (kind "label") or a schematic port (kind "port")
function addLabel(kind)
	if not R.schematic() then
		return result(nil,"Open a schematic first")
	end
	local name = wx.wxGetTextFromUser(kind == "port" and "Port name" or "Net name",
		kind == "port" and "Add port" or "Add label","",frame)
	if name ~= "" then
		editor.startLabel(name,kind)
		cnvobj.cnv:SetFocus()
	end
end

local function save()
	local sch = R.schematic()
	if sch then
		if result(sch:save()) then
			R.report("info","Saved "..sch.representation.file)
		end
	end
end

------------------------------------------------------------------------------------------------------------------------
-- Project tree

function refreshTree()
	tree:DeleteAllItems()
	treeData = {}
	local prj = R.project()
	if not prj then
		tree:AddRoot("No project")
		return
	end
	local root = tree:AddRoot(prj.name)
	for _,lib in ipairs(prj:libraries()) do
		local label = lib.isProject and (lib.name.." (project)") or (lib.name.." ("..lib.componentMode..", "..lib.pathMode..")")
		local li = tree:AppendItem(root,label)
		treeData[li:GetValue()] = {kind = "library",lib = lib}
		lib:refresh()
		for _,comp in ipairs(lib:components()) do
			local ci = tree:AppendItem(li,comp.name..(comp.error and " (error)" or ""))
			treeData[ci:GetValue()] = {kind = "component",comp = comp}
			for _,rep in ipairs(comp:representations()) do
				local text = rep.name.." ["..rep:kind().."]"..(rep.abstracts and (" abstracts "..rep.abstracts) or "")
				local ri = tree:AppendItem(ci,text)
				treeData[ri:GetValue()] = {kind = "representation",rep = rep,lib = lib,comp = comp}
			end
		end
		if lib.isProject then
			tree:Expand(li)
		end
	end
	tree:Expand(root)
end

local function activate(item)
	local d = treeData[item:GetValue()]
	if not d then return end
	local target = d
	if d.kind == "component" then
		local rep = d.comp:defaultRepresentation()
		if not rep then return end
		target = {kind = "representation",rep = rep,lib = d.comp.library,comp = d.comp}
	end
	if target.kind ~= "representation" then return end
	if target.rep:kind() == "schematic" then
		if askSave() then
			result(R.openSchematic(target.rep))
		end
	else
		local sch = R.schematic()
		if not sch then
			return result(nil,"Open a schematic to place "..target.comp.name.." in")
		end
		result(editor.place(target.lib.name,target.comp.name,target.rep.name))
		cnvobj.cnv:SetFocus()
	end
end

------------------------------------------------------------------------------------------------------------------------
-- Right click menu of instances

local function contextMenu(inst,items)
	if #items == 0 then return end
	local menu = wx.wxMenu()
	local actions = {}
	for _,it in ipairs(items) do
		if it.label == "-" then
			menu:AppendSeparator()
		else
			local id = newId()
			menu:Append(id,it.label)
			actions[id] = it.action
		end
	end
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
	local prj,sch = R.project(),R.schematic()
	local t = "rigeda"
	if prj then
		t = t.." - "..prj.name
		if sch then
			t = t.." / "..sch.component.name..(sch.dirty and " *" or "")
		end
	end
	if frame:GetTitle() ~= t then
		frame:SetTitle(t)
	end
end

function build()
	frame = wx.wxFrame(wx.NULL,wx.wxID_ANY,"rigeda",wx.wxDefaultPosition,wx.wxSize(1200,800))
	makeTerminal()

	-- Menus
	menuBar = wx.wxMenuBar()
	frame:SetMenuBar(menuBar)
	local file = wx.wxMenu()
	menuBar:Append(file,"&File")
	menus["&File"] = file
	addMenuItem(file,"&New project...",newProject)
	addMenuItem(file,"&Open project...",openProject)
	addMenuItem(file,"&Add library...",addLibrary)
	addMenuItem(file,"New &schematic...",newSchematic)
	addMenuItem(file,"&Save",save,"Ctrl+S")
	file:AppendSeparator()
	addMenuItem(file,"E&xit",function() frame:Close() end)
	local view = wx.wxMenu()
	menuBar:Append(view,"&View")
	menus["&View"] = view
	local edit = wx.wxMenu()
	menuBar:Append(edit,"&Edit")
	menus["&Edit"] = edit
	addMenuItem(edit,"&Undo   (Ctrl+Z)",function() editor.key("undo") end)
	addMenuItem(edit,"&Redo   (Ctrl+Y)",function() editor.key("redo") end)
	edit:AppendSeparator()
	addMenuItem(edit,"Cu&t   (Ctrl+X)",function() editor.key("cut") end)
	addMenuItem(edit,"&Copy   (Ctrl+C)",function() editor.key("copy") end)
	addMenuItem(edit,"&Paste   (Ctrl+V)",function() editor.key("paste") cnvobj.cnv:SetFocus() end)
	addMenuItem(edit,"&Delete   (Del)",function() editor.key("delete") end)
	addMenuItem(edit,"R&otate   (R, Shift+R back)",function() editor.key("rotate") end)
	addMenuItem(edit,"Flip &horizontally   (H)",function() editor.key("flipH") end)
	addMenuItem(edit,"Flip &vertically   (V)",function() editor.key("flipV") end)
	edit:AppendSeparator()
	addMenuItem(edit,"&Wire mode   (W)",function() editor.key("wire") cnvobj.cnv:SetFocus() end)
	addMenuItem(edit,"Add &label...   (L)",function() addLabel("label") end)
	addMenuItem(edit,"Add &port...   (P)",function() addLabel("port") end)
	addMenuItem(view,"Zoom &in   (])",function() zoomIn() end)
	addMenuItem(view,"Zoom &out   ([)",function() zoomOut() end)
	addMenuItem(view,"Zoom to &fit   (F)",function() zoomFit() end)
	addMenuItem(view,"Lua &terminal",showTerminal,"Ctrl+T")
	local help = wx.wxMenu()
	menuBar:Append(help,"&Help")
	menus["&Help"] = help
	addMenuItem(help,"&About",function()
		local lines = {"rigeda "..R._VERSION,"","Plugins:"}
		for _,p in ipairs(R.plugins.describe()) do
			lines[#lines + 1] = "  "..p.name.." "..p.version.." "..(p.error and ("FAILED: "..p.error) or p.description)
		end
		wx.wxMessageBox(table.concat(lines,"\n"),"About rigeda",wx.wxOK,frame)
	end)

	-- Toolbar
	toolBar = frame:CreateToolBar(wx.wxTB_FLAT + wx.wxTB_HORIZONTAL)
	toolBar:SetToolBitmapSize(wx.wxSize(24,24))
	addTool("Open project","wxART_FILE_OPEN","Open a project",openProject)
	addTool("Save","wxART_FILE_SAVE","Save the schematic",save)
	toolBar:AddSeparator()
	addTool("Zoom in","wxART_PLUS","Zoom in (])",zoomIn)
	addTool("Zoom out","wxART_MINUS","Zoom out ([)",zoomOut)
	addTool("Zoom to fit","wxART_FULL_SCREEN","Zoom to fit (F)",zoomFit)
	toolBar:AddSeparator()
	addTool("Terminal","wxART_EXECUTABLE_FILE","Lua terminal",showTerminal)
	toolBar:AddSeparator()

	-- Side notebook and canvas
	local splitter = wx.wxSplitterWindow(frame,wx.wxID_ANY)
	notebook = wx.wxNotebook(splitter,wx.wxID_ANY)
	tree = wx.wxTreeCtrl(notebook,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,
		wx.wxTR_HAS_BUTTONS + wx.wxTR_LINES_AT_ROOT)
	notebook:AddPage(tree,"Project")
	tree:Connect(wx.wxEVT_COMMAND_TREE_ITEM_ACTIVATED,function(event)
		guarded(activate,event:GetItem())
	end)
	canvasPanel = wx.wxPanel(splitter,wx.wxID_ANY)
	canvasPanel:SetSizer(wx.wxBoxSizer(wx.wxVERTICAL))
	local LGL = require("lua-gl")
	local para = R.canvasParameters()
	para.parent = canvasPanel
	cnvobj = _G.assert(LGL.new(para))
	R.applyColors(cnvobj)
	R.setCanvas(cnvobj)
	editor.attach()
	editor.showContextMenu = contextMenu
	canvasPanel:GetSizer():Add(cnvobj.cnv,1,wx.wxEXPAND)
	splitter:SplitVertically(notebook,canvasPanel,260)
	splitter:SetMinimumPaneSize(100)

	statusBar = frame:CreateStatusBar(2)
	frame:SetStatusWidths({-1,180})

	-- Clicking the canvas gives it the keyboard
	R.addCanvasHook("MOUSECLICKPRE",function()
		cnvobj.cnv:SetFocus()
	end,"rigeda focus")

	-- Keys on the canvas
	local KEYS = {
		[wx.WXK_DELETE] = "delete",[wx.WXK_BACK] = "delete",[wx.WXK_ESCAPE] = "escape",
		[string.byte("R")] = "rotate",[string.byte("H")] = "flipH",[string.byte("V")] = "flipV",
		[string.byte("W")] = "wire",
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
			if k == string.byte("Z") then
				name = "undo"
			elseif k == string.byte("Y") then
				name = "redo"
			elseif k == string.byte("C") then
				name = "copy"
			elseif k == string.byte("X") then
				name = "cut"
			elseif k == string.byte("V") then
				name = "paste"
			end
		elseif k == string.byte("R") and event:ShiftDown() then
			name = "rotateBack"
		elseif k == string.byte("L") then
			addLabel("label")
			return
		elseif k == string.byte("P") then
			addLabel("port")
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
		else
			name = KEYS[k]
		end
		local ok,used = guarded(editor.key,name)
		if not (name and ok and used) then
			event:Skip()
		end
	end)
	R.events.subscribe("editorMode",function(m)
		statusBar:SetStatusText(m == "select" and "" or ("Mode: "..m.." (Esc to stop)"),0)
	end,"wxgui")

	-- Core events
	R.events.subscribe("projectOpened",function() refreshTree() updateTitle() end,"wxgui")
	R.events.subscribe("projectClosed",function() refreshTree() updateTitle() end,"wxgui")
	R.events.subscribe("schematicOpened",function() zoomFit() updateTitle() end,"wxgui")
	R.events.subscribe("message",function(level,text)
		statusBar:SetStatusText((level == "info" and "" or (level..": "))..tostring(text):match("[^\n]*"),0)
		if level ~= "info" then
			print(level..": "..tostring(text))
		end
	end,"wxgui")

	-- The extension points: what plugins added before the window, and from now on
	for _,s in ipairs(gui.menus) do addMenuItem(menuNamed(s.menu),s.label,s.action,s.shortcut) end
	for _,s in ipairs(gui.tools) do addTool(s.label,s.art,s.tip,s.action) end
	for _,s in ipairs(gui.panels) do addPanel(s) end
	gui.builder = {
		menu = function(s) addMenuItem(menuNamed(s.menu),s.label,s.action,s.shortcut) end,
		tool = function(s) addTool(s.label,s.art,s.tip,s.action) end,
		panel = addPanel,
		message = function(text) statusBar:SetStatusText(text,0) end,
	}

	-- Mouse position and title
	local timer = wx.wxTimer(frame)
	frame:Connect(wx.wxEVT_TIMER,function()
		local x,y = cnvobj:sCoor2dCoor(cnvobj:getMouseOnCanvas())
		statusBar:SetStatusText("X="..x..", Y="..y,1)
		updateTitle()
	end)
	timer:Start(100)

	frame:Connect(wx.wxEVT_CLOSE_WINDOW,function(event)
		if event:CanVeto() and not askSave() then
			event:Veto()
			return
		end
		timer:Stop()
		termFrame:Destroy()
		event:Skip()
	end)
	refreshTree()
	M.frame = frame
	M.notebook = notebook
	M.tree = tree
	return frame
end

function show()
	frame:Centre(wx.wxBOTH)
	frame:Show(true)
	cnvobj.cnv:SetFocus()
end

return M
