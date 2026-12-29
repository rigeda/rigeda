-- pluginreadme.lua: writes the API section of each plugin's README.md from the source, the same text help() shows in
-- the Lua terminal (rigeda.help: each function's comment). Loads rigeda headless with its configuration's plugins,
-- and switchcap when it is beside rigeda.
-- > cd <rigeda>/src
-- > lua ../tools/pluginreadme.lua            writes the READMEs whose API section changed
-- > lua ../tools/pluginreadme.lua check      only tells which are out of date (exit code 1 if any): the tests run it
-- The section is everything from the line "<!-- API -->" to the end of the README (added at the end when missing):
-- write by hand above it, never in it.
-- A comment's lines make one paragraph, but for a list in it: a line starting with "* " (after any spaces) is a
-- point under the function (the lines after it go on with it), "* key: text" shows the key as code. So the keys of
-- an opts table are written one per point:
--   -- Do something. opts:
--   --   * plot: the plot, "tran" or "ac"
--   --   * color: {r, g, b}
-- As a module (the tests): local PR = dofile("../tools/pluginreadme.lua") with ... = "module"; PR.run(R, check)

local MARK = "<!-- API -->"

local M = {}

local function trim(s) return (s:gsub("^%s+",""):gsub("%s+$","")) end

-- An entry's signature and description. A comment in the header style ("name(a[, b])   what it does", or several
-- signatures "a(), b(x)   what they do") gives its signature (it shows the optional arguments) and the rest is the
-- description
local function shown(e,prefix)
	local doc = trim(e.doc or "")
	local sig = prefix..e.short.."("..(e.params or "")..")"
	local parts,pos = {},1
	while true do
		local a,b = doc:find("^[%w_%.:]+%b()",pos)
		if not a then break end
		parts[#parts + 1] = doc:sub(a,b)
		pos = b + 1
		local c,d = doc:find("^,%s*",pos)
		if not c then break end
		pos = d + 1
	end
	for _,part in ipairs(parts) do
		local name = part:match("([%w_]+)%(")
		if name == e.short then
			sig = prefix..part:match("([%w_]+%b())$")
			doc = trim(doc:sub(pos))
			break
		end
	end
	-- one paragraph: the comment's lines joined; the lines from "* " on: the points under it
	local lines,points = {},{}
	for l in (doc.."\n"):gmatch("(.-)\n") do
		l = trim(l)
		local point = l:match("^%* (.*)$")
		if point then
			points[#points + 1] = point
		elseif l ~= "" then
			if #points > 0 then
				points[#points] = points[#points].." "..l
			else
				lines[#lines + 1] = l
			end
		end
	end
	for k,p in ipairs(points) do
		local key,rest = p:match("^([%w_]+): (.*)$")
		if key then points[k] = "`"..key.."`: "..rest end
	end
	return sig,table.concat(lines," "),points
end

-- The API section of a plugin's README: its functions, then each table of functions it gives
local function section(name,groups)
	local t = {MARK,"","## API","",
		"Made from the comments in the source (the same text `help(\""..name.."\")` shows in the Lua terminal) by "..
		"rigeda's `tools/pluginreadme.lua`.",""}
	local var = name
	t[#t + 1] = "```lua"
	t[#t + 1] = "local "..var.." = rigeda.plugins.get(\""..name.."\")"
	t[#t + 1] = "```"
	for _,g in ipairs(groups) do
		local list = {}
		local key = g.name:sub(#name + 2)		-- "" for the plugin, Plot, Plot.Object ...
		local prefix
		if key == "" then
			prefix = var.."."
		else
			if g.name:match("%.%u[%w_]*%.%u[%w_]*$") then
				-- a table of methods: obj:method()
				prefix = key:match("^([%w_]+)"):lower()..":"
				t[#t + 1] = ""
				t[#t + 1] = "### The methods of "..var.."."..key
				t[#t + 1] = ""
				t[#t + 1] = "The objects it makes (`"..var.."."..key:match("^([%w_]+)")..".new()`) have these methods."
			else
				prefix = var.."."..key.."."
				t[#t + 1] = ""
				t[#t + 1] = "### "..var.."."..key
			end
		end
		for _,e in ipairs(g.entries) do
			if not (key == "" and (e.short == "init" or e.short == "unload")) then
				local sig,desc,points = shown(e,prefix)
				list[#list + 1] = {sig = sig,desc = desc,points = points}
			end
		end
		-- several functions documented by one header line show once
		t[#t + 1] = ""
		local seen = {}
		for _,x in ipairs(list) do
			local k = x.sig.."\0"..x.desc.."\0"..table.concat(x.points,"\0")
			if not seen[k] then
				seen[k] = true
				t[#t + 1] = "* `"..x.sig.."`"..(x.desc ~= "" and (": "..x.desc) or "")
				for _,p in ipairs(x.points) do t[#t + 1] = "  * "..p end
			end
		end
	end
	return table.concat(t,"\n").."\n"
end

-- The READMEs: {name =, file =, text = <the README as it should be>, old = <as it is>}
function M.readmes(R)
	local cat = R.help.catalog()
	local byPlugin = {}
	for _,g in ipairs(cat.groups) do
		if g.kind == "plugin" then
			local p = g.name:match("^([%w_]+)")
			byPlugin[p] = byPlugin[p] or {}
			table.insert(byPlugin[p],g)
		end
	end
	local out = {}
	local names = {}
	for n in pairs(byPlugin) do names[#names + 1] = n end
	table.sort(names)
	for _,n in ipairs(names) do
		-- rigeda's plugins/<name>, or switchcap's rigeda/ beside rigeda
		local file
		for _,try in ipairs{"../plugins/"..n.."/README.md","../../"..n.."/rigeda/README.md"} do
			if R.files.isFile(try) then file = try break end
		end
		if file then
			local f = assert(io.open(file,"rb"))
			local old = f:read("a")
			f:close()
			local crlf = old:find("\r\n",1,true) ~= nil
			local body = old:gsub("\r\n","\n")
			local at = body:find(MARK,1,true)
			local head = at and body:sub(1,at - 1) or (body:gsub("\n*$","").."\n\n")
			local text = head..section(n,byPlugin[n])
			if crlf then text = text:gsub("\n","\r\n") end
			out[#out + 1] = {name = n,file = file,text = text,old = old}
		end
	end
	return out
end

-- Write (or, check = true, only list) the READMEs that are out of date. Returns the names of those
function M.run(R,check)
	local stale = {}
	for _,r in ipairs(M.readmes(R)) do
		if r.text ~= r.old then
			stale[#stale + 1] = r.name
			if not check then
				local f = assert(io.open(r.file,"wb"))
				f:write(r.text)
				f:close()
			end
		end
	end
	return stale
end

if ... == "module" then return M end

-- As a program, from rigeda/src
local check = arg and arg[1] == "check"
package.path = "./?.lua;./?/init.lua;"..package.path
require("submodsearcher")
package.loaded["lua-gl.guifw"] = require("lua-gl.guifw_headless")
local R = require("rigeda")
R.trustAsker = function() return true end
assert(R.loadConfig("../config.lua",false))	-- read only
for _,f in ipairs(R.loadPlugins() or {}) do
	io.stderr:write("plugin not loaded: ",tostring(f.name or f[1]),": ",tostring(f.msg or f[2]),"\n")
end
local SC = R.files.abs("../../switchcap/rigeda/plugin")
if R.files.isFile(SC.."/init.lua") then
	local P = assert(loadfile(SC.."/init.lua"))("switchcap",SC)
	P.init(R,{})
	R.plugins.loaded.switchcap = P
end
local stale = M.run(R,check)
if check then
	if #stale > 0 then
		print("Out of date (run lua ../tools/pluginreadme.lua from src): "..table.concat(stale,", "))
		os.exit(1)
	end
	print("The plugins' READMEs are up to date")
else
	print(#stale == 0 and "Nothing to change" or ("Written: "..table.concat(stale,", ")))
end
