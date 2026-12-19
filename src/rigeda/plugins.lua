-- Plugin loading.
-- A plugin is a folder with an init.lua (or a single .lua file). The chunk is called with (name, folder) and returns
-- the plugin table:
--   _VERSION, _DESCRIPTION   strings shown to the user
--   requires = {names}       plugins that must be loaded (and initialized) before this one
--   init(rigeda, settings)   called once all of its requires are initialized. settings is the entry's settings table
-- Any other keys are the plugin's own API; other plugins and the Lua terminal reach it with rigeda.plugins.get(name).
-- A plugin that fails (or whose requires fail) is reported and skipped; the others still load.
-- A configuration entry is {name=, path=, settings=, enabled=}; enabled = false keeps it in the list without loading it.
-- loadOne loads a plugin later (the plugin manager's "Load now"); describe lists the entries for the plugin manager.
-- unload takes a plugin away: its optional unload(rigeda) first (for what only it knows: sockets, windows), then its
-- event subscriptions and the menu items, tools and side pages it added. reload reads its file again and initializes
-- it with its entry's settings (so changed settings and code apply without a restart); the plugins that require it
-- are reloaded after it.

local loadfile = loadfile
local xpcall = xpcall
local type = type
local tostring = tostring
local ipairs = ipairs
local pairs = pairs
local debug = debug
local require = require
local setmetatable = setmetatable
local _G = _G

local files = require("rigeda.files")
local gui = require("rigeda.gui")
local table = table

local function titleOf(p,name)
	if type(p) == "table" then
		if type(p.menuTitle) == "string" then return p.menuTitle end
		local t = type(p._DESCRIPTION) == "string" and p._DESCRIPTION:match("^([^:]+):")
		if t then return t end
	end
	return name
end

-- Run a plugin's init with what it adds to the GUI marked as its own
local function runInit(p,name,rigeda,settings)
	gui.owner,gui.ownerTitle = name,titleOf(p,name)
	local ok,err = xpcall(p.init,debug.traceback,rigeda,settings)
	gui.owner,gui.ownerTitle = nil,nil
	if not ok then
		rigeda.events.unsubscribeOwner(name)
		gui.removeOwner(name)
		require("rigeda.annotators").removeOwner(name)
	end
	return ok,err
end

local M = {}
package.loaded[...] = M
_ENV = M

loaded = {}		-- name -> plugin table, for the plugins that initialized
errors = {}		-- name -> message, for the plugins that failed
order = {}		-- names in the order they were initialized
entries = {}	-- name -> the configuration entry

local function entryName(entry)
	return entry.name or files.name(entry.path):gsub("%.lua$","")
end

-- Load the chunk of a plugin and return its table, or nil,msg
local function loadChunk(name,path)
	local file = path
	local folder = files.dir(path)
	if files.isDir(path) then
		folder = path
		file = files.join(path,"init.lua")
	end
	if not files.isFile(file) then
		return nil,"No plugin file at "..file
	end
	local chunk,msg = loadfile(file,"t",setmetatable({},{__index = _G}))
	if not chunk then
		return nil,msg
	end
	local ok,res = xpcall(chunk,debug.traceback,name,folder)
	if not ok then
		return nil,res
	end
	if type(res) ~= "table" then
		return nil,"The plugin file does not return a table"
	end
	res._NAME = name
	res._FOLDER = folder
	return res
end

-- Load the plugins of the list (the configuration's plugins). Paths are relative to baseDir (or baseDir is a function
-- giving the absolute path of a path). Sends pluginLoading(name) before each plugin's init (the splash screen
-- shows it). Returns the array of
-- "name: message" strings of the plugins that failed.
function loadAll(list,baseDir)
	local rigeda = require("rigeda")
	local tabs = {}
	local names = {}
	for _,entry in ipairs(list or {}) do
		local name = entryName(entry)
		if entries[name] or tabs[name] then
			errors[name] = "Listed twice in the configuration"
		elseif entry.enabled == false then
			entries[name] = entry
		else
			entries[name] = entry
			names[#names + 1] = name
			local p,msg = loadChunk(name,type(baseDir) == "function" and baseDir(entry.path) or files.abs(entry.path,baseDir))
			if p then
				tabs[name] = p
			else
				errors[name] = tostring(msg)
			end
		end
	end
	-- Initialize in the list order, each after its requires
	local state = {}	-- name -> "busy" | "done"
	local function initialize(name)
		if state[name] == "done" then
			return loaded[name] ~= nil
		end
		if state[name] == "busy" then
			errors[name] = "Its requires make a cycle"
			return false
		end
		state[name] = "busy"
		local p = tabs[name]
		if not p then
			state[name] = "done"
			return false
		end
		for _,req in ipairs(p.requires or {}) do
			if not entries[req] then
				errors[name] = "Requires "..req..", which is not in the configuration"
			elseif not initialize(req) then
				errors[name] = errors[name] or ("Requires "..req..", which failed: "..tostring(errors[req]))
			end
			if errors[name] then
				state[name] = "done"
				return false
			end
		end
		rigeda.events.emit("pluginLoading",name)
		if type(p.init) == "function" then
			local ok,msg = runInit(p,name,rigeda,entries[name].settings or {})
			if not ok then
				errors[name] = "init failed: "..tostring(msg)
				state[name] = "done"
				return false
			end
		end
		loaded[name] = p
		order[#order + 1] = name
		state[name] = "done"
		return true
	end
	local failed = {}
	for _,name in ipairs(names) do
		initialize(name)
	end
	for _,name in ipairs(names) do
		if errors[name] then
			failed[#failed + 1] = name..": "..errors[name]
		end
	end
	for name,msg in pairs(errors) do
		if not tabs[name] and not entries[name] then
			failed[#failed + 1] = name..": "..msg
		end
	end
	return failed
end

-- Load and initialize one plugin now (after startup): its requires must be loaded already. Returns the plugin or
-- nil,msg
function loadOne(entry,baseDir)
	local rigeda = require("rigeda")
	local name = entryName(entry)
	if loaded[name] then
		return loaded[name]
	end
	entries[name] = entry
	errors[name] = nil
	local p,msg = loadChunk(name,type(baseDir) == "function" and baseDir(entry.path) or files.abs(entry.path,baseDir))
	if not p then
		errors[name] = tostring(msg)
		return nil,errors[name]
	end
	for _,req in ipairs(p.requires or {}) do
		if not loaded[req] then
			errors[name] = "Requires "..req..", which is not loaded"
			return nil,errors[name]
		end
	end
	if type(p.init) == "function" then
		local ok,err = runInit(p,name,rigeda,entry.settings or {})
		if not ok then
			errors[name] = "init failed: "..tostring(err)
			return nil,errors[name]
		end
	end
	loaded[name] = p
	order[#order + 1] = name
	return p
end

-- Take a loaded plugin away. Returns true or nil,msg
function unload(name)
	local rigeda = require("rigeda")
	local p = loaded[name]
	if not p then
		return nil,tostring(name).." is not loaded"
	end
	if type(p.unload) == "function" then
		local ok,err = xpcall(p.unload,debug.traceback,rigeda)
		if not ok then
			rigeda.report("warning","Plugin "..name..": unload failed: "..tostring(err))
		end
	end
	rigeda.events.unsubscribeOwner(name)
	gui.removeOwner(name)
	require("rigeda.annotators").removeOwner(name)
	loaded[name] = nil
	for i = #order,1,-1 do
		if order[i] == name then table.remove(order,i) end
	end
	return true
end

-- The loaded plugins that require name, directly or through others, in load order
function dependents(name)
	local need = {[name] = true}
	local out = {}
	for _,n in ipairs(order) do
		local p = loaded[n]
		if n ~= name and p then
			for _,req in ipairs(p.requires or {}) do
				if need[req] then
					need[n] = true
					out[#out + 1] = n
					break
				end
			end
		end
	end
	return out
end

-- Load a plugin again from its file with its entry's settings (entry: its configuration entry, default the one it
-- was loaded with). The plugins that require it are reloaded after it. Returns the plugin or nil,msg
function reload(name,entry,baseDir)
	local rigeda = require("rigeda")
	entry = entry or entries[name]
	if not entry then
		return nil,"No plugin "..tostring(name)
	end
	local deps = dependents(name)
	for i = #deps,1,-1 do unload(deps[i]) end
	if loaded[name] then unload(name) end
	errors[name] = nil
	local p,msg = loadOne(entry,baseDir)
	if not p then
		return nil,msg
	end
	for _,d in ipairs(deps) do
		local ok,err = loadOne(entries[d],baseDir)
		if not ok then
			rigeda.report("warning","Plugin "..d.." (requires "..name.."): "..tostring(err))
		end
	end
	return p
end

-- The plugin table of a loaded plugin, or nil,msg
-- A plugin's title (its submenu): its menuTitle, else its _DESCRIPTION before a colon, else its name
function title(name)
	return titleOf(loaded[name],name)
end

function get(name)
	if loaded[name] then
		return loaded[name]
	end
	return nil,errors[name] or ("No plugin named "..tostring(name))
end

-- The entries of a plugin list (default: the configuration's) for display, in their order:
-- {name=, path=, enabled=, state=, version=, description=, requires=, error=, settings=, folder=}
-- state: "loaded", "failed", "disabled" or "not loaded" (added or enabled since the start)
function describe(list)
	list = list or require("rigeda").config.plugins or {}
	local out = {}
	for _,entry in ipairs(list) do
		local name = entryName(entry)
		local p = loaded[name]
		local state
		if p then
			state = "loaded"
		elseif errors[name] then
			state = "failed"
		elseif entry.enabled == false then
			state = "disabled"
		else
			state = "not loaded"
		end
		out[#out + 1] = {
			name = name,
			path = entry.path,
			enabled = entry.enabled ~= false,
			state = state,
			version = p and tostring(p._VERSION or "") or "",
			description = p and tostring(p._DESCRIPTION or "") or "",
			requires = p and p.requires or {},
			error = errors[name],
			settings = entry.settings,
			folder = p and p._FOLDER,
		}
	end
	return out
end

-- Forget every plugin (for tests)
function reset()
	loaded,errors,order,entries = {},{},{},{}
end

return M
