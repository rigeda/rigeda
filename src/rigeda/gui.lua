-- GUI extension points. Plugins call these whether or not a window exists: the calls are recorded here, and the wx
-- GUI (rigeda.wxgui) builds the menus, tools and panels from the records, now and for later calls.
--
--   addMenu(path, label, action[, opts])      a menu item. path: the menu it goes in, its submenus after a /
--                                             ("View/Grid"); the top menus are File, Edit, Draw, View, Tools and
--                                             Help, a new name makes a new one (before Help). A plugin's items go
--                                             in a submenu of its own under Tools (Tools > <its title>): path nil,
--                                             "Tools" or "Tools/<sub>" (inside its submenu); another path is kept.
--                                             label "-" is a separator. opts: the shortcut (a string, as
--                                             "Ctrl+M"), or {shortcut =, checked = function() return on end (a
--                                             check mark), radio = true (one of a group: the radio items next to
--                                             each other)}
--   placeOf(spec)                             where an item goes: the array of menu names, top menu first
--   collectItems(event, items, ...)           sends the event (...: its arguments) that makes a right click menu;
--                                             an item a plugin adds is marked as its own (owner =, ownerTitle =).
--                                             Returns items
--   contextItems(items)                       a right click menu's items as a tree (for the GUI): each item
--                                             {label =, action =, path = "Sub/Sub" (submenus; default: the
--                                             plugin that added it, its title; "" the top), checked =,
--                                             radio =}; gives {{label =, item =} or {label =, sub = {...}}}; a
--                                             menu that is all one submenu is that submenu's items
--   addTool(label, art, tip, action)          a toolbar button; art is a wxArtProvider id string or a wxBitmap
--   addPanel(title, create)                   a page in the side notebook: create(parent) returns the wxWindow
--   message(text)                             a short text in the status bar
-- What a plugin adds while its init runs is its own (owner = its name): removeOwner(name) takes it all away again
-- (when the plugin is unloaded or reloaded).

local table = table
local pairs,ipairs,tostring,type,require = pairs,ipairs,tostring,type,require

local M = {}
package.loaded[...] = M
_ENV = M

menus = {}
tools = {}
TOPS = {"File","Edit","Draw","View","Tools","Help"}	-- the top menus, in order
panels = {}
builder = nil	-- set by the GUI: {menu = function(spec), tool = function(spec), panel = function(spec), message = function(text),
				-- remove = function(kind, spec): kind "menu", "tool" or "panel"}
owner = nil		-- the plugin being initialized (rigeda.plugins sets it)
ownerTitle = nil	-- its title (the submenu of its items)

-- A menu name as compared: no & and no spaces at the ends, lower case
local function plain(name)
	return (tostring(name):gsub("&",""):match("^%s*(.-)%s*$"):lower())
end

local function split(path)
	local out = {}
	for part in tostring(path or ""):gmatch("[^/]+") do
		if part:match("%S") then out[#out + 1] = part:match("^%s*(.-)%s*$") end
	end
	return out
end

function placeOf(spec)
	local parts = split(spec.menu)
	for _,t in ipairs(TOPS) do
		if parts[1] and plain(parts[1]) == plain(t) then parts[1] = t end
	end
	if spec.owner then
		if #parts == 0 or parts[1] == "Tools" then
			table.remove(parts,1)
			table.insert(parts,1,spec.ownerTitle or spec.owner)
			table.insert(parts,1,"Tools")
		end
	elseif #parts == 0 then
		parts[1] = "Tools"
	end
	return parts
end

function addMenu(menu,label,action,opts)
	if type(opts) ~= "table" then opts = {shortcut = opts} end
	local spec = {menu = menu,label = label,action = action,shortcut = opts.shortcut,checked = opts.checked,
		radio = opts.radio,owner = owner,ownerTitle = ownerTitle}
	table.insert(menus,spec)
	if builder then
		builder.menu(spec)
	end
	return spec
end

function addTool(label,art,tip,action)
	local spec = {label = label,art = art,tip = tip,action = action,owner = owner}
	table.insert(tools,spec)
	if builder then
		builder.tool(spec)
	end
	return spec
end

function addPanel(title,create)
	local spec = {title = title,create = create,owner = owner}
	table.insert(panels,spec)
	if builder then
		builder.panel(spec)
	end
	return spec
end

function message(text)
	if builder then
		builder.message(text)
	end
end

-- Take away everything a plugin added
function removeOwner(name)
	for kind,list in pairs{menu = menus,tool = tools,panel = panels} do
		for i = #list,1,-1 do
			local spec = list[i]
			if spec.owner == name then
				table.remove(list,i)
				if builder and builder.remove then
					builder.remove(kind,spec)
				end
			end
		end
	end
end

function collectItems(event,items,...)
	local events,plugins = require("rigeda.events"),require("rigeda.plugins")
	local seen = {}
	for _,it in ipairs(items) do seen[it] = true end
	events.emitEach(event,function(who)
		for _,it in ipairs(items) do
			if not seen[it] then
				seen[it] = true
				if who and plugins.get(who) and type(it) == "table" and it.owner == nil then
					it.owner,it.ownerTitle = who,plugins.title(who)
				end
			end
		end
	end,...)
	return items
end

function contextItems(items)
	local root = {}
	local subs = {[""] = root}
	local function node(path)
		local key = ""
		local list = root
		for _,part in ipairs(split(path)) do
			key = key.."/"..plain(part)
			if not subs[key] then
				local t = {}
				list[#list + 1] = {label = part,sub = t}
				subs[key] = t
			end
			list = subs[key]
		end
		return list
	end
	for _,it in ipairs(items) do
		local path = it.path
		if path == nil then path = it.ownerTitle or it.owner end
		local list = node(path)
		list[#list + 1] = {label = it.label,item = it}
	end
	-- all of it in one submenu (a plot's menu: the plugin's items only): no submenu
	while #root == 1 and root[1].sub do root = root[1].sub end
	return root
end

-- Forget everything (for tests)
function reset()
	menus,tools,panels = {},{},{}
end

return M
