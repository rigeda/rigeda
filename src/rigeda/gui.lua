-- GUI extension points. Plugins call these whether or not a window exists: the calls are recorded here, and the wx
-- GUI (rigeda.wxgui) builds the menus, tools and panels from the records, now and for later calls.
--
--   addMenu(menu, label, action[, shortcut])  an item in the top menu named menu (made if it is new)
--   addTool(label, art, tip, action)          a toolbar button; art is a wxArtProvider id string or a wxBitmap
--   addPanel(title, create)                   a page in the side notebook: create(parent) returns the wxWindow
--   message(text)                             a short text in the status bar

local table = table

local M = {}
package.loaded[...] = M
_ENV = M

menus = {}
tools = {}
panels = {}
builder = nil	-- set by the GUI: {menu = function(spec), tool = function(spec), panel = function(spec), message = function(text)}

function addMenu(menu,label,action,shortcut)
	local spec = {menu = menu,label = label,action = action,shortcut = shortcut}
	table.insert(menus,spec)
	if builder then
		builder.menu(spec)
	end
	return spec
end

function addTool(label,art,tip,action)
	local spec = {label = label,art = art,tip = tip,action = action}
	table.insert(tools,spec)
	if builder then
		builder.tool(spec)
	end
	return spec
end

function addPanel(title,create)
	local spec = {title = title,create = create}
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

-- Forget everything (for tests)
function reset()
	menus,tools,panels = {},{},{}
end

return M
