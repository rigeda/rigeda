-- Reading and writing Lua data files (configuration, project, component and schematic files).
-- A data file is a Lua chunk that returns a table. It runs with no globals: it can hold only data. Code (the
-- configuration, a library's library.lua) is loaded with globals = true.
-- Writing is deterministic (keys sorted) so the files diff well under version control.

local loadfile = loadfile
local setmetatable = setmetatable
local pcall = pcall
local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local string = string
local table = table
local math = math
local _G = _G
local error = error

local files = require("rigeda.files")

local M = {}
package.loaded[...] = M
_ENV = M

-- Run a data file and return the table it returns, or nil,msg. globals: true, the file reads the globals (it is
-- code); a table, the file reads that table's keys (an environment: a library's for its components); else none.
-- The arguments after globals are given to the chunk (its ...)
function load(file,globals,...)
	if not files.isFile(file) then
		return nil,"File not found: "..file
	end
	local env
	if type(globals) == "table" then
		env = setmetatable({},{__index = globals})
	else
		env = globals and setmetatable({},{__index = _G}) or {}
	end
	local chunk,msg = loadfile(file,"t",env)
	if not chunk then
		return nil,msg
	end
	local ok,res = pcall(chunk,...)
	if not ok then
		return nil,res
	end
	if type(res) ~= "table" then
		return nil,file.." does not return a table"
	end
	return res
end

local function isIdent(k)
	return type(k) == "string" and k:match("^[%a_][%w_]*$") ~= nil and not ({
		["and"]=1,["break"]=1,["do"]=1,["else"]=1,["elseif"]=1,["end"]=1,["false"]=1,["for"]=1,["function"]=1,
		["goto"]=1,["if"]=1,["in"]=1,["local"]=1,["nil"]=1,["not"]=1,["or"]=1,["repeat"]=1,["return"]=1,["then"]=1,
		["true"]=1,["until"]=1,["while"]=1})[k]
end

local function value(v)
	if type(v) == "string" then
		return string.format("%q",v)
	elseif type(v) == "number" then
		if math.type(v) == "integer" then
			return tostring(v)
		end
		return string.format("%.17g",v)
	elseif type(v) == "boolean" then
		return tostring(v)
	end
	return nil
end

-- The Lua text of a value made of tables, strings, numbers and booleans. Errors on anything else and on cycles
function serialize(v,indent,seen)
	indent = indent or ""
	seen = seen or {}
	local s = value(v)
	if s then
		return s
	end
	if type(v) ~= "table" then
		error("Cannot write a value of type "..type(v))
	end
	if seen[v] then
		error("Cannot write a table that contains itself")
	end
	seen[v] = true
	local n = #v
	local keys = {}
	for k in pairs(v) do
		if not (math.type(k) == "integer" and k >= 1 and k <= n) then
			if type(k) ~= "string" and type(k) ~= "number" then
				error("Cannot write a key of type "..type(k))
			end
			keys[#keys + 1] = k
		end
	end
	table.sort(keys,function(a,b)
		if type(a) == type(b) then
			return a < b
		end
		return type(a) == "number"
	end)
	if n == 0 and #keys == 0 then
		seen[v] = nil
		return "{}"
	end
	local inner = indent.."\t"
	local out = {}
	-- Short arrays of plain values on one line
	local flat = #keys == 0 and n <= 8
	for i = 1,n do
		if type(v[i]) == "table" then
			flat = false
		end
	end
	if flat then
		for i = 1,n do
			out[i] = serialize(v[i],inner,seen)
		end
		seen[v] = nil
		return "{"..table.concat(out,", ").."}"
	end
	for i = 1,n do
		out[#out + 1] = inner..serialize(v[i],inner,seen)..","
	end
	for _,k in ipairs(keys) do
		local ks = isIdent(k) and k or "["..value(k).."]"
		out[#out + 1] = inner..ks.." = "..serialize(v[k],inner,seen)..","
	end
	seen[v] = nil
	return "{\n"..table.concat(out,"\n").."\n"..indent.."}"
end

-- Write a table as a data file. Returns true or nil,msg
function save(file,t,comment)
	local ok,s = pcall(serialize,t)
	if not ok then
		return nil,s
	end
	local text = (comment and ("-- "..comment.."\n") or "").."return "..s.."\n"
	local res,msg = files.mkdirs(files.dir(file))
	if not res then
		return nil,msg
	end
	return files.writeFile(file,text)
end

return M
