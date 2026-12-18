-- Plugin manager: the plugin list of the configuration, changed and saved to the user configuration file
-- (<home>/.rigeda/config.lua, see rigeda.saveUserConfig). The application's config.lua is not changed; deleting the
-- plugins key of the user file goes back to its list.
--
-- Functions (usable from the Lua terminal and tests; each saves the list):
--   list()                        plugins.describe(): name, path, enabled, state, version, description, requires,
--                                 error, settings, folder
--   add(path[, name])             add a plugin (a folder with init.lua or a .lua file) at the end of the list
--   remove(name)
--   rename(name, newName)         give it another name (the name it is found by: rigeda.plugins.get(newName)); a
--                                 loaded plugin loads again under the new name. Refused while loaded plugins require
--                                 it by its old name
--   move(name, delta)             change its place in the list (the load order; requires still load first)
--   setEnabled(name, on)
--   setSettings(name, settings)   a table, or the Lua text of one
--   loadNow(name)                 load an enabled plugin that is not loaded yet (its requires must be loaded)
--   reload(name)                  load a loaded plugin again (its file and its settings; the plugins that require it
--                                 too)
-- New settings of a loaded plugin apply at once: setSettings reloads it. Removing or disabling a loaded plugin takes
-- effect at the next start.
--   show(parent)                  the window (wx)

local require = require
local ipairs = ipairs
local type = type
local tostring = tostring
local table = table
local load = load
local pcall = pcall
local setmetatable = setmetatable
local _G = _G

local M = {}
package.loaded[...] = M
_ENV = M

local R = require("rigeda")

local function entries()
	R.config.plugins = R.config.plugins or {}
	return R.config.plugins
end

local function find(name)
	for i,e in ipairs(entries()) do
		if (e.name or R.files.name(e.path):gsub("%.lua$","")) == name then
			return e,i
		end
	end
end

local function save()
	local ok,msg = R.saveUserConfig()
	if not ok then
		return nil,"Not saved: "..tostring(msg)
	end
	return true
end

function list()
	return R.plugins.describe(entries())
end

-- The path to store: relative to the configuration's folder when the plugin is inside it
local function storedPath(path)
	local abs = R.files.abs(path)
	local base = R.config._DIR
	if base then
		local rel = R.files.rel(abs,base)
		if rel and not rel:find("^%.%.") then
			return rel
		end
	end
	return abs
end

function add(path,name)
	if type(path) ~= "string" or path == "" then
		return nil,"No plugin path"
	end
	local abs = R.files.abs(path)
	if not (R.files.isFile(R.files.join(abs,"init.lua")) or (R.files.isFile(abs) and abs:match("%.lua$"))) then
		return nil,"Not a plugin: "..abs.." (a folder with init.lua, or a .lua file)"
	end
	name = name or R.files.name(abs):gsub("%.lua$","")
	if find(name) then
		return nil,"There is already a plugin named "..name
	end
	local e = {name = name,path = storedPath(abs),settings = {}}
	table.insert(entries(),e)
	local ok,msg = save()
	if not ok then
		return nil,msg
	end
	return e
end

function remove(name)
	local e,i = find(name)
	if not e then
		return nil,"No plugin "..tostring(name)
	end
	table.remove(entries(),i)
	return save()
end

function rename(name,newName)
	local e = find(name)
	if not e then
		return nil,"No plugin "..tostring(name)
	end
	newName = type(newName) == "string" and newName:match("^%s*(.-)%s*$") or ""
	if newName == "" then
		return nil,"Type the plugin's new name"
	end
	if newName == name then
		return true
	end
	if find(newName) then
		return nil,"There is already a plugin named "..newName
	end
	local deps = R.plugins.loaded[name] and R.plugins.dependents(name) or {}
	if #deps > 0 then
		return nil,table.concat(deps,", ").." require "..name.." by that name"
	end
	e.name = newName
	local ok,msg = save()
	if not ok then
		e.name = name
		return nil,msg
	end
	R.plugins.errors[name] = nil
	R.plugins.entries[name] = nil
	if R.plugins.loaded[name] then
		R.plugins.unload(name)
		return R.plugins.loadOne(e,R.resolvePath)
	end
	return true
end

function move(name,delta)
	local e,i = find(name)
	if not e then
		return nil,"No plugin "..tostring(name)
	end
	local list = entries()
	local j = i + delta
	if j < 1 or j > #list then
		return nil,"Cannot move it further"
	end
	table.remove(list,i)
	table.insert(list,j,e)
	return save()
end

function setEnabled(name,on)
	local e = find(name)
	if not e then
		return nil,"No plugin "..tostring(name)
	end
	if on then
		e.enabled = nil
	else
		e.enabled = false
	end
	return save()
end

-- The table of a settings text ("{...}" or "return {...}")
function parseSettings(text)
	local chunk,msg = load(text:match("^%s*return") and text or ("return "..text),"settings","t",
		setmetatable({},{__index = _G}))
	if not chunk then
		return nil,msg
	end
	local ok,res = pcall(chunk)
	if not ok then
		return nil,res
	end
	if type(res) ~= "table" then
		return nil,"The settings must be a table"
	end
	return res
end

function setSettings(name,settings)
	local e = find(name)
	if not e then
		return nil,"No plugin "..tostring(name)
	end
	if type(settings) == "string" then
		local msg
		settings,msg = parseSettings(settings)
		if not settings then
			return nil,msg
		end
	end
	local ok,msg = pcall(R.data.serialize,settings)
	if not ok then
		return nil,"The settings can only hold tables, strings, numbers and booleans: "..tostring(msg)
	end
	e.settings = settings
	local saved,err = save()
	if not saved then
		return nil,err
	end
	-- a loaded plugin takes its new settings now
	if R.plugins.loaded[name] then
		return reload(name)
	end
	return true
end

function reload(name)
	local e = find(name)
	if not e then
		return nil,"No plugin "..tostring(name)
	end
	if not R.plugins.loaded[name] then
		return nil,name.." is not loaded"
	end
	return R.plugins.reload(name,e,R.resolvePath)
end

function loadNow(name)
	local e = find(name)
	if not e then
		return nil,"No plugin "..tostring(name)
	end
	if e.enabled == false then
		return nil,name.." is disabled"
	end
	return R.plugins.loadOne(e,R.resolvePath)
end

------------------------------------------------------------------------------------------------------------------------
-- Window

local frame

-- The application icon on a window (wxgui is loaded when needed: it loads this module)
local function appIcon(win)
	local ok,G = pcall(require,"rigeda.wxgui")
	if ok and G.setAppIcon then
		G.setAppIcon(win)
	end
end

function show(parent)
	local wx = _G.wx
	if frame then
		frame:Show(true)
		frame:Raise()
		return frame
	end
	frame = wx.wxFrame(parent or wx.NULL,wx.wxID_ANY,"Plugin manager",wx.wxDefaultPosition,wx.wxSize(760,480),
		wx.wxDEFAULT_FRAME_STYLE + (parent and wx.wxFRAME_FLOAT_ON_PARENT or 0))
	appIcon(frame)
	local panel = wx.wxPanel(frame,wx.wxID_ANY)
	local sizer = wx.wxBoxSizer(wx.wxVERTICAL)
	local listCtrl = wx.wxListCtrl(panel,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxSize(-1,220),
		wx.wxLC_REPORT + wx.wxLC_SINGLE_SEL)
	listCtrl:InsertColumn(0,"Plugin",wx.wxLIST_FORMAT_LEFT,110)
	listCtrl:InsertColumn(1,"Version",wx.wxLIST_FORMAT_LEFT,60)
	listCtrl:InsertColumn(2,"State",wx.wxLIST_FORMAT_LEFT,80)
	listCtrl:InsertColumn(3,"Description",wx.wxLIST_FORMAT_LEFT,480)
	local details = wx.wxTextCtrl(panel,wx.wxID_ANY,"",wx.wxDefaultPosition,wx.wxSize(-1,120),
		wx.wxTE_MULTILINE + wx.wxTE_READONLY + wx.wxTE_DONTWRAP)
	local note = wx.wxStaticText(panel,wx.wxID_ANY,"The list is saved in "..tostring(R.config._USERFILE)..
		". Changes to loaded plugins take effect at the next start.")
	local buttons = wx.wxBoxSizer(wx.wxHORIZONTAL)
	local rows = {}
	local function selected()
		local i = listCtrl:GetNextItem(-1,wx.wxLIST_NEXT_ALL,wx.wxLIST_STATE_SELECTED)
		return i >= 0 and rows[i+1] or nil,i
	end
	local fill
	local function showDetails()
		local r = selected()
		if not r then
			details:SetValue("")
			return
		end
		local lines = {
			"Path: "..tostring(r.path)..(r.folder and ("   (folder "..r.folder..")") or ""),
			"Requires: "..(#r.requires > 0 and table.concat(r.requires,", ") or "nothing"),
			"Settings: "..(r.settings and R.data.serialize(r.settings):gsub("%s+"," ") or "{}"),
		}
		if r.error then
			lines[#lines + 1] = "Error: "..r.error
		end
		details:SetValue(table.concat(lines,"\n"))
	end
	fill = function(selectName)
		rows = list()
		listCtrl:DeleteAllItems()
		for i,r in ipairs(rows) do
			local item = listCtrl:InsertItem(i-1,r.name)
			listCtrl:SetItem(item,1,r.version)
			listCtrl:SetItem(item,2,r.state)
			listCtrl:SetItem(item,3,r.error and ("ERROR: "..r.error:match("[^\n]*")) or r.description)
			if r.state == "failed" then
				listCtrl:SetItemTextColour(item,wx.wxColour(200,0,0))
			elseif r.state ~= "loaded" then
				listCtrl:SetItemTextColour(item,wx.wxColour(128,128,128))
			end
			if r.name == selectName then
				listCtrl:SetItemState(item,wx.wxLIST_STATE_SELECTED,wx.wxLIST_STATE_SELECTED)
			end
		end
		showDetails()
	end
	local function result(ok,msg,keep)
		if not ok then
			wx.wxMessageBox(tostring(msg),"Plugin manager",wx.wxOK + wx.wxICON_ERROR,frame)
		end
		fill(keep)
		return ok
	end
	local function button(label,tip,action)
		local b = wx.wxButton(panel,wx.wxID_ANY,label)
		b:SetToolTip(tip)
		b:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
			local ok,err = _G.xpcall(action,_G.debug.traceback)
			if not ok then
				R.report("error",err)
			end
		end)
		buttons:Add(b,0,wx.wxALL,2)
	end
	button("Add...","Add a plugin: its folder (with init.lua)",function()
		local dlg = wx.wxDirDialog(frame,"Plugin folder (with init.lua)",R.config._DIR or "",wx.wxDD_DEFAULT_STYLE)
		local path = dlg:ShowModal() == wx.wxID_OK and dlg:GetPath()
		dlg:Destroy()
		if not path then return end
		local name = wx.wxGetTextFromUser("The plugin's name (rigeda.plugins.get(name) finds it)","Add plugin",
			R.files.name(path):gsub("%.lua$",""),frame)
		if name == "" then return end
		local e,msg = add(path,name:match("^%s*(.-)%s*$"))
		result(e,msg,e and e.name)
	end)
	button("Rename...","Give the plugin another name",function()
		local r = selected()
		if not r then return end
		local name = wx.wxGetTextFromUser("The plugin's new name (rigeda.plugins.get(name) finds it)",
			"Rename "..r.name,r.name,frame)
		if name == "" or name == r.name then return end
		local ok,msg = rename(r.name,name)
		result(ok,msg,ok and name:match("^%s*(.-)%s*$") or r.name)
	end)
	button("Remove","Remove the plugin from the list",function()
		local r = selected()
		if r and wx.wxMessageBox("Remove "..r.name.." from the list?","Plugin manager",wx.wxYES_NO,frame) == wx.wxYES then
			result(remove(r.name))
		end
	end)
	button("Up","Load it earlier",function()
		local r = selected()
		if r then result(move(r.name,-1),nil,r.name) end
	end)
	button("Down","Load it later",function()
		local r = selected()
		if r then result(move(r.name,1),nil,r.name) end
	end)
	button("Enable / Disable","A disabled plugin stays in the list but is not loaded",function()
		local r = selected()
		if r then result(setEnabled(r.name,not r.enabled),nil,r.name) end
	end)
	button("Settings...","Edit the settings table given to the plugin's init",function()
		local r = selected()
		if not r then return end
		local dlg = wx.wxDialog(frame,wx.wxID_ANY,"Settings of "..r.name,wx.wxDefaultPosition,wx.wxSize(520,380),
			wx.wxDEFAULT_DIALOG_STYLE + wx.wxRESIZE_BORDER)
		appIcon(dlg)
		local s = wx.wxBoxSizer(wx.wxVERTICAL)
		local text = wx.wxTextCtrl(dlg,wx.wxID_ANY,R.data.serialize(r.settings or {}),wx.wxDefaultPosition,
			wx.wxDefaultSize,wx.wxTE_MULTILINE + wx.wxTE_DONTWRAP)
		text:SetFont(wx.wxFont(10,wx.wxFONTFAMILY_TELETYPE,wx.wxFONTSTYLE_NORMAL,wx.wxFONTWEIGHT_NORMAL))
		s:Add(text,1,wx.wxEXPAND + wx.wxALL,4)
		s:Add(dlg:CreateButtonSizer(wx.wxOK + wx.wxCANCEL),0,wx.wxEXPAND + wx.wxALL,4)
		dlg:SetSizer(s)
		while dlg:ShowModal() == wx.wxID_OK do
			local ok,msg = setSettings(r.name,text:GetValue())
			if ok then break end
			wx.wxMessageBox(tostring(msg),"Settings of "..r.name,wx.wxOK + wx.wxICON_ERROR,dlg)
		end
		dlg:Destroy()
		fill(r.name)
	end)
	button("Load now","Load an enabled plugin that is not loaded yet",function()
		local r = selected()
		if r then result(loadNow(r.name),nil,r.name) end
	end)
	button("Reload","Load a loaded plugin again: its file and its settings, without a restart",function()
		local r = selected()
		if r then result(reload(r.name),nil,r.name) end
	end)
	button("Close","",function() frame:Show(false) end)
	listCtrl:Connect(wx.wxEVT_COMMAND_LIST_ITEM_SELECTED,showDetails)
	listCtrl:Connect(wx.wxEVT_COMMAND_LIST_ITEM_DESELECTED,showDetails)
	frame:Connect(wx.wxEVT_CLOSE_WINDOW,function(event)
		frame:Show(false)
		if event:CanVeto() then
			event:Veto()
		else
			event:Skip()
		end
	end)
	sizer:Add(listCtrl,1,wx.wxEXPAND + wx.wxALL,4)
	sizer:Add(details,0,wx.wxEXPAND + wx.wxLEFT + wx.wxRIGHT,4)
	sizer:Add(note,0,wx.wxEXPAND + wx.wxALL,4)
	sizer:Add(buttons,0,wx.wxALL,2)
	panel:SetSizer(sizer)
	M.window = {frame = frame,list = listCtrl,details = details,fill = fill}
	fill()
	frame:Show(true)
	return frame
end

-- Forget the window (the application closes)
function close()
	if frame then
		frame:Destroy()
		frame = nil
	end
end

return M
