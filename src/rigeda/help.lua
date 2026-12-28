-- Help for the API, from the source: a function's description is the comment above it (or at the end of its line),
-- read when asked, so it is always the code's own. The Lua terminal has help() and find().
--
--   help.text([x])            the help as text: x = a function, a name ("Schematic:place", "place", "rigeda.jobs.start"),
--                             a module, class or plugin (its table or its name: "jobs", "Schematic", "waves", "canvas"),
--                             an event ("projectOpened"), "events", or nothing (what there is)
--   help.find(text)           the functions whose name or description has the text (any case), as text
--   help.catalog()            {entries = {...}, byName = {}, byFunc = {}, groups = {...}}: the functions of rigeda, its
--                             modules and classes, the loaded plugins and the canvas (lua-gl). An entry: {name =,
--                             group =, params =, doc =, file =, line =, fn =}; a group: {name =, title =, kind =, file =,
--                             entries = {...}}
--   help.doc(fn)              {params =, doc =, file =, line =} of a Lua function, from its source
--   help.missing()            the entries without a description
--   help.events()             the events: {name =, args =, doc =} from the list in rigeda/events.lua

local require = require
local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local table = table
local io = io
local debug = debug
local getmetatable = getmetatable
local package = package
local pcall = pcall
local _G = _G

local M = {}
package.loaded[...] = M
_ENV = M

------------------------------------------------------------------------------------------------------------------------
-- Reading the source

local fileLines = {}		-- file -> its lines (read once)

local function linesOf(file)
	if fileLines[file] == nil then
		local f = io.open(file,"rb")
		if not f then
			fileLines[file] = false
		else
			local t = {}
			for l in (f:read("a"):gsub("\r","").."\n"):gmatch("(.-)\n") do t[#t + 1] = l end
			f:close()
			fileLines[file] = t
		end
	end
	return fileLines[file] or nil
end

-- Forget the files read (after the source changed)
function reload()
	fileLines = {}
end

local function trim(s)
	return (s:gsub("^%s+",""):gsub("%s+$",""))
end

-- The comment block above line n (or the comment at the end of line n)
local function commentAbove(lines,n)
	local out = {}
	local i = n - 1
	-- a --[[ ... ]] block ending just above
	if lines[i] and lines[i]:match("%]%]%s*$") and not lines[i]:match("^%s*%-%-[^%[]") then
		local j = i
		while j > 0 and not lines[j]:match("^%s*%-%-%[%[") do j = j - 1 end
		if j > 0 then
			for k = j,i do
				local l = lines[k]:gsub("^%s*%-%-%[%[",""):gsub("%]%]%s*$","")
				out[#out + 1] = l
			end
			i = j - 1
		end
	end
	local block = {}
	while i > 0 and lines[i]:match("^%s*%-%-") and not lines[i]:match("^%s*%-%-%-%-%-%-") do
		table.insert(block,1,(lines[i]:gsub("^%s*%-%-%s?","")))
		i = i - 1
	end
	for _,l in ipairs(out) do block[#block + 1] = l end
	if #block == 0 and lines[n] then
		local tail = lines[n]:match("%-%-%s*(.-)%s*$")
		if tail and not lines[n]:match("^%s*%-%-") then block[1] = tail end
	end
	-- leading and trailing empty lines go
	while block[1] and trim(block[1]) == "" do table.remove(block,1) end
	while block[#block] and trim(block[#block]) == "" do table.remove(block) end
	return table.concat(block,"\n")
end

-- The file and line of a Lua function, and its parameters and description from the source
function doc(fn)
	if type(fn) ~= "function" then return nil end
	local info = debug.getinfo(fn,"S")
	if not info or info.what ~= "Lua" or not info.source:match("^@") then return nil end
	local file,line = info.source:sub(2),info.linedefined
	local lines = linesOf(file)
	local params,colon = "",false
	local text = ""
	if lines and lines[line] then
		local name,p = lines[line]:match("function%s*([%w_%.:]*)%s*(%b())")
		if p then
			params = p:sub(2,-2)
			colon = name ~= nil and name:find(":",1,true) ~= nil
		end
		text = commentAbove(lines,line)
	end
	return {params = params,colon = colon,doc = text,file = file:gsub("\\","/"),line = line}
end

-- The top comment of a file (a module's description)
local function fileHeader(file)
	local lines = file and linesOf(file)
	if not lines then return "" end
	local out = {}
	for _,l in ipairs(lines) do
		if not l:match("^%-%-") then break end
		out[#out + 1] = (l:gsub("^%-%-%s?",""))
	end
	return table.concat(out,"\n")
end

-- The lines of a file's top comment that describe name(...): the line and the more indented ones under it
local function headerDoc(file,name)
	local lines = file and linesOf(file)
	if not lines then return "" end
	local pat = "[%s%.:]"..name:gsub("%p","%%%0").."%("
	for i,l in ipairs(lines) do
		if not l:match("^%-%-") then break end
		if l:match(pat) then
			local indent = #(l:match("^%-%-(%s*)"))
			local out = {trim(l:sub(3))}
			local j = i + 1
			while lines[j] and lines[j]:match("^%-%-") do
				local ind = #(lines[j]:match("^%-%-(%s*)"))
				local rest = lines[j]:sub(3 + ind)
				if ind <= indent or rest == "" then break end
				out[#out + 1] = "  "..rest
				j = j + 1
			end
			return table.concat(out,"\n")
		end
	end
	return ""
end

-- A path to show: from src/, plugins/ or the last folders
function shortPath(f)
	f = f:gsub("\\","/")
	local n
	repeat f,n = f:gsub("/[^/%.][^/]*/%.%./","/") until n == 0
	f = f:gsub("^%./","")
	local s = f:match("/src/(.+)$") or f:match("/(plugins/.+)$") or f:match("/(rigeda/plugin/.+)$")
	return s or f
end

------------------------------------------------------------------------------------------------------------------------
-- The catalog

-- A method: defined with :, or (method == true: the canvas) its first parameter is the object
local SELF = {cnvobj = true,self = true,cnv = true,_ = true}
local function isMethod(d,method)
	if d.colon then return true end
	return method == true and SELF[d.params:match("^%s*([%w_]+)") or ""] or false
end

-- The parameters shown: a method defined with . leaves out its first one
local function shownParams(d,method)
	local p = d.params
	if method and not d.colon then
		p = p:gsub("^%s*[%w_]+%s*,?%s*","")
	end
	return (p:gsub("%s*,%s*",", "))
end

local function firstLine(s)
	return (s:match("^[^\n]*") or "")
end

local function sourceOf(t)
	-- the file most of a table's functions come from
	local count,best = {},nil
	for _,v in pairs(t) do
		if type(v) == "function" then
			local info = debug.getinfo(v,"S")
			if info.what == "Lua" and info.source:match("^@") then
				local f = info.source:sub(2)
				count[f] = (count[f] or 0) + 1
				if not best or count[f] > count[best] then best = f end
			end
		end
	end
	return best
end

local WINDOW = {wxgui = true,splash = true}	-- the modules of the window: they need wx
local CLASSES = {"Project","Library","Component","Representation","Schematic","Instance","Port","Net"}

function catalog()
	local R = require("rigeda")
	local entries,byName,byFunc,groups = {},{},{},{}
	local function group(name,title,kind,t,sep,method,file)
		local g = {name = name,title = title,kind = kind,entries = {},file = file or (t and sourceOf(t)),table = t}
		groups[#groups + 1] = g
		if not t then return g end
		local keys = {}
		for k,v in pairs(t) do
			if type(k) == "string" and type(v) == "function" and not k:match("^_") then keys[#keys + 1] = k end
		end
		table.sort(keys)
		for _,k in ipairs(keys) do
			local fn = t[k]
			local d = doc(fn)
			if d then
				local m = isMethod(d,method)
				local full = name..((m and ":") or (sep == ":" and "." or sep))..k
				local text = d.doc
				if trim(text) == "" then
					text = headerDoc(d.file,k)
					if text == "" and g.file then text = headerDoc(g.file,k) end
				end
				local e = {name = full,short = k,group = g,params = shownParams(d,m),doc = text,
					file = shortPath(d.file),line = d.line,fn = fn}
				g.entries[#g.entries + 1] = e
				entries[#entries + 1] = e
				byName[full] = e
				byFunc[fn] = byFunc[fn] or e
			end
		end
		return g
	end
	group("rigeda","rigeda: the core API","core",R,".",false,sourceOf(R))
	-- the modules of src/rigeda not loaded yet (rigeda.libkit is loaded by the code of a library that uses it) are
	-- loaded here, so that they are listed; the window's (wxgui, splash) only when wx is there
	local here = R.files.dir((debug.getinfo(1,"S").source:gsub("^@","")))
	for _,f in ipairs(R.files.list(here,"file")) do
		local n = f:match("^([%w_]+)%.lua$")
		if n and package.loaded["rigeda."..n] == nil and (_G.wx or not WINDOW[n]) then
			if not pcall(require,"rigeda."..n) then package.loaded["rigeda."..n] = nil end
		end
	end
	-- the core's modules: rigeda.<name> and the other modules of src/rigeda
	local mods = {}
	for name,m in pairs(package.loaded) do
		if type(name) == "string" and name:match("^rigeda%.[%w_]+$") and type(m) == "table" and name ~= "rigeda.help" then
			mods[#mods + 1] = name
		end
	end
	mods[#mods + 1] = "rigeda.help"
	table.sort(mods)
	for _,name in ipairs(mods) do
		local short = name:sub(8)
		local m = package.loaded[name]
		local shown = R[short] == m and name or ("require(\""..name.."\")")
		local g = group(name,"module "..shown,"module",m,".",false)
		g.short = short
	end
	for _,c in ipairs(CLASSES) do
		if type(R[c]) == "table" then group(c,"class rigeda."..c..": its objects' methods","class",R[c],".","auto") end
	end
	-- the plugins loaded, and the tables of functions they give (waves.Plot ...)
	local names = {}
	for n in pairs(R.plugins.loaded or {}) do names[#names + 1] = n end
	table.sort(names)
	for _,n in ipairs(names) do
		local p = R.plugins.loaded[n]
		local g = group(n,"plugin "..n..": rigeda.plugins.get(\""..n.."\")","plugin",p,".","auto")
		g.plugin = true
		local subs = {}
		for k,v in pairs(p) do
			if type(k) == "string" and k:match("^%u") and type(v) == "table" and sourceOf(v) then subs[#subs + 1] = k end
		end
		table.sort(subs)
		for _,k in ipairs(subs) do
			local sub = p[k]
			group(n.."."..k,"plugin "..n..": rigeda.plugins.get(\""..n.."\")."..k,"plugin",sub,".","auto")
			-- and the tables of methods it gives (waves.Plot.Object: the plot object's methods)
			local objs = {}
			for k2,v in pairs(sub) do
				if type(k2) == "string" and k2:match("^%u") and type(v) == "table" and sourceOf(v) then
					objs[#objs + 1] = k2
				end
			end
			table.sort(objs)
			for _,k2 in ipairs(objs) do
				group(n.."."..k.."."..k2,"plugin "..n..": the methods of rigeda.plugins.get(\""..n.."\")."..k.."."..k2,
					"plugin",sub[k2],".","auto")
			end
		end
	end
	-- the canvas (lua-gl)
	local cnv = R.canvas
	local mt = cnv and getmetatable(cnv)
	if mt and type(mt.__index) == "table" then
		group("canvas","the canvas: rigeda.canvas (lua-gl), canvas:method(...)","canvas",mt.__index,":",true)
	end
	return {entries = entries,byName = byName,byFunc = byFunc,groups = groups}
end

function missing()
	local out = {}
	for _,e in ipairs(catalog().entries) do
		if trim(e.doc) == "" then out[#out + 1] = e end
	end
	return out
end

------------------------------------------------------------------------------------------------------------------------
-- Events

function events()
	local evm = require("rigeda.events")
	local file = sourceOf(evm)
	local lines = file and linesOf(file) or {}
	local out = {}
	for _,l in ipairs(lines) do
		if not l:match("^%-%-") then break end
		-- "--   name(args)   text" lines: an event starts the line or comes after two spaces; several on a line share
		-- the text after the last one unless they have their own
		local body = l:sub(3)
		local sigs = {}
		for pos,name,args,stop in body:gmatch("()([%l][%w]*)(%b())()") do
			local before = body:sub(1,pos - 1)
			if before:match("^%s+$") or before:match("%S%s%s+$") and #sigs > 0 then
				sigs[#sigs + 1] = {name = name,args = args:sub(2,-2),pos = pos,stop = stop}
			end
		end
		for k,sg in ipairs(sigs) do
			local nxt = sigs[k + 1]
			local own = trim(body:sub(sg.stop,nxt and nxt.pos - 1 or -1))
			if own == "" then own = trim(body:sub(sigs[#sigs].stop)) end
			out[#out + 1] = {name = sg.name,args = sg.args,doc = own}
		end
	end
	return out,fileHeader(file)
end

------------------------------------------------------------------------------------------------------------------------
-- Text

local function where(e)
	return e.file..":"..e.line
end

local function signature(e)
	return e.name.."("..e.params..")"
end

local function entryText(e)
	local t = {signature(e)}
	if trim(e.doc) ~= "" then
		for l in (e.doc.."\n"):gmatch("(.-)\n") do t[#t + 1] = "  "..l end
	else
		t[#t + 1] = "  (no description)"
	end
	t[#t + 1] = "  "..where(e)
	return table.concat(t,"\n")
end

local function listLine(e,width)
	local s = signature(e)
	local d = firstLine(e.doc)
	if d ~= "" then s = s.."  "..d end
	if width and #s > width then s = s:sub(1,width - 3).."..." end
	return s
end

local function groupText(g)
	local t = {g.title}
	local head = fileHeader(g.file)
	if g.kind ~= "class" and head ~= "" then
		t[#t + 1] = ""
		for l in (head.."\n"):gmatch("(.-)\n") do t[#t + 1] = "  "..l end
	end
	t[#t + 1] = ""
	for _,e in ipairs(g.entries) do t[#t + 1] = "  "..listLine(e,118) end
	t[#t + 1] = ""
	t[#t + 1] = "help(\"<name>\") for one of them, find(\"<text>\") to search"
	return table.concat(t,"\n")
end

local function overview(cat)
	local t = {"rigeda's API. help(x): x = a function, a name (\"Schematic:place\", \"place\"), a module, class or",
		"plugin (\"jobs\", \"Schematic\", \"waves\", \"canvas\"), an event (\"projectOpened\") or \"events\" (all of",
		"them). find(\"text\") searches the names and descriptions.",""}
	local kinds = {{"core","The core"},{"module","Modules"},{"class","Classes (rigeda.<Class>)"},{"plugin","Plugins"},
		{"canvas","The canvas (lua-gl)"}}
	for _,k in ipairs(kinds) do
		local names = {}
		for _,g in ipairs(cat.groups) do
			if g.kind == k[1] then names[#names + 1] = (g.short or g.name).." ("..#g.entries..")" end
		end
		if #names > 0 then
			t[#t + 1] = k[2]..": "..table.concat(names,", ")
		end
	end
	t[#t + 1] = "Events: help(\"events\")"
	return table.concat(t,"\n")
end

local function eventsText()
	local list = events()
	local t = {"Events: rigeda.events.subscribe(name, function(...) end[, owner]); rigeda.events.emit(name, ...)",""}
	for _,e in ipairs(list) do
		t[#t + 1] = "  "..e.name.."("..e.args..")"..(e.doc ~= "" and ("  "..e.doc) or "")
	end
	return table.concat(t,"\n")
end

-- One event: its arguments, what it means and how to listen to it
local function eventText(e)
	local args = e.args:gsub("[%[%]]","")
	local t = {"event "..e.name.."("..e.args..")"}
	if e.doc ~= "" then t[#t + 1] = "  "..e.doc end
	t[#t + 1] = "  rigeda.events.subscribe(\""..e.name.."\", function("..args..") ... end, <owner>)"
	t[#t + 1] = "  (the list of events: help(\"events\"))"
	return table.concat(t,"\n")
end

local function findEvent(name)
	for _,e in ipairs(events()) do
		if e.name == name then return e end
	end
end

local function findGroup(cat,x)
	for _,g in ipairs(cat.groups) do
		if g.table == x or g.name == x or g.short == x or ("rigeda."..(g.short or "")) == x then return g end
	end
end

function text(x)
	local cat = catalog()
	if x == nil then return overview(cat) end
	if type(x) == "function" then
		local e = cat.byFunc[x]
		if e then return entryText(e) end
		local d = doc(x)
		if not d then return "Not a Lua function of a source file (a C function?)" end
		return entryText({name = "function",params = d.params,doc = d.doc,file = d.file,line = d.line})
	end
	if type(x) == "table" then
		local g = findGroup(cat,x)
		if g then return groupText(g) end
		return "Not a module, class or plugin: help() lists them"
	end
	x = tostring(x)
	if x == "events" then return eventsText() end
	local e = cat.byName[x] or cat.byName["rigeda."..x]
	if e then return entryText(e) end
	local g = findGroup(cat,x)
	if g then return groupText(g) end
	local ev = findEvent(x)
	-- the last part of the name
	local short = x:match("[%w_]+$") or x
	local hits = {}
	for _,en in ipairs(cat.entries) do
		if en.short == short then hits[#hits + 1] = en end
	end
	local evText = ev and eventText(ev)
	if #hits == 1 then return entryText(hits[1])..(evText and ("\n\n"..evText) or "") end
	if #hits > 1 then
		local t = {#hits.." functions are called "..short..":"}
		for _,h in ipairs(hits) do t[#t + 1] = "  "..listLine(h,118) end
		if evText then t[#t + 1] = "" t[#t + 1] = evText end
		return table.concat(t,"\n")
	end
	if evText then return evText end
	return "Nothing is called "..x..". find(\""..x.."\") searches the descriptions too"
end

function find(s)
	local cat = catalog()
	s = tostring(s or ""):lower()
	local hits = {}
	for _,e in ipairs(cat.entries) do
		if e.name:lower():find(s,1,true) or e.doc:lower():find(s,1,true) then hits[#hits + 1] = e end
	end
	local ev = {}
	for _,e in ipairs(events()) do
		if (e.name..e.args..e.doc):lower():find(s,1,true) then ev[#ev + 1] = e end
	end
	if #hits == 0 and #ev == 0 then return "Nothing has "..s end
	local t = {}
	for _,e in ipairs(hits) do t[#t + 1] = listLine(e,118) end
	for _,e in ipairs(ev) do t[#t + 1] = "event "..e.name.."("..e.args..")  "..e.doc end
	t[#t + 1] = (#hits + #ev).." found. help(\"<name>\") shows one"
	return table.concat(t,"\n")
end

return M
