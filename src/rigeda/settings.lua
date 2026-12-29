-- The application configuration: the defaults and the startup file (userconfig.lua) over them. The startup file is
-- Lua code that returns the configuration; the shipped one returns dofile(DIR.."/config.lua"), the file rigeda writes.
-- Tables are merged key by key; arrays (plugins) are replaced as a whole.

local type = type
local pairs = pairs
local next = next
local setmetatable = setmetatable
local _G = _G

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

-- Merge src into dst: tables with string keys are merged, everything else (arrays included) replaced
function merge(dst,src)
	for k,v in pairs(src) do
		if type(v) == "table" and type(dst[k]) == "table" and not isArray(v) and not isArray(dst[k]) then
			merge(dst[k],v)
		else
			dst[k] = copy(v)
		end
	end
	return dst
end

-- Load the configuration from file (optional): Lua code that returns a table, run with the global DIR, the folder of
-- file. Returns the configuration table, or nil,msg. The table gets the field _DIR: the folder of file, which plugin
-- paths are relative to.
function load(file)
	local cfg = copy(defaults)
	cfg._DIR = files.cwd()
	if file then
		local dir = files.dir(files.abs(file))
		local t,msg = data.load(file,setmetatable({DIR = dir},{__index = _G}))
		if not t then
			return nil,"Configuration "..file..": "..msg
		end
		merge(cfg,t)
		cfg._DIR = dir
	end
	return cfg
end

return M
