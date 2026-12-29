-- Reading and writing Lua data files (configuration, component and schematic files).
-- A data file is a Lua chunk that returns a table. It runs with no globals: it can hold only data. Code (the
-- configuration, a library's library.lua) is loaded with globals = true.
-- A table file (a library's library.data.lua) is a table constructor and nothing else, no return: checkTable makes
-- sure it holds no code, so rigeda can read and rewrite it safely (loadTable, saveTable).
-- Writing is deterministic (keys sorted) so the files diff well under version control.

local loadfile = loadfile
local luaload = load		-- the module has its own load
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

------------------------------------------------------------------------------------------------------------------------
-- Table files: a table constructor of literals only

local KEYWORDS = {["and"]=1,["break"]=1,["do"]=1,["else"]=1,["elseif"]=1,["end"]=1,["false"]=1,["for"]=1,
	["function"]=1,["goto"]=1,["if"]=1,["in"]=1,["local"]=1,["nil"]=1,["not"]=1,["or"]=1,["repeat"]=1,
	["return"]=1,["then"]=1,["true"]=1,["until"]=1,["while"]=1}

-- Whether text is one table constructor made of literals: braces, keys (names before =, or [literal]), =, , and ;,
-- strings, numbers (with a leading -), true, false and nil. Comments are allowed. true, or nil and the reason with
-- its line
function checkTable(text)
	local i,n,line = 1,#text,1
	local toks = {}		-- {kind, value, line}
	local function longBracket(at)		-- [[ ]] or [==[ ]==] starting at at: its end, or nil
		local eq = text:match("^%[(=*)%[",at)
		if not eq then return nil end
		local close = "]"..eq.."]"
		local e = text:find(close,at,true)
		if not e then return false end
		return e + #close - 1
	end
	while i <= n do
		local c = text:sub(i,i)
		if c == "\n" then
			line = line + 1
			i = i + 1
		elseif c:match("%s") then
			i = i + 1
		elseif text:sub(i,i+1) == "--" then
			local e = longBracket(i + 2)
			if e == false then return nil,"line "..line..": unfinished comment" end
			if e then
				local _,k = text:sub(i,e):gsub("\n","")
				line = line + k
				i = e + 1
			else
				local nl = text:find("\n",i,true)
				i = nl or n + 1
			end
		elseif c == '"' or c == "'" then
			local j = i + 1
			while true do
				local d = text:sub(j,j)
				if d == "" or d == "\n" then return nil,"line "..line..": unfinished string" end
				if d == "\\" then j = j + 2
				elseif d == c then break
				else j = j + 1 end
			end
			toks[#toks + 1] = {"lit",nil,line}
			i = j + 1
		elseif c == "[" and text:match("^%[=*%[",i) then
			local e = longBracket(i)
			if not e then return nil,"line "..line..": unfinished string" end
			local _,k = text:sub(i,e):gsub("\n","")
			toks[#toks + 1] = {"lit",nil,line}
			line = line + k
			i = e + 1
		elseif c:match("%d") or (c == "." and text:sub(i+1,i+1):match("%d")) then
			local num = text:match("^0[xX][%x%.]+[pP]?[%+%-]?%x*",i) or text:match("^%d*%.?%d*[eE][%+%-]?%d+",i) or
				text:match("^%d*%.?%d*",i)
			toks[#toks + 1] = {"lit",nil,line}
			i = i + #num
		elseif c:match("[%a_]") then
			local name = text:match("^[%a_][%w_]*",i)
			if name == "true" or name == "false" or name == "nil" then
				toks[#toks + 1] = {"lit",nil,line}
			elseif KEYWORDS[name] then
				return nil,"line "..line..": "..name.." is code, not data"
			else
				toks[#toks + 1] = {"name",name,line}
			end
			i = i + #name
		elseif c:match("[{}%[%]=,;%-]") then
			if c == "=" and text:sub(i+1,i+1) == "=" then return nil,"line "..line..": == is code, not data" end
			toks[#toks + 1] = {c,nil,line}
			i = i + 1
		else
			return nil,"line "..line..": "..c.." is code, not data"
		end
	end
	-- The order: one table constructor; a name only as a key (before =); - only before a number
	if #toks == 0 or toks[1][1] ~= "{" then return nil,"it is not a table: it must start with {" end
	local depth = 0
	for k,t in ipairs(toks) do
		local nxt = toks[k + 1]
		if t[1] == "{" then depth = depth + 1
		elseif t[1] == "}" then
			depth = depth - 1
			if depth == 0 and nxt then return nil,"line "..nxt[3]..": something after the table" end
		elseif t[1] == "name" then
			if not (nxt and nxt[1] == "=") then return nil,"line "..t[3]..": "..t[2].." is code, not data" end
		elseif t[1] == "-" then
			if not (nxt and nxt[1] == "lit") then return nil,"line "..t[3]..": - is code, not data" end
		elseif t[1] == "[" then
			local close = toks[k + 2]
			if not (nxt and nxt[1] == "lit" and close and close[1] == "]") then
				return nil,"line "..t[3]..": a [key] must be a string or a number"
			end
		end
		if depth < 0 then return nil,"line "..t[3]..": } without {" end
	end
	if depth ~= 0 then return nil,"the table is not closed" end
	return true
end

-- Read a table file: the table, or nil,msg (also when it is not just data)
function loadTable(file)
	local text = files.readFile(file)
	if not text then
		return nil,"File not found: "..file
	end
	local ok,msg = checkTable(text)
	if not ok then
		return nil,file..": "..msg
	end
	local chunk
	chunk,msg = luaload("return "..text,"="..file,"t",{})
	if not chunk then
		return nil,msg
	end
	local res
	ok,res = pcall(chunk)
	if not ok then
		return nil,res
	end
	return res
end

-- Write a table file: a comment line, then the table (no return). Returns true or nil,msg
function saveTable(file,t,comment)
	local ok,s = pcall(serialize,t)
	if not ok then
		return nil,s
	end
	return files.writeFile(file,(comment and ("-- "..comment.."\n") or "")..s.."\n")
end

return M
