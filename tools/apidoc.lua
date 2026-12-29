-- apidoc.lua: the API reference pages of the website, from the same source as help() in the Lua terminal
-- (rigeda.help: each function's comment). Loads rigeda headless with its configuration's plugins, switchcap when it is
-- beside rigeda, and a canvas.
-- > cd <rigeda>/src
-- > lua ../tools/apidoc.lua <output folder>
-- Writes one TiddlyWiki Classic text file per page (<title>.tw2.txt) and pages.txt (title|tags per line), as the
-- website's tools/readme2tw.lua does: they go into its wiki the same way.

local outDir = arg[1]
assert(outDir,"usage (from rigeda/src): lua ../tools/apidoc.lua <output folder>")

package.path = "./?.lua;./?/init.lua;"..package.path
require("submodsearcher")
package.loaded["lua-gl.guifw"] = require("lua-gl.guifw_headless")
local R = require("rigeda")
R.trustAsker = function() return true end
assert(R.loadConfig("../config.lua",false))	-- read only
for _,f in ipairs(R.loadPlugins() or {}) do
	io.stderr:write("plugin not loaded: ",tostring(f.name or f[1]),": ",tostring(f.msg or f[2]),"\n")
end
-- switchcap, when it is beside rigeda
local SC = R.files.abs("../../switchcap/rigeda/plugin")
if R.files.isFile(SC.."/init.lua") then
	local P = assert(loadfile(SC.."/init.lua"))("switchcap",SC)
	P.init(R,{})
	R.plugins.loaded.switchcap = P
end
R.newCanvas()

local H = R.help
local TAGS = "Published rigeda excludeWikiWords"

local function esc(s)
	return (tostring(s):gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;"))
end

-- The source on GitHub
local function sourceURL(file,line)
	local repo,path
	if file:match("^rigeda/plugin/") then
		repo,path = "switchcap","rigeda/plugin/"..file:sub(15)
	elseif file:match("^lua%-gl") then
		repo,path = "lua-gl","src/"..file
	elseif file:match("^plugins/") then
		repo,path = "rigeda",file
	else
		repo,path = "rigeda","src/"..file
	end
	return "https://github.com/rigeda/"..repo.."/blob/master/"..path.."#L"..line
end

local cat = H.catalog()

-- A group as HTML: the module's own description, then each function
local function groupHTML(g)
	local t = {"<html>"}
	local head = ""
	if g.kind ~= "class" and g.file then
		local lines = {}
		for l in io.lines(g.file) do
			if not l:match("^%-%-") then break end
			lines[#lines + 1] = (l:gsub("^%-%-%s?",""))
		end
		head = table.concat(lines,"\n"):gsub("^%s+",""):gsub("%s+$","")
	end
	if head ~= "" then t[#t + 1] = "<pre class=\"apihead\">"..esc(head).."</pre>" end
	for _,e in ipairs(g.entries) do
		t[#t + 1] = "<div class=\"api\"><code class=\"sig\">"..esc(e.name).."("..esc(e.params)..")</code>"
			.."<a class=\"src\" href=\""..sourceURL(e.file,e.line).."\">"..esc(e.file)..":"..e.line.."</a>"
			.."<pre class=\"desc\">"..esc(e.doc).."</pre></div>"
	end
	t[#t + 1] = "</html>"
	-- one line: TiddlyWiki turns line ends outside the html into breaks
	return table.concat(t)
end

local PAGES = {
	{title = "API core and modules",kinds = {core = true,module = true},
		intro = "rigeda's core functions (rigeda.*) and the modules of src/rigeda."},
	{title = "API classes",kinds = {class = true},
		intro = "The methods of rigeda's objects: projects, libraries, components, schematics, instances, ports, nets. "
			.."A plugin adds a method by adding a key to the class (rigeda.Instance.hello = function(inst) ... end)."},
	{title = "API plugins",kinds = {plugin = true},
		intro = "The functions the plugins rigeda ships (and switchcap) give: rigeda.plugins.get(name).<function>."},
	{title = "API canvas",kinds = {canvas = true},
		intro = "The drawing canvas, rigeda.canvas: lua-gl's API (its own descriptions)."},
}

local function writeFile(name,s)
	local f = assert(io.open(outDir.."/"..name,"wb"))
	f:write(s)
	f:close()
end

local list,counts = {},{}
for _,p in ipairs(PAGES) do
	local t = {"<<showtoc>>","",p.intro.." In the Lua terminal: help(\"name\") shows one, find(\"text\") searches. "
		.."Made from the source by rigeda's tools/apidoc.lua.",""}
	local n = 0
	for _,g in ipairs(cat.groups) do
		if p.kinds[g.kind] and #g.entries > 0 then
			t[#t + 1] = "! "..g.title
			t[#t + 1] = groupHTML(g)
			t[#t + 1] = ""
			n = n + #g.entries
		end
	end
	t[#t + 1] = "----"
	t[#t + 1] = "Back to [[the API reference|API reference]]."
	writeFile(p.title..".tw2.txt",table.concat(t,"\n").."\n")
	list[#list + 1] = p.title.."|"..TAGS
	counts[p.title] = n
end

-- The events
do
	local t = {"<<showtoc>>","","The events rigeda and its plugins send. Listen with rigeda.events.subscribe(name, "
		.."function(...) end, owner); send your own with rigeda.events.emit(name, ...). In the Lua terminal: "
		.."help(\"events\"). The list is in src/rigeda/events.lua.",""}
	local h = {"<html><div class=\"events\">"}
	for _,e in ipairs(H.events()) do
		h[#h + 1] = "<div class=\"api\"><code class=\"sig\">"..esc(e.name).."("..esc(e.args)..")</code>"
			..(e.doc ~= "" and ("<pre class=\"desc\">"..esc(e.doc).."</pre>") or "").."</div>"
	end
	h[#h + 1] = "</div></html>"
	t[#t + 1] = "! The events"
	t[#t + 1] = table.concat(h)
	t[#t + 1] = ""
	t[#t + 1] = "----"
	t[#t + 1] = "Back to [[the API reference|API reference]]."
	writeFile("API events.tw2.txt",table.concat(t,"\n").."\n")
	list[#list + 1] = "API events|"..TAGS
	counts["API events"] = #H.events()
end

-- The index
do
	local t = {"rigeda's API, from the comments in its source: the same text help() shows in the Lua terminal "
		.."(Tools > Lua terminal, Ctrl+T).","","!! In the Lua terminal","{{{",
		"help()                    what there is: the modules, classes, plugins and the canvas",
		"help(\"Schematic:place\")   one function: its parameters, what it does, its file and line",
		"help(\"place\")             every function called place",
		"help(rigeda.jobs)         a module, class or plugin and its functions (also help(\"jobs\"), help(\"waves\"))",
		"help(\"events\")            the events",
		"find(\"net\")               the functions whose name or description has net",
		"}}}","","!! The pages",""}
	for _,p in ipairs(PAGES) do
		t[#t + 1] = "* [["..p.title.."]] ("..counts[p.title].." functions): "..p.intro
	end
	t[#t + 1] = "* [[API events]] ("..counts["API events"].." events): what rigeda and its plugins send."
	t[#t + 1] = ""
	t[#t + 1] = "The Lua terminal also shows the functions of the window (rigeda.wxgui, rigeda.editor) and of any plugin "
		.."you load; these pages have what loads without a window. Back to [[the documentation|Documentation]]."
	writeFile("API reference.tw2.txt",table.concat(t,"\n").."\n")
	table.insert(list,1,"API reference|"..TAGS)
end
writeFile("pages.txt",table.concat(list,"\n").."\n")
print(#list.." pages written to "..outDir..": "..#cat.entries.." functions, "..#H.events().." events")
