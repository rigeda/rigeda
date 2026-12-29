-- The application configuration: defaults, the configuration file and an optional user file that overrides it.
-- Tables are merged key by key. A list of named entries (the plugins, a plugin's libraries) is merged by the names: the
-- user file's entries, in its order, over the same named ones of the configuration, then the configuration's other
-- entries; an entry {name = n, removed = true} of the user file leaves n out. Other arrays are replaced as a whole.

local type = type
local pairs = pairs
local next = next
local ipairs = ipairs

local data = require("rigeda.data")
local files = require("rigeda.files")

local M = {}
package.loaded[...] = M
_ENV = M

-- The colors of the Light scheme: printing uses them (unless print.colors = "screen")
lightColors = {
	background = {255, 255, 255},
	grid = {200, 200, 200},
	wire = {0, 120, 0},
	component = {160, 0, 0},
	componentFill = {255, 255, 200},
	port = {0, 0, 160},
	text = {0, 0, 0},
	selection = {255, 0, 255},
}

defaults = {
	plugins = {},
	colors = {
		background = {30, 30, 36},
		grid = {70, 70, 80},
		wire = {80, 210, 80},
		component = {230, 110, 90},
		componentFill = {70, 60, 40},
		port = {110, 160, 255},
		text = {230, 230, 230},
		selection = {255, 80, 255},
	},
	grid = {x = 10, y = 10, snap = true, visible = true},
	text = {typeface = "Helvetica", size = 10},	-- the default text style of drawings
	junction = {shape = "ELLIPSE", size = 3},	-- wire junctions: ELLIPSE (dots) or RECT (squares), size 0 for none
	canvas = {width = 900, height = 600},
	-- the scale on paper and the paper of Print to scale; colors: "light" (the Light scheme, white paper) or "screen"
	print = {mmPerUnit = 0.254, paper = "A4", landscape = true, colors = "light"},
	rulers = {visible = true, unit = "mm"},		-- unit: mm or inch
	ports = {visible = true},	-- a marker on every port (pins and wire ends to connect), on screen only
	-- The graphic a new pin of a drawing comes with: graphic = "line" (a pin line of length, going from the pin end
	-- to direction: right, left, up or down), "square", "box", "dot", "circle" (size: half the side or the radius)
	-- or "none" (the pin goes on the shape clicked). onShape: a click on a shape puts the pin on it, no graphic
	pin = {graphic = "line", length = 20, direction = "right", size = 2, onShape = false},
	-- How wires look by the names of their nets (Schematic:applyNetStyles); a library's netStyles come before these
	netStyles = {{bus = true, width = 3, color = {70, 140, 255}}},
	netPrefix = "_autoN",	-- the name of a net nothing names: this prefix and the net's number
	splash = true,		-- the splash screen while rigeda starts
	-- The log: level = what is recorded, in the log panel and in rigeda.log (DEBUG, INFO, WARN, ERROR); lines = how
	-- many lines the log panel keeps; panel = the log panel shown under the drawing, height its height in pixels
	log = {level = "INFO", lines = 5000, panel = true, height = 160},
}

local function isArray(t)
	return type(t) == "table" and (t[1] ~= nil or next(t) == nil)
end

local function copy(v)
	if type(v) ~= "table" then
		return v
	end
	local t = {}
	for k,x in pairs(v) do
		t[k] = copy(x)
	end
	return t
end

-- A list whose entries all are tables with a name (the plugin list, a library list)
local function isNamedList(t)
	if not isArray(t) or t[1] == nil then
		return false
	end
	for _,e in ipairs(t) do
		if type(e) ~= "table" or type(e.name) ~= "string" then
			return false
		end
	end
	return true
end

-- The entries of list by their names
local function byName(list)
	local t = {}
	for _,e in ipairs(list) do
		t[e.name] = e
	end
	return t
end

local mergeNamed

-- Merge src into dst: tables with string keys are merged, a list of named entries over a list of named entries by
-- the names (see the top), everything else (other arrays) replaced
function merge(dst,src)
	for k,v in pairs(src) do
		if type(v) == "table" and type(dst[k]) == "table" and not isArray(v) and not isArray(dst[k]) then
			merge(dst[k],v)
		elseif isNamedList(dst[k]) and isArray(v) and (v[1] == nil or isNamedList(v)) then
			dst[k] = mergeNamed(dst[k],v)
		else
			dst[k] = copy(v)
		end
	end
	return dst
end

-- The named list src merged over the named list dst
function mergeNamed(dst,src)
	local old,list,seen = byName(dst),{},{}
	for _,e in ipairs(src) do
		if not seen[e.name] then
			seen[e.name] = true
			if not e.removed then
				list[#list+1] = old[e.name] and merge(copy(old[e.name]),e) or copy(e)
			end
		end
	end
	for _,e in ipairs(dst) do
		if not seen[e.name] then
			list[#list+1] = copy(e)
		end
	end
	return list
end

-- A copy of v to write to the user file, where base is the value the configuration without the user file has: in a
-- list of named entries, the entries of base that v has not are written as {name = n, removed = true}
function userValue(v,base)
	if type(v) ~= "table" or type(base) ~= "table" then
		return copy(v)
	end
	if isNamedList(base) and isArray(v) and (v[1] == nil or isNamedList(v)) then
		local old,list = byName(base),{}
		for i,e in ipairs(v) do
			list[i] = userValue(e,old[e.name])
		end
		local now = byName(v)
		for _,e in ipairs(base) do
			if not now[e.name] then
				list[#list+1] = {name = e.name,removed = true}
			end
		end
		return list
	end
	if isArray(v) or isArray(base) then
		return copy(v)
	end
	local t = {}
	for k,x in pairs(v) do
		t[k] = userValue(x,base[k])
	end
	return t
end

-- Load the configuration. file and userFile are optional. Returns the configuration table, or nil,msg.
-- The table gets the fields _DIR: the folder of file, which plugin paths are relative to, and _BASE: the
-- configuration without the user file.
function load(file,userFile)
	local cfg = copy(defaults)
	cfg._DIR = files.cwd()
	if file then
		local t,msg = data.load(file,true)
		if not t then
			return nil,"Configuration "..file..": "..msg
		end
		merge(cfg,t)
		cfg._DIR = files.dir(files.abs(file))
	end
	cfg._BASE = copy(cfg)	-- without the user file: what the user file is written against (userValue)
	if userFile and files.isFile(userFile) then
		local t,msg = data.load(userFile,true)
		if not t then
			return nil,"User configuration "..userFile..": "..msg
		end
		merge(cfg,t)
	end
	return cfg
end

return M
