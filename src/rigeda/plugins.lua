-- Plugin loading.
-- A plugin is a folder with an init.lua (or a single .lua file). The chunk is called with (name, folder) and returns
-- the plugin table:
--   _VERSION, _DESCRIPTION   strings shown to the user
--   requires = {names}       plugins that must be loaded (and initialized) before this one
--   init(rigeda, settings)   called once all of its requires are initialized. settings is the entry's settings table
-- Any other keys are the plugin's own API; other plugins and the Lua terminal reach it with rigeda.plugins.get(name).
-- A plugin that fails (or whose requires fail) is reported and skipped; the others still load.

local loadfile = loadfile
local xpcall = xpcall
local type = type
local tostring = tostring
local ipairs = ipairs
local pairs = pairs
local table = table
local debug = debug
local require = require
local setmetatable = setmetatable
local _G = _G

local files = require("rigeda.files")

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

-- Load the plugins of the list (the configuration's plugins). Paths are relative to baseDir. Returns the array of
-- "name: message" strings of the plugins that failed.
function loadAll(list,baseDir)
	local rigeda = require("rigeda")
	local tabs = {}
	local names = {}
	for _,entry in ipairs(list or {}) do
		local name = entryName(entry)
		if entries[name] or tabs[name] then
			errors[name] = "Listed twice in the configuration"
		else
			entries[name] = entry
			names[#names + 1] = name
			local p,msg = loadChunk(name,files.abs(entry.path,baseDir))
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
		if type(p.init) == "function" then
			local ok,msg = xpcall(p.init,debug.traceback,rigeda,entries[name].settings or {})
			if not ok then
				errors[name] = "init failed: "..tostring(msg)
				rigeda.events.unsubscribeOwner(name)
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

-- The plugin table of a loaded plugin, or nil,msg
function get(name)
	if loaded[name] then
		return loaded[name]
	end
	return nil,errors[name] or ("No plugin named "..tostring(name))
end

-- For display: {name=, path=, version=, description=, error=}
function describe()
	local out = {}
	for name,entry in pairs(entries) do
		local p = loaded[name]
		out[#out + 1] = {
			name = name,
			path = entry.path,
			version = p and p._VERSION or "",
			description = p and p._DESCRIPTION or "",
			error = errors[name],
		}
	end
	table.sort(out,function(a,b) return a.name < b.name end)
	return out
end

-- Forget every plugin (for tests)
function reset()
	loaded,errors,order,entries = {},{},{},{}
end

return M
