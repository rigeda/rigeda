-- rigeda core API
--
--   local rigeda = require("rigeda")
--   rigeda.loadConfig(file[, saveFile])     the application configuration (rigeda.config)
--   rigeda.loadPlugins()                    the plugins of the configuration; returns the failures
--   rigeda.newLibrary(folder, name), rigeda.openLibrary(folder), rigeda.library(), rigeda.closeLibrary()
--                                           the library being worked on (the project manager calls it the project)
--   rigeda.openSchematic(rep[, opts]), rigeda.schematic()   the open document: a schematic, or a drawing (a .dia
--                                           representation such as a symbol) opened for editing (kind "drawing").
--                                           opts.path: the instance path it is reached by (descending into a block)
--   rigeda.descend(inst)                    open a block's inside (its schematic) as that copy (the path through inst)
--   rigeda.ascend()                         go up from a block descended into: opens the schematic it was reached
--                                           from; returns it and the instance it was reached through. Both ask
--                                           rigeda.leaveAsker(sch) first when the open schematic has changes
--   rigeda.parentOf(path)                   the schematic one level up of an instance path: its representation,
--                                           its own path (nil at the top) and the id of the instance; or nil,msg
--   rigeda.representationOf(file)           the representation with this file, of the library being worked on or
--                                           of a library of its list
--   rigeda.annotators                       what fills the parts' annotation slots: one annotator active at a time
--                                           (register, activate, deactivate, active, refresh; rigeda/annotators.lua)
--   rigeda.formats.register(prefix, resolver), .unregister(prefix), .prefixes()   namespaces of the property texts:
--                                           $(<prefix><key>) is resolver(inst, key) (value[, unit]), not a property
--                                           (schematic.lua: Property texts); rigeda.formats.eng(v) 1.5m, 2.2k
--   rigeda.saveConfig([keys])               write the plugin list (or keys) to config.lua, the file rigeda writes
--   rigeda.Library, Component, Representation, Schematic, Instance, Port, Net
--                                           the classes: every object finds the keys of its class table, so a
--                                           plugin adds methods by adding keys (rigeda.Port.type = function...)
--   rigeda.events, rigeda.plugins, rigeda.gui, rigeda.jobs (background work), rigeda.files, rigeda.data
--   rigeda.canvas                           the lua-gl canvas (made by the GUI, or headless by newCanvas)
--   rigeda.report(level, text)              a message for the user (and the log)
--   rigeda.log                              the log: rigeda.log.add(level, text[, source]), its level, its lines
--                                           (rigeda/log.lua); rigeda.logger is its LuaLogging logger
--   rigeda.help                             API help from the source: rigeda.help.text(x), rigeda.help.find(text)
--                                           (the Lua terminal has help(x) and find(text))
--   rigeda.trustLibrary(lib), rigeda.trust(folder), rigeda.trustAsker   whether a library's code runs (it does,
--                                           unless the configuration's askLibraryTrust is set)
--
-- A component describes itself in its component.lua (see library.lua). A library's library.lua runs once: it gives
-- its components the environment their files run in, and gets the events of its instances and of the schematics
-- that use it.

local require = require
local tostring = tostring
local pairs = pairs
local type = type
local getmetatable = getmetatable
local table = table
local ipairs = ipairs
local tonumber = tonumber
local select = select
local xpcall = xpcall
local pcall = pcall
local error = error
local debug = debug
local rawget = rawget
local package = package
local _G = _G

local M = {}
package.loaded[...] = M
_ENV = M

-- The version: major.year.month.day.build of the day (1.2026.12.16.01)
_VERSION = "1.2026.12.29.03"

-- The classes, and the metatables of their objects
Library,Component,Representation = {},{},{}
Schematic,Instance,Port,Net = {},{},{},{}
meta = {}
for name,class in pairs{Library = Library,Component = Component,Representation = Representation,
		Schematic = Schematic,Instance = Instance,Port = Port,Net = Net} do
	meta[name] = {__index = class,__name = "rigeda."..name}
end

files = require("rigeda.files")
data = require("rigeda.data")
netnames = require("rigeda.netnames")
events = require("rigeda.events")
plugins = require("rigeda.plugins")
gui = require("rigeda.gui")
annotators = require("rigeda.annotators")
jobs = require("rigeda.jobs")
log = require("rigeda.log")
help = require("rigeda.help")
log.watchJobs()
settings = require("rigeda.settings")
local libraryM = require("rigeda.library")
local schematicM = require("rigeda.schematic")
formats = {register = schematicM.registerFormat,unregister = schematicM.unregisterFormat,
	prefixes = schematicM.formatPrefixes,eng = schematicM.eng}

config = settings.load()
logger = nil		-- a LuaLogging logger, given by the application (log.open)

-- The log's settings of the configuration
local function applyLogConfig(cfg)
	local l = cfg.log or {}
	log.setLevel(l.level or "INFO")
	log.setMax(l.lines or 5000)
end
applyLogConfig(config)
canvas = nil		-- the lua-gl canvas
local currentLibrary,currentSchematic		-- the library being worked on (opened), the open schematic

-- Report a message to the user and the log. level: "info", "warning", "error"
function report(level,text)
	log.add(level == "error" and "ERROR" or level == "warning" and "WARN" or "INFO",tostring(text))
	events.emit("message",level,text)
end
events.setReporter(report)

-- Load the configuration from file (the startup file, userconfig.lua). saveFile: the file saveConfig writes; default
-- config.lua beside file; false: none (a tool that only reads the configuration)
function loadConfig(file,saveFile)
	local cfg,msg = settings.load(file)
	if not cfg then
		return nil,msg
	end
	cfg._FILE = file
	if saveFile ~= false then
		cfg._SAVEFILE = saveFile or (file and files.join(files.dir(files.abs(file)),"config.lua"))
	end
	config = cfg
	applyLogConfig(cfg)
	return cfg
end

-- Write keys of the configuration to the file rigeda writes (config._SAVEFILE: config.lua beside the startup file
-- userconfig.lua), keeping its other keys. keys: an array of "plugins" (the plugin list with the entries' enabled flags
-- and settings), "trustedLibraries" or other keys of the configuration; default: plugins. The file is written as data:
-- comments and code in it are not kept (those go in userconfig.lua). Returns true or nil,msg
function saveConfig(keys)
	keys = keys or {"plugins"}
	local file = config._SAVEFILE
	if not file then
		return nil,"There is no configuration file to write"
	end
	local t = {}
	if files.isFile(file) then
		local msg
		t,msg = data.load(file,true)
		if not t then
			return nil,msg
		end
	end
	for _,k in ipairs(keys) do
		if k == "plugins" then
			local list = {}
			for i,e in ipairs(config.plugins or {}) do
				list[i] = {name = e.name,path = e.path,settings = e.settings,enabled = e.enabled}
			end
			t.plugins = list
		elseif k == "trustedLibraries" then
			t.trustedLibraries = config.trustedLibraries
		else
			t[k] = config[k]
		end
	end
	local ok,msg = files.mkdirs(files.dir(file))
	if not ok then
		return nil,msg
	end
	return data.save(file,t,"rigeda configuration, written by rigeda (Plugin manager, Preferences, Project manager): "..
		"userconfig.lua loads it; your own changes go there")
end

-- The absolute path of a path of the configuration (a plugin, a library): relative to the configuration file's
-- folder, else to the application's folder (config._APPDIR) when it is there and not in the first
function resolvePath(p)
	if files.isAbs(p) then
		return files.norm(p)
	end
	local first = files.abs(p,config._DIR)
	if not files.exists(first) and config._APPDIR then
		local other = files.abs(p,config._APPDIR)
		if files.exists(other) then
			return other
		end
	end
	return first
end

------------------------------------------------------------------------------------------------------------------------
-- Library code

-- Asks the user whether to run a library's code: function(lib) returns true to trust it (set by the GUI; without it
-- code that is not trusted does not run)
trustAsker = nil
-- Asked before descend and ascend leave a schematic with changes: function(sch) saves them or not, and returns
-- false to stay (set by the GUI; without it the changes are dropped, as openSchematic does)
leaveAsker = nil
local declined = {}	-- folder -> true: the user said no in this session

-- Trust the code of the library in folder from now on (kept in config.lua)
function trust(folder)
	folder = files.norm(folder)
	config.trustedLibraries = config.trustedLibraries or {}
	for _,f in ipairs(config.trustedLibraries) do
		if files.rel(folder,f) == "." then
			return true
		end
	end
	table.insert(config.trustedLibraries,folder)
	declined[folder] = nil
	if config._SAVEFILE then
		return saveConfig({"trustedLibraries"})
	end
	return true
end

-- Whether the code of lib may run (library.lua, and its components' files). It runs without asking: whoever adds a
-- library takes it from a source they trust. With the configuration's askLibraryTrust set, only the libraries shipped
-- with the application and the trusted ones run; for the others the user is asked (trustAsker)
function trustLibrary(lib)
	if not config.askLibraryTrust then
		return true
	end
	local folder = files.norm(lib.folder)
	if config._APPDIR then
		local r = files.rel(folder,config._APPDIR)
		if r and r ~= ".." and not r:match("^%.%./") then
			return true
		end
	end
	for _,f in ipairs(config.trustedLibraries or {}) do
		if files.rel(folder,f) == "." then
			return true
		end
	end
	if declined[folder] then
		return false
	end
	if trustAsker and trustAsker(lib) then
		trust(folder)
		return true
	end
	declined[folder] = true
	report("warning","The code of library "..lib.name.." ("..folder..") does not run: it is not trusted")
	return false
end

-- The library of an instance: of an embedded one, the copy embedded with it (Schematic:embeddedLibrary); else the
-- one of its schematic's library's list. nil without one
local function libraryOf(inst)
	if inst.embedded and inst.schematic then
		local l = inst.schematic:embeddedLibrary(inst.lib)
		if l then return l end
	end
	local lib = inst.schematic and inst.schematic.library
	return lib and (lib:library(inst.lib))
end

-- Events go to library code: an event with an instance to the instance's library, else an event with a schematic to
-- the libraries of the schematic's instances. A library handles an event with events[name] in its library.lua
events.setForwarder(function(name,...)
	local n = select("#",...)
	local args = {...}
	local libs = {}
	for i = 1,n do
		if getmetatable(args[i]) == meta.Instance then
			libs[1] = libraryOf(args[i])
			break
		end
	end
	if #libs == 0 then
		for i = 1,n do
			if getmetatable(args[i]) == meta.Schematic then
				local seen = {}
				for _,inst in ipairs(args[i]:instances()) do
					local l = libraryOf(inst)
					if l and not seen[l] then
						seen[l] = true
						libs[#libs + 1] = l
					end
				end
				break
			end
		end
	end
	for _,l in ipairs(libs) do
		local ev = l:code().events
		local f = type(ev) == "table" and ev[name]
		if type(f) == "function" then
			local ok,msg = xpcall(f,debug.traceback,...)
			if not ok then
				report("error","Library "..l.name.." ("..name.."): "..tostring(msg))
			end
		end
	end
end)

-- Load the plugins of the configuration. Returns the array of "name: message" of the ones that failed
function loadPlugins()
	local failed = plugins.loadAll(config.plugins,resolvePath)
	for _,f in pairs(failed) do
		report("error","Plugin "..f)
	end
	return failed
end

-- The lua-gl canvas parameters from the configuration
function canvasParameters()
	local g,c = config.grid,config.canvas
	return {
		width = c.width,
		height = c.height,
		grid_x = g.x,
		grid_y = g.y,
		snapGrid = g.snap,
		gridVisibility = g.visible,
		backgroundColor = config.colors.background,
		logger = log.fileLogger(),
	}
end

-- Apply the configuration colors and text style to a lua-gl canvas. lua-gl resets them when the canvas is erased,
-- so this is done again after every erase
-- colors: a colors table to use in place of config.colors
function applyColors(cnvobj,colors)
	local col = colors or config.colors
	local function set(itemType,changes)
		local attr = {}
		for k,v in pairs(cnvobj.getDefVisualAttr(itemType)) do
			attr[k] = v
		end
		for k,v in pairs(changes) do
			attr[k] = v
		end
		local ok,msg = cnvobj.setDefVisualAttr(attr,itemType)
		if not ok then
			report("warning","Display attribute "..itemType..": "..tostring(msg))
		end
	end
	set(1,{color = col.component})
	set(3,{color = col.componentFill})
	set(4,{color = col.wire})
	set(5,{color = col.wire})
	set(6,{color = col.text,typeface = config.text.typeface,size = config.text.size,align = cnvobj.GRAPHICS.BASE_LEFT})
	cnvobj.viewOptions.backgroundColor = col.background
	cnvobj.viewOptions.gridColor = col.grid
	local j = config.junction or {}
	local size = tonumber(j.size) or 3
	cnvobj.viewOptions.junction = {dx = size,dy = size,shape = j.shape == "RECT" and "RECT" or "ELLIPSE"}
	cnvobj.viewOptions.showPorts = (config.ports or {}).visible and true or false
	if col.port and cnvobj.viewOptions.portMarker then
		-- a new table: lua-gl keeps the drawing settings per marker table
		local pm = {}
		for k,v in pairs(cnvobj.viewOptions.portMarker) do
			pm[k] = v
		end
		pm.color = col.port
		cnvobj.viewOptions.portMarker = pm
	end
end

-- Run fn(...) with the canvas in the print colors: the Light scheme (settings.lightColors), or the screen colors
-- when config.print.colors is "screen". The screen colors come back after. Returns what fn returns; an error in fn
-- is raised again after the colors are back
function withPrintColors(cnvobj,fn,...)
	if (config.print or {}).colors == "screen" then
		return fn(...)
	end
	local light = {}
	for k,v in pairs(settings.lightColors) do
		light[k] = v
	end
	applyColors(cnvobj,light)
	local res = table.pack(pcall(fn,...))
	applyColors(cnvobj)
	if not res[1] then
		error(res[2],0)
	end
	return table.unpack(res,2,res.n)
end

-- Hooks of the canvas that stay through resets (lua-gl removes all hooks when the canvas is erased)
local canvasHooks = {}

-- Add a hook to the canvas (lua-gl addHook) that is added again after every reset. Returns its record
function addCanvasHook(key,fn,info)
	local h = {key = key,fn = fn,info = info}
	canvasHooks[#canvasHooks + 1] = h
	if canvas then
		h.id = canvas:addHook(key,fn,info)
	end
	return h
end

-- Remove a hook added with addCanvasHook (h is what it returned)
function removeCanvasHook(h)
	for i = #canvasHooks,1,-1 do
		if canvasHooks[i] == h then
			table.remove(canvasHooks,i)
		end
	end
	if canvas and h.id then
		canvas:removeHook(h.id)
	end
end

-- Erase the canvas and set it up again: colors, the canvas hooks. Sends canvasReset(cnvobj)
function resetCanvas(cnvobj)
	cnvobj:erase()
	applyColors(cnvobj)
	for _,h in ipairs(canvasHooks) do
		h.id = cnvobj:addHook(h.key,h.fn,h.info)
	end
	events.emit("canvasReset",cnvobj)
end

-- Make the canvas when the application has not given one (headless use: the lua-gl backend in use must not need a
-- parent window). Returns the canvas
function newCanvas(para)
	local LGL = require("lua-gl")
	local p = canvasParameters()
	for k,v in pairs(para or {}) do
		p[k] = v
	end
	local cnvobj,msg = LGL.new(p)
	if not cnvobj then
		return nil,msg
	end
	applyColors(cnvobj)
	setCanvas(cnvobj)
	return cnvobj
end

-- Use cnvobj as the canvas (the GUI makes it): the canvas hooks are added to it
function setCanvas(cnvobj)
	canvas = cnvobj
	for _,h in ipairs(canvasHooks) do
		h.id = cnvobj:addHook(h.key,h.fn,h.info)
	end
end

-- The library being worked on (opened with openLibrary), or nil
function library()
	return currentLibrary
end

function schematic()
	return currentSchematic
end

local function closeSchematic()
	if currentSchematic then
		currentSchematic:close()
		events.emit("schematicClosed",currentSchematic)
		currentSchematic = nil
	end
end

local function setCurrent(lib)
	closeSchematic()
	if currentLibrary then
		local old = currentLibrary
		currentLibrary = nil
		events.emit("libraryClosed",old)
	end
	currentLibrary = lib
	events.emit("libraryOpened",lib)
	return lib
end

-- Make a new library in folder (with its data file) and work on it. Returns it or nil,msg
function newLibrary(folder,name)
	local lib,msg = libraryM.create(folder,name)
	if not lib then
		return nil,msg
	end
	return setCurrent(lib)
end

-- Work on the library in folder (the one before is closed). Returns it or nil,msg
function openLibrary(folder)
	local lib,msg = libraryM.open(folder)
	if not lib then
		return nil,msg
	end
	return setCurrent(lib)
end

-- Open a schematic representation on the canvas (the current schematic is closed without saving: check dirty first).
-- rep may also be a component (its "schematic" or default representation), or the name of a component of the
-- library being worked on. The schematic is in its component's library: its parts are found through that library's
-- list. Returns the schematic or nil,msg
function openSchematic(rep,opts)
	if not currentLibrary then
		return nil,"No library is open"
	end
	if type(rep) == "string" then
		local c,msg = currentLibrary:component(rep)
		if not c then
			return nil,msg
		end
		rep = c
	end
	if getmetatable(rep) == meta.Component then
		local r = rep:representation("schematic") or rep:defaultRepresentation()
		if not r then
			return nil,"Component "..rep.name.." has no schematic"
		end
		rep = r
	end
	if not canvas then
		local ok,msg = newCanvas()
		if not ok then
			return nil,msg
		end
	end
	closeSchematic()
	local sch,msg
	if rep:kind() == "drawing" then
		sch,msg = schematicM.openDrawing(rep,canvas,rep.component.library or currentLibrary)
	else
		sch,msg = schematicM.open(rep,canvas,rep.component.library or currentLibrary)
	end
	if not sch then
		return nil,msg
	end
	for _,w in pairs(sch.warnings) do
		report("warning",w)
	end
	currentSchematic = sch
	sch.path = type(opts) == "table" and opts.path or nil
	if sch.path then
		-- the texts of the values of this copy of the block
		sch:updateTexts()
	end
	if sch.kind ~= "drawing" then
		sch:applyNetStyles()
	end
	canvas:refresh()
	events.emit("schematicOpened",sch)
	return sch
end

-- The representation that is this file: of the library being worked on, then of the libraries of its list; or nil
function representationOf(file)
	if not currentLibrary or not file then return nil end
	local f = files.norm(file):lower()
	for _,lib in ipairs(currentLibrary:libraries()) do
		for _,c in ipairs(lib:components()) do
			for _,r in ipairs(c:representations()) do
				if r.file and files.norm(r.file):lower() == f then return r end
			end
		end
	end
	return nil
end

function parentOf(path)
	if type(path) ~= "table" or type(path.ids) ~= "table" or #path.ids == 0 then
		return nil,"Not inside a block (descend into one first)"
	end
	local rep = representationOf(path.top)
	if not rep then
		return nil,"The top schematic is not in the library: "..tostring(path.top)
	end
	-- down from the top along the path, but for its last instance
	local ids,refs = {},{}
	for k = 1,#path.ids - 1 do
		local s,msg = readSchematic(rep)
		if not s then return nil,msg end
		local inst = s:instance(path.ids[k])
		if not inst then return nil,"The instance "..tostring(path.ids[k]).." of the path is not there any more" end
		ids[k],refs[k] = inst.id,inst.ref or inst.id
		rep = inst:descend()
		if not rep then return nil,(inst.ref or inst.id).." is not a block any more" end
	end
	return rep,#ids > 0 and {top = path.top,ids = ids,refs = refs} or nil,path.ids[#path.ids]
end

-- The open schematic may be left: true, or nil and "Cancelled" (leaveAsker says to stay)
local function mayLeave()
	local sch = currentSchematic
	if sch and sch.dirty and leaveAsker and not leaveAsker(sch) then
		return nil,"Cancelled"
	end
	return true
end

function descend(inst)
	if not inst or not inst.schematic then return nil,"Not an instance" end
	local r,msg = inst:descend()
	if not r then return nil,msg or ((inst.ref or inst.id).." is not a block") end
	if r:kind() ~= "schematic" then return nil,(inst.ref or inst.id).." is not a block" end
	local path = inst.schematic:instancePath(inst)
	local ok,why = mayLeave()
	if not ok then return nil,why end
	return openSchematic(r,{path = path})
end

-- Go up from a block: the schematic it was reached from
function ascend()
	local sch = currentSchematic
	if not sch then return nil,"No schematic is open" end
	local rep,parentPath,id = parentOf(sch.path)
	if not rep then return nil,parentPath end
	local ok,why = mayLeave()
	if not ok then return nil,why end
	local s,msg = openSchematic(rep,parentPath and {path = parentPath} or nil)
	if not s then return nil,msg end
	return s,s:instance(id)
end

-- Read a schematic representation that is not the open document (for the netlister): it is opened on a canvas of
-- its own that is never shown, and stays usable until the next readSchematic. The open document is returned when it
-- is that representation. Returns the schematic or nil,msg
local readCanvas
-- A schematic read from its representation without opening it (the open one when it is that file): for
-- netlists and checks of other sheets. Returns the schematic or nil,msg
function readSchematic(rep)
	if currentSchematic and currentSchematic.representation and currentSchematic.representation.file == rep.file then
		return currentSchematic
	end
	if not readCanvas then
		local p = canvasParameters()
		local GUIFW = require("lua-gl.guifw")
		if rawget(_G,"wx") and GUIFW ~= package.loaded["lua-gl.guifw_headless"] then
			if not canvas then
				return nil,"No canvas to read the schematic on"
			end
			local panel = _G.wx.wxPanel(canvas.cnv,_G.wx.wxID_ANY)
			panel:Hide()
			p.parent = panel
		end
		local msg
		readCanvas,msg = require("lua-gl").new(p)
		if not readCanvas then
			return nil,msg
		end
	end
	return schematicM.open(rep,readCanvas,rep.component.library or currentLibrary,true)
end

-- Close the open schematic or drawing without saving (check dirty first)
function closeDocument()
	closeSchematic()
	if canvas then
		resetCanvas(canvas)
		canvas:refresh()
	end
end

-- Stop working on the library (for tests and the GUI)
function closeLibrary()
	closeSchematic()
	if currentLibrary then
		-- gone before the listeners hear it: rigeda.library() is nil for them (the event gives the library)
		local lib = currentLibrary
		currentLibrary = nil
		events.emit("libraryClosed",lib)
	end
	if canvas then
		resetCanvas(canvas)
		canvas:refresh()
	end
end

-- Forget the plugins, listeners, GUI records and the library being worked on (for tests)
function reset()
	canvasHooks = {}
	closeLibrary()
	plugins.reset()
	events.clear()
	events.setReporter(report)
	log.watchJobs()
	gui.reset()
end

return M
