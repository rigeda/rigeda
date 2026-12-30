-- Headless tests of the rigeda core. Run from test/: lua run.lua
-- Writes its projects in test/out (deleted at the start).
require("submodsearcher")
package.path = "../tools/?.lua;"..package.path
package.loaded["lua-gl.guifw"] = require("lua-gl.guifw_headless")

local rigeda = require("rigeda")
local files = rigeda.files
local data = rigeda.data
local symbols = require("symbols")
local tu = require("tableUtils")

local OUT = files.abs("out")
files.removeTree(OUT)
assert(files.mkdirs(OUT))
-- The tests' libraries are trusted (their library.lua runs); "library code" checks a library that is not
rigeda.trustAsker = function() return true end

local passed,failed = 0,0
local current
local function check(cond,msg)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		print("  FAIL ["..current.."] "..msg.."\n"..debug.traceback("",2):match("\n[^\n]*\n([^\n]*)"))
	end
	return cond
end
local function eq(a,b,msg)
	return check(a == b,msg.." (got "..tostring(a)..", expected "..tostring(b)..")")
end
local messages = {}
local function test(name,fn)
	current = name
	print("== "..name)
	messages = {}
	rigeda.events.subscribe("message",function(level,text) messages[#messages + 1] = level..": "..text end)
	local ok,err = xpcall(fn,debug.traceback)
	if not ok then
		failed = failed + 1
		print("  ERROR "..err)
	end
	rigeda.reset()
end
local function names(list,key)
	local t = {}
	for i,v in ipairs(list) do
		t[i] = tostring(v[key or "name"])
	end
	return table.concat(t,",")
end
local function writePlugin(name,text)
	files.mkdirs(OUT.."/plugins/"..name)
	files.writeFile(OUT.."/plugins/"..name.."/init.lua",text)
end

------------------------------------------------------------------------------------------------------------------------
test("net names",function()
	local nn = rigeda.netnames
	local function ex(name)
		local s,msg = nn.expand(name)
		return s and table.concat(s," ") or ("ERR "..msg)
	end
	eq(ex("VCC"),"VCC","plain name")
	eq(ex("  my net  "),"my net","trimmed")
	eq(ex("D[3:0]"),"D3 D2 D1 D0","descending range")
	eq(ex("D[0:2]"),"D0 D1 D2","ascending range")
	eq(ex("D[ 1 : 0 ]"),"D1 D0","spaces in the range")
	eq(ex("D[5]"),"D5","one index")
	eq(ex("D[05:04]"),"D5 D4","leading zeros dropped")
	eq(ex("ADDR_[1:0]"),"ADDR_1 ADDR_0","base with a separator")
	eq(ex("{CLK, RST, D[1:0]}"),"CLK RST D1 D0","list")
	eq(ex("{A,{B[1:0],C},D}"),"A B1 B0 C D","nested list")
	eq(ex("{A,A}"),"A A","repeats are kept")
	for _,bad in ipairs({"","D[","D]","[3:0]","D[a:0]","D[3:0]X","D[1][0]","A,B","{A,B","{A}x","{A,,B}","D[-1:0]",
		"{A,B]}","D[1:0:2]"}) do
		check(not nn.expand(bad),"malformed: '"..bad.."'")
	end
	eq(table.concat(nn.signals("D[a]")," "),"D[a]","a malformed name is one signal as written")
	eq(nn.width("D[7:0]"),8,"width")
	eq(nn.width("D[a]"),1,"malformed width")
	check(nn.isBus("D[1:0]") and not nn.isBus("D[1]") and not nn.isBus("D"),"isBus")
	eq(nn.signal("D[7]"),"D7","D[7] is D7")
	eq(nn.signal("D7"),"D7","plain signal")
	eq(nn.signal("D[1:0]"),nil,"a bus is not one signal")
	check(nn.contains("D[7:0]","D3") and nn.contains("D[7:0]","D[3]"),"a member")
	check(nn.contains("D[7:0]","D[1:0]") and nn.contains("{A,D[7:0]}","{D2,A}"),"a part")
	check(not nn.contains("D[7:0]","D8") and not nn.contains("D[7:0]","{D1,X}"),"not a member")
	check(nn.isRange("D[1]") and nn.isRange("{A}") and not nn.isRange("D1"),"isRange")
	check(not nn.expand("D[0:70000]"),"too wide")
end)

------------------------------------------------------------------------------------------------------------------------
test("files",function()
	eq(files.norm("a\\b/./c/../d/"),"a/b/d","norm")
	eq(files.norm("C:\\x\\..\\y"),"C:/y","norm drive")
	eq(files.rel("C:/a/b/c","C:/a/d"),"../b/c","rel")
	if package.config:sub(1,1) == "\\" then
		eq(files.rel("c:/A/b","C:/a"),"b","rel ignores case on Windows")
	else
		eq(files.rel("/a/A/b","/a/a"),"../A/b","rel keeps case on Linux")
	end
	eq(files.rel("D:/a","C:/a"),nil,"rel across drives")
	eq(files.abs("x/y","C:/base"),"C:/base/x/y","abs")
	eq(files.join("C:/a","../b","c"),"C:/b/c","join")
	eq(files.ext("a/b.Sch"),"Sch","ext")
end)

test("data",function()
	local t = {b = 2,a = {1,2,"x"},c = {d = true,[5] = 0.5,["not ident"] = "q\nr"},list = {{x = 1},{x = 2}}}
	local s1 = data.serialize(t)
	local s2 = data.serialize(t)
	eq(s1,s2,"deterministic")
	assert(data.save(OUT.."/d.lua",t))
	local back = assert(data.load(OUT.."/d.lua"))
	eq(back.c["not ident"],"q\nr","string round trip")
	eq(back.c[5],0.5,"number key round trip")
	eq(back.list[2].x,2,"array of tables")
	check(not pcall(data.serialize,{f = print}),"functions are refused")
	local cyc = {}
	cyc.me = cyc
	check(not pcall(data.serialize,cyc),"cycles are refused")
end)

test("configuration",function()
	files.writeFile(OUT.."/config.lua",[[return {
		colors = {wire = {1,2,3}},
		grid = {x = 5},
		plugins = {{name = "p", path = "plugins/p"}},
	}]])
	-- the startup file: code that loads config.lua from its folder (DIR) and changes it
	files.writeFile(OUT.."/userconfig.lua",[[local cfg = dofile(DIR.."/config.lua")
		cfg.grid.visible = false
		return cfg]])
	local cfg = assert(rigeda.loadConfig(OUT.."/userconfig.lua"))
	eq(cfg.colors.wire[3],3,"file overrides a color")
	eq(cfg.colors.text[1],230,"other colors keep the default")
	eq(cfg.grid.x,5,"grid x from the file")
	eq(cfg.grid.y,10,"grid y default")
	eq(cfg.grid.visible,false,"the startup file's change")
	eq(#cfg.plugins,1,"plugins list")
	eq(cfg._DIR,OUT,"_DIR is the folder of the file")
	eq(cfg._SAVEFILE,OUT.."/config.lua","rigeda writes config.lua beside it")
	-- saving writes config.lua, keeping its other keys; the startup file stays
	cfg.colors.wire = {7,8,9}
	assert(rigeda.saveConfig({"colors"}))
	local saved = assert(data.load(OUT.."/config.lua"))
	eq(saved.colors.wire[1],7,"saved to config.lua")
	eq(saved.grid.x,5,"its other keys kept")
	check(files.readFile(OUT.."/userconfig.lua"):find("visible = false",1,true),"the startup file untouched")
	-- the shipped startup file loads the shipped config.lua
	cfg = assert(rigeda.loadConfig("../userconfig.lua"))
	eq(cfg._SAVEFILE,files.abs("../config.lua"),"the shipped config.lua is written")
	cfg = assert(rigeda.loadConfig("../userconfig.lua",false))
	check(not cfg._SAVEFILE and not rigeda.saveConfig(),"false: nothing is written")
	check(#cfg.plugins > 3,"the shipped plugins")
	check(not rigeda.loadConfig(OUT.."/missing.lua"),"a missing file is an error")
	rigeda.config = rigeda.settings.load()	-- back to the defaults for the other tests
end)

------------------------------------------------------------------------------------------------------------------------
test("plugins",function()
	writePlugin("a",[[local name,folder = ...
		return {_VERSION = "1", requires = {"b"}, init = function(R, s) R.events.emit("trace", "a:"..s.x) end}]])
	writePlugin("b",[[return {init = function(R) R.events.emit("trace", "b") end, hello = function() return "hi" end}]])
	writePlugin("c",[[return {init = function() error("boom") end}]])
	writePlugin("d",[[return {requires = {"nothere"}, init = function() end}]])
	writePlugin("e",[[return {requires = {"f"}, init = function() end}]])
	writePlugin("f",[[return {requires = {"e"}, init = function() end}]])
	writePlugin("g",[[syntax error here]])
	writePlugin("h",[[return {requires = {"c"}}]])
	writePlugin("ext",[[local name = ...
		return {init = function(R)
			R.Port.label = function(port) return "<"..port:fullName()..">" end
			R.events.subscribe("contextMenu", function(inst, items)
				items[#items + 1] = {label = "From ext", action = function() end}
			end, name)
			R.gui.addMenu("Tools", "Ext item", function() end)
		end}]])
	local trace = {}
	rigeda.events.subscribe("trace",function(t) trace[#trace + 1] = t end)
	rigeda.config.plugins = {
		{name = "a",path = "plugins/a",settings = {x = 7}},
		{name = "b",path = "plugins/b"},
		{name = "c",path = "plugins/c"},
		{name = "d",path = "plugins/d"},
		{name = "e",path = "plugins/e"},
		{name = "f",path = "plugins/f"},
		{name = "g",path = "plugins/g"},
		{name = "h",path = "plugins/h"},
		{name = "ext",path = "plugins/ext"},
	}
	rigeda.config._DIR = OUT
	local failures = rigeda.loadPlugins()
	eq(table.concat(trace,","),"b,a:7","requires initialize first, settings passed")
	eq(table.concat(rigeda.plugins.order,","),"b,a,ext","initialized plugins in order")
	eq(#failures,6,"failures: c d e f g h")
	check(rigeda.plugins.errors.c:find("boom"),"init error kept")
	check(rigeda.plugins.errors.d:find("not in the configuration"),"missing require")
	check(rigeda.plugins.errors.e:find("cycle") or rigeda.plugins.errors.f:find("cycle"),"cycle found")
	check(rigeda.plugins.errors.h:find("Requires c"),"failed require")
	eq(rigeda.plugins.get("b").hello(),"hi","plugin API reachable")
	eq(#rigeda.gui.menus,1,"menu recorded")
	eq(type(rigeda.Port.label),"function","class extended")
	check(#messages >= 6,"failures reported as messages")
end)

-- Bodies of background jobs: Lua source, run in a thread with (progress, args...)
local jobSquare = [[
local progress,list = ...
local out = {}
for i,v in ipairs(list) do
	progress("item "..i)
	out[i] = v*v
end
return out,#list
]]
local jobFail = [[
local progress = ...
progress("starting")
error("broken on purpose",0)
]]
local jobLong = [[
local progress = ...
local t0 = os.clock()
while os.clock() - t0 < 20 do
	progress("working")
end
return "not stopped"
]]

test("background jobs",function()
	local jobs = rigeda.jobs
	check(jobs.threads(),"Lanes is there: jobs run in threads")
	local seen,done = {},nil
	rigeda.events.subscribe("jobProgress",function(_,text) seen[#seen + 1] = text end,"jobtest")
	local job = assert(jobs.start{name = "squares",body = jobSquare,args = {{1,2,3}},
		onDone = function(_,ok,out,n) done = {ok,out,n} end})
	eq(job.state,"running","a job runs")
	check(jobs.wait(job,10),"it ends")
	eq(job.state,"done","done")
	check(done and done[1] and done[2][3] == 9 and done[3] == 3,"its results come to onDone")
	check(#seen >= 1 and seen[#seen] == "item 3","its progress comes as events")
	local bad
	local j2 = assert(jobs.start{name = "fails",body = jobFail,onDone = function(_,ok,msg) bad = {ok,msg} end})
	jobs.wait(j2,10)
	eq(j2.state,"error","an error ends the job")
	check(bad and bad[1] == false and tostring(bad[2]):find("broken on purpose",1,true),"the error comes to onDone")
	local stopped
	local j3 = assert(jobs.start{name = "long",key = "long",body = jobLong,
		onDone = function(_,ok,msg) stopped = {ok,msg} end})
	check(not jobs.start{name = "long",key = "long",body = jobLong},"one running job per key")
	j3:stop()
	check(jobs.wait(j3,10),"a stopped job ends")
	eq(j3.state,"stopped","its state is stopped")
	check(stopped and stopped[1] == false and stopped[2] == "stopped","onDone hears it was stopped")
	eq(#jobs.running(),0,"nothing runs")
	-- a program (no wx here: it runs at once)
	local lua = arg[-1] or "lua"
	local pdone
	local j4 = assert(jobs.process{name = "program",command = '"'..lua..'" -e "os.exit(0)"',
		onDone = function(_,ok) pdone = ok end})
	jobs.wait(j4,10)
	check(pdone == true and j4.state == "done","a program job")
	rigeda.events.unsubscribeOwner("jobtest")
end)

test("the log",function()
	local log = rigeda.log
	local jobs = rigeda.jobs
	log.setLevel("INFO")
	log.clear()
	local got = {}
	rigeda.events.subscribe("logged",function(e) got[#got + 1] = e end,"logtest")
	rigeda.report("warning","a warning")
	rigeda.report("info","two\nlines")
	log.add("DEBUG","not recorded at INFO")
	log.add("error","an error","myplugin")
	local all = log.entries()
	eq(#all,4,"report and add keep their lines, a DEBUG line is left out at INFO")
	eq(#got,4,"each line is sent with the logged event")
	check(all[1].level == "WARN" and all[1].source == "rigeda" and all[1].text == "a warning","a warning report")
	check(all[2].text == "two" and all[3].text == "lines","text with a line end is two lines")
	check(all[4].level == "ERROR" and all[4].source == "myplugin","a line with its own source")
	eq(#log.entries({levels = {ERROR = true}}),1,"the filter by level")
	eq(#log.entries({levels = {ERROR = true,WARN = true,INFO = true,DEBUG = true},text = "MYPLUGIN"}),1,
		"the filter by text finds the source too, any case")
	check(log.format(all[4]):find("ERROR [myplugin] an error",1,true),"a line as text: "..log.format(all[4]))
	check(log.setLevel("DEBUG") and log.level() == "DEBUG","the level changes")
	log.add("DEBUG","recorded now")
	eq(log.entries()[#log.entries()].text,"recorded now","a DEBUG line at DEBUG")
	check(not log.setLevel("LOUD"),"an unknown level is refused")
	-- save
	local file = files.join(OUT,"log.txt")
	check(log.save(file),"the lines saved")
	local text = files.readFile(file)
	check(text and select(2,text:gsub("\n","")) == 5,"one line of text each")
	-- the most kept
	log.setMax(3)
	for k = 1,10 do log.add("INFO","line "..k) end
	local kept = log.entries()
	check(#kept == 3 and kept[3].text == "line 10" and kept[1].text == "line 8","only the last 3 lines are kept")
	log.setMax(5000)
	local cleared
	rigeda.events.subscribe("logCleared",function() cleared = true end,"logtest")
	log.clear()
	check(cleared and #log.entries() == 0,"clear forgets the lines and says so")
	-- a program's output file, read as it grows (no wx: when the program ends) and the job's lines
	local outFile = files.join(OUT,"prog.log")
	local script = files.join(OUT,"prog.lua")
	files.writeFile(script,"local f = io.open(arg[1],'w') f:write('Circuit: test\\nWarning: a floating node\\n"
		.."Error: no such model\\nlast line without an end') f:close()")
	local lua = arg[-1] or "lua"
	local lines = {}
	local j = assert(jobs.process{name = "prog",command = '"'..lua..'" "'..script..'" "'..outFile..'"',output = outFile,
		onOutput = function(_,line) lines[#lines + 1] = line end})
	jobs.wait(j,10)
	eq(#lines,4,"onOutput hears every line of the output file, the last one too")
	local levels,texts = {},{}
	for _,e in ipairs(log.entries()) do
		if e.source == "prog" then
			levels[#levels + 1] = e.level
			texts[#texts + 1] = e.text
		end
	end
	eq(table.concat(levels,","),"INFO,INFO,WARN,ERROR,INFO,INFO",
		"the job's lines in the log: started, the output by its words, done ("..table.concat(texts," | ")..")")
	check(texts[#texts]:find("^prog done in"),"the job's end: "..tostring(texts[#texts]))
	-- the log file
	local logFile = files.join(OUT,"test-rigeda.log")
	local logger = log.open(logFile)
	log.setLevel("INFO")
	rigeda.report("error","to the file")
	logger:debug("left out")
	check((files.readFile(logFile) or ""):find("ERROR to the file",1,true),"rigeda's lines go to the log file")
	check(not (files.readFile(logFile) or ""):find("left out",1,true),"below the level: not in the file")
	log.add("INFO","printed","print")
	check(not (files.readFile(logFile) or ""):find("printed",1,true),"other sources stay out of the file")
	log.fileLogger():info("from lua-gl")
	check((files.readFile(logFile) or ""):find("from lua-gl",1,true),"the library logger writes to the file")
	check(log.entries()[#log.entries()].text ~= "from lua-gl","and not to the log panel's lines")
	rigeda.events.unsubscribeOwner("logtest")
end)

test("API help",function()
	local H = rigeda.help
	if not rigeda.canvas then rigeda.newCanvas() end
	local cat = H.catalog()
	check(#cat.entries > 200,"the catalog has the API: "..#cat.entries.." functions")
	-- every function has a description (but the tests' own replacements)
	local missing = {}
	for _,e in ipairs(H.missing()) do
		local src = debug.getinfo(e.fn,"S").source:gsub("\\","/")
		if not src:find("/test/",1,true) and not src:find("run.lua",1,true) then
			missing[#missing + 1] = e.name.." ("..e.file..":"..e.line..")"
		end
	end
	eq(#missing,0,"every function has a description: "..table.concat(missing,", "))
	local place = H.text("Schematic:place")
	check(place:find("^Schematic:place%(lib, comp, repName, x, y, interactive%)") and place:find("Place a component",1,true)
		and place:find("rigeda/schematic.lua:",1,true),"help for a method: its parameters, description and file:line")
	eq(H.text(rigeda.Schematic.place),place,"help for the function itself")
	check(H.text("rigeda.jobs.start"):find("Lanes thread",1,true),"a module function described in the module's header")
	check(H.text("jobs"):find("rigeda.jobs.start(spec)",1,true),"help for a module lists its functions")
	check(H.text("Schematic"):find("Schematic:wire(points)",1,true),"help for a class lists its methods")
	check(H.text("files.isFile"):find("true when p is a file",1,true),"a module function by a shorter name")
	check(H.text("canvas"):find("canvas:drawObj(",1,true) and H.text("canvas"):find("canvas.getTextAttrFunc(attr)",1,true),
		"the canvas: methods with :, functions without the canvas with .")
	check(H.text("nothing_is_called_this"):find("Nothing is called",1,true),"an unknown name")
	check(H.text():find("Classes",1,true) and H.text():find("canvas",1,true),"help() lists what there is")
	local found = H.find("undo")
	check(found:find("found",1,true) and found:find("Schematic:undoLast()",1,true) and found:find("as Edit > Undo",1,true),
		"find searches the names and descriptions")
	-- every event the code sends is in the list of rigeda/events.lua
	local listed = {}
	for _,e in ipairs(H.events()) do listed[e.name] = true end
	local unlisted = {}
	local function scan(dir)
		for _,f in ipairs(files.list(dir) or {}) do
			local p = files.join(dir,f)
			if files.isDir(p) then
				scan(p)
			elseif f:match("%.lua$") then
				for name in (files.readFile(p) or ""):gmatch("events%.emit%(\"([%w]+)\"") do
					if not listed[name] then unlisted[#unlisted + 1] = name.." ("..f..")" end
				end
			end
		end
	end
	scan(files.abs("../src"))
	scan(files.abs("../plugins"))
	eq(#unlisted,0,"every event sent is in the events list: "..table.concat(unlisted,", "))
	check(H.text("events"):find("simulationDone(schematic, results)",1,true),"help(\"events\")")
	local pe = H.text("libraryOpened")
	check(pe:find("^event libraryOpened%(library%)") and pe:find("rigeda.events.subscribe(\"libraryOpened\", "
		.."function(library) ... end, <owner>)",1,true),"help for one event: "..pe)
	check(H.text("editorMode"):find("function(mode, detail)",1,true),"an event's optional arguments in the listener")
	local msg = H.text("message")
	check(msg:find("rigeda.gui.message(text)",1,true) and msg:find("event message(level, text)",1,true),
		"a name that is a function and an event shows both")
end)

test("events",function()
	local got = {}
	rigeda.events.subscribe("x",function() error("bad listener") end,"badplugin")
	rigeda.events.subscribe("x",function(v) got[#got + 1] = v end)
	eq(rigeda.events.emit("x",5),1,"one listener failed")
	eq(got[1],5,"the next listener still ran")
	check(messages[1] and messages[1]:find("badplugin"),"the failure names the plugin")
end)

------------------------------------------------------------------------------------------------------------------------
local PRJ = OUT.."/proj"
local LIBDIR = files.abs("libs/basic")

test("project",function()
	local prj = assert(rigeda.newLibrary(PRJ,"proj"))
	check(not rigeda.newLibrary(PRJ,"again"),"no second project in a folder")
	local lib,w = assert(prj:addLibrary{name = "basic",path = "libs/basic",pathMode = "relative",componentMode = "linked"})
	eq(lib.storedPath,"../../libs/basic","relative path stored")
	eq(w,nil,"no warning")
	eq(lib.componentMode,"linked","default componentMode")
	lib = assert(prj:addLibrary{name = "basicE",path = LIBDIR,pathMode = "absolute",componentMode = "embedded"})
	eq(lib.storedPath,LIBDIR,"absolute path stored")
	check(not prj:addLibrary{name = "basic",path = "libs/basic",
		pathMode = "relative",componentMode = "linked"},"duplicate library name refused")
	check(not prj:addLibrary{name = "x",path = "nowhere",pathMode = "relative",componentMode = "linked"},
		"missing folder refused")
	check(not prj:addLibrary{name = "proj",path = "libs/basic",
		pathMode = "relative",componentMode = "linked"},"a library cannot have the project's name")
	assert(prj:save())
	prj = assert(rigeda.openLibrary(PRJ))
	eq(names(prj:libraries()),"proj,basic,basicE","libraries after reopening")
	eq(prj:library("basicE").componentMode,"embedded","componentMode kept")
	eq(prj:library("basic").folder,LIBDIR,"relative path resolved")
	-- Changing the modes
	assert(prj:setLibrary("basic",{pathMode = "absolute"}))
	eq(prj:library("basic").storedPath,LIBDIR,"now absolute")
	assert(prj:setLibrary("basic",{pathMode = "relative"}))
	eq(prj:library("basic").storedPath,"../../libs/basic","relative again")
	check(not prj:setLibrary("proj",{componentMode = "embedded"}),"the project library stays linked")
	-- Components and representations
	lib = prj:library("basic")
	eq(names(lib:components()),"GND,R,V","components sorted")
	local r = assert(lib:component("R"))
	eq(r.manifest.prefix,"R","manifest read")
	eq(names(r:representations()),"symbol","representations")
	local rep = r:defaultRepresentation()
	eq(rep:kind(),"drawing","kind")
	eq(names(rep:ports()),"A,B","port names from the drawing")
	eq(table.concat(r:files(),","),"component.lua,datasheet.bin,symbol.dia","component files")
	eq(lib:info().name,"basic","library.lua")
	eq(rigeda.library(),prj,"current project")
end)

-- A symbol for the schematic amp of the project: amp/symbol.dia beside amp/schematic.sch
local function addAmpSymbol(prj)
	local comp = assert(prj:newSchematic("amp"))
	symbols.write(comp:path("symbol.dia"),{
		rects = {{-30,-30,30,30}},
		pins = {{name = "IN",-30,0,-50,0},{name = "OUT",30,0,50,0},{name = "G",0,-30,0,-50}},
		texts = {{0,40,"$(ref)"}},
	})
	local m = comp.manifest
	m.representations[#m.representations + 1] = {name = "symbol",file = "symbol.dia"}
	m.default = "symbol"
	assert(data.save(comp:path("component.lua"),m))
	prj:refresh()
	return prj:component("amp")
end

test("schematic",function()
	local prj = assert(rigeda.openLibrary(PRJ))
	local top = assert(prj:newSchematic("top"))
	check(not prj:newSchematic("top"),"no second top")
	eq(top:representation("schematic"):kind(),"schematic","new schematic representation")
	local sch = assert(rigeda.openSchematic("top"))
	eq(#sch:instances(),0,"empty")
	local col = rigeda.config.colors
	eq(sch.cnvobj.getDefVisualAttr(1).color,col.component,"component color applied after erase")
	eq(sch.cnvobj.getDefVisualAttr(4).color,col.wire,"wire color applied")
	eq(sch.cnvobj.getDefVisualAttr(6).size,rigeda.config.text.size,"text size applied")
	-- printing: the Light colors while printing, the screen colors after (also after an error)
	local light = rigeda.settings.lightColors
	local inside
	local pr = rigeda.withPrintColors(sch.cnvobj,function(a)
		inside = {sch.cnvobj.getDefVisualAttr(4).color,sch.cnvobj.viewOptions.backgroundColor}
		return a + 1
	end,1)
	eq(pr,2,"withPrintColors returns what the function returns")
	eq(inside[1],light.wire,"printing: the Light wire color")
	eq(inside[2],light.background,"printing: a white background")
	eq(sch.cnvobj.getDefVisualAttr(4).color,col.wire,"the screen wire color after printing")
	eq(sch.cnvobj.viewOptions.backgroundColor,col.background,"the screen background after printing")
	check(not pcall(rigeda.withPrintColors,sch.cnvobj,function() error("x") end),"an error goes through")
	eq(sch.cnvobj.getDefVisualAttr(4).color,col.wire,"the screen colors after an error")
	rigeda.config.print.colors = "screen"
	rigeda.withPrintColors(sch.cnvobj,function() inside = sch.cnvobj.getDefVisualAttr(4).color end)
	eq(inside,col.wire,"print.colors = screen prints the screen colors")
	rigeda.config.print.colors = "light"
	local placed = {}
	rigeda.events.subscribe("placed",function(s,i) placed[#placed + 1] = i.id end)
	local v = assert(sch:place("basicE","V",nil,0,100))
	local r = assert(sch:place("basic","R","symbol",100,100))
	local g = assert(sch:place("basic","GND",nil,0,60))
	eq(table.concat(placed,","),"I1,I2,I3","placed events")
	-- linked and embedded
	eq(v.embedded,true,"V is embedded")
	eq(r.embedded,false,"R is linked")
	eq(v:component().folder,files.join(top.folder,"embedded/basicE/V"),"embedded copy used")
	eq(r:component().folder,files.join(LIBDIR,"R"),"library component used")
	local er = assert(sch:place("basicE","R",nil,300,100))
	eq(files.readFile(files.join(top.folder,"embedded/basicE/R/datasheet.bin")),files.readFile(LIBDIR.."/R/datasheet.bin"),
		"binary files embedded")
	eq(files.readFile(files.join(top.folder,"embedded/basicE/library.lua")),files.readFile(LIBDIR.."/library.lua"),
		"the library's library.lua is embedded with its components")
	eq(er:component().library.folder,files.join(top.folder,"embedded/basicE"),
		"an embedded part's library: the copy embedded with it")
	eq(er:library().folder,files.join(top.folder,"embedded/basicE"),"inst:library(): the embedded copy too")
	-- the placing says linked or embedded, whatever the library's mode
	local lr = assert(sch:place("basicE","R",nil,400,100,{embedded = false}))
	eq(lr.embedded,false,"placed linked from a library whose parts are embedded")
	local ee = assert(sch:place("basic","GND",nil,500,100,{embedded = true}))
	eq(ee.embedded,true,"placed embedded from a linked library")
	check(files.isFile(files.join(top.folder,"embedded/basic/GND/component.lua")),"its copy made")
	sch:remove(lr) sch:remove(ee)
	-- ports
	local ax,ay = r:port("A"):position()
	eq(ax..","..ay,"100,140","port A at its place")
	eq(names(v:ports()),"P,N","V ports")
	-- property texts
	r:setRef("R1")
	r:setProperty("VALUE","10k")
	local texts = r:propertyTexts()
	eq(#texts,2,"two property texts")
	eq(texts[1].data.text.."|"..texts[2].data.text,"R1|10k","texts follow the properties")
	v:setRef("V1")
	v:setProperty("DC","5")
	eq(v:propertyTexts()[2].data.text,"DC 5","format with fixed text")
	eq(r:port("A"):fullName(),"R1.A","full port name")
	-- wires and nets
	assert(sch:wire{0,140,100,140})
	assert(sch:wire{100,60,0,60})
	local function netSummary(s)
		local out = {}
		for _,n in ipairs(s:nets()) do
			local ps = {}
			for _,p in ipairs(n.ports) do
				ps[#ps + 1] = p:fullName()
			end
			table.sort(ps)
			if #ps > 0 then
				out[#out + 1] = table.concat(ps,"+")
			end
		end
		table.sort(out)
		return table.concat(out," ")
	end
	g:setRef("#G1")
	er:setRef("R2")
	eq(netSummary(sch),"#G1.G+R1.B+V1.N R1.A+V1.P R2.A R2.B","nets")
	local n = r:port("A"):net()
	check(n and n:name():match("^_autoN%d+$"),"automatic net name")
	n.properties.name = "in"
	eq(n:name(),"in","net name property")
	-- extension by a plugin, seen by existing objects
	rigeda.Port.twice = function(p) return p.name..p.name end
	eq(r:port("A"):twice(),"AA","class extension reaches existing objects")
	rigeda.Port.twice = nil
	-- save and open again
	assert(sch:save())
	eq(sch.dirty,false,"clean after save")
	local sch2 = assert(rigeda.openSchematic("top"))
	check(sch2 ~= sch,"a new schematic object")
	eq(names(sch2:instances(),"ref"),"V1,R1,#G1,R2","instances back")
	local r2 = sch2:instance("R1")
	eq(r2.properties.VALUE,"10k","properties back")
	ax,ay = r2:port("A"):position()
	eq(ax..","..ay,"100,140","ports back")
	eq(netSummary(sch2),"#G1.G+R1.B+V1.N R1.A+V1.P R2.A R2.B","nets back")
	eq(r2:propertyTexts()[2].data.text,"10k","texts back")
	-- removing
	local deleted
	rigeda.events.subscribe("deleted",function(s,i) deleted = i.ref end)
	sch2:remove(sch2:instance("R2"))
	eq(deleted,"R2","deleted event")
	eq(#sch2:instances(),3,"removed")
	-- objects removed through lua-gl directly
	local gi = sch2:instance("#G1")
	for _,o in ipairs(gi:shapes()) do
		sch2.cnvobj:removeObj(o)
	end
	eq(#sch2:instances(),2,"pruned after its objects were removed")
end)

test("hierarchy",function()
	local prj = assert(rigeda.openLibrary(PRJ))
	local amp = addAmpSymbol(prj)
	eq(names(amp:representations()),"schematic,symbol","amp representations")
	local sym = amp:representation("symbol")
	eq(sym:kind(),"drawing","the symbol is a drawing")
	eq(amp:schematics()[1],amp:representation("schematic"),"the component's schematic")
	local sch = assert(rigeda.openSchematic("top"))
	local a = assert(sch:place("proj","amp",nil,400,300))
	eq(a.rep,"symbol","default representation placed")
	eq(a:descend().file,amp:representation("schematic").file,"descend gives the schematic")
	eq(names(a:ports()),"IN,OUT,G","block ports")

	-- context menu
	local items = sch:contextMenu(a)
	eq(names(items,"id"),"descend,delete,update","core items")
	items[1].action(a)
	eq(rigeda.schematic().representation.file,amp:representation("schematic").file,"descend opens the block")
	local inner = rigeda.schematic()
	check(not inner:place("proj","amp",nil,0,0),"a schematic cannot contain itself")
end)

test("context menu control",function()
	assert(rigeda.openLibrary(PRJ))
	local sch = assert(rigeda.openSchematic("top"))
	rigeda.events.subscribe("contextMenu",function(inst,items)
		if inst.comp == "R" then
			for i = #items,1,-1 do
				table.remove(items,i)
			end
			items[#items + 1] = {id = "tune",label = "Tune",action = function(i) i:setProperty("VALUE","tuned") end}
		end
	end,"lib")
	local r = sch:instance("R1")
	local items = sch:contextMenu(r)
	eq(names(items,"id"),"tune","a listener replaces the items")
	items[1].action(r)
	eq(r.properties.VALUE,"tuned","the action ran")
end)

test("menus: paths, a submenu for each plugin, right click submenus",function()
	local gui = rigeda.gui
	local function at(menu,owner,title) return table.concat(gui.placeOf({menu = menu,owner = owner,ownerTitle = title}),">") end
	eq(at("&View/Grid"),"View>Grid","a path: the top menu and a submenu")
	eq(at("view"),"View","a top menu by name, & and case aside")
	eq(at(nil),"Tools","no path, not a plugin: Tools")
	eq(at("Reports"),"Reports","a new top menu")
	eq(at(nil,"waves","Waveforms"),"Tools>Waveforms","a plugin's item: its own submenu")
	eq(at("&Tools","waves","Waveforms"),"Tools>Waveforms","a plugin's Tools item too")
	eq(at("Tools/Back annotation","waves","Waveforms"),"Tools>Waveforms>Back annotation","a submenu of its own")
	eq(at("Edit/Pin","waves","Waveforms"),"Edit>Pin","another path is kept")
	eq(at(nil,"x"),"Tools>x","no title: its name")
	-- the recorded item: options
	local n = #gui.menus
	local on = true
	local spec = gui.addMenu("View","Thing",function() end,{shortcut = "Ctrl+K",checked = function() return on end})
	eq(#gui.menus,n + 1,"recorded")
	eq(spec.shortcut,"Ctrl+K","the shortcut")
	eq(spec.checked(),true,"a check mark")
	eq(gui.addMenu("View","Old",nil,"F2").shortcut,"F2","the shortcut as before (a string)")
	table.remove(gui.menus) table.remove(gui.menus)
	-- the plugins' titles
	rigeda.plugins.reset()
	rigeda.config.plugins = {{name = "mt",path = OUT.."/mtplugin"}}
	files.mkdirs(OUT.."/mtplugin")
	files.writeFile(OUT.."/mtplugin/init.lua",[[return {_DESCRIPTION = "Menu test: a plugin", requires = {},
		init = function(R) R.gui.addMenu(nil, "Go", function() end)
			R.events.subscribe("contextMenu", function(inst, items)
				items[#items + 1] = {label = "Mine", action = function() end}
				items[#items + 1] = {label = "At the top", path = "", action = function() end}
				items[#items + 1] = {label = "Deeper", path = "Menu test/More", action = function() end}
			end, "mt")
		end}]])
	eq(#rigeda.loadPlugins(),0,"loaded")
	eq(rigeda.plugins.title("mt"),"Menu test","the title: the description before the colon")
	local mine
	for _,sp in ipairs(gui.menus) do if sp.owner == "mt" then mine = sp end end
	eq(table.concat(gui.placeOf(mine),">"),"Tools>Menu test","its item in Tools > Menu test")
	-- right click: the plugin's items are marked as its own
	assert(rigeda.openLibrary(PRJ))
	local sch = assert(rigeda.openSchematic("top"))
	local items = sch:contextMenu(sch:instances()[1])
	local byLabel = {}
	for _,it in ipairs(items) do byLabel[it.label] = it end
	eq(byLabel.Mine.owner,"mt","marked with the plugin")
	eq(byLabel.Delete and byLabel.Delete.owner,nil,"the core's item: not marked")
	local tree = gui.contextItems(items)
	local top,sub = {},nil
	for _,e in ipairs(tree) do
		top[#top + 1] = e.label
		if e.sub and e.label == "Menu test" then sub = e.sub end
	end
	check(table.concat(top,","):find("Delete",1,true),"the core's items at the top")
	check(table.concat(top,","):find("At the top",1,true),"path \"\": at the top")
	check(sub,"the plugin's submenu")
	local inner = {}
	for _,e in ipairs(sub or {}) do inner[#inner + 1] = e.label end
	eq(table.concat(inner,","),"Mine,More","in it: its item, then the submenu its path gives")
	local only = gui.contextItems({{label = "A",owner = "mt",ownerTitle = "Menu test"},
		{label = "B",owner = "mt",ownerTitle = "Menu test"}})
	eq(#only == 2 and only[1].label..only[2].label,"AB","all of the menu in one plugin's submenu: shown without it")
	rigeda.plugins.unload("mt")
	for _,sp in ipairs(gui.menus) do check(sp.owner ~= "mt","unloaded: its menu item gone") end
	rigeda.plugins.reset()
end)

------------------------------------------------------------------------------------------------------------------------
-- Phase 2: undo, placement data, library updates, labels, editing with the mouse

local GUIFW = require("lua-gl.guifw")
local editor = require("rigeda.editor")

-- Mouse on the canvas of the open schematic, in database coordinates
local function cv() return rigeda.schematic().cnvobj end
local function scr(x,y) return cv():dCoor2sCoor(x,y) end
local function mbutton(b,p,x,y,st)
	local sx,sy = scr(x,y)
	GUIFW.button(cv(),b,p,sx,sy,st or {})
end
local function press(x,y,st) mbutton(cv().MOUSE.BUTTON1,1,x,y,st) end
local function release(x,y,st) mbutton(cv().MOUSE.BUTTON1,0,x,y,st) end
local function click(x,y,st) press(x,y,st) release(x,y,st) end
local function rclick(x,y) mbutton(cv().MOUSE.BUTTON3,1,x,y) mbutton(cv().MOUSE.BUTTON3,0,x,y) end
local function moveTo(x,y)
	local sx,sy = scr(x,y)
	GUIFW.motion(cv(),sx,sy,{})
end
local function pos(inst,port)
	local x,y = inst:port(port):position()
	return x..","..y
end
local function tf(inst)
	local t = inst:transform()
	return t and table.concat(t,",") or "nil"
end
local function netOf(sch,inst,port,nets)
	local p = inst:port(port)
	for _,n in ipairs(nets or sch:nets()) do
		for _,q in ipairs(n.ports) do
			if q.id == p.id then
				return n
			end
		end
	end
end

-- True when the two ports are on the same net
local function joined(sch,i1,p1,i2,p2)
	local nets = sch:nets()
	return netOf(sch,i1,p1,nets) == netOf(sch,i2,p2,nets)
end

local function freshSchematic(name)
	local prj = assert(rigeda.openLibrary(PRJ))
	if not prj:component(name) then
		assert(prj:newSchematic(name))
	end
	return assert(rigeda.openSchematic(name)),prj
end

test("undo",function()
	local sch = freshSchematic("undo")
	local r = assert(sch:place("basic","R",nil,100,100))
	-- its component.lua alone gives a new part its default values and the reference <prefix>?
	eq(r.ref,"R?","placed: the reference R? (component.lua: prefix)")
	eq(r.properties.VALUE,"1k","placed: the default value (component.lua: properties)")
	r:setRef("R1")
	r:setProperty("VALUE","22k")
	eq(r:propertyTexts()[2].data.text,"22k","text before undo")
	check(sch:undoLast(),"undo property")
	eq(r.properties.VALUE,"1k","property undone: the default again")
	eq(r:propertyTexts()[2].data.text,"1k","text undone")
	check(sch:undoLast(),"undo ref")
	eq(r.ref,"R?","ref undone: R? again")
	check(sch:undoLast(),"undo placement")
	eq(#sch:instances(),0,"placement undone")
	eq(#sch.cnvobj.drawn.obj,0,"objects removed")
	check(sch:redoLast(),"redo placement")
	eq(#sch:instances(),1,"placement redone")
	eq(pos(r,"A"),"100,140","same ports after redo")
	sch:redoLast()
	sch:redoLast()
	eq(r.properties.VALUE,"22k","property redone")
	eq(r.ref,"R1","ref redone")
	check(not sch:redoLast(),"nothing more to redo")
	-- remove and undo
	sch:remove(r)
	eq(#sch:instances(),0,"removed")
	sch:undoLast()
	eq(#sch:instances(),1,"remove undone")
	eq(sch:instances()[1],r,"the same instance object")
	-- a new change clears redo
	sch:undoLast()
	check(sch.undo:canRedo(),"redo available")
	local g = assert(sch:place("basic","GND",nil,0,0))
	check(not sch.undo:canRedo(),"a new change clears redo")
	eq(#sch:instances(),2,"the instance and the new one")
	eq(sch:instances()[2],g,"the new instance")
end)

test("placement data",function()
	local sch = freshSchematic("place")
	local r = assert(sch:place("basic","R",nil,200,100))
	eq(tf(r),"1,0,0,1,200,100","transform after placing")
	editor.detach()
	editor.attach()
	editor.select({{kind = "instance",inst = r}})
	check(editor.key("rotate"),"rotate in place")
	eq(tf(r),"0,-1,1,0,200,100","rotated 90 around the middle (the origin here)")
	eq(pos(r,"A"),"160,100","port A rotated")
	check(editor.key("flipH"),"flip")
	eq(tf(r),"0,1,1,0,200,100","flipped")
	sch:undoLast()
	sch:undoLast()
	eq(tf(r),"1,0,0,1,200,100","undone twice")
	-- the save keeps it
	assert(sch:save())
	sch = assert(rigeda.openSchematic("place"))
	eq(tf(sch:instances()[1]),"1,0,0,1,200,100","transform after reopening")
end)

test("linked update",function()
	-- A copy of the library that the test changes
	local LC = OUT.."/libcopy"
	files.removeTree(LC)
	assert(files.copyTree(LIBDIR,LC))
	local prj = assert(rigeda.openLibrary(PRJ))
	if not prj:library("lc") then
		assert(prj:addLibrary{name = "lc",path = LC,pathMode = "relative",componentMode = "linked"})
		assert(prj:save())
	end
	local sch = freshSchematic("linked")
	local r = assert(sch:place("lc","R",nil,100,100))
	assert(sch:place("basicE","R",nil,300,100))
	r:setRef("R1")
	r:setProperty("VALUE","5k")
	editor.detach()
	editor.attach()
	editor.select({{kind = "instance",inst = r}})
	editor.key("rotate")
	local before = pos(r,"A")
	assert(sch:wire{0,0,100,0})
	assert(sch:wire{100,0,tonumber(before:match("^(%-?%d+)")),tonumber(before:match(",(%-?%d+)$"))})
	assert(sch:save())
	-- Change the library symbol: a wider body and the value text elsewhere; the ports stay
	symbols.write(LC.."/R/symbol.dia",{
		rects = {{-15,-20,15,20}},
		pins = {{name = "A",0,20,0,40},{name = "B",0,-20,0,-40}},
		texts = {{20,10,"$(ref)"},{-60,0,"$(VALUE)"}},
	})
	sch = assert(rigeda.openSchematic("linked"))
	local r2 = sch:instance("R1")
	eq(#sch.updated,1,"one instance updated")
	eq(sch.updated[1],r2,"the linked one")
	check(sch.dirty,"dirty after an update")
	eq(tf(r2),"0,-1,1,0,100,100","placement kept")
	eq(pos(r2,"A"),before,"port kept")
	eq(r2.properties.VALUE,"5k","properties kept")
	local texts = r2:propertyTexts()
	eq(texts[2].data.text,"5k","texts filled")
	local net = netOf(sch,r2,"A")
	check(net and #net.wires > 0,"the wire is still on port A")
	-- the rectangle is the new one
	local w
	for _,o in ipairs(r2:shapes()) do
		if o.shape == "RECT" then w = math.abs(o.y[2]-o.y[1]) end
	end
	eq(w,30,"new body (rotated: its width is along y)")
	-- embedded ones are not updated
	local e2
	for _,i in ipairs(sch:instances()) do if i.embedded then e2 = i end end
	check(e2 and not tu.inArray(sch.updated,e2),"embedded instance not updated")
	-- the update can be undone? no: it is part of opening
	check(not sch.undo:canUndo(),"opening is not undoable")
	-- the update from the context menu
	assert(sch:save())
	symbols.write(LC.."/R/symbol.dia",{
		rects = {{-10,-20,10,20}},
		pins = {{name = "A",0,20,0,40},{name = "B",0,-20,0,-40}},
		texts = {{20,10,"$(ref)"},{20,-10,"$(VALUE)"}},
	})
	local items = sch:contextMenu(r2)
	for _,it in ipairs(items) do
		if it.id == "update" then it.action(r2) end
	end
	for _,o in ipairs(r2:shapes()) do
		if o.shape == "RECT" then w = math.abs(o.y[2]-o.y[1]) end
	end
	eq(w,20,"updated from the menu")
	sch:undoLast()
	for _,o in ipairs(r2:shapes()) do
		if o.shape == "RECT" then w = math.abs(o.y[2]-o.y[1]) end
	end
	eq(w,30,"menu update undone")
	eq(tf(r2),"0,-1,1,0,100,100","placement after undo")
end)

test("labels and ports",function()
	local sch = freshSchematic("labels")
	local v = assert(sch:place("basic","V",nil,0,100))
	local r = assert(sch:place("basic","R",nil,300,100))
	v:setRef("V1") r:setRef("R1")
	-- two wires not connected to each other, joined by labels with the same name
	assert(sch:wire{0,140,0,200,100,200})
	assert(sch:wire{300,140,300,200,200,200})
	check(not joined(sch,v,"P",r,"A"),"separate before labels")
	assert(sch:label("in",100,200))
	assert(sch:label("in",200,200))
	check(joined(sch,v,"P",r,"A"),"joined by labels")
	eq(netOf(sch,v,"P"):name(),"in","net name from the label")
	-- a port of the schematic
	assert(sch:wire{0,60,0,0})
	assert(sch:label("gnd",0,0,"port"))
	local ng = netOf(sch,v,"N")
	eq(ng:name(),"gnd","port names the net")
	eq(table.concat(ng.hierPorts,","),"gnd","hierarchical port on the net")
	-- rename
	local lab = sch:labels()[1]
	sch:renameLabel(lab.obj,"vin")
	check(not joined(sch,v,"P",r,"A"),"renaming splits the nets joined by the name")
	eq(netOf(sch,v,"P"):name(),"vin","renamed")
	sch:undoLast()
	check(joined(sch,v,"P",r,"A"),"rename undone")
	-- two names on one net
	assert(sch:label("other",50,200))
	local n = netOf(sch,v,"P")
	eq(table.concat(n.names or {},","),"in,other","two names on one net")
	eq(n:name(),"in","the first name names it")
	-- a label not on a wire names nothing
	assert(sch:label("float",500,500))
	eq(netOf(sch,r,"B"):name():match("^_autoN%d+$") ~= nil,true,"unlabelled net")
	assert(sch:save())
	eq(names(sch.representation:ports()),"gnd","ports of the schematic representation")
end)

test("buses",function()
	local sch = freshSchematic("buses")
	local function res(ref,x)
		local r = assert(sch:place("basic","R",nil,x,200))
		r:setRef(ref)
		return r,r:port("A"):position()
	end
	-- a bus along y = 0 with taps down to resistor pins
	local r1,x1,y1 = res("R1",100)
	local r2,x2,y2 = res("R2",200)
	local r3,x3,y3 = res("R3",300)
	assert(sch:wire{0,0,500,0})
	assert(sch:wire{x1,0,x1,y1})
	assert(sch:wire{x2,0,x2,y2})
	assert(sch:wire{x3,0,x3,y3})
	check(joined(sch,r1,"A",r2,"A") and joined(sch,r1,"A",r3,"A"),"one plain net before the labels")
	local busLabel = assert(sch:label("D[3:0]",450,0))
	assert(sch:label("D1",x1,y1//2))
	assert(sch:label("D[2]",x2,y2//2))
	-- a separate wire named D[1] elsewhere
	local r4,x4,y4 = res("R4",800)
	assert(sch:wire{x4,y4,x4,0})
	assert(sch:label("D[1]",x4,0))
	local nets,buses = sch:nets()
	eq(#buses,1,"one bus")
	local bus = buses[1]
	eq(bus.name,"D[3:0]","the bus name")
	eq(table.concat(bus.signals," "),"D3 D2 D1 D0","its signals")
	local n1,n2 = netOf(sch,r1,"A",nets),netOf(sch,r2,"A",nets)
	eq(n1 and n1:name(),"D1","the tap names its net")
	eq(n2 and n2:name(),"D2","D[2] is D2")
	check(n1 ~= n2,"two taps are two nets")
	eq(netOf(sch,r4,"A",nets),n1,"D[1] elsewhere is the same net as the tap D1")
	eq(netOf(sch,r3,"A",nets),nil,"a pin on a tap without a label is on the bus, in no net")
	eq(bus.ports[1] and bus.ports[1]:fullName(),"R3.A","the pin on the bus")
	eq(bus.nets[3],n1,"the bus's D1 is the tap's net")
	eq(bus.nets[4]:name(),"D0","a signal only in the bus is a net")
	eq(#bus.nets[4].ports,0,"without pins")
	check(n1.buses[1] and n1.buses[1].bus == bus and n1.buses[1].index == 3,"the net knows its bus")
	check(#bus.segments > 0 and #n1.segments > 0,"segments split between the bus and the taps")
	check(tu.inArray(bus.wires,n1.wires[1]),"one connector carries both")
	-- a second name on the bus aliases the signals by position
	local alias = assert(sch:label("A[3:0]",20,0))
	nets,buses = sch:nets()
	eq(#buses,1,"still one bus")
	eq(table.concat(buses[1].names,","),"A[3:0],D[3:0]","with two names")
	n1 = netOf(sch,r1,"A",nets)
	eq(table.concat(n1.labels,","),"A1,D1","D1 is A1")
	sch.cnvobj:removeObj(alias)
	-- the bus label renamed to a plain name: plain names on one wire join
	sch:renameLabel(busLabel,"X")
	nets,buses = sch:nets()
	eq(#buses,0,"no bus")
	n1 = netOf(sch,r1,"A",nets)
	check(n1 == netOf(sch,r2,"A",nets) and n1 == netOf(sch,r3,"A",nets),"all one net")
	eq(table.concat(n1.names or {},","),"D1,D2,X","with the three names")
	-- a bus the taps are not members of: one net with mixed widths (plugins report it)
	sch:renameLabel(busLabel,"{A,B}")
	nets = sch:nets()
	n1 = netOf(sch,r1,"A",nets)
	check(n1 and n1.mixed and n1 == netOf(sch,r3,"A",nets),"mixed widths join, marked mixed")
	sch:undoLast()
	sch:undoLast()
	buses = select(2,sch:nets())
	eq(#buses,1,"the bus is back")
	sch.dirty = false
end)

test("net styles",function()
	local sch,prj = freshSchematic("styles")
	local c = sch.cnvobj
	local r1 = assert(sch:place("basic","R",nil,100,200))
	local x1,y1 = r1:port("A"):position()
	assert(sch:wire{0,600,400,600})
	assert(sch:wire{x1,600,x1,y1})
	assert(sch:label("D[3:0]",380,600))
	assert(sch:label("D1",x1,500))
	local nets,buses = sch:nets()
	local bus = buses[1]
	local n1 = netOf(sch,r1,"A",nets)
	local function styleOf(seg)
		return c.styles and c.styles[seg]
	end
	-- the configuration's default: buses wider
	local bs = styleOf(bus.segments[1])
	check(bs and bs.width == 3,"the bus is drawn wider after the change")
	check(not styleOf(n1.segments[1]),"the tap is not styled")
	-- the project's rules replace the configuration's; attributes from the first rule giving them
	prj.netStyles = {
		{match = "D?",color = {255,0,0}},
		{match = {"X","D*"},width = 2,color = {0,255,0}},
		{bus = false,style = "dashed"},
	}
	sch:applyNetStyles()
	local ts = styleOf(n1.segments[1])
	check(ts and ts.color[1] == 255 and ts.width == 2 and ts.style == "DASHED","the tap: red (first rule), width 2, dashed")
	bs = styleOf(bus.segments[1])
	check(bs and bs.color[2] == 255 and bs.width == 2 and bs.style == nil,"the bus: D* only (D? and bus=false do not)")
	check(styleOf(n1.segments[1]) == styleOf(n1.segments[#n1.segments]),"one attribute table for a net")
	-- every change applies them again
	prj.netStyles = {{match = "D2",width = 4}}
	sch:renameLabel(sch:labels()[2].obj,"D[2]")
	nets = sch:nets()
	n1 = netOf(sch,r1,"A",nets)
	ts = styleOf(n1.segments[1])
	check(ts and ts.width == 4,"renaming the tap restyles it")
	bs = styleOf(bus.segments[1])
	check(bs and bs.width == 3,"the bus: no project rule, the application's applies")
	-- the styles are not saved
	assert(sch:save())
	local text = files.readFile(sch.representation.file)
	check(not text:find("width=4",1,true) and not text:find("width = 4",1,true),"not in the file")
	-- * applies to a wire without a name too (its net's name <netPrefix><number>)
	prj.netStyles = {{match = "*",bus = false,color = {1,2,3}}}
	assert(sch:wire{800,800,900,800})
	local nw = c.drawn.conn[#c.drawn.conn]
	ts = styleOf(nw.segments[1])
	check(ts and ts.color[3] == 3,"* styles a new wire without a name")
	prj.netStyles = {}
	local appRules = rigeda.config.netStyles
	rigeda.config.netStyles = {}
	sch:applyNetStyles()
	check(c.styles == nil or next(c.styles) == nil,"no rules: no styles")
	rigeda.config.netStyles = appRules
end)

test("editor mouse",function()
	local sch = freshSchematic("mouse")
	editor.detach()
	editor.attach()
	-- interactive placement: the origin follows the mouse, a click drops it
	moveTo(300,300)
	local r = assert(editor.place("basic","R"))
	check(editor.busy(),"placing")
	moveTo(400,200)
	eq(pos(r,"A"),"400,240","follows the mouse")
	editor.key("rotate")
	moveTo(410,200)
	click(410,200)
	check(not editor.busy(),"dropped")
	eq(tf(r),"0,-1,1,0,410,200","rotated while placing")
	eq(#editor.selection,1,"the placed instance is selected")
	check(next(sch.cnvobj.highlights or {}) ~= nil,"selection highlighted")
	-- the placement is one undo step
	sch:undoLast()
	eq(#sch:instances(),0,"placement undone in one step")
	sch:redoLast()
	eq(#sch:instances(),1,"redone")
	-- Escape aborts a placement and leaves no undo step
	local count = #sch.undo.undoStack
	moveTo(100,100)
	assert(editor.place("basic","V"))
	moveTo(150,100)
	editor.key("escape")
	eq(#sch:instances(),1,"aborted placement removed")
	eq(#sch.undo.undoStack,count,"no undo step from the aborted placement")
	-- place V at 100,100 with clicks
	moveTo(100,100)
	local v = assert(editor.place("basic","V"))
	click(100,100)
	-- select by clicking: empty space clears, a body selects
	click(700,500)
	eq(#editor.selection,0,"click on nothing clears")
	click(100,100)
	eq(editor.selection[1] and editor.selection[1].inst,v,"click selects V")
	click(410,200,{ctrl = true})
	eq(#editor.selection,2,"ctrl adds")
	click(410,200,{ctrl = true})
	eq(#editor.selection,1,"ctrl removes")
	-- wire mode: from V+ (100,140) to R.B; R rotated: B at 450,200
	editor.key("wire")
	moveTo(100,140)
	click(100,140)
	check(editor.busy(),"drawing a wire")
	moveTo(450,140)
	click(450,140)
	moveTo(450,200)
	click(450,200)
	check(editor.key("escape"),"escape leaves wire mode")
	eq(editor.mode,"select","select mode")
	check(joined(sch,v,"P",r,"B"),"wired with the mouse")
	-- drag V by its body: the wire follows
	click(700,500)
	press(100,100)
	moveTo(110,100)
	moveTo(100,0)
	release(100,0)
	check(not editor.busy(),"drag ended on release")
	eq(tf(v),"1,0,0,1,100,0","V dragged")
	check(joined(sch,v,"P",r,"B"),"still wired after the drag")
	sch:undoLast()
	eq(tf(v),"1,0,0,1,100,100","drag undone")
	sch:redoLast()
	-- drag a property text alone
	local t = v:propertyTexts()[1]
	local tx,ty = t.x[1],t.y[1]
	click(700,500)
	click(tx+2,ty+2)
	eq(editor.selection[1] and editor.selection[1].kind,"instance","a first click on the text selects the instance")
	click(tx+2,ty+2)
	eq(editor.selection[1] and editor.selection[1].kind,"text","the second one the property text")
	press(tx+2,ty+2)
	moveTo(tx+12,ty+2)
	moveTo(tx+42,ty+22)
	release(tx+42,ty+22)
	eq((t.x[1]-tx)..","..(t.y[1]-ty),"40,20","text moved")
	eq(tf(v),"1,0,0,1,100,0","the instance did not move")
	-- label with a click on the wire: it follows the mouse, as it will look, until the click
	moveTo(300,300)
	editor.startLabel("out")
	local following
	for _,o in ipairs(sch.cnvobj.drawn.obj) do
		if o.shape == "TEXT" and o.data.label and o.data.text == "out" then following = o end
	end
	check(following and following.x[1] == 300 and following.y[1] == 300,"the label is drawn at the mouse at once")
	check(editor.busy(),"putting the label")
	moveTo(450,200)
	eq(following.x[1]..","..following.y[1],"450,200","it follows the mouse")
	click(450,200)
	eq(netOf(sch,r,"B"):name(),"out","label put with the mouse")
	eq(editor.mode,"select","back to select")
	eq(editor.selection[1] and editor.selection[1].obj,following,"and selected")
	-- escape takes a label being put away
	local nObjs = #sch.cnvobj.drawn.obj
	editor.startLabel("gone")
	editor.key("escape")
	eq(#sch.cnvobj.drawn.obj,nObjs,"escape: no label")
	eq(editor.mode,"select","escape: select mode")
	sch:undoLast()
	eq(netOf(sch,r,"B"):name(),"_autoN2","undo takes the label put away")
	sch:redoLast()
	-- delete with the key and undo
	click(700,500)
	click(100,0)
	check(editor.key("delete"),"delete")
	eq(sch:instance(v.id),nil,"V deleted")
	sch:undoLast()
	eq(sch:instance(v.id),v,"delete undone")
	-- the right click menu
	local shown
	editor.showContextMenu = function(inst,items) shown = {inst = inst,items = items} end
	rclick(100,0)
	eq(shown and shown.inst,v,"context menu of V")
	check(shown and #shown.items >= 2,"with items")
	-- right click ends a wire without a menu; the wire gets its net style at once (a redraw after the change)
	shown = nil
	local prj = rigeda.library()
	local oldStyles = prj.netStyles
	prj.netStyles = {{match = "*",bus = false,color = {1,2,3}}}
	local wcv = sch.cnvobj
	local refreshes = 0
	wcv.refresh = function(...)
		refreshes = refreshes + 1
		return getmetatable(wcv).__index.refresh(...)
	end
	editor.key("wire")
	moveTo(600,300)
	click(600,300)
	moveTo(700,300)
	refreshes = 0
	rclick(700,300)
	eq(shown,nil,"no menu when ending a wire")
	local st = wcv.styles and wcv.styles[wcv.drawn.conn[#wcv.drawn.conn].segments[1]]
	check(st and st.color[3] == 3,"a wire drawn with the mouse is styled")
	check(refreshes > 0,"and redrawn")
	wcv.refresh = nil
	prj.netStyles = oldStyles
	sch:applyNetStyles()
	editor.showContextMenu = nil
	editor.key("escape")
end)

test("wire segment drag",function()
	local sch = freshSchematic("segdrag")
	editor.detach()
	editor.attach()
	local v = assert(sch:place("basic","V",nil,0,100))
	local r = assert(sch:place("basic","R",nil,300,100))
	assert(sch:wire{0,140,0,200,300,200,300,140})
	click(150,200)
	eq(editor.selection[1] and editor.selection[1].kind,"wire","segment selected")
	press(150,200)
	moveTo(150,210)
	moveTo(150,260)
	release(150,260)
	check(not editor.busy(),"segment drag ended")
	local found
	for _,c in ipairs(sch.cnvobj.drawn.conn) do
		for _,sg in ipairs(c.segments) do
			if sg.start_y == 260 and sg.end_y == 260 then found = true end
		end
	end
	check(found,"the segment is at y=260")
	check(joined(sch,v,"P",r,"A"),"still connected")
	sch:undoLast()
	found = false
	for _,c in ipairs(sch.cnvobj.drawn.conn) do
		for _,sg in ipairs(c.segments) do
			if sg.start_y == 200 and sg.end_y == 200 then found = true end
		end
	end
	check(found,"segment drag undone")
end)

test("canvas hooks survive resets",function()
	local sch = freshSchematic("mouse")
	editor.detach()
	editor.attach()
	local before = #sch.cnvobj.hook
	sch = freshSchematic("undo")
	eq(#sch.cnvobj.hook,before,"hooks added again after the reset")
	moveTo(500,500)
	assert(editor.place("basic","GND"))
	click(500,500)
	check(not editor.busy(),"the editor works after the reset")
end)


------------------------------------------------------------------------------------------------------------------------
-- Phase 3 core: instance texts, copy and paste

test("instance texts",function()
	local sch = freshSchematic("texts")
	local r = assert(sch:place("basic","R",nil,100,100))
	r:setRef("R1")
	r:setProperty("TOL","5%")
	eq(#r:propertyTexts(),2,"texts of the symbol")
	local o = assert(r:addText("tol=$(TOL)"))
	eq(#r:propertyTexts(),3,"text added")
	eq(o.data.text,"tol=5%","added text expanded")
	check(o.group and tu.inArray(o.group,r:shapes()[1]),"the text joins the instance's group")
	r:setProperty("TOL","1%")
	eq(o.data.text,"tol=1%","added text follows the property")
	sch:undoLast()	-- TOL back to 5%
	sch:undoLast()	-- the text
	eq(#r:propertyTexts(),2,"addText undone")
	sch:redoLast()
	eq(#r:propertyTexts(),3,"addText redone")
	local value = r:propertyTexts()[2]
	eq(value.data.format,"$(VALUE)","the value text")
	assert(r:removeText(value))
	eq(#r:propertyTexts(),2,"text removed")
	sch:undoLast()
	eq(#r:propertyTexts(),3,"removeText undone")
	-- saved and opened
	assert(sch:save())
	sch = assert(rigeda.openSchematic("texts"))
	r = sch:instance("R1")
	eq(#r:propertyTexts(),3,"texts back after opening")
	-- moved text and added text survive an update from the library
	local ref = r:propertyTexts()[1]
	sch.cnvobj:move({ref},0,100,true)
	local ry = ref.y[1]
	assert(sch:update(r))
	local texts = r:propertyTexts()
	eq(#texts,3,"texts kept by the update")
	local found
	for _,t in ipairs(texts) do
		if t.data.format == "$(ref)" then found = t end
	end
	eq(found and found.y[1],ry,"moved text stays where it was")
	check(tu.inArray(texts[1].group or {},r:shapes()[1]),"kept texts in the new group")
end)

test("copy and paste",function()
	local sch = freshSchematic("copy")
	local r = assert(sch:place("basic","R",nil,100,100))
	local v = assert(sch:place("basicE","V",nil,0,100))
	r:setRef("R1")
	r:setProperty("VALUE","47k")
	v:setRef("V1")
	assert(sch:wire{0,140,100,140})
	local lab = assert(sch:label("out",100,60))
	local conn = sch.cnvobj.drawn.conn[1]
	local clip = assert(sch:copy{instances = {r,v},objects = {lab},segments = {{conn = conn,seg = 1}}})
	eq(#clip.instances,2,"two instances in the clip")
	eq(#clip.ports,4,"their ports")
	local placed = {}
	rigeda.events.subscribe("placed",function(s,i,info) placed[#placed + 1] = info and info.pasted and "pasted" or "placed" end)
	local insts = assert(sch:paste(clip,400,400))
	eq(#insts,2,"two new instances")
	eq(table.concat(placed,","),"pasted,pasted","placed events with pasted")
	local r2 = insts[1]
	check(r2.id ~= r.id,"new id")
	eq(r2.properties.VALUE,"47k","properties copied")
	eq(r2.ref,"R1","reference copied (renumbering is for the library plugin)")
	eq(#r2:propertyTexts(),2,"texts")
	eq(r2:propertyTexts()[2].data.text,"47k","texts filled")
	eq(#sch:instances(),4,"four instances")
	check(joined(sch,insts[1],"A",insts[2],"P"),"the copied wire joins the copies")
	check(not joined(sch,insts[1],"A",r,"A"),"not joined to the originals")
	eq(#sch:labels(),2,"label copied")
	local rx,ry = r:port("A"):position()
	local px,py = r2:port("A"):position()
	eq((px-rx)..","..(py-ry),(400-clip.x)..","..(400-clip.y),"moved by the paste offset")
	check(r2:transform(),"placement of the copy")
	-- one undo removes the paste
	sch:undoLast()
	eq(#sch:instances(),2,"paste undone")
	eq(#sch:labels(),1,"label paste undone")
	sch:redoLast()
	eq(#sch:instances(),4,"paste redone")
	-- into another schematic: the embedded copy comes along
	assert(sch:save())
	local other = freshSchematic("pasted")
	files.removeTree(other:embeddedFolder())
	local got = assert(other:paste(clip,0,0))
	eq(#other:instances(),2,"pasted in another schematic")
	check(files.isFile(files.join(other:embeddedFolder(),"basicE/V/component.lua")),"embedded copy made")
	check(got[2]:component(),"embedded instance finds its component")
	assert(other:save())
	other = assert(rigeda.openSchematic("pasted"))
	eq(#other:instances(),2,"saved and opened")
end)

test("copy and paste with the editor",function()
	local sch = freshSchematic("copy2")
	editor.detach()
	editor.attach()
	local r = assert(sch:place("basic","R",nil,100,100))
	r:setRef("R1")
	editor.select({{kind = "instance",inst = r}})
	check(editor.key("copy"),"copy")
	check(editor.clipboard,"clipboard set")
	moveTo(300,300)
	check(editor.key("paste"),"paste")
	check(editor.busy(),"the paste follows the mouse")
	moveTo(400,300)
	editor.key("rotate")
	click(400,300)
	check(not editor.busy(),"dropped")
	eq(#sch:instances(),2,"pasted")
	eq(#editor.selection,1,"the paste is selected")
	local p = editor.selection[1].inst
	check(p ~= r,"a new instance")
	eq(tf(p):match("^(%-?%d+,%-?%d+,%-?%d+,%-?%d+)"),"0,-1,1,0","rotated while pasting")
	-- Esc aborts a paste
	moveTo(600,300)
	editor.key("paste")
	editor.key("escape")
	eq(#sch:instances(),2,"aborted paste leaves nothing")
	-- cut
	editor.select({{kind = "instance",inst = p}})
	check(editor.key("cut"),"cut")
	eq(#sch:instances(),1,"cut removes")
	moveTo(500,500)
	editor.key("paste")
	click(500,500)
	eq(#sch:instances(),2,"pasted after a cut")
	sch:undoLast()
	eq(#sch:instances(),1,"one undo for the paste")
end)


------------------------------------------------------------------------------------------------------------------------
-- Phase 3: library code with the basic library, the properties and project manager plugins

local STDLIB = files.abs("../libs/basic")
local PLUGINDIR = files.abs("../plugins")

-- Load the properties and project manager plugins (settings of the project manager: s)
local OFFERED = OUT.."/offeredlib"	-- a copy of the basic library, in another folder than the project's "std"
local function loadPhase3Plugins(s)
	rigeda.config.plugins = {
		{name = "properties",path = PLUGINDIR.."/properties"},
		{name = "projectmanager",path = PLUGINDIR.."/projectmanager",settings = s or {}},
		{name = "netlister",path = PLUGINDIR.."/netlister"},
	}
	rigeda.config._DIR = OUT
	local failures = rigeda.loadPlugins()
	assert(#failures == 0,table.concat(failures,"\n"))
	return rigeda.plugins.get("properties"),rigeda.plugins.get("projectmanager"),rigeda.plugins.get("netlister")
end

-- A project with the basic library as "std"
local function stdProject()
	local prj = assert(rigeda.openLibrary(PRJ))
	if not prj:library("std") then
		assert(prj:addLibrary{name = "std",path = STDLIB,pathMode = "relative",componentMode = "linked"})
		assert(prj:save())
	end
	return prj
end

test("basic library",function()
	loadPhase3Plugins()
	local prj = stdProject()
	local lib = prj:library("std")
	eq(names(lib:components()),"C,D,E,F,G,GND,H,I,L,NMOS,NMOS3,NPN,PMOS,PMOS3,PNP,R,SPICE,V","components")
	eq(table.concat(lib:pinTypes(),","),"passive,input,output,bidirectional,power,unspecified","pin types")
	for _,c in ipairs(lib:components()) do
		check(not c.error,c.name.." component.lua loads")
		check(c:description() ~= "",c.name.." has a description")
		local rep = c:defaultRepresentation()
		local ports = {}
		for _,p in ipairs(rep:ports()) do
			ports[p.name] = p
			check(p.x % 10 == 0 and p.y % 10 == 0,c.name.." port "..p.name.." on the grid")
		end
		for _,pin in ipairs(c:pins()) do
			check(ports[pin.port],c.name.." pin "..pin.number.." has its port "..tostring(pin.port))
			check(tu.inArray(lib:pinTypes(),pin.type),c.name.." pin "..pin.number.." type "..tostring(pin.type))
		end
		eq(#c:pins(),#rep:ports(),c.name.." one pin per port")
		local formats = {}
		for _,o in ipairs(tu.s2tr(rep:drawing()).obj) do
			if o.shape == "TEXT" and o.data and o.data.format then
				formats[#formats + 1] = o.data.format
			end
		end
		local all = table.concat(formats," ")
		for _,d in ipairs(c:propertyDefs()) do
			if d.visible then
				check(all:find("$("..d.name..")",1,true),c.name.." shows "..d.name)
			end
		end
		if c.name ~= "GND" and c.name ~= "SPICE" then
			check(all:find("$(ref)",1,true),c.name.." shows its reference")
		end
	end
end)

test("library code",function()
	files.removeTree(OFFERED)
	assert(files.copyTree(STDLIB,OFFERED))
	local _,L = loadPhase3Plugins{libraries = {{name = "offered",path = "offeredlib"},{name = "same",path = STDLIB}}}
	stdProject()
	local warnings = {}
	rigeda.events.subscribe("message",function(level,text)
		if level == "warning" then warnings[#warnings + 1] = text end
	end,"test")
	local sch,prj = freshSchematic("lib3")
	local r1 = assert(sch:place("std","R",nil,100,100))
	eq(r1.ref,"R?","the library gives the reference prefix, not a number")
	eq(r1.properties.VALUE,"1k","default property")
	eq(r1.properties.TC1,nil,"empty defaults are not set")
	eq(r1:propertyTexts()[2].data.text,"1k","value shown")
	r1:setRef("R1")
	local r2 = assert(sch:place("std","R",nil,200,100))
	eq(r2.ref,"R?","no number on placing")
	local v = assert(sch:place("std","V",nil,0,100))
	eq(v.ref,"V?","own prefix")
	eq(v:propertyTexts()[2].data.text,"DC 0","format of the definition")
	local g = assert(sch:place("std","GND",nil,0,0))
	eq(g.ref,"#GND?","ground reference")
	eq(#warnings,0,"no warnings yet")
	-- pins and types
	eq(names(v:pins(),"number"),"1,2","pin numbers")
	eq(names(v:pins()),"+,-","pin names")
	eq(v:pin("2").port.name,"N","pin by number")
	eq(v:pin("+").number,"1","pin by name")
	eq(v:port("P"):type(),"passive","port type")
	eq(g:port("G"):type(),"power","power pin")
	eq(v:port("N"):pin().name,"-","pin of a port")
	eq(r1:prefix(),"R","prefix")
	eq(r1:library().name,"std","library of an instance")
	-- ground names its net
	local gx,gy = g:port("G"):position()
	local nx,ny = v:port("N"):position()
	assert(sch:wire{gx,gy,nx,ny})
	eq(v:port("N"):net():name(),"0","ground net")
	check(v:port("P"):net():name() ~= "0","other nets keep numbers")
	local lab = assert(sch:label("vdd",nx,ny))
	eq(v:port("N"):net():name(),"vdd","a label wins over the ground name")
	sch.cnvobj:removeObj(lab)
	-- undo of a placement takes the properties and the reference with it
	local r3 = assert(sch:place("std","R",nil,300,100))
	eq(r3.properties.VALUE,"1k","r3")
	sch:undoLast()
	eq(#sch:instances(),4,"placement undone at once")
	-- the project manager's reference check: a reference set that another instance has
	r2:setRef("R1")
	eq(#warnings,1,"a repeated reference is reported")
	check(warnings[1] and warnings[1]:find("R1 is already used",1,true),"the warning names it")
	sch:undoLast()
	eq(r2.ref,"R?","undone")
	eq(#warnings,1,"no warning while undoing")
	-- paste: the copy keeps the reference, and it is reported
	local clip = assert(sch:copy{instances = {r1}})
	local got = assert(sch:paste(clip,500,500))
	eq(got[1].ref,"R1","pasted copy keeps its reference")
	eq(#warnings,2,"the pasted repeated reference is reported")
	eq(got[1].properties.VALUE,"1k","pasted properties")
	local rep = L.repeatedReferences(sch)
	eq(rep.R1 and #rep.R1,2,"repeated references")
	eq(#L.sameReference(r1),1,"same reference")
	-- annotate (the project manager's numbering): the first of a repeated reference (top first) keeps it
	eq(L.annotate(sch),4,"references for R?, V?, #GND? and the repeated R1")
	eq(got[1].ref,"R1","top first keeps R1")
	eq(r1.ref,"R2","the repeated one gets a free number")
	eq(r2.ref,"R3","R? numbered")
	eq(v.ref,"V1","own prefix numbered")
	eq(g.ref,"#GND1","ground numbered")
	eq(#warnings,2,"no warnings while annotating")
	check(next(L.repeatedReferences(sch)) == nil,"no repeated references")
	r2:setRef("R?")
	eq(L.annotate(sch),1,"one reference set")
	eq(r2.ref,"R3","lowest free number")
	r1:setRef("R7")
	local n = L.annotate(sch,{all = true})
	eq(n,1,"renumbered all: only R7 changes")
	eq(r1.ref,"R2","R7 back to R2")
	sch:undoLast()
	eq(r1.ref,"R7","annotation undone at once")
	rigeda.events.unsubscribeOwner("test")
	-- offered libraries
	local offered
	for _,l in ipairs(L.libraries()) do
		if l.name == "offered" then offered = l end
	end
	check(offered and not offered.inProject,"configured library offered")
	local same
	for _,l in ipairs(L.libraries()) do
		if l.name == "same" then same = l end
	end
	check(not same,"a configured library the project has (same folder) is not offered again")
	eq(#L.components("offered"),18,"its components")
	check(L.component("offered","C"),"component of an offered library")
	editor.detach()
	editor.attach()
	moveTo(400,0)
	local no,nowhy = L.place("offered","C")
	check(not no and nowhy:find("needs pathMode",1,true),"adding it without saying how it is kept: refused")
	local c = assert(L.place("offered","C",nil,{pathMode = "relative",componentMode = "linked"}))
	click(400,0)
	check(prj:library("offered"),"library added to the project")
	eq(assert(data.loadTable(files.join(PRJ,"library.data.lua"))).libraries[#prj:libraries()-1].name,"offered",
		"saved in the library's data file")
	eq(c.ref,"C?","placed from the offered library")
	eq(L.component("offered","R"):description(),"Resistor","an offered library's component describes itself")
	-- right click menus from menu.lua
	local MC = OUT.."/menulib"
	files.removeTree(MC)
	assert(files.copyTree(STDLIB,MC))
	files.writeFile(MC.."/menu.lua",[[return function(inst, items, R)
		items[#items + 1] = {id = "libitem", label = "From the library", action = function() end}
	end]])
	files.writeFile(MC.."/R/menu.lua",[[return function(inst, items, R)
		for i = #items, 1, -1 do
			if items[i].id == "delete" then table.remove(items, i) end
		end
		items[#items + 1] = {id = "compitem", label = "From the component", action = function(i) i:setProperty("VALUE", "menu") end}
	end]])
	assert(prj:addLibrary{name = "menulib",path = MC,pathMode = "relative",componentMode = "linked"})
	local mr = assert(sch:place("menulib","R",nil,600,100))
	local mv = assert(sch:place("menulib","V",nil,700,100))
	eq(names(sch:contextMenu(mr),"id"),"update,libitem,compitem","library and component menus")
	eq(names(sch:contextMenu(mv),"id"),"delete,update,libitem","library menu only")
	local items = sch:contextMenu(mr)
	items[3].action(mr)
	eq(mr.properties.VALUE,"menu","component menu action")
	prj:removeLibrary("menulib")
	prj:removeLibrary("offered")
	assert(prj:save())
	-- a library's environment: what library.lua defines, its components' files can use
	local EL = OUT.."/envlib"
	files.removeTree(EL)
	assert(files.copyTree(STDLIB,EL))
	files.writeFile(EL.."/library.lua",[[
function twoPins(a, b)		-- for the components' component.lua
	return {{number = "1", name = a, port = "1", type = "passive"}, {number = "2", name = b, port = "2", type = "passive"}}
end
return {events = {placed = function(sch, inst) inst:setProperty("TOUCHED", "yes") end}}]])

			local rtext = files.readFile(EL.."/R/component.lua")
	files.writeFile(EL.."/R/component.lua",(rtext:gsub("\n\tpins = %b{},","\n\tpins = twoPins(\"left\", \"right\"),",1)))
	local asked = 0
	local keepAsker = rigeda.trustAsker
	rigeda.trustAsker = function() asked = asked + 1 return true end
	assert(prj:addLibrary{name = "envlib",path = EL,pathMode = "relative",componentMode = "linked"})
	local er = assert(sch:place("envlib","R",nil,800,100))
	eq(names(er:pins()),"left,right","component.lua worked out its pins with the library's function")
	eq(er.properties.TOUCHED,"yes","the library's placed event ran")
	eq(asked,0,"library code runs without asking")
	-- a library.lua with no events returns nothing: its functions are still its components' environment
	files.writeFile(EL.."/library.lua",[[
function twoPins(a, b)
	return {{number = "1", name = a, port = "1"}, {number = "2", name = b, port = "2"}}
end]])
	local elib = assert(rigeda.library():library("envlib"))
	elib:refresh()
	eq(names(elib:component("R"):pins()),"left,right","library.lua returning nothing: its function still works")
	eq(next(elib:code()),nil,"and it has no hooks")
	prj:removeLibrary("envlib")
	-- askLibraryTrust set and the answer no: the library's code does not run; its components still describe themselves
	local UT = OUT.."/untrusted"
	files.removeTree(UT)
	assert(files.copyTree(STDLIB,UT))
	rigeda.config.askLibraryTrust = true
	rigeda.trustAsker = function() asked = asked + 1 return false end
	local ut = assert(prj:addLibrary{name = "ut",path = UT,pathMode = "relative",componentMode = "linked"})
	local ur = assert(sch:place("ut","R",nil,800,200))
	rigeda.config.askLibraryTrust = nil
	rigeda.trustAsker = keepAsker
	eq(asked,1,"asked once")
	eq(ur.ref,"R?","its reference prefix (component.lua)")
	eq(ur.properties.VALUE,"1k","its defaults")
	eq(#ur:pins(),2,"its pins")
	eq(ut:component("R"):description(),"Resistor","its description")
	eq(ut:pinTypes()[1],"passive","its data file is read (data, not code)")
	eq(next(ut:code()),nil,"its code did not run")
	check(not tu.inArray(rigeda.config.trustedLibraries or {},files.norm(UT)),"not remembered")
	prj:removeLibrary("ut")
	assert(prj:save())
	-- trusting writes only the trusted list to the user file
	local uf = OUT.."/trustuser.lua"
	local keep = rigeda.config._SAVEFILE
	rigeda.config._SAVEFILE = uf
	assert(rigeda.trust(UT))
	local saved = assert(data.load(uf))
	check(tu.inArray(saved.trustedLibraries,files.norm(UT)),"trusted folder saved")
	eq(saved.plugins,nil,"the plugin list is not written")
	rigeda.config._SAVEFILE = keep
end)

test("properties plugin",function()
	local PP = loadPhase3Plugins()
	stdProject()
	local sch = freshSchematic("props3")
	local r = assert(sch:place("std","R",nil,100,100))
	local rows = PP.rows(r)
	eq(names(rows),"ref,VALUE,TC1,TC2","rows: reference, then the definitions")
	eq(tostring(rows[1].shown)..tostring(rows[2].shown)..tostring(rows[3].shown),"truetruefalse","shown")
	eq(rows[2].format,"$(VALUE)","format")
	eq(rows[3].def.description,"First order temperature coefficient","definition")
	-- values
	PP.setValue(r,"VALUE","10k")
	eq(r.properties.VALUE,"10k","value set")
	PP.setValue(r,"ref","RX")
	eq(r.ref,"RX","reference set")
	PP.setValue(r,"TC1","")
	eq(r.properties.TC1,nil,"empty removes")
	-- show and format
	PP.setValue(r,"TC1","0.01")
	local t = assert(PP.setShown(r,"TC1",true))
	eq(t.data.text,"0.01","shown with $(TC1)")
	eq(PP.rows(r)[3].shown,true,"row shown")
	local vt = PP.rows(r)[2].text
	local x,y = vt.x[1],vt.y[1]
	local nt = assert(PP.setFormat(r,"VALUE","R=$(VALUE)"))
	eq(nt.data.text,"R=10k","new format")
	eq(nt.x[1]..","..nt.y[1],x..","..y,"same place")
	local function ownTexts(i) local n = 0 for _,o in ipairs(i:propertyTexts()) do if not o.data.slot then n = n + 1 end end return n end
	eq(ownTexts(r),3,"no extra text (ref, value, TC1; the slots aside)")
	sch:undoLast()
	eq(PP.rows(r)[2].format,"$(VALUE)","format change undone at once")
	assert(PP.setShown(r,"TC1",false))
	eq(PP.rows(r)[3].shown,false,"hidden")
	-- extra properties
	check(not PP.addProperty(r,"bad name","x"),"bad name refused")
	assert(PP.addProperty(r,"NOTE","hi"))
	eq(PP.rows(r)[5].name,"NOTE","extra property after the definitions")
	PP.setShown(r,"NOTE",true)
	PP.removeProperty(r,"NOTE")
	eq(r.properties.NOTE,nil,"property removed")
	eq(ownTexts(r),2,"its text removed")
	sch:undoLast()
	eq(r.properties.NOTE,"hi","removal undone at once")
	eq(ownTexts(r),3,"text back")
	-- the choice of shown properties is saved
	assert(sch:save())
	sch = assert(rigeda.openSchematic("props3"))
	r = sch:instance("RX")
	eq(PP.rows(r)[5].shown,true,"shown after opening")
end)


------------------------------------------------------------------------------------------------------------------------
-- Drawing documents and the drawing tools

test("properties plugin: pins, texts, shapes, groups",function()
	local PP = loadPhase3Plugins()
	local prj = stdProject()
	local d = assert(rigeda.openSchematic(prj:library("std"):component("NMOS"):representation("symbol")))
	editor.detach() editor.attach()
	local c = d.cnvobj
	local gate,ref,shape
	for _,o in ipairs(c.drawn.obj) do
		if o.port and o.port[1] and o.port[1].name == "G" then gate = o end
		if o.shape == "TEXT" and o.data and o.data.format == "$(ref)" then ref = o end
		if not shape and o.shape == "LINE" and not (o.port and o.port[1]) then shape = o end
	end
	-- a pin
	editor.select({{kind = "object",obj = gate}})
	local it,n = PP.item()
	local title,rows = PP.itemRows(d,it,n)
	eq(title,"Pin G","a pin: its title")
	local byName = {}
	for _,r in ipairs(rows) do byName[r.name] = r end
	eq(byName.Name.value.."|"..byName.Number.value.."|"..byName.Type.value,"G|2|passive","its name, number and type")
	check(byName.Position and byName.Position.value:find(","),"its position")
	check(byName.Name.set and byName.Name.setShown,"the name editable, and whether it is shown")
	assert(byName.Name.set("GATE"))
	eq(gate.port[1].name,"GATE","renamed")
	d:undoLast()
	eq(gate.port[1].name,"G","renaming undone")
	-- a property text: its format
	editor.select({{kind = "object",obj = ref}})
	title,rows = PP.itemRows(d,PP.item())
	eq(title.."|"..rows[1].value,"Property text|$(ref)","a property text: its format")
	assert(rows[1].set("$(ref)!"))
	eq(ref.data.format,"$(ref)!","changed")
	d:undoLast()
	eq(ref.data.format,"$(ref)","undone")
	-- a shape
	editor.select({{kind = "object",obj = shape}})
	title,rows = PP.itemRows(d,PP.item())
	eq(title.."|"..rows[1].value,"Line|Line","a shape: its kind")
	check(rows[2].name == "Points" and rows[2].value:find(","),"its points")
	check(not rows[1].set,"not editable here")
	-- the group a first click selects, and several items
	local gx,gy = gate.x[1],gate.y[1]
	click((gx + gate.x[2])/2,(gy + gate.y[2])/2)
	title,rows = PP.itemRows(d,PP.item())
	check(title:find("^Group of %d+ items"),"a click on the symbol: its group: "..title)
	local pinsRow
	for _,r in ipairs(rows) do if r.name == "Pins" then pinsRow = r end end
	eq(pinsRow and pinsRow.value,4,"the group's pins")
	editor.select({{kind = "object",obj = shape},{kind = "object",obj = ref}})
	title = PP.itemRows(d,PP.item())
	eq(title,"2 items selected","several items")
	editor.select({})
	d.dirty = false
	-- a symbol's pin: its number and type edited (in the component's component.lua), undone
	local own = prj
	if own:component("pinpart") then files.removeTree(files.join(own.folder,"pinpart")) own:refresh() end
	local _,PMGp = loadPhase3Plugins()
	local pc = assert(PMGp.newComponent(own.name,"pinpart"))
	symbols.write(pc:representation("symbol").file,{rects = {{-20,-20,20,20}},
		pins = {{name = "A",-20,0,-40,0},{name = "B",20,0,40,0}}})
	own:refresh()
	pc = own:component("pinpart")
	eq(pc.manifest.pins,nil,"a new part: its pins follow the symbol")
	local ps = assert(rigeda.openSchematic(pc:representation("symbol")))
	editor.detach() editor.attach()
	local pa
	for _,o in ipairs(ps.cnvobj.drawn.obj) do if o.port and o.port[1] and o.port[1].name == "A" then pa = o end end
	editor.select({{kind = "object",obj = pa}})
	local _,prow = PP.itemRows(ps,PP.item())
	local pby = {}
	for _,r in ipairs(prow) do pby[r.name] = r end
	check(pby.Type.set and pby.Number.set,"a symbol's pin: its number and type editable")
	check(pby.Type.choices and pby.Type.choices[2] == "passive","the type: one of the library's")
	assert(pby.Type.set("input"))
	local pinA
	for _,p in ipairs(ps.component:pins()) do if p.name == "A" then pinA = p end end
	eq(pinA and pinA.type,"input","the type set")
	eq(#ps.component.manifest.pins,2,"the pins are listed in component.lua now")
	local bad,why = pby.Type.set("sideways")
	check(not bad and why:find("not a pin type",1,true),"a type the library does not have: refused")
	assert(pby.Number.set("7"))
	local numA
	for _,p in ipairs(ps.component:pins()) do if p.name == "A" then numA = p.number end end
	eq(numA,"7","the number set")
	bad,why = pby.Number.set("2")
	check(not bad and why:find("is B's",1,true),"a number another pin has: refused")
	ps:undoLast() ps:undoLast()
	eq(ps.component.manifest.pins,nil,"undone twice: the pins follow the symbol again")
	editor.select({})
	ps.dirty = false
	-- a placed part: the whole part shows its properties, the items inside it themselves
	local sch = freshSchematic("propsub")
	local m = assert(sch:place("std","NMOS",nil,0,0))
	m:setRef("M1")
	local mg,mref,mline
	for _,o in ipairs(m:shapes()) do
		if o.port and o.port[1] and o.port[1].name == "G" then mg = o end
		if o.shape == "TEXT" and o.data and o.data.format == "W=$(W)" then mref = o end
		if not mline and o.shape == "LINE" and not (o.port and o.port[1]) then mline = o end
	end
	editor.select({{kind = "instance",inst = m}})
	eq(PP.selected(),m,"the whole part: its properties")
	editor.select({{kind = "part",obj = mg,inst = m}})
	eq(PP.selected(),nil,"one of its pins: not the part's properties")
	title,rows = PP.itemRows(sch,PP.item())
	byName = {}
	for _,r in ipairs(rows) do byName[r.name] = r end
	eq(title,"Pin G  (of M1)","a pin of the part")
	eq(byName.Name.value.."|"..byName.Number.value,"G|2","its name and number, as its symbol has them")
	check(not byName.Name.set,"read only on a placed part")
	eq(byName.Net and byName.Net.value,"(not connected)","the net it is on")
	editor.select({{kind = "text",obj = mref,inst = m}})
	title,rows = PP.itemRows(sch,PP.item())
	eq(title.."|"..rows[1].value.."|"..rows[2].value,"Property text  (of M1)|W=$(W)|W=10u","a property text: its format, what it shows")
	assert(rows[1].set("Width $(W)"))
	eq(mref.data and m:propertyTexts()[1] and (function()
		for _,o in ipairs(m:propertyTexts()) do if o.data.format == "Width $(W)" then return o.data.text end end
	end)(),"Width 10u","the format changed")
	editor.select({{kind = "part",obj = mline,inst = m}})
	title = PP.itemRows(sch,PP.item())
	eq(title,"Line  (of M1)","a shape of the part")
	editor.select({})
	sch.dirty = false
end)

test("annotation slots and annotators",function()
	local _,PMG = loadPhase3Plugins()
	local prj = stdProject()
	local own = prj
	if own:component("slotpart") then files.removeTree(files.join(own.folder,"slotpart")) own:refresh() end
	local comp = assert(PMG.newComponent(own.name,"slotpart",{prefix = "X"}))
	local function writeSymbol(pinY)
		symbols.write(comp:representation("symbol").file,{
			rects = {{-20,-20,20,20}},
			pins = {{name = "A",-20,pinY,-40,pinY},{name = "B",20,0,40,0}},
			texts = {{24,24,"$(ref)"}},
			slots = {{24,8,1},{24,-8,2},{-44,pinY + 6,1,"A"},{-44,pinY + 18,2,"A"},{44,6,1,"B"}},
		})
		own:refresh()
		comp = own:component("slotpart")
	end
	writeSymbol(0)
	-- in the symbol's drawing: the markers
	local d = assert(rigeda.openSchematic(comp:representation("symbol")))
	local marks = {}
	for _,o in ipairs(d.cnvobj.drawn.obj) do
		if o.shape == "TEXT" and o.data and o.data.slot then marks[#marks + 1] = o.data.text end
	end
	table.sort(marks)
	eq(table.concat(marks," "),"<1> <2> <A.1> <A.2> <B.1>","the symbol shows its slots' markers")
	d.dirty = false
	-- placed: the slots are empty
	local sch = freshSchematic("slots1")
	local x = assert(sch:place(own.name,"slotpart",nil,0,0))
	x:setRef("X1")
	local sl = x:slots()
	eq(#sl,5,"the part's slots")
	local function shown()
		local t = {}
		for _,e in ipairs(x:slots()) do t[#t + 1] = (e.pin or "part").."."..e.n.."="..e.obj.data.text end
		table.sort(t)
		return table.concat(t," ")
	end
	eq(shown(),"A.1= A.2= B.1= part.1= part.2=","no annotator: empty")
	-- an annotator fills them
	local A = rigeda.annotators
	assert(A.register("ta",{label = "Test A",text = function(t,slot)
		return (t.inst and t.inst.ref or "?")..":"..(slot.pin or "part").."#"..slot.n
	end}))
	assert(A.register("tb",{label = "Test B",text = function(_,slot) if slot.pin then return "b" end end}))
	assert(A.activate("ta"))
	eq(A.active(),"ta","the active annotator")
	eq(shown(),"A.1=X1:A#1 A.2=X1:A#2 B.1=X1:B#1 part.1=X1:part#1 part.2=X1:part#2","it fills every slot")
	assert(A.activate("tb"))
	eq(shown(),"A.1=b A.2=b B.1=b part.1= part.2=","another: the slots cleared, then its texts only")
	A.deactivate("ta")
	eq(A.active(),"tb","deactivating another one changes nothing")
	A.deactivate()
	eq(shown(),"A.1= A.2= B.1= part.1= part.2=","none: empty again")
	-- an error in an annotator: reported, the slot empty
	assert(A.register("bad",{text = function() error("boom") end}))
	A.activate("bad")
	eq(shown(),"A.1= A.2= B.1= part.1= part.2=","an annotator that fails: empty")
	A.unregister("bad")
	eq(A.active(),nil,"unregistering the active one turns it off")
	-- the property texts' column leaves the slots out
	local t = assert(x:addText("$(VALUE)"))
	eq(t.x[1],24,"a new property text: in the column of $(ref), not by a slot")
	-- update from the library: the symbol's slots (pin A moved down 20)
	A.activate("ta")
	writeSymbol(-20)
	assert(sch:update(x))
	local aY
	for _,e in ipairs(x:slots()) do if e.pin == "A" and e.n == 1 then aY = e.obj.y[1] end end
	eq(#x:slots(),5,"after the update: the symbol's slots, not twice")
	eq(aY,-14,"where the symbol has them now")
	eq(shown(),"A.1=X1:A#1 A.2=X1:A#2 B.1=X1:B#1 part.1=X1:part#1 part.2=X1:part#2","filled again")
	check(#x:propertyTexts() == 7,"the part's own texts kept: $(ref), $(VALUE) and the 5 slots")
	A.deactivate()
	A.unregister("ta") A.unregister("tb")
	-- the slot tool in a drawing: the next free number
	d = assert(rigeda.openSchematic(comp:representation("symbol")))
	editor.detach() editor.attach()
	assert(editor.startSlot("A"))
	click(-60,40)
	local made
	for _,o in ipairs(d.cnvobj.drawn.obj) do
		local osl = o.shape == "TEXT" and o.data and o.data.slot
		if osl and osl.attach and osl.attach.pin == "A" and osl.n == 3 then made = o end
	end
	check(made and made.data.text == "<A.3>","the slot tool: pin A's next slot, its marker")
	check(editor.startSlot(),"a slot of the part")
	editor.key("escape")
	d.dirty = false
	sch.dirty = false
end)

test("annotation slots anywhere; moved labels and net slots keep their point",function()
	local SCH = require("rigeda.schematic")
	local sch = freshSchematic("slotsany")
	editor.detach()
	editor.attach()
	local r = assert(sch:place("std","R",nil,100,0))
	r:setRef("R1")
	local ax,ay = r:port("1"):position()
	local px,py = r:port("2"):position()
	assert(sch:wire{px,py,px+100,py})
	local function own(kind)
		for _,e in ipairs(sch:slots()) do if e.attach.kind == kind then return e end end
	end
	local function put(x,y)
		moveTo(x,y)
		assert(editor.startSlot())
		click(x,y)
	end
	-- put on a wire: the net's; on a pin: the pin's; on the part: the part's; elsewhere: the drawing's
	put(px+60,py)
	put(px,py)
	put(math.floor((ax+px)/2/10)*10,math.floor((ay+py)/2/10)*10)
	put(px+300,py+300)
	eq(#sch:slots(),4,"four slots of the schematic")
	eq(own("net").obj.data.text,"<net.1>","on the wire: the net's")
	eq(own("pin").obj.data.text,"<R1.2.1>","on pin 2 of R1: the pin's")
	eq(own("pin").attach.inst,r.id,"attached to R1 by its id")
	eq(own("instance").obj.data.text,"<R1:1>","on R1: the part's")
	eq(own("drawing").obj.data.text,"<1>","elsewhere: the drawing's")
	-- an annotator is told what each is attached to
	local A = rigeda.annotators
	assert(A.register("tt",{text = function(t,slot)
		return t.kind..":"..tostring(t.name or t.pin or (t.inst and t.inst.ref) or "-")..":"..slot.n
	end}))
	assert(A.activate("tt"))
	local netName = sch:netAt(px+60,py):name()
	eq(own("net").obj.data.text,"net:"..netName..":1","a net slot: its net")
	eq(own("pin").obj.data.text,"pin:2:1","a pin slot")
	eq(own("instance").obj.data.text,"instance:R1:1","a part slot")
	eq(own("drawing").obj.data.text,"schematic:-:1","the drawing's slot: the schematic")
	A.deactivate()
	eq(own("net").obj.data.text,"<net.1>","no annotator: the markers")
	-- attached again from its right click menu
	local items = sch:itemMenu({kind = "object",obj = own("drawing").obj})
	check(items[1] and items[1].label:find("attach to what it is on",1,true),"the slot's right click menu")
	assert(sch:setSlotAttach(own("instance").obj,{kind = "drawing"}))
	eq(#sch:slots(),4,"still four")
	local two = 0
	for _,e in ipairs(sch:slots()) do if e.attach.kind == "drawing" then two = two + 1 end end
	eq(two,2,"two slots of the drawing now")
	sch:undoLast()
	check(own("instance"),"undone: the part's again")
	-- a net label: moved alone, it keeps its point (the net keeps the name), a leader line joins them
	local l = assert(sch:label("OUT",px+40,py))
	eq(sch:netAt(px+60,py):name(),"OUT","the label names the net")
	eq(#sch:leaders(),0,"no leader lines")
	editor.select({{kind = "label",obj = l}})
	moveTo(px+40,py)
	assert(editor.startMove("move"))
	moveTo(px+40,py+30)
	click(px+40,py+30)
	editor.key("escape")
	eq(l.y[1],py+30,"the label's text moved")
	local lx,ly = SCH.anchorOf(l)
	eq(lx..","..ly,(px+40)..","..py,"its point stayed")
	eq(sch:netAt(px+60,py):name(),"OUT","the net keeps the name")
	eq(#sch:leaders(),1,"a leader line to the point")
	sch:undoLast()
	eq(l.y[1]..","..select(2,SCH.anchorOf(l)),py..","..py,"undone")
	sch:redoLast()
	eq(l.y[1]..","..select(2,SCH.anchorOf(l)),(py+30)..","..py,"redone")
	-- moved with the wire it is on: the point goes with the wire
	local conn = sch.cnvobj.drawn.conn[1]
	editor.select({{kind = "wire",conn = conn,seg = 1},{kind = "label",obj = l}})
	moveTo(px+50,py)
	assert(editor.startMove("move"))
	moveTo(px+50,py+100)
	click(px+50,py+100)
	editor.key("escape")
	lx,ly = SCH.anchorOf(l)
	eq(lx..","..ly..","..l.y[1],(px+40)..","..(py+100)..","..(py+130),"moved with its wire: the point too")
	sch:undoLast()
	-- a net slot moved alone: still the net's
	local ns = own("net")
	editor.select({{kind = "object",obj = ns.obj}})
	moveTo(px+60,py)
	assert(editor.startMove("move"))
	moveTo(px+60,py-40)
	click(px+60,py-40)
	editor.key("escape")
	eq(ns.obj.y[1],py-40,"the net slot's text moved")
	eq(sch:slotTarget(own("net")).name,"OUT","still the net's")
	-- pasted: the point goes as far as the copy
	local clip = assert(sch:copy({objects = {l}}))
	local _,pasted = assert(sch:paste(clip,clip.x+200,clip.y))
	local nl
	for _,o in ipairs(pasted) do if o.data and o.data.label then nl = o end end
	local nx,ny = SCH.anchorOf(nl)
	eq(nx..","..ny,(px+240)..","..py,"the pasted label's point: as far as it went")
	-- saved and opened again: the points, the markers, the net's name kept for a placed schematic
	assert(sch:save())
	local s2 = assert(rigeda.openSchematic("slotsany"))
	local n2
	for _,e in ipairs(s2:slots()) do if e.attach.kind == "net" then n2 = e end end
	eq(n2.obj.data.text,"<net.1>","reopened: the marker")
	eq(n2.attach.net,"OUT","the net's name kept")
	local found
	for _,lb in ipairs(s2:labels()) do if lb.name == "OUT" and lb.x == px+40 and lb.y == py then found = true end end
	check(found,"reopened: the label's point")
	A.unregister("tt")
	s2.dirty = false
end)

test("drawing a symbol",function()
	local prj = assert(rigeda.openLibrary(PRJ))
	local own = prj
	if own:component("buf") then
		files.removeTree(files.join(own.folder,"buf"))
		own:refresh()
	end
	local comp = assert(own:newComponent("buf",{description = "Buffer"}))
	eq(names(comp:representations()),"symbol","new component has a symbol")
	eq(comp.manifest.description,"Buffer","manifest fields kept")
	check(not own:newComponent("buf"),"no second buf")
	check(not own:newComponent("bad name"),"bad name refused")
	local doc = assert(rigeda.openSchematic(comp:representation("symbol")))
	eq(doc.kind,"drawing","a drawing document")
	eq(#doc.cnvobj.drawn.obj,0,"empty")
	check(not doc:place("basic","R",nil,0,0),"no components in a drawing")
	editor.detach()
	editor.attach()
	-- a triangle of lines and a rectangle with the draw tool
	assert(editor.startDraw("LINE"))
	eq(editor.mode,"draw","draw mode")
	local function line(x1,y1,x2,y2)
		moveTo(x1,y1)
		press(x1,y1) release(x1,y1)
		moveTo(x2,y2)
		press(x2,y2) release(x2,y2)
	end
	line(-20,-20,-20,20)
	line(-20,20,20,0)
	line(20,0,-20,-20)
	eq(#doc.cnvobj.drawn.obj,3,"three lines")
	eq(editor.mode,"draw","still in draw mode")
	check(not editor.busy() or editor.mode == "draw","no operation left open")
	editor.key("escape")
	eq(editor.mode,"select","Esc leaves draw mode")
	assert(editor.startDraw("RECT"))
	line(100,100,140,120)
	local rect = doc.cnvobj.drawn.obj[4]
	eq(rect.shape,"RECT","rectangle")
	eq(table.concat(rect.x,",")..";"..table.concat(rect.y,","),"100,140;100,120","rectangle corners")
	-- arc: 4 points
	assert(editor.startDraw("ARC"))
	for _,p in ipairs{{200,100},{240,140},{240,120},{220,100}} do
		moveTo(p[1],p[2])
		press(p[1],p[2]) release(p[1],p[2])
	end
	eq(doc.cnvobj.drawn.obj[5].shape,"ARC","arc drawn")
	eq(#doc.cnvobj.drawn.obj[5].x,4,"arc has 4 points")
	editor.key("escape")
	-- undo of a shape
	doc:undoLast()
	eq(#doc.cnvobj.drawn.obj,4,"arc undone")
	-- select a plain shape, drag it, delete it
	click(120,100)
	eq(editor.selection[1] and editor.selection[1].kind,"object","a shape is selected")
	-- (120,100 is the handle in the middle of its top: the press is away from it)
	press(110,100)
	moveTo(140,100)
	moveTo(150,100)
	release(150,100)
	eq(rect.x[1],140,"dragged")
	editor.key("delete")
	eq(#doc.cnvobj.drawn.obj,3,"deleted")
	doc:undoLast()
	eq(#doc.cnvobj.drawn.obj,4,"delete undone")
	doc:undoLast()
	eq(rect.x[1],100,"drag undone")
	-- group
	editor.select({{kind = "object",obj = doc.cnvobj.drawn.obj[1]},{kind = "object",obj = doc.cnvobj.drawn.obj[2]}})
	check(editor.key("group"),"grouped")
	check(doc.cnvobj.drawn.obj[1].group == doc.cnvobj.drawn.obj[2].group,"same group")
	doc:undoLast()
	check(not doc.cnvobj.drawn.obj[1].group,"group undone")
	-- pins: on the line ends (the shape clicked); the name counts up
	local pinConfig = rigeda.config.pin
	rigeda.config.pin = {graphic = "square",size = 2,onShape = true}
	check(not editor.startPin(""),"a pin needs a name")
	assert(editor.startPin("IN1"))
	click(-20,0)
	click(-20,-20)
	eq(#doc.cnvobj.drawn.port,2,"two pins")
	eq(doc.cnvobj.drawn.port[1].name,"IN1","first pin name")
	eq(doc.cnvobj.drawn.port[2].name,"IN2","next pin name counts up")
	eq(doc.cnvobj.drawn.port[1].obj.shape,"LINE","pin on the line")
	editor.key("escape")
	assert(editor.startPin("OUT"))
	click(60,0)	-- nothing there: a small square carries it
	eq(doc.cnvobj.drawn.port[3].obj.shape,"FILLEDRECT","pin on a square")
	doc:undoLast()
	eq(#doc.cnvobj.drawn.port,2,"pin undone")
	editor.key("escape")
	-- the pin graphic of the settings: a pin line from the pin end, R turns it; none needs a shape
	rigeda.config.pin = {graphic = "line",length = 30,direction = "left"}
	assert(editor.startPin("T"))
	click(200,0)
	local tp = doc.cnvobj.drawn.port[3]
	eq(tp.obj.shape,"LINE","a pin line")
	eq(table.concat(tp.obj.x,",")..";"..table.concat(tp.obj.y,","),"200,170;0,0","from the pin end to the left")
	check(editor.key("rotate"),"R turns the pin line")
	eq(editor.pinSettings().direction,"up","now up")
	click(200,100)
	local tp2 = doc.cnvobj.drawn.port[4]
	eq(table.concat(tp2.obj.y,","),"100,70","going up")
	editor.key("escape")
	rigeda.config.pin = {graphic = "circle",size = 3}
	assert(editor.startPin("C"))
	click(300,0)
	eq(doc.cnvobj.drawn.port[5].obj.shape,"ELLIPSE","a circle")
	editor.key("escape")
	rigeda.config.pin = {graphic = "none"}
	assert(editor.startPin("N"))
	click(400,400)
	eq(#doc.cnvobj.drawn.port,5,"none: no pin where there is no shape")
	editor.key("escape")
	for _ = 1,3 do doc:undoLast() end
	eq(#doc.cnvobj.drawn.port,2,"the new pins undone")
	rigeda.config.pin = {graphic = "square",size = 2,onShape = true}
	-- the output pin on a line drawn for it
	assert(editor.startDraw("LINE"))
	line(20,0,40,0)
	editor.key("escape")
	assert(editor.startPin("OUT"))
	click(40,0)
	editor.key("escape")
	rigeda.config.pin = pinConfig
	-- texts: a property text and a plain one
	assert(editor.startText("$(ref)"))
	moveTo(0,30)
	click(0,30)
	assert(editor.startText("buf"))
	moveTo(-10,0)
	click(-10,0)
	local fmt,plain
	for _,o in ipairs(doc.cnvobj.drawn.obj) do
		if o.shape == "TEXT" then
			if o.data.format then fmt = o else plain = o end
		end
	end
	check(fmt and fmt.data.format == "$(ref)","property text in a drawing")
	check(plain and plain.data.text == "buf" and not plain.data.format,"plain text")
	check(doc.dirty,"dirty")
	assert(doc:save())
	check(not doc.dirty,"saved")
	-- the saved symbol: ports with names, placed in a schematic
	local rep = comp:representation("symbol")
	eq(names(rep:ports()),"IN1,IN2,OUT","pins of the saved symbol")
	local sch = freshSchematic("usebuf")
	local b = assert(sch:place("proj","buf",nil,300,300))
	eq(names(b:ports()),"IN1,IN2,OUT","instance ports")
	b:setRef("B1")
	eq(b:propertyTexts()[1].data.text,"B1","property text works")
	-- a drawing opens again with its pins
	doc = assert(rigeda.openSchematic(rep))
	eq(#doc.cnvobj.drawn.port,3,"pins back")
	eq(doc.cnvobj.drawn.port[3].name,"OUT","pin names back")
	-- a representation added to a component
	local r2 = assert(comp:addRepresentation{name = "iec",file = "iec.dia"})
	eq(r2:kind(),"drawing","added representation")
	eq(names(own:component("buf"):representations()),"symbol,iec","in the manifest")
	check(not comp:addRepresentation{name = "iec",file = "x.dia"},"no second iec")
end)

test("wire routers",function()
	local sch = freshSchematic("routers")
	editor.detach()
	editor.attach()
	for _,r in ipairs{"manual","orthogonal","guided","auto"} do
		editor.router = r
		editor.key("wire")
		local y = #sch.cnvobj.drawn.conn*40 + 400
		moveTo(0,y)
		press(0,y) release(0,y)
		moveTo(100,y+20)
		press(100,y+20) release(100,y+20)
		mbutton(cv().MOUSE.BUTTON3,1,100,y+20) mbutton(cv().MOUSE.BUTTON3,0,100,y+20)
		editor.key("escape")
	end
	editor.router = "manual"
	eq(#sch.cnvobj.drawn.conn,4,"a wire with every router")
end)


test("plugin manager",function()
	local PM = require("rigeda.pluginmanager")
	local USER = OUT.."/pmuser/config.lua"
	files.removeTree(OUT.."/pmuser")
	writePlugin("pa",[[return {_VERSION = "2", _DESCRIPTION = "A", init = function(R, s) R.events.emit("trace", "pa:"..tostring(s.x)) end}]])
	writePlugin("pb",[[return {_VERSION = "1", requires = {"pa"}, init = function(R) R.events.emit("trace", "pb") end}]])
	writePlugin("pc",[[return {init = function(R) R.events.emit("trace", "pc") end}]])
	local trace = {}
	rigeda.events.subscribe("trace",function(t) trace[#trace + 1] = t end)
	rigeda.config.plugins = {
		{name = "pa",path = "plugins/pa",settings = {x = 1}},
		{name = "pb",path = "plugins/pb"},
		{name = "pc",path = "plugins/pc",enabled = false},
	}
	rigeda.config._DIR = OUT
	rigeda.config._SAVEFILE = USER
	eq(#rigeda.loadPlugins(),0,"no failures")
	eq(table.concat(trace,","),"pa:1,pb","the disabled plugin is not loaded")
	local l = PM.list()
	eq(names(l),"pa,pb,pc","listed in order")
	eq(l[1].state..","..l[3].state,"loaded,disabled","states")
	eq(l[1].version.."|"..l[1].description,"2|A","version and description")
	eq(table.concat(l[2].requires,","),"pa","requires")
	-- enable and load now
	assert(PM.setEnabled("pc",true))
	eq(PM.list()[3].state,"not loaded","enabled, not loaded yet")
	assert(PM.loadNow("pc"))
	eq(trace[#trace],"pc","loaded now")
	eq(PM.list()[3].state,"loaded","loaded")
	-- saved to the user file, the application file untouched
	local saved = assert(data.load(USER))
	eq(names(saved.plugins),"pa,pb,pc","user file has the list")
	eq(saved.plugins[3].enabled,nil,"enabled again")
	-- order, settings, disable, add, remove
	assert(PM.move("pc",-2))
	eq(names(PM.list()),"pc,pa,pb","moved up")
	check(not PM.move("pc",-1),"cannot move past the top")
	check(not PM.setSettings("pa","{x = "),"bad settings text refused")
	assert(PM.setSettings("pa","{x = 5, list = {1, 2}}"))
	eq(rigeda.config.plugins[2].settings.x,5,"settings set")
	assert(PM.setEnabled("pb",false))
	eq(assert(data.load(USER)).plugins[3].enabled,false,"disabled saved")
	writePlugin("pd",[[return {init = function(R) R.events.emit("trace", "pd") end}]])
	check(not PM.add(OUT.."/nothere"),"not a plugin")
	local e = assert(PM.add(OUT.."/plugins/pd"))
	eq(e.path,"plugins/pd","stored relative to the configuration folder")
	check(not PM.add(OUT.."/plugins/pd"),"no second pd")
	assert(PM.loadNow("pd"))
	eq(trace[#trace],"pd","added plugin loads")
	-- rename: a loaded plugin loads again under its new name
	assert(PM.rename("pd","dee"))
	eq(names(PM.list()),"pc,pa,pb,dee","renamed in the list")
	check(rigeda.plugins.get("dee") and not rigeda.plugins.get("pd"),"found by its new name")
	eq(PM.list()[4].state,"loaded","loaded under the new name")
	eq(assert(data.load(USER)).plugins[4].name,"dee","the new name saved")
	check(not PM.rename("dee","pa"),"not the name of another plugin")
	check(not PM.rename("dee","  "),"not an empty name")
	check(not PM.rename("pa","aa"),"not while a loaded plugin requires it by its name")
	assert(PM.rename("dee","pd"))
	assert(PM.remove("pd"))
	eq(names(PM.list()),"pc,pa,pb","removed")
	-- add with a name of its own
	e = assert(PM.add(OUT.."/plugins/pd","mine"))
	eq(e.name,"mine","added with its own name")
	assert(PM.remove("mine"))
	-- a new start with the saved file: its list
	local cfg = assert(rigeda.settings.load(USER))
	eq(names(cfg.plugins),"pc,pa,pb","the saved list")
	eq(cfg.plugins[2].settings.x,5,"its settings")
	-- a plugin whose requires are not loaded cannot load now
	rigeda.plugins.reset()
	check(not PM.loadNow("pb"),"requires not loaded")
	rigeda.config = rigeda.settings.load()
end)

test("application libraries (project manager)",function()
	local _,PMG = loadPhase3Plugins({libraries = {}})
	rigeda.closeLibrary()
	local keepUser = rigeda.config._SAVEFILE
	local udir = OUT.."/applibuser"
	files.removeTree(udir)
	rigeda.config._SAVEFILE = udir.."/config.lua"
	files.removeTree(OFFERED)
	assert(files.copyTree(STDLIB,OFFERED))
	-- without a project
	check(PMG.addAppLibrary("mine",OFFERED),"a library added without a project")
	local libNames = {}
	for _,l in ipairs(PMG.libraries()) do libNames[#libNames + 1] = l.name end
	eq(table.concat(libNames,","),"mine","it is offered (no project)")
	check(#PMG.components("mine") > 0,"its components")
	local saved = rigeda.data.load(rigeda.config._SAVEFILE)
	local entry
	for _,e in ipairs(saved and saved.plugins or {}) do if e.name == "projectmanager" then entry = e end end
	check(entry and entry.settings.libraries[1].name == "mine","saved in the user configuration")
	check(not PMG.addAppLibrary("mine",STDLIB),"a name once")
	check(not PMG.addAppLibrary("other",OFFERED),"a folder once")
	check(not PMG.addAppLibrary("none",OUT.."/no such folder"),"a folder that is not there is refused")
	-- with a project: offered there too
	stdProject()
	local offered
	for _,l in ipairs(PMG.libraries()) do if l.name == "mine" then offered = not l.inProject end end
	check(offered,"offered in a project")
	check(PMG.removeAppLibrary("mine") and not PMG.appLibrary("mine"),"removed")
	saved = rigeda.data.load(rigeda.config._SAVEFILE)
	for _,e in ipairs(saved.plugins) do if e.name == "projectmanager" then entry = e end end
	eq(#entry.settings.libraries,0,"and saved")
	rigeda.config._SAVEFILE = keepUser
end)

test("component settings",function()
	local _,PMG = loadPhase3Plugins()
	stdProject()
	local prj = rigeda.library()
	local own = prj
	if own:component("cset") then files.removeTree(files.join(own.folder,"cset")) own:refresh() end
	local c = assert(PMG.newComponent(own.name,"cset",{description = "first"}))
	local fd = PMG.componentFields(c)
	check(fd.description == "first" and fd.prefix == "U" and fd.pins == false and #fd.properties == 0,
		"a new component's settings (the project manager gives it the prefix U)")
	local changed
	rigeda.events.subscribe("componentChanged",function(comp) changed = comp end,"csettest")
	check(PMG.setComponentFields(c,{description = "An amplifier",prefix = "A",default = "symbol",
		properties = {{name = "GAIN",default = "10",visible = true,description = "Voltage gain"}},pins = false}),
		"the settings are written")
	rigeda.events.unsubscribeOwner("csettest")
	eq(changed,c,"componentChanged sent")
	local m = rigeda.data.load(files.join(c.folder,"component.lua"))
	check(m.description == "An amplifier" and m.prefix == "A" and m.properties[1].name == "GAIN" and m.pins == nil,
		"component.lua has them")
	eq(c:prefix(),"A","its component.lua gives the prefix")
	eq(c:propertyDef("GAIN").default,"10","and the properties")
	check(PMG.setComponentFields(c,{description = "",prefix = "",default = "symbol",properties = {},
		pins = {{number = "1",name = "IN",port = "IN",type = "input"}}}),"fixed pins")
	m = rigeda.data.load(files.join(c.folder,"component.lua"))
	check(m.description == nil and m.prefix == nil and m.properties == nil and m.pins[1].type == "input",
		"empty fields are taken out, pins kept")
	eq(c:pins()[1].type,"input","the pins as component.lua gives them")
	check(not PMG.setComponentFields(c,{properties = {{name = "bad name"}}}),"a bad property name is refused")
	check(not PMG.setComponentFields(c,{properties = {{name = "X"},{name = "X"}}}),"a property twice is refused")
	check(not c:setFields({default = "nosuch"}),"an unknown representation is refused")
	check(not c:setFields({representations = {}}),"representations are not changed here")
	files.removeTree(c.folder)
	own:refresh()
end)

test("project manager functions",function()
	local _,PMG = loadPhase3Plugins()
	stdProject()
	local prj = rigeda.library()
	local own = prj
	for _,n in ipairs{"blk","sym1"} do
		if own:component(n) then files.removeTree(files.join(own.folder,n)) end
	end
	own:refresh()
	local libs = {}
	for _,l in ipairs(PMG.libraries()) do libs[#libs + 1] = l.name end
	check(table.concat(libs,","):find("^proj,"),"the project first")
	-- the linked libraries: not the project, not the embedded ones, not the offered ones
	local usedNames = {}
	for _,l in ipairs(PMG.usedLibraries()) do
		usedNames[#usedNames + 1] = l.name
		check(l.library and l.library.componentMode == "linked" and not (l.library == rigeda.library()),l.name.." is linked")
	end
	check(#usedNames > 0,"the project links some")
	local first = usedNames[1]
	assert(prj:setLibrary(first,{componentMode = "embedded"}))
	local still
	for _,l in ipairs(PMG.usedLibraries()) do still = still or l.name == first end
	check(not still,"an embedded library is not listed")
	assert(prj:setLibrary(first,{componentMode = "linked"}))
	eq(#PMG.usedLibraries(),#usedNames,"listed again when linked")
	local blk = assert(PMG.newSchematic("blk"))
	eq(blk:defaultRepresentation():kind(),"schematic","new schematic")
	-- ports of the schematic, then a symbol for it
	local sch = assert(rigeda.openSchematic(blk))
	sch:label("IN",0,0,"port")
	sch:label("OUT",100,0,"port")
	assert(sch:save())
	local rep = assert(PMG.addSymbol("blk"))
	eq(own:component("blk"):schematics()[1].name,"schematic","the symbol's component has the schematic")
	eq(own:component("blk"):defaultRepresentation().name,"symbol","the symbol is placed by default")
	check(not PMG.addSymbol("blk"),"no second symbol")
	local doc = assert(rigeda.openSchematic(rep))
	eq(doc.kind,"drawing","the symbol opens as a drawing")
	-- a component in the project
	local c = assert(PMG.newComponent("proj","sym1",{description = "My part",prefix = "X"}))
	eq(c:description(),"My part","with the library format fields")
	eq(c:prefix(),"X","prefix")
	check(not PMG.newComponent("nolib","x"),"unknown library")
	eq(PMG.component("std","R").name,"R","component of a library")
end)


test("attributes and junctions",function()
	local sch = freshSchematic("attrs")
	local G = sch.cnvobj.GRAPHICS
	eq(sch.cnvobj.viewOptions.junction.dx,3,"junction size from the configuration")
	rigeda.config.junction = {shape = "RECT",size = 0}
	rigeda.applyColors(sch.cnvobj)
	eq(sch.cnvobj.viewOptions.junction.dx..sch.cnvobj.viewOptions.junction.shape,"0RECT","junctions off")
	rigeda.config = rigeda.settings.load()
	local line = assert(sch.cnvobj:drawObj("LINE",{{x = 0,y = 0},{x = 100,y = 0}}))
	local box = assert(sch.cnvobj:drawObj("FILLEDRECT",{{x = 0,y = 50},{x = 40,y = 90}}))
	local txt = assert(sch.cnvobj:drawObj("TEXT",{{x = 0,y = 120}},{text = "note"}))
	assert(sch:wire{0,200,100,200})
	local conn = sch.cnvobj.drawn.conn[1]
	local n = assert(sch:setAttributes({line,box,txt,{conn = conn,seg = 1}},
		{color = {10,20,30},width = 3,lineStyle = G.DASHED,fillStyle = G.HOLLOW,size = 20}))
	eq(n,4,"four items")
	eq(table.concat(line.vattr.color,","),"10,20,30","line color")
	eq(line.vattr.width..","..tostring(line.vattr.style == G.DASHED),"3,true","line width and style")
	check(box.vattr.style == G.HOLLOW,"fill style")
	eq(txt.vattr.size,20,"text size")
	eq(conn.segments[1].vattr.width,3,"wire segment width")
	sch:undoLast()
	eq(line.vattr,nil,"undone at once")
	eq(conn.segments[1].vattr,nil,"segment undone")
	sch:redoLast()
	eq(line.vattr.width,3,"redone")
	assert(sch:save())
	sch = assert(rigeda.openSchematic("attrs"))
	local back
	for _,o in ipairs(sch.cnvobj.drawn.obj) do if o.shape == "LINE" then back = o end end
	eq(back and back.vattr and back.vattr.width,3,"saved and opened")
	assert(sch:setAttributes({back},{reset = true}))
	eq(back.vattr,nil,"reset to the default look")
end)

test("labels follow wires and ports",function()
	local sch = freshSchematic("follow")
	editor.detach()
	editor.attach()
	local r = assert(sch:place("basic","R",nil,100,100))
	assert(sch:wire{100,140,100,200,300,200})
	local onWire = assert(sch:label("sig",200,200))
	local ax,ay = r:port("B"):position()
	local onPort = assert(sch:label("low",ax,ay))
	-- drag the horizontal segment of the wire up by 40
	local seg
	for i,s in ipairs(sch.cnvobj.drawn.conn[1].segments) do
		if s.start_y == 200 and s.end_y == 200 then seg = i end
	end
	editor.select({{kind = "wire",conn = sch.cnvobj.drawn.conn[1],seg = seg}})
	press(250,200)
	moveTo(250,220)
	moveTo(250,240)
	release(250,240)
	eq(onWire.x[1]..","..onWire.y[1],"200,240","the label followed its segment")
	local n = sch:nets()
	local named
	for _,net in ipairs(n) do if net.properties.name == "sig" and #net.ports > 0 then named = true end end
	check(named,"the label still names the wire net")
	-- drag the resistor: the label on its port follows
	editor.select({{kind = "instance",inst = r}})
	press(100,100)
	moveTo(130,100)
	moveTo(150,100)
	release(150,100)
	local bx,by = r:port("B"):position()
	check(bx ~= ax,"the resistor moved")
	eq(onPort.x[1]..","..onPort.y[1],bx..","..by,"the label followed the port")
	-- one undo takes the drag and the label back
	sch:undoLast()
	eq(onPort.x[1]..","..onPort.y[1],ax..","..ay,"label back with the undo")
end)

test("plots on the schematic",function()
	loadPhase3Plugins()
	local sch = freshSchematic("plots")
	editor.detach()
	editor.attach()
	assert(sch:wire{100,200,300,200})
	assert(sch:label("out",200,200))
	assert(sch:wire{100,600,300,600})
	local W = loadfile("../plugins/waves/init.lua")("waves","../plugins/waves")
	W.headless = true
	W.init(rigeda,{})
	-- the net at a point
	eq(sch:netAt(250,200) and sch:netAt(250,200):name(),"out","the net at a point of its wire")
	check(sch:netAt(250,600) and sch:netAt(250,600):name():find("^_autoN"),"an unnamed net has its automatic name")
	eq(sch:netAt(700,700),nil,"no net where there is no wire")
	-- a plot
	local p = assert(W.placePlot{x1 = 400,y1 = 100,x2 = 700,y2 = 280,signals = {"out","in"},kind = "tran"})
	eq(p.shape,"IMAGE","a plot is an IMAGE object")
	eq(#W.plots(),1,"listed")
	eq(table.concat(W.plotSignals(p),","),"out,in","its signals")
	check(not W.placePlot{x1 = 0,y1 = 0},"a plot needs its corners")
	sch:undoLast()
	eq(#W.plots(),0,"placing it can be undone")
	sch:redoLast()
	p = W.plots()[1]
	check(p and p.data.plot.kind == "tran","and redone, with its spec")
	-- changing it
	assert(W.setPlot(p,{signals = {"x"},title = "mine"}))
	eq(table.concat(W.plotSignals(p),",").."|"..p.data.plot.title,"x|mine","its signals and title changed")
	sch:undoLast()
	eq(table.concat(W.plotSignals(p),",").."|"..tostring(p.data.plot.title),"out,in|nil","the change undone")
	-- a probe: the net of its wire
	local pr = assert(W.probe(200,200))
	check(pr.data.plot.probe and pr.data.anchor.x == 200 and pr.data.anchor.y == 200,"a probe keeps its point")
	eq(table.concat(W.plotSignals(pr),","),"out","its signal is the net there")
	check(pr.x[1] > 200 and pr.y[1] > 200,"beside the point")
	check(not W.probe(700,700),"no probe where there is no wire")
	-- the right click menus: Probe on a wire, the plot's items on a plot
	local menu
	editor.showContextMenu = function(_,items) menu = items end
	rclick(250,600)
	local labels = {}
	for _,it in ipairs(menu or {}) do labels[#labels + 1] = it.label end
	check(table.concat(labels,"|"):find("Probe",1,true),"a wire's menu has Probe")
	for _,it in ipairs(menu or {}) do if it.label:find("Probe",1,true) then it.action(editor.selection[1] and
		{kind = "wire",x = 250,y = 600} or nil) end end
	local probe2 = W.plots()[#W.plots()]
	check(probe2 ~= pr and probe2.data.plot.probe and W.plotSignals(probe2)[1]:find("^_autoN"),
		"its Probe puts a probe of that net")
	menu = nil
	rclick(550,190)
	labels = {}
	for _,it in ipairs(menu or {}) do labels[#labels + 1] = it.label end
	eq(table.concat(labels,"|"),"Signals...|Analysis...|Title...|Open in the waveform viewer","a plot's menu")
	editor.showContextMenu = nil
	-- a probe follows its wire when the wire is dragged, and one undo takes both back
	local px,py = pr.x[1],pr.y[1]
	local seg
	for _,c in ipairs(sch.cnvobj.drawn.conn) do
		for k,sg in ipairs(c.segments) do
			if sg.start_y == 200 and sg.end_y == 200 then seg = {kind = "wire",conn = c,seg = k} end
		end
	end
	editor.select({seg})
	press(150,200)
	moveTo(150,220)
	moveTo(150,240)
	release(150,240)
	eq(pr.data.anchor.x..","..pr.data.anchor.y,"200,240","the probe's point followed the wire")
	eq(pr.x[1]..","..pr.y[1],px..","..(py + 40),"and the probe moved as much")
	eq(W.plotSignals(pr)[1],"out","still on its net")
	sch:undoLast()
	eq(pr.data.anchor.y..","..pr.y[1],"200,"..py,"one undo takes the wire and the probe back")
	-- saved and opened with their specs
	assert(sch:save())
	sch = assert(rigeda.openSchematic("plots"))
	local back = W.plots(sch)
	eq(#back,3,"saved and opened")
	local kinds = {}
	for _,o in ipairs(back) do kinds[#kinds + 1] = o.data.plot.probe and "probe" or table.concat(o.data.plot.signals,",") end
	table.sort(kinds)
	eq(table.concat(kinds,"|"),"out,in|probe|probe","with their specs")
	-- placed with the mouse (Tools > Plot on the schematic: draw mode for an IMAGE with the plot's data)
	assert(editor.startDraw("IMAGE",{data = {plot = {signals = {"out"}}}}))
	moveTo(800,100)
	click(800,100)
	moveTo(1000,200)
	click(1000,200)
	editor.setMode("select")
	local drawnPlot = W.plots(sch)[#W.plots(sch)]
	check(#W.plots(sch) == 4 and drawnPlot.data.plot.signals[1] == "out" and drawnPlot.x[2] == 1000,
		"a plot drawn with the mouse (two clicks), with its data")
	sch:undoLast()
	eq(#W.plots(sch),3,"undone")
	-- without wx no picture is made (the GUI keeps one after each simulation)
	eq(W.updatePictures(sch),0,"no pictures headless")
	sch.dirty = false
end)

test("resizing shapes with their handles",function()
	local sch = freshSchematic("resize")
	editor.detach()
	editor.attach()
	local c = sch.cnvobj
	local r = assert(c:drawObj("RECT",{{x = 100,y = 100},{x = 300,y = 200}}))
	local r2 = assert(c:drawObj("RECT",{{x = 500,y = 100},{x = 600,y = 200}}))
	eq(c.handles,nil,"no handles without a selection")
	click(100,150)
	eq(editor.selection[1] and editor.selection[1].obj,r,"the rectangle selected")
	check(c.handles and c.handles[1] == r,"its handles show")
	click(500,150,{ctrl = true})
	eq(#editor.selection,2,"two selected")
	eq(c.handles,nil,"no handles on two")
	click(100,150)
	check(c.handles and c.handles[1] == r,"one again: its handles")
	-- drag the corner at 300,200
	local before = #sch.undo.undoStack
	press(300,200)
	check(editor.busy(),"pressing on a handle starts resizing")
	moveTo(352,248)
	eq(r.x[2]..","..r.y[2],"350,250","the corner follows the mouse, on the grid")
	moveTo(402,298)
	release(402,298)
	check(not editor.busy(),"releasing ends it")
	eq(r.x[1]..","..r.y[1]..","..r.x[2]..","..r.y[2],"100,100,400,300","resized")
	eq(#sch.undo.undoStack,before + 1,"one undo step")
	eq(editor.selection[1] and editor.selection[1].obj,r,"still selected")
	check(c.handles and c.handles[1] == r,"with its handles")
	-- a side handle changes one side
	press(100,200)
	moveTo(50,260)
	release(50,260)
	eq(r.x[1]..","..r.y[1]..","..r.x[2]..","..r.y[2],"50,100,400,300","the left side moved, not the height")
	sch:undoLast()
	eq(r.x[1],100,"undo")
	sch:undoLast()
	eq(r.x[2]..","..r.y[2],"300,200","undo again: the first size")
	check(r2.x[2] == 600,"the other rectangle did not change")
	-- pressing on the shape away from the handles still drags it
	click(150,100)
	press(150,100)
	moveTo(170,140)
	release(170,140)
	eq(r.x[1]..","..r.y[1],"120,140","pressing on its side away from the handles moves it")
	-- a plot is resized the same way
	loadPhase3Plugins()
	local W = loadfile("../plugins/waves/init.lua")("waves","../plugins/waves")
	W.headless = true
	W.init(rigeda,{})
	local p = assert(W.placePlot{x1 = 700,y1 = 400,x2 = 900,y2 = 500,signals = {"out"}})
	editor.clearSelection()
	click(800,450)
	check(c.handles and c.handles[1] == p,"a selected plot shows its handles")
	press(900,500)
	moveTo(1000,600)
	release(1000,600)
	eq(p.x[2]..","..p.y[2],"1000,600","the plot resized")
	eq(table.concat(W.plotSignals(p),","),"out","it keeps its signals")
	editor.clearSelection()
	eq(c.handles,nil,"no selection: no handles")
	W.unload()
end)

test("symbol made from the schematic's ports",function()
	local _,PMG = loadPhase3Plugins()
	stdProject()
	local prj = rigeda.library()
	local own = prj
	if own:component("blk2") then files.removeTree(files.join(own.folder,"blk2")) own:refresh() end
	local blk = assert(PMG.newSchematic("blk2"))
	local sch = assert(rigeda.openSchematic(blk))
	sch:label("IN",0,0,"port")
	sch:label("CLK",0,40,"port")
	sch:label("OUT",300,0,"port")
	assert(sch:save())
	local rep = assert(PMG.addSymbol("blk2"))
	eq(names(rep:ports()),"IN,CLK,OUT","a pin for each port")
	local parsed = tu.s2tr(rep:drawing())
	eq(parsed.port[1].x < 0 and parsed.port[3].x > 0,true,"inputs left, the output right")
	for _,p in ipairs(parsed.port) do
		check(p.x % 10 == 0 and p.y % 10 == 0,"pin "..p.name.." on the grid")
	end
	local top = freshSchematic("useblk2")
	local b = assert(top:place("proj","blk2",nil,500,500))
	eq(names(b:ports()),"IN,CLK,OUT","the block's ports")
	eq(b.ref,"U?","reference prefix U (written by the project manager with the symbol)")
	eq(b:descend().file,blk:representation("schematic").file,"it descends into the schematic")
	local doc = assert(rigeda.openSchematic(rep))
	eq(#doc.cnvobj.drawn.port,3,"the symbol opens for editing")
end)

test("paper: scale, rulers, origin, print to scale",function()
	local paper = require("rigeda.paper")
	eq(paper.scale(),0.254,"default scale: the 10 grid is 2.54 mm")
	local w,h = paper.size("A4",true)
	eq(w..","..h,"297,210","A4 landscape")
	-- ruler steps: at 1:1 (0.254 mm per pixel) minor 2 mm (8 px), labels every 20 mm (79 px)
	local minor,lab = paper.steps(0.254)
	eq(minor..","..lab,"2.0,20.0","steps at 1:1")
	minor,lab = paper.steps(0.02)
	eq(minor..","..lab,"0.2,2.0","zoomed in: ticks a tenth of the labelled step")
	minor,lab = paper.steps(0.254,25.4)
	check(math.abs(lab - 25.4) < 1e-9 and math.abs(minor - 2.54) < 1e-9,"inch: labels every inch, ticks every 0.1")
	eq(paper.label(20.0),"20","label without zeros")
	eq(paper.label(0.5),"0.5","label with a fraction")
	-- the origin
	local sch = freshSchematic("paper1")
	local x,y,set = paper.origin(sch)
	eq(x..","..y..","..tostring(set),"0,0,false","origin 0,0 when not set")
	local px,py = paper.toPaper(sch,100,-200)
	check(math.abs(px - 25.4) < 1e-9 and math.abs(py - 50.8) < 1e-9,"paper position: x right, y down")
	local r = assert(sch:place("basic","R",nil,100,100))
	local xmin,ymin,xmax,ymax = paper.bounds{{kind = "instance",inst = r}}
	check(xmin and xmin <= xmax and ymin <= ymax,"bounds of an instance")
	paper.setOrigin(sch,xmin,ymax)
	check(sch.dirty,"origin change makes the schematic dirty")
	px,py = paper.toPaper(sch,xmin,ymax)
	eq(px..","..py,"0.0,0.0","the origin reads 0")
	assert(sch:save())
	sch = freshSchematic("paper1")
	x,y,set = paper.origin(sch)
	eq(x..","..y..","..tostring(set),xmin..","..ymax..",true","the origin is saved with the schematic")
	-- print to scale: the area starts at the origin and is the paper's size
	local opts,warning = paper.printOptions(sch,sch.cnvobj)
	eq(opts.mmPerUnit,0.254,"print scale")
	eq(opts.area.xmin..","..opts.area.ymax,xmin..","..ymax,"the origin at the paper's top left")
	check(math.abs((opts.area.xmax - opts.area.xmin)*0.254 - 297) < 1e-6,"the area is the paper width")
	eq(warning,nil,"it fits")
	assert(sch.cnvobj:doprint("t",opts))
	local lp = GUIFW.lastPrint
	eq(lp.w..","..lp.h,"1188,840","A4 landscape page")
	check(math.abs(lp.zoom - 1/(0.254*4)) < 1e-9,"printed at the scale")
	-- a drawing too large for the paper
	paper.setOrigin(sch,nil)
	assert(sch:place("basic","R",nil,5000,100))
	opts,warning = paper.printOptions(sch,sch.cnvobj)
	eq(opts.area,nil,"no origin: centered")
	check(warning and warning:find("does not fit",1,true),"too large is reported")
	sch.dirty = false
end)

-- Helpers to build circuits: placing with a reference and properties, a net label on a pin, a ground below a pin
local function builder(sch,lib)
	local B = {}
	function B.place(c,x,y,ref,props,l)
		local i = assert(sch:place(l or lib,c,nil,x,y))
		if ref then i:setRef(ref) end
		for k,v in pairs(props or {}) do i:setProperty(k,v) end
		return i
	end
	function B.label(name,inst,port,kind)
		local x,y = inst:port(port):position()
		assert(sch:label(name,x,y,kind))
	end
	function B.ground(inst,port)
		local x,y = inst:port(port):position()
		local g = assert(sch:place(lib,"GND",nil,x,y-60))
		local gx,gy = g:port("G"):position()
		assert(sch:wire{x,y,gx,gy})
	end
	return B
end

test("connections plugin: an annotator of connection counts",function()
	loadPhase3Plugins()
	local C = dofile("../plugins/connections/init.lua")
	C.init(rigeda)
	stdProject()
	local sch = freshSchematic("conn1")
	local B = builder(sch,"std")
	local v = B.place("V",0,0,"V1")
	local r1 = B.place("R",300,0,"R1")
	local r2 = B.place("R",600,0,"R2")
	B.label("a",v,"P") B.label("a",r1,"1")
	B.label("b",r1,"2") B.label("b",r2,"1")
	B.ground(v,"N") B.ground(r2,"2")
	local function slot(inst,pin,n)
		for _,e in ipairs(inst:slots()) do if e.pin == pin and e.n == n then return e.obj.data.text end end
	end
	eq(slot(r1,"1",1),"","off: empty")
	assert(C.annotate(true))
	check(C.annotating(),"on")
	eq(slot(r1,"1",1),"1","R1 pin 1: the net a reaches V1")
	eq(slot(r1,"2",1),"1","R1 pin 2: R2")
	eq(slot(r2,"2",1),"3","R2 pin 2: the ground net, V1 and the two ground symbols")
	eq(slot(r1,"1",2),"","a pin's second slot: not this annotator's")
	eq(slot(r1,nil,1),"","nor the part's slots")
	-- the wiring changes: the counts follow
	local r3 = B.place("R",900,0,"R3")
	B.label("a",r3,"1")
	eq(slot(r1,"1",1),"2","another part on net a: 2")
	eq(C.count(r3:port("1")),2,"count(port)")
	-- another annotator takes the slots
	rigeda.annotators.register("t2",{text = function() return nil end})
	rigeda.annotators.activate("t2")
	eq(slot(r1,"1",1),"","another annotator: the counts gone")
	rigeda.annotators.unregister("t2")
	C.unload()
	eq(rigeda.annotators.active(),nil,"unloaded: off")
	sch.dirty = false
end)

test("netlister: template language",function()
	local _,_,NL = loadPhase3Plugins()
	local nets = {["1"] = "in",["2"] = "0",["3"] = "c1",["4"] = "0"}
	local function ex(t,props)
		return (NL.expand(t,function(k) return props[k] end,function(k) return nets[k] end))
	end
	-- the examples of doc/Plan.md 6.1
	eq(ex("R2 %(1) %(2)?( R=$(VALUE))?( TC1=$(TC1))?( TC2=$(TC2))",{VALUE = "1k",TC2 = "0.001"}),"R2 in 0 R=1k TC2=0.001",
		"optional parts")
	local vt = "V1 %(1) %(2)?( DC $(DC_VALUE))?( AC $(ACMAG)?( $(ACPHASE)))"
	eq(ex(vt,{DC_VALUE = "5",ACMAG = "1"}),"V1 in 0 DC 5 AC 1","nested optional part left out")
	eq(ex(vt,{ACMAG = "1",ACPHASE = "90"}),"V1 in 0 AC 1 90","nested optional part written")
	eq(ex("E1 %(1) %(2) %(3) %(4)?( $(GAIN))",{GAIN = "10"}),"E1 in 0 c1 0 10","four nets")
	eq(ex("B1 %(1) %(2) V={x*(2)}",{}),"B1 in 0 V={x*(2)}","other text and parentheses copied")
	local text,missing = NL.expand("R1 %(1) %(9) $(VALUE)",function() end,function(k) return nets[k] end)
	eq(text,"R1 in  ","missing values are empty")
	eq(table.concat(missing,","),"%(9),$(VALUE)","and reported")
	eq(ex("X?( a=$(A))",{A = ""}),"X","an empty value is no value")
end)

test("netlister: ngspice netlist",function()
	local _,_,NL = loadPhase3Plugins()
	stdProject()
	local sch = freshSchematic("nl1")
	local B = builder(sch,"std")
	local v = B.place("V",0,0,"V1",{DC = "5"})
	local r1 = B.place("R",200,0,"R1")
	local r2 = B.place("R",400,0,"R2",{VALUE = "2k"})
	local c = B.place("C",600,0,"C1",{VALUE = "1n"})
	local d = B.place("D",800,0,"D1")
	B.label("in",v,"P") B.label("in",r1,"1")
	B.label("out",r1,"2") B.label("out",r2,"1") B.label("out",c,"1") B.label("out",d,"A")
	B.ground(v,"N") B.ground(r2,"2") B.ground(c,"2") B.ground(d,"K")
	B.place("SPICE",0,-300,nil,{TEXT = ".tran 1u 1m"})
	B.place("SPICE",0,-400,nil,{TEXT = ".include models.lib",WHERE = "top",ORDER = "5"})
	local text,problems = NL.netlist(sch)
	eq(text,table.concat({
		"* rigeda netlist of proj/nl1",
		".include models.lib",
		".model D D",
		"C1 out 0 1n",
		"D1 out 0 D",
		"R1 in out 1k",
		"R2 out 0 2k",
		"V1 in 0 DC 5",
		".tran 1u 1m",
		".end",""},"\n"),"golden netlist")
	eq(table.concat(problems,"; "),"","no problems")
	-- problems: no reference number, a pin not connected
	local r3 = B.place("R",1000,0)
	text,problems = NL.netlist(sch)
	local all = table.concat(problems,"; ")
	check(all:find("R? has no reference number",1,true),"unnumbered reference reported")
	check(all:find("pin 1 (1) is not connected",1,true),"unconnected pin reported")
	check(text:find("R? N",1,true) or text:find("\nR? ",1,true),"still written")
	r3:setRef("R1")
	_,problems = NL.netlist(sch)
	check(table.concat(problems,"; "):find("R1 is used more than once",1,true),"repeated reference reported")
	sch:remove(r3)
	-- written next to the schematic
	local file,probs = assert(NL.write(sch))
	eq(file,files.join(PRJ,"nl1","nl1.cir"),"the netlist file")
	eq(#probs,0,"written without problems")
	eq(files.readFile(file),(NL.netlist(sch)),"the file has the netlist")
end)

test("the ngspice library (with the ngspice plugin): SWCLK",function()
	local _,_,NL = loadPhase3Plugins()
	local prj = stdProject()
	if not prj:library("ngspice") then
		assert(prj:addLibrary{name = "ngspice",path = PLUGINDIR.."/ngspice/library",pathMode = "relative",componentMode = "linked"})
		assert(prj:save())
	end
	local lib = prj:library("ngspice")
	eq(names(lib:components()),"AC,DC,IC,INCLUDE,LIB,NODESET,NOISE,OP,OPTIONS,PARAM,SAVE,SWCLK,TEMP,TF,TRAN",
		"its parts: SWCLK and the directives")
	local c = assert(lib:component("SWCLK"))
	eq(c:prefix(),"S","its prefix")
	eq(#c:pins(),2,"two pins")
	local sch = freshSchematic("swclk")
	local B = builder(sch,"std")
	local v = B.place("V",0,0,"V1",{DC = "1"})
	local s = assert(sch:place("ngspice","SWCLK",nil,200,0))
	eq(s.ref,"S?","placed as S?")
	s:setRef("S1")
	s:setProperty("FS","2meg")
	local cap = B.place("C",400,0,"C1",{VALUE = "1p"})
	B.label("in",v,"P") B.label("in",s,"1")
	B.label("out",s,"2") B.label("out",cap,"1")
	B.ground(v,"N") B.ground(cap,"2")
	B.place("SPICE",0,-300,nil,{TEXT = ".tran 1n 10u"})
	local text,problems = NL.netlist(sch)
	eq(table.concat(problems,"; "),"","no problems")
	check(text:find("\nS1 in out clk_S1 0 sw_S1\n",1,true),"the switch, closed by its own clock: "..text)
	check(text:find("\nVclk_S1 clk_S1 0 PULSE(0 1 0 1n 1n {0.05/2meg-1n} {1/2meg})\n",1,true),"its clock source")
	check(text:find("\n.model sw_S1 sw vt=0.5 vh=0.1 ron=100 roff=1e12\n",1,true),"its model, at the top")
end)

test("the ngspice library: SPICE directive parts",function()
	local _,_,NL = loadPhase3Plugins()
	local prj = stdProject()
	if not prj:library("ngspice") then
		assert(prj:addLibrary{name = "ngspice",path = PLUGINDIR.."/ngspice/library",pathMode = "relative",componentMode = "linked"})
		assert(prj:save())
	end
	local sch = freshSchematic("directives")
	local B = builder(sch,"std")
	local v = B.place("V",0,0,"V1",{DC = "1"})
	local r = B.place("R",200,0,"R1",{VALUE = "1k"})
	local cap = B.place("C",400,0,"C1",{VALUE = "1p"})
	B.label("in",v,"P") B.label("in",r,"1")
	B.label("out",r,"2") B.label("out",cap,"1")
	B.ground(v,"N") B.ground(cap,"2")
	local function put(name,x,y,props)
		local d = assert(sch:place("ngspice",name,nil,x,y))
		for k,val in pairs(props or {}) do d:setProperty(k,val) end
		return d
	end
	local tran = put("TRAN",0,-300,{TSTEP = "1n",TSTOP = "10u"})
	eq(tran.ref,"#TRAN?","a directive's reference: not numbered")
	put("AC",0,-400)
	put("DC",0,-500,{SOURCE = "V1",START = "0",STOP = "2",STEP = "0.1"})
	put("OP",0,-600)
	put("PARAM",0,-700,{NAME = "rval",VALUE = "2k"})
	put("OPTIONS",0,-800,{TEXT = "method=gear"})
	local ic = put("IC",600,0,{VALUE = "0.5"})
	B.label("out",ic,"1")
	local noise = put("NOISE",800,0)
	B.label("out",noise,"1")
	local text,problems = NL.netlist(sch)
	eq(table.concat(problems,"; "),"","no problems")
	check(text:find("\n.tran 1n 10u 0\n",1,true),".tran from its properties (the empty ones left out): "..text)
	check(text:find("\n.ac dec 10 1 1g\n",1,true),".ac")
	check(text:find("\n.dc V1 0 2 0.1\n",1,true),".dc: no second sweep")
	check(text:find("\n.op\n",1,true),".op")
	check(text:find("\n.ic v(out)=0.5\n",1,true),".ic on the net of its pin")
	check(text:find("\n.noise v(out) V1 dec 10 1 1g\n",1,true),".noise at the net of its pin")
	local pPos,tPos = text:find(".param rval=2k",1,true),text:find(".tran",1,true)
	check(pPos and pPos < tPos,".param at the top")
	check(text:find(".options method=gear",1,true),".options")
	-- the symbol shows the line, its empty optional parts left out
	local shown
	for _,o in ipairs(tran:propertyTexts()) do if o.data.format:find(".tran",1,true) then shown = o.data.text end end
	eq(shown,".tran 1n 10u 0","the symbol shows the line")
	tran:setProperty("TMAX","10n")
	tran:setProperty("UIC","uic")
	for _,o in ipairs(tran:propertyTexts()) do if o.data.format:find(".tran",1,true) then shown = o.data.text end end
	eq(shown,".tran 1n 10u 0 10n uic","and its optional parts when they are set")
	text = NL.netlist(sch)
	check(text:find("\n.tran 1n 10u 0 10n uic\n",1,true),"the netlist too")
	sch.dirty = false
end)

test("netlister: buses and names",function()
	local _,_,NL = loadPhase3Plugins()
	stdProject()
	local sch = freshSchematic("nlbus")
	local B = builder(sch,"std")
	local r1 = B.place("R",100,200,"R1")
	local r2 = B.place("R",300,200,"R2")
	local r3 = B.place("R",500,200,"R3")
	B.ground(r1,"2") B.ground(r2,"2") B.ground(r3,"2")
	local x1,y1 = r1:port("1"):position()
	local x2,y2 = r2:port("1"):position()
	local x3,y3 = r3:port("1"):position()
	assert(sch:wire{0,600,400,600})
	assert(sch:wire{x1,600,x1,y1})
	assert(sch:wire{x2,600,x2,y2})
	assert(sch:label("D[1:0]",380,600))
	assert(sch:label("D[1]",x1,500))
	-- R3: a wire with two plain names
	assert(sch:wire{x3,y3,x3,y3+200})
	assert(sch:label("P",x3,y3+100))
	assert(sch:label("Q",x3,y3+150))
	local text,problems = NL.netlist(sch)
	local all = table.concat(problems,"\n")
	check(text:find("R1 D1 0",1,true),"the tap's signal in the netlist")
	check(all:find("R2.1 is on the bus D[1:0] (2 signals)",1,true),"a pin on the bus is reported")
	check(all:find("a net has several names: P, Q; written as P",1,true),"several names reported")
	check(text:find("R3 P 0",1,true),"written under the first name")
	-- a net without a name does not take a name users give (N2)
	local r4 = B.place("R",700,200,"R4")
	local r5 = B.place("R",900,200,"R5")
	B.label("N2",r4,"1") B.ground(r4,"2")
	B.ground(r5,"2")
	text = NL.netlist(sch)
	local n5 = text:match("\nR5 (%S+) 0")
	check(n5 and n5:match("^_autoN%d+$"),"an unnamed net is written _autoN<number>: "..tostring(n5))
	-- the prefix is a setting
	local prefix = rigeda.config.netPrefix
	rigeda.config.netPrefix = "net"
	check(NL.netlist(sch):match("\nR5 (%S+) 0"):match("^net%d+$"),"another prefix")
	rigeda.config.netPrefix = prefix
	check(text:find("\nR4 N2 0",1,true),"the label N2 keeps its name")
	-- two names that SPICE writes alike are reported
	B.label("A#B",r5,"1")
	local r6 = B.place("R",1100,200,"R6")
	B.label("A_B",r6,"1") B.ground(r6,"2")
	problems = select(2,NL.netlist(sch))
	all = table.concat(problems,"\n")
	check(all:find("two nets are written as A_B",1,true),"names written alike are reported: "..all)
	sch.dirty = false
end)

test("netlister: transistors",function()
	local _,_,NL = loadPhase3Plugins()
	stdProject()
	local sch = freshSchematic("nl3")
	local B = builder(sch,"std")
	local q = B.place("NPN",0,0,"Q1")
	local m1 = B.place("NMOS3",300,0,"M1")
	local m2 = B.place("PMOS",600,0,"M2")
	local qp = B.place("PNP",900,0,"Q2",{MODEL = "BC557"})
	for p,n in pairs{C = "vc",B = "vb",E = "ve"} do B.label(n,q,p) B.label(n.."p",qp,p) end
	for p,n in pairs{D = "d1",G = "g1",S = "s1"} do B.label(n,m1,p) end
	for p,n in pairs{D = "d2",G = "g2",S = "s2",B = "b2"} do B.label(n,m2,p) end
	eq((NL.netlist(sch)),table.concat({
		"* rigeda netlist of proj/nl3",
		".model NMOS NMOS level=1",
		".model PMOS PMOS level=1",
		".model NPN NPN",
		"M1 d1 g1 s1 s1 NMOS W=10u L=1u",
		"M2 d2 g2 s2 b2 PMOS W=20u L=1u",
		"Q1 vc vb ve NPN",
		"Q2 vcp vbp vep BC557",
		".end",""},"\n"),"transistors: the default models get their .model line, another model does not")
	eq(#q:pins()..#m1:pins()..#m2:pins(),"334","pins")
end)

test("netlister: hierarchy",function()
	local _,PMG,NL = loadPhase3Plugins()
	stdProject()
	local prj = rigeda.library()
	local own = prj
	for _,n in ipairs{"nlamp","nltop"} do
		if own:component(n) then files.removeTree(files.join(own.folder,n)) end
	end
	own:refresh()
	local amp = assert(PMG.newSchematic("nlamp"))
	local sch = assert(rigeda.openSchematic(amp))
	local B = builder(sch,"std")
	local r = B.place("R",0,0,"R1")
	local c = B.place("C",300,0,"C1")
	B.label("IN",r,"1","port")
	B.label("OUT",r,"2","port")
	B.label("OUT",c,"1")
	B.ground(c,"2")
	assert(sch:save())
	assert(PMG.addSymbol("nlamp"))
	local top = freshSchematic("nltop")
	B = builder(top,"std")
	local u1 = B.place("nlamp",0,0,"U1",nil,"proj")
	local u2 = B.place("nlamp",400,0,"U2",nil,"proj")
	local v = B.place("V",-400,0,"V1",{DC = "1"})
	B.label("in",v,"P") B.ground(v,"N")
	B.label("in",u1,"IN") B.label("o1",u1,"OUT")
	B.label("o1",u2,"IN") B.label("o2",u2,"OUT")
	local text,problems = NL.netlist(top)
	eq(text,table.concat({
		"* rigeda netlist of proj/nltop",
		".subckt nlamp IN OUT",
		"C1 OUT 0 1p",
		"R1 IN OUT 1k",
		".ends nlamp",
		"XU1 in o1 nlamp",
		"XU2 o1 o2 nlamp",
		"V1 in 0 DC 1",
		".end",""},"\n"),"a block is a subcircuit, written once")
	local all = table.concat(problems,"; ")
	check(not all:find("U1",1,true) and not all:find("nlamp:",1,true),"no problems in the blocks: "..all)
	eq(rigeda.schematic(),top,"the open schematic stays open")
	-- the netlist of a schematic that is not open
	text = NL.netlist(amp)
	check(text:find("R1 IN OUT 1k",1,true),"netlist of a component's schematic")
	-- the block placed as its schematic: the same subcircuit (the traversal list: the placed file is a schematic)
	local u3 = assert(top:place("proj","nlamp","schematic",0,800))
	u3:setRef("U3")
	B.label("o2",u3,"IN") B.label("o3",u3,"OUT")
	text = NL.netlist(top)
	check(text:find("XU3 o2 o3 nlamp",1,true) and select(2,text:gsub("%.subckt nlamp","")) == 1,
		"a placed schematic is the same block: "..text)
	-- a second schematic in the folder: schematic.sch comes first in the default list
	assert(files.copyFile(files.join(amp.folder,"schematic.sch"),files.join(amp.folder,"alt.sch")))
	own:refresh()
	local res = NL.resolve(u1,"ngspice")
	eq(res and res.file,"schematic.sch","schematic.sch first")
	-- a traversal list that resolves nothing is reported; several matches of a glob are warned about
	NL.init(rigeda,{traversal = {ngspice = {"symbol.dia"}}})
	local _,noRes = NL.netlist(top)
	check(table.concat(noRes,"; "):find("U1 (proj/nlamp) has no ngspice netlist: nothing in the traversal list",1,true),
		"nothing resolves: reported")
	NL.init(rigeda,{traversal = {ngspice = {"*.sch"}}})
	local warned
	res = NL.resolve(u1,"ngspice",function(t) warned = t end)
	check(res and res.file == "alt.sch" and warned and warned:find("several files match",1,true),
		"a glob with several matches: the first by name, with a warning")
	NL.init(rigeda,{})
	os.remove(files.join(amp.folder,"alt.sch"))
	own:refresh()
	top.dirty = false
end)

test("netlister: bus ports",function()
	local _,PMG,NL = loadPhase3Plugins()
	stdProject()
	local own = rigeda.library()
	for _,n in ipairs{"nlbblk","nlbtop"} do
		if own:component(n) then files.removeTree(files.join(own.folder,n)) end
	end
	own:refresh()
	-- the block: a bus port D[1:0], R1 on D1 and R2 on D0
	local blk = assert(PMG.newSchematic("nlbblk"))
	local sch = assert(rigeda.openSchematic(blk))
	local B = builder(sch,"std")
	local r1 = B.place("R",100,200,"R1")
	local r2 = B.place("R",300,200,"R2")
	B.ground(r1,"2") B.ground(r2,"2")
	local x1,y1 = r1:port("1"):position()
	local x2,y2 = r2:port("1"):position()
	assert(sch:wire{0,600,400,600})
	assert(sch:wire{x1,600,x1,y1})
	assert(sch:wire{x2,600,x2,y2})
	assert(sch:label("D[1:0]",0,600,"port"))
	assert(sch:label("D[1]",x1,500))
	assert(sch:label("D0",x2,500))
	assert(sch:save())
	assert(PMG.addSymbol("nlbblk"))
	-- the top: U1 on the bus X[1:0] (R3 on X1), U2 and U3 joined by a wire without a name, U4 on a plain net
	local top = freshSchematic("nlbtop")
	B = builder(top,"std")
	local u = {}
	for k = 1,4 do u[k] = B.place("nlbblk",0,(k-1)*600,"U"..k,nil,"proj") end
	B.label("X[1:0]",u[1],"D[1:0]")
	local r3 = B.place("R",600,0,"R3")
	B.label("X1",r3,"1") B.ground(r3,"2")
	local ax,ay = u[2]:port("D[1:0]"):position()
	local bx,by = u[3]:port("D[1:0]"):position()
	assert(top:wire{ax,ay,ax-100,ay,bx-100,by,bx,by})
	B.label("Y",u[4],"D[1:0]")
	local text,problems = NL.netlist(top)
	local all = table.concat(problems,"\n")
	check(text:find(".subckt nlbblk D1 D0\nR1 D1 0 1k\nR2 D0 0 1k\n.ends nlbblk",1,true),"a bus port is a pin per signal: "..text)
	check(text:find("\nR3 X1 0 1k\nXU1 X1 X0 nlbblk\n",1,true),"a bus on a bus port, by position")
	local a1,a2 = text:match("\nXU2 (%S+) (%S+) nlbblk\n")
	check(a1 and a1:match("_1$") and a2 == a1:gsub("_1$","_2") and text:find("\nXU3 "..a1.." "..a2.." nlbblk\n",1,true),
		"a wire without a name between bus pins: a bus of its own")
	check(text:find("\nXU4 NC_U4_D1 NC_U4_D0 nlbblk\n",1,true),"a bus pin on a plain net is not connected")
	check(all:find("U4.D[1:0] (2 signals) is on the net Y (1 signal)",1,true),"and reported: "..all)
	eq(#problems,1,"no other problems: "..all)
	top.dirty = false
end)

test("property texts turn as one block",function()
	local sch = freshSchematic("textblock")
	editor.detach()
	editor.attach()
	local c = sch.cnvobj
	local r = assert(sch:place("basic","R",nil,300,300))
	r:setRef("R[1:10]")
	r:setProperty("VALUE","1k")
	local texts = r:propertyTexts()
	eq(#texts,2,"two property texts")
	local function at()
		local out = {}
		for k,o in ipairs(texts) do out[k] = o.x[1]..","..o.y[1] end
		return table.concat(out," ")
	end
	local function layout()
		return (texts[2].x[1]-texts[1].x[1])..","..(texts[2].y[1]-texts[1].y[1])
	end
	local function overlaps()
		local body = {}
		for _,o in ipairs(r:shapes()) do
			if o.shape ~= "TEXT" and o.shape ~= "BLOCKINGRECT" then body[#body + 1] = o end
		end
		local x1,y1,x2,y2
		for _,o in ipairs(body) do
			for k = 1,#o.x do
				x1,x2 = math.min(x1 or o.x[k],o.x[k]),math.max(x2 or o.x[k],o.x[k])
				y1,y2 = math.min(y1 or o.y[k],o.y[k]),math.max(y2 or o.y[k],o.y[k])
			end
		end
		for _,o in ipairs(texts) do
			local a1,b1,a2,b2 = c:textBounds(o)
			if a1 < x2 and a2 > x1 and b1 < y2 and b2 > y1 then return true end
		end
		return false
	end
	local start,stack = at(),layout()
	check(not overlaps(),"the texts are off the body")
	editor.select({{kind = "instance",inst = r}})
	for k = 1,4 do
		editor.key("rotate")
		eq(layout(),stack,"rotated "..(k*90)..": the texts keep their stacking")
		check(not overlaps(),"rotated "..(k*90)..": the texts are off the body")
	end
	eq(at(),start,"four turns: back where they were")
	editor.key("flipH")
	eq(layout(),stack,"flipped: the stacking stays")
	check(not overlaps(),"flipped: off the body")
	editor.key("flipH")
	eq(at(),start,"flipped back")
	sch:undoLast()
	eq(layout(),stack,"undo keeps the stacking")
	sch.dirty = false
end)

test("netlister: arrays of instances",function()
	local _,PMG,NL = loadPhase3Plugins()
	stdProject()
	local sch = freshSchematic("nlarr")
	local B = builder(sch,"std")
	-- RA[1:0] on the bus D[1:0]: a signal to each copy; RB[1:0] on X: the same net to both
	local ra = B.place("R",0,0,"RA[1:0]")
	local rb = B.place("R",300,0,"RB[1:0]")
	local rc = B.place("R",600,0,"RC[1:0]")
	local rd = B.place("R",900,0,"RB1")
	B.label("D[1:0]",ra,"1") B.ground(ra,"2")
	B.label("X",rb,"1") B.ground(rb,"2")
	B.label("Y[2:0]",rc,"1") B.ground(rc,"2")
	B.label("Z",rd,"1") B.ground(rd,"2")
	local text,problems = NL.netlist(sch)
	local all = table.concat(problems,"\n")
	check(text:find("\nRA1 D1 0 1k\nRA0 D0 0 1k\n",1,true),"a slice of the bus to each copy, in order: "..text)
	check(text:find("\nRB1 X 0 1k\nRB0 X 0 1k\n",1,true),"a plain net to every copy")
	check(all:find("RC[1:0].1 (1 signal on 2 copies) is on the bus Y[2:0] (3 signals): it needs 1 or 2 signals",1,true),
		"a bus of another width is reported: "..all)
	check(all:find("the reference RB1 is used more than once",1,true),"a copy's reference used again is reported")
	-- annotation keeps an array's reference and its numbers
	local r1 = B.place("R",0,600,"R[2:1]")
	local r2 = B.place("R",300,600)
	PMG.annotate(sch,{all = true})
	eq(r1.ref,"R[2:1]","annotation leaves an array alone")
	eq(r2.ref,"R3","and does not give its numbers to another")
	sch.dirty = false
end)

test("properties: nets",function()
	local PR = loadPhase3Plugins()
	stdProject()
	local sch = freshSchematic("propnets")
	local B = builder(sch,"std")
	local r1 = B.place("R",100,200,"R1")
	local r2 = B.place("R",300,200,"R2")
	local r3 = B.place("R",600,200,"R3")
	B.ground(r1,"2") B.ground(r2,"2") B.ground(r3,"2")
	local x1,y1 = r1:port("1"):position()
	local x2,y2 = r2:port("1"):position()
	local x3,y3 = r3:port("1"):position()
	assert(sch:wire{0,600,400,600})
	assert(sch:wire{x1,600,x1,y1})
	assert(sch:wire{x2,600,x2,y2})
	assert(sch:label("D[1:0]",380,600))
	assert(sch:label("D[1]",x1,500))
	assert(sch:wire{x3,y3,x3,y3+200})
	local function rows(x,y)
		local seg = assert(PR.segmentAt(sch,x,y),"a wire at "..x..","..y)
		local out = {}
		for _,r in ipairs(PR.netRows(sch,seg) or {}) do out[r.name] = r.value end
		return out,seg
	end
	-- a tap: its signal and its bus
	local t1 = rows(x1,550)
	eq(t1.name,"D1","the tap's net")
	eq(t1.buses,"D[1:0] #1","the bus it is a signal of")
	check(t1.pins and t1.pins:find("R1.1",1,true),"its pins")
	-- the bus
	local tb = rows(200,600)
	eq(tb.name,"D[1:0]","the bus")
	eq(tb.signals,"2 (D1 D0)","its signals")
	-- a wire without a name gets a label
	local tn,seg3 = rows(x3,y3+100)
	check(tn.name:match("^_autoN%d+$"),"no label: <netPrefix><number>")
	assert(PR.setNetName(sch,seg3,"OUT"))
	eq(rows(x3,y3+100).name,"OUT","named by a new label")
	-- renaming renames the labels that carry the name, in one undo step
	assert(sch:label("OUT",x3,y3+150))
	assert(PR.setNetName(sch,seg3,"VO"))
	local labelNames = {}
	for _,l in ipairs(sch:labels()) do labelNames[#labelNames + 1] = l.name end
	table.sort(labelNames)
	eq(table.concat(labelNames,","),"D[1:0],D[1],VO,VO","every label of the name renamed")
	sch:undoLast()
	eq(rows(x3,y3+100).name,"OUT","undone at once")
	-- a member by its label: D[1] is D1
	assert(PR.setNetName(sch,PR.segmentAt(sch,x1,550),"D0"))
	eq(rows(x1,550).name,"D0","the tap's label renamed")
	-- "" removes the labels
	assert(PR.setNetName(sch,seg3,""))
	check(rows(x3,y3+100).name:match("^_autoN%d+$"),"labels removed")
	-- a name from a port of the schematic is not changed here
	assert(sch:label("IN",x3,y3+200,"port"))
	local ok,msg = PR.setNetName(sch,seg3,"X")
	check(not ok and msg:find("rename the port",1,true),"a port's name: "..tostring(msg))
	-- a click on a wire (the editor's wire item: the segment's index) shows its net
	editor.detach()
	editor.attach()
	moveTo(x3,y3+50)
	click(x3,y3+50)
	local selInst,selSeg = PR.selected()
	check(selInst == nil and selSeg ~= nil,"a clicked wire: the panel shows its net")
	eq(selSeg and PR.netRows(sch,selSeg)[1].value,"IN","its name (the port's)")
	-- a name from a part: the ground's 0
	local gseg
	for _,n in ipairs(sch:nets()) do
		if n:name() == "0" then gseg = n.segments[1] end
	end
	ok,msg = PR.setNetName(sch,gseg,"X")
	check(not ok and msg:find("comes from a part",1,true),"the ground's name: "..tostring(msg))
	sch.dirty = false
end)

test("mcp server",function()
	loadPhase3Plugins()
	stdProject()
	local json = require("dkjson")
	local M = dofile("../plugins/mcpserver/init.lua")
	M.noAutoStart = true
	local TOKEN,ADMIN = string.rep("a",32),string.rep("b",32)
	M.init(rigeda,{token = TOKEN,adminToken = ADMIN,port = 0})
	local nextId = 0
	local function rpc(method,params,admin)
		nextId = nextId + 1
		local out = M.handle(json.encode({jsonrpc = "2.0",id = nextId,method = method,params = params}),admin)
		return json.decode(out)
	end
	local function call(name,args,admin)
		local r = rpc("tools/call",{name = name,arguments = args},admin)
		return r.result,r.error
	end
	local function textOf(res) return res and res.content and res.content[1] and res.content[1].text or "" end
	local init = rpc("initialize",{protocolVersion = "2025-06-18",capabilities = {},clientInfo = {name = "t"}})
	eq(init.result.protocolVersion,"2025-06-18","initialize: the protocol version")
	eq(init.result.serverInfo.name,"rigeda","initialize: the server")
	eq(M.handle(json.encode({jsonrpc = "2.0",method = "notifications/initialized"})),nil,"a notification: no answer")
	eq(rpc("nosuch").error.code,-32601,"an unknown method")
	local function toolNames(admin)
		local t = {}
		for _,x in ipairs(rpc("tools/list",nil,admin).result.tools) do t[x.name] = true end
		return t
	end
	check(toolNames().place and not toolNames().run_lua,"the editing tools, without run_lua")
	check(toolNames(true).run_lua,"run_lua with the admin token")
	-- editing through the tools
	local sch = freshSchematic("mcp1")
	local res = call("place",{library = "std",component = "R",x = 100,y = 200,ref = "R1",properties = {VALUE = "2k"}})
	check(res and not res.isError,"place: "..textOf(res))
	local placed = json.decode(textOf(res))
	eq(placed.ref,"R1","placed with its reference")
	eq(placed.properties.VALUE,"2k","and its properties")
	local p1,p2 = placed.pins[1],placed.pins[2]
	check(p1.x and p2.x,"its pins' positions")
	res = call("place",{library = "std",component = "GND",x = p2.x,y = p2.y - 60})
	local g = json.decode(textOf(res))
	call("wire",{points = {p2.x,p2.y,g.pins[1].x,g.pins[1].y}})
	call("wire",{points = {p1.x,p1.y,p1.x,p1.y + 40}})
	res = call("label",{name = "IN",x = p1.x,y = p1.y + 40})
	check(res and not res.isError,"label: "..textOf(res))
	local got = json.decode(textOf(call("get_schematic",{})))
	local netNames = {}
	for _,n in ipairs(got.nets) do netNames[n.name] = table.concat(n.pins,",") end
	check(netNames.IN and netNames.IN:find("R1.1",1,true),"get_schematic: the net IN at R1.1")
	check(textOf(call("netlist",{})):find("R1 IN 0 2k",1,true),"netlist through the tool")
	-- one undo step per call
	call("set_property",{ref = "R1",name = "VALUE",value = "5k"})
	eq(sch:instance("R1").properties.VALUE,"5k","set_property")
	call("undo",{})
	eq(sch:instance("R1").properties.VALUE,"2k","undo takes the call back")
	res = call("turn",{ref = "R1",how = "rotate"})
	check(res and not res.isError,"turn: "..textOf(res))
	res = call("delete",{ref = "nosuch"})
	check(res.isError and textOf(res):find("No instance nosuch",1,true),"a tool error is a result with isError")
	-- run_lua: only with the admin token
	local _,err = call("run_lua",{code = "return 1+1"})
	check(err and err.message:find("admin token",1,true),"run_lua needs the admin token")
	res = call("run_lua",{code = "print('hi') return 1+1"},true)
	eq(textOf(res),"hi\n2","run_lua prints and returns")
	-- over HTTP
	local socket = require("socket")
	assert(M.start(0))
	local port = M.url():match(":(%d+)/")
	local function http(body,token,path)
		local c = assert(socket.connect("127.0.0.1",tonumber(port)))
		c:send("POST "..(path or "/mcp").." HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\n"..
			(token and ("Authorization: Bearer "..token.."\r\n") or "").."Content-Length: "..#body.."\r\n\r\n"..body)
		c:settimeout(0)
		local reply = ""
		for _ = 1,200 do
			M.poll()
			local d,e,part = c:receive("*a")
			reply = reply..(d or part or "")
			if e == "closed" or d then break end
			socket.sleep(0.01)
		end
		c:close()
		return tonumber(reply:match("^HTTP/1%.1 (%d+)")),reply:match("\r\n\r\n(.*)$")
	end
	local ping = json.encode({jsonrpc = "2.0",id = 7,method = "ping"})
	local code,body = http(ping,TOKEN)
	eq(code,200,"HTTP: answered")
	eq(json.decode(body).id,7,"HTTP: the JSON-RPC answer")
	eq((http(ping)),401,"HTTP: no token, refused")
	eq((http(ping,"wrong")),401,"HTTP: a wrong token, refused")
	eq((http(ping,TOKEN,"/other")),404,"HTTP: another path")
	eq((http(json.encode({jsonrpc = "2.0",method = "notifications/initialized"}),TOKEN)),202,"HTTP: a notification")
	-- a request whose work runs the event loop (a dialog): the timer's poll comes again while it is served
	_G.MCPTEST = M
	local calls0 = #M.log
	local runAgain = json.encode({jsonrpc = "2.0",id = 8,method = "tools/call",params = {name = "run_lua",
		arguments = {code = "MCPTEST.poll() MCPTEST.poll() return 'served once'"}}})
	code,body = http(runAgain,ADMIN)
	_G.MCPTEST = nil
	eq(code,200,"HTTP: answered")
	local rr = json.decode(body or "{}")
	eq(rr.result and rr.result.content[1].text,"served once","HTTP: a poll while a request is served does not serve it again")
	eq(#M.log - calls0,1,"one call logged")
	-- a second server on the same port is refused (Windows would share it with SO_REUSEADDR)
	local M2 = dofile("../plugins/mcpserver/init.lua")
	M2.noAutoStart = true
	M2.init(rigeda,{token = TOKEN,adminToken = ADMIN,port = tonumber(port)})
	local ok2,msg2 = M2.start()
	check(not ok2 and tostring(msg2):find("Cannot listen",1,true),"a port in use is refused: "..tostring(msg2))
	M2.stop()
	M.stop()
	check(not M.running(),"stopped")
	sch.dirty = false
end)

test("ngspice: raw files and a simulation",function()
	loadPhase3Plugins()
	local NG = dofile("../plugins/ngspice/init.lua")
	local NGPATH = os.getenv("NGSPICE") or "G:/Milind/Documents/Programs/Spice64/bin/ngspice_con.exe"
	NG.init(rigeda,{ngspice = NGPATH})
	-- ASCII: a transient plot and an AC plot (complex) in one file
	local ascii = table.concat({
		"Title: * t","Date: x","Plotname: Transient Analysis","Flags: real","No. Variables: 2","No. Points: 2",
		"Variables:","\t0\ttime\ttime","\t1\tv(out)\tvoltage","Values:",
		"0\t\t0.000000000000000e+00","\t1.000000000000000e+00",
		"1\t\t1.000000000000000e-03","\t5.000000000000000e-01","",
		"Title: * t","Date: x","Plotname: AC Analysis","Flags: complex","No. Variables: 2","No. Points: 1",
		"Variables:","\t0\tfrequency\tfrequency","\t1\tv(out)\tvoltage","Values:",
		"0\t\t1.000000000000000e+03,0.000000000000000e+00","\t3.000000000000000e-01,-4.000000000000000e-01",""},"\n")
	local plots = NG.readRaw(ascii)
	eq(#plots,2,"two plots")
	eq(plots[1].kind,"tran","the transient plot")
	local v,xs = plots[1]:get("OUT")
	eq(v and v[2],0.5,"a net's voltage by its name")
	eq(xs and xs[2],1e-3,"and the time")
	eq(plots[2].kind,"ac","the AC plot")
	check(plots[2].complex and plots[2]:get("out")[1][2] == -0.4,"complex values")
	-- empty lines between the points (Xyce), and the names without v()
	local xy = NG.readRaw(table.concat({"Title: x","Plotname: Transient Analysis","Flags: real","No. Variables: 2",
		"No. Points: 2","Variables:","\t0\ttime\ttime","\t1\tOUT\tvoltage","Values:","0\t0.0e+00","\t1.0e+00","",
		"1\t1.0e-03","\t5.0e-01","",""},"\n"))
	check(xy[1] and xy[1]:get("out")[2] == 0.5 and xy[1].values[1][2] == 1e-3,"empty lines between the points")
	-- binary, real
	local head = table.concat({"Title: * b","Date: x","Plotname: Transient Analysis","Flags: real","No. Variables: 2",
		"No. Points: 2","Variables:","\t0\ttime\ttime","\t1\tv(a)\tvoltage","Binary:",""},"\n")
	local bin = NG.readRaw(head..string.pack("<d<d<d<d",0,1.5,2e-3,2.5))
	check(bin[1] and bin[1]:get("a")[2] == 2.5 and bin[1].values[1][2] == 2e-3,"binary raw files")
	-- a real simulation when ngspice is here: an RC step, 1k and 1u (tau 1 ms)
	if not NG.program() then
		print("  (ngspice not found: the simulation is not tested)")
		return
	end
	stdProject()		-- std: the shipped basic library
	local sch = freshSchematic("ngrc")
	local function place(c,x,y,ref,props)
		local inst = assert(sch:place("std",c,nil,x,y))
		if ref then inst:setRef(ref) end
		for k,val in pairs(props or {}) do inst:setProperty(k,val) end
		return inst
	end
	local function pin(inst,name) return inst:port(name):position() end
	local v1 = place("V",0,0,"V1",{DC = "0",TRAN = "PULSE(0 1 0 1n 1n 5m 10m)"})
	local r1 = place("R",200,100,"R1",{VALUE = "1k"})
	local c1 = place("C",400,0,"C1",{VALUE = "1u"})
	place("SPICE",0,-300,nil,{TEXT = ".tran 10u 3m"})
	local function label(name,inst,p) local x,y = pin(inst,p) assert(sch:label(name,x,y)) end
	label("in",v1,"P") label("in",r1,"1") label("out",r1,"2") label("out",c1,"1")
	for _,g in ipairs{{v1,"N"},{c1,"2"}} do
		local x,y = pin(g[1],g[2])
		local gnd = assert(sch:place("std","GND",nil,x,y-60))
		local gx,gy = gnd:port("G"):position()
		assert(sch:wire{x,y,gx,gy})
	end
	local got
	rigeda.events.subscribe("simulationDone",function(_,res) got = res end,"ngtest")
	local res,problems = NG.simulate(sch)
	rigeda.events.unsubscribeOwner("ngtest")
	check(res,"simulated: "..table.concat(problems or {},"; "))
	if not res then return end
	eq(got,res,"simulationDone sent with the results")
	local tran = res:plot("tran")
	check(tran and tran.points > 10,"a transient plot")
	local vout,time = tran:get("out")
	check(vout,"v(out) in the results: "..table.concat(tran:names(),","))
	-- the value at 1 ms: 1 - 1/e
	local best,bv
	for k,tk in ipairs(time) do
		if not best or math.abs(tk - 1e-3) < best then best,bv = math.abs(tk - 1e-3),vout[k] end
	end
	check(bv and math.abs(bv - (1 - math.exp(-1))) < 0.01,"v(out) at one time constant: "..tostring(bv))
	eq(#res.problems,0,"no problems: "..table.concat(res.problems,"; "))
	-- in the background (a program job; without wx it runs at once): the same results come to onDone
	local bres
	local job = NG.start(sch,function(r2,p2) bres = {r2,p2} end)
	check(job and rigeda.jobs.wait(job,60),"the background simulation ends")
	local bt = bres and bres[1] and bres[1]:plot("tran")
	check(bt and bt.points == tran.points,"its results come to onDone")
	-- the MCP server's simulate answers later (a background job)
	local json = require("dkjson")
	local M = dofile("../plugins/mcpserver/init.lua")
	M.noAutoStart = true
	local TOK = string.rep("c",32)
	M.init(rigeda,{token = TOK,adminToken = string.rep("d",32),port = 0})
	local keepNG = rigeda.plugins.loaded.ngspice
	rigeda.plugins.loaded.ngspice = NG
	local later = M.call("simulate",{})
	check(type(later) == "table" and later.wait,"simulate answers later")
	local lres = later:wait()
	local ltext = lres and lres.content and lres.content[1] and lres.content[1].text or ""
	check(not lres.isError and ltext:find('"kind":"tran"',1,true),"its answer: the plots ("..ltext:sub(1,80)..")")
	-- over HTTP: the connection waits for the answer
	local socket = require("socket")
	assert(M.start(0))
	local port = tonumber(M.url():match(":(%d+)/"))
	local body = json.encode({jsonrpc = "2.0",id = 41,method = "tools/call",params = {name = "simulate",arguments = {}}})
	local c = assert(socket.connect("127.0.0.1",port))
	c:send("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer "..TOK.."\r\nContent-Length: "..#body..
		"\r\n\r\n"..body)
	c:settimeout(0)
	local reply = ""
	for _ = 1,3000 do
		M.poll()
		rigeda.jobs.poll()
		local d,e,part = c:receive("*a")
		reply = reply..(d or part or "")
		if e == "closed" or d then break end
		socket.sleep(0.01)
	end
	c:close()
	local rb = reply:match("\r\n\r\n(.*)$")
	local rj = rb and json.decode(rb)
	check(reply:match("^HTTP/1%.1 200") and rj and rj.id == 41 and rj.result and not rj.result.isError,
		"HTTP: the simulate answer comes on the same connection")
	M.stop()
	rigeda.plugins.loaded.ngspice = keepNG
	sch.dirty = false
	-- no analysis: refused with a message
	local s2 = freshSchematic("ngnone")
	assert(s2:place("std","R",nil,0,0))
	local r,pr = NG.simulate(s2)
	check(not r and pr[1]:find("no analysis",1,true),"no analysis: "..tostring(pr and pr[1]))
	s2.dirty = false
end)


test("back annotation: device and pin values from ngspice",function()
	local _,PMG,NL = loadPhase3Plugins()
	local NG = dofile("../plugins/ngspice/init.lua")
	local NGPATH = os.getenv("NGSPICE") or "G:/Milind/Documents/Programs/Spice64/bin/ngspice_con.exe"
	NG.init(rigeda,{ngspice = NGPATH})
	stdProject()
	local prj = rigeda.library()
	local own = prj
	for _,n in ipairs{"baamp","batop"} do
		if own:component(n) then files.removeTree(files.join(own.folder,n)) end
	end
	own:refresh()
	-- a block: a MOS with a load resistor
	local amp = assert(PMG.newSchematic("baamp"))
	local bs = assert(rigeda.openSchematic(amp))
	local B = builder(bs,"std")
	local mi = B.place("NMOS3",0,0,"M1",{W = "10u",L = "1u"})
	local ri = B.place("R",300,300,"R1",{VALUE = "10k"})
	B.label("IN",mi,"G","port") B.label("OUT",mi,"D","port") B.label("VDD",ri,"1","port")
	B.label("OUT",ri,"2") B.ground(mi,"S")
	assert(bs:save())
	local innerM,innerR = mi.id,ri.id
	assert(PMG.addSymbol("baamp"))
	-- the top: the block twice, and a MOS of its own
	local top = freshSchematic("batop")
	B = builder(top,"std")
	local u1 = B.place("baamp",0,0,"U1",nil,"proj")
	local u2 = B.place("baamp",600,0,"U2",nil,"proj")
	local vdd = B.place("V",-600,0,"VDD",{DC = "5"})
	local vin = B.place("V",-900,0,"VIN",{DC = "2",TRAN = "PULSE(2 3 1m 1u 1u 1m 2m)"})
	local m1 = B.place("NMOS3",0,800,"M1",{W = "20u",L = "1u"})
	local rl = B.place("R",300,1100,"RL",{VALUE = "5k"})
	B.label("vdd",vdd,"P") B.ground(vdd,"N") B.label("in",vin,"P") B.ground(vin,"N")
	B.label("in",u1,"IN") B.label("o1",u1,"OUT") B.label("vdd",u1,"VDD")
	B.label("o1",u2,"IN") B.label("o2",u2,"OUT") B.label("vdd",u2,"VDD")
	B.label("in",m1,"G") B.label("d1",m1,"D") B.ground(m1,"S") B.label("vdd",rl,"1") B.label("d1",rl,"2")
	B.place("SPICE",-900,-400,nil,{TEXT = ".op"})
	B.place("SPICE",-900,-700,nil,{TEXT = ".tran 10u 2m"})
	assert(top:save())		-- (the next test uses it)
	-- the netlister's nlNames
	local _,_,nlNames = NL.netlist(top)
	local topFile = top.representation.file
	eq(nlNames.top,topFile,"the nlNames: the top file")
	eq(nlNames[topFile][m1.id].name,"M1","a device: its first word")
	eq(nlNames[topFile][u2.id].name,"XU2","a block: its call")
	check(nlNames[topFile][u2.id].sub and nlNames[nlNames[topFile][u2.id].sub][innerM].name == "M1","inside the block")
	eq(table.concat(nlNames[topFile][m1.id].terms,","),"1,2,3,3","the terminals: the template's order of the pins")
	if not NG.program() then
		print("  (ngspice not found: the values are not tested)")
		return
	end
	local pM1 = top:instancePath(m1)
	local pInner = {top = topFile,ids = {u2.id,innerM}}
	local pInnerR = {top = topFile,ids = {u2.id,innerR}}
	-- the saves asked for before the run
	rigeda.events.subscribe("simulationPrepare",function(_,req)
		req:save(pM1,"gm") req:save(pInner,"gm") req:save(pM1,"i.D") req:save(pInnerR,"i.1")
	end,"batest")
	local res,problems = NG.simulate(top)
	rigeda.events.unsubscribeOwner("batest")
	check(res,"simulated: "..table.concat(problems or {},"; "))
	if not res then return end
	local deck = files.readFile(res.deck)
	check(deck:find("\n.save all\n",1,true) and deck:find("@m1[gm]",1,true) and deck:find("@m.xu2.m1[gm]",1,true),
		"the deck saves what was asked: "..deck:match("%.save.-\n%.end"))
	eq(res:deviceName(pM1),"m1","a device's name")
	eq(res:deviceName(pInner),"m.xu2.m1","inside a block")
	eq(res:deviceName({top = "elsewhere",ids = {m1.id}}),nil,"not for another top")
	eq(res:node(pM1,"D"),"d1","a pin's node")
	eq(res:node(pInner,"D"),"o2","a pin on a port of the block: the net outside")
	eq(res:node(pInner,"S"),"0","the ground")
	-- a block's own pins: the nets of its call (its ports' order)
	local pU2 = top:instancePath(u2)
	eq(res:node(pU2,"IN"),"o1","a block's pin: the net outside")
	eq(res:node(pU2,"OUT"),"o2","another pin of it")
	local choiceKeys = {}
	for _,c in ipairs(rigeda.plugins.get("waves") and rigeda.plugins.get("waves").annotationChoices(u2) or {}) do
		choiceKeys[#choiceKeys + 1] = c.key
	end
	if #choiceKeys > 0 then
		check(not table.concat(choiceKeys,","):find("i%."),"a block: no pin currents offered: "..table.concat(choiceKeys,","))
	end
	local op = res:plot("op")
	local gm,u = res:annotation(pM1,"gm")
	check(gm and gm > 0 and u == "S","gm at the operating point: "..tostring(gm)..tostring(u))
	local vd = res:annotation(pM1,"v.D")
	eq(vd,op:get("d1")[1],"a pin's voltage")
	eq(res:annotation(pInner,"v.S"),0,"the ground's voltage")
	local id = res:annotation(pM1,"i.D")
	check(id and math.abs(id - (5 - vd)/5000) < 1e-9,"the drain current: (5-vd)/5k: "..tostring(id))
	local is = res:annotation(pM1,"i.S")
	check(is and math.abs(is + id) < 1e-12,"the source current: -id")
	local ir = res:annotation(pInnerR,"i.1")
	local vo1 = op:get("o2")[1]
	check(ir and math.abs(ir - (5 - vo1)/10000) < 1e-9,"a resistor's current into pin 1: "..tostring(ir))
	eq(res:annotation(pInnerR,"i.2"),-ir,"and into pin 2")
	check(res:annotation(pInner,"gm"),"gm inside the block")
	-- the transient at a time: between the points
	local tg1 = res:annotation(pM1,"gm",{kind = "tran",x = 0.5e-3})
	local tg2 = res:annotation(pM1,"gm",{kind = "tran",x = 1.5e-3})
	check(tg1 and tg2 and math.abs(tg1 - gm) < 1e-6*gm and math.abs(tg2 - tg1) > 1e-3*gm,
		"gm in the transient: as at the operating point before the step, another after it: "..tostring(tg1).." "..
		tostring(tg2))
	eq(res:annotation(pM1,"gm",{kind = "tran",x = 5}),nil,"outside the analysis: nothing")
	eq(res:annotation(pM1,"gds"),nil,"not saved: nothing")
	eq(res:annotation(pM1,"gm",{kind = "ac"}),nil,"no such analysis: nothing")
	check(tu.inArray(res:deviceValues(pM1),"gm"),"the device's saved values")
	check(#NG.commonValues("m") > 5 and NG.commonValues("M1")[1] == "id","the values a MOS usually has")
	top.dirty = false
end)

test("back annotation: the waves annotator fills the slots",function()
	loadPhase3Plugins()
	local NG = dofile("../plugins/ngspice/init.lua")
	local NGPATH = os.getenv("NGSPICE") or "G:/Milind/Documents/Programs/Spice64/bin/ngspice_con.exe"
	NG.init(rigeda,{ngspice = NGPATH})
	if not NG.program() then
		print("  (ngspice not found: back annotation is not tested)")
		return
	end
	local getPlugin = rigeda.plugins.get
	rigeda.plugins.get = function(n) if n == "ngspice" then return NG end return getPlugin(n) end
	stdProject()
	local own = rigeda.library()
	-- the circuit of the test before: a block with a MOS, twice, and a MOS (with slots: the basic library) at the top
	local amp = own:component("baamp")
	check(amp,"the block of the test before")
	if not amp then rigeda.plugins.get = getPlugin return end
	local top = assert(rigeda.openSchematic(own:component("batop")))
	local m1 = top:instance("M1")
	local u1,u2 = top:instance("U1"),top:instance("U2")
	local W = loadfile("../plugins/waves/init.lua")("waves","../plugins/waves")
	W.headless = true
	W.init(rigeda,{})
	local function sim(sch)
		local r,pr = NG.simulate(sch)
		if not r then error("simulation: "..table.concat(pr or {},"; "),2) end
		return r
	end
	local function slot(inst,pin,n)
		for _,e in ipairs(inst:slots()) do
			if e.pin == pin and e.n == n then return e.obj.data.text end
		end
	end
	eq(#m1:slots(),3 + 2*3,"the MOS (3 pins) from the basic library: 3 slots of its own, 2 for every pin")
	eq(slot(m1,nil,2),"","the waves annotator off: empty")
	assert(W.annotate(true))
	check(W.annotating() and rigeda.annotators.active() == "waves","on: the active annotator")
	eq(slot(m1,nil,2),"","no results yet: empty")
	-- a simulation, saving gm and the drain current (saveAnnotated would save what the slots show)
	rigeda.events.subscribe("simulationPrepare",function(sch,req)
		req:save(sch:instancePath(m1),"gm") req:save(sch:instancePath(m1),"i.D")
	end,"batest")
	local res = sim(top)
	rigeda.events.unsubscribeOwner("batest")
	local p = top:instancePath(m1)
	local gm,vd = res:annotation(p,"gm"),res:annotation(p,"v.D")
	eq(slot(m1,nil,2),"gm="..rigeda.formats.eng(gm).."S","a MOS's second slot: gm at the operating point")
	eq(slot(m1,nil,1),"","its first slot (vth): not saved, empty")
	eq(slot(m1,"D",1),rigeda.formats.eng(vd).."V","a pin's first slot: its voltage")
	check(slot(m1,"D",2):match("^[%d%.]+uA$"),"its second slot: the current into it: "..slot(m1,"D",2))
	eq(W.annotationPoint().kind,"op","the point: auto, the operating point")
	check(not top.dirty,"the values are no change of the schematic")
	local gmSlot
	for _,e in ipairs(m1:slots()) do if not e.pin and e.n == 2 then gmSlot = e end end
	eq(W.annotationText(m1:slotTarget(gmSlot),gmSlot),slot(m1,nil,2),"annotationText: what a slot shows")
	-- another point: the transient after the step
	W.annotateAt({kind = "tran",x = 1.5e-3})
	local g2 = res:annotation(p,"gm",{kind = "tran",x = 1.5e-3})
	eq(slot(m1,nil,2),"gm="..rigeda.formats.eng(g2).."S","at a time of the transient")
	-- following the viewer's cursor
	W.followCursor(true)
	W.add("d1",{plot = "tran"})
	W.cursor(1,0.5e-3)
	local g3 = res:annotation(p,"gm",{kind = "tran",x = 0.5e-3})
	eq(slot(m1,nil,2),"gm="..rigeda.formats.eng(g3).."S","the cursor moved: the values follow")
	W.cursor(2,1.5e-3)
	eq(slot(m1,nil,2),"gm="..rigeda.formats.eng(g3).."S","cursor 2 does not move them")
	W.followCursor(false)
	-- reset: empty until the next simulation
	W.resetAnnotation()
	eq(slot(m1,nil,2),"","reset: empty")
	eq(W.annotationPoint(),nil,"no point")
	W.cursor(1,0.2e-3)
	eq(slot(m1,nil,2),"","the cursor does not bring them back")
	-- another annotator takes the slots: no mixing
	rigeda.annotators.register("other",{text = function(_,sl) return sl.pin and "o" or nil end})
	rigeda.annotators.activate("other")
	check(not W.annotating(),"another annotator on: the waves one off")
	eq(slot(m1,"D",1).."|"..slot(m1,nil,2),"o|","its texts, the others empty")
	rigeda.annotators.unregister("other")
	assert(W.annotate(true))
	res = sim(top)
	check(slot(m1,"D",1):match("V$"),"on again, the next simulation: shown")
	-- the hierarchy: the block's MOS shows the values of the copy descended through
	local function inner(u)
		local s2 = assert(rigeda.openSchematic(amp:representation("schematic"),{path = top:instancePath(u)}))
		return s2,s2:instance("M1")
	end
	local _,bm1 = inner(u1)
	eq(slot(bm1,"D",1),rigeda.formats.eng(res:plot("op"):get("o1")[1]).."V","descended through U1: its drain is o1")
	local _,bm2 = inner(u2)
	eq(slot(bm2,"D",1),rigeda.formats.eng(res:plot("op"):get("o2")[1]).."V","through U2: o2")
	eq(slot(bm2,nil,2),"","gm inside the block was not saved: empty")
	local plain = assert(rigeda.openSchematic(amp))
	eq(slot(plain:instance("M1"),"D",1),"","opened on its own: not the simulated top, empty")
	-- nothing is saved: the file has no values
	top = assert(rigeda.openSchematic(own:component("batop")))
	m1 = top:instance("M1")
	top.dirty = true
	assert(top:save())
	local text = files.readFile(top.representation.file)
	check(not text:find("annotation",1,true) and not text:find(rigeda.formats.eng(vd).."V",1,true),
		"the schematic file keeps no annotation and no values")
	-- the results of that simulation opened again (after the session): the slots show them
	local raw = res.raw
	W.unload()
	local W2 = loadfile("../plugins/waves/init.lua")("waves","../plugins/waves")
	W2.headless = true
	W2.init(rigeda,{saveAnnotated = true})
	top = assert(rigeda.openSchematic(own:component("batop")))
	m1 = top:instance("M1")
	eq(slot(m1,"D",1),"","a new session: nothing shown")
	local opened = assert(NG.open(raw,top))
	assert(W2.annotate(true))
	eq(slot(m1,"D",1),rigeda.formats.eng(opened:annotation(top:instancePath(m1),"v.D")).."V",
		"results opened again: annotated")
	eq(slot(m1,"D",1),rigeda.formats.eng(vd).."V","the same values as then")
	-- saveAnnotated: the simulation saves what the slots would show, inside the blocks for every copy
	res = sim(top)
	local d = files.readFile(res.deck):lower()
	check(d:find("@m1[vth]",1,true) and d:find("@m1[gm]",1,true) and d:find("@m1[vdsat]",1,true) and
		d:find("@m1[id]",1,true),"saveAnnotated: the deck saves the MOS's vth, gm, vdsat and its drain current")
	check(d:find("@m.xu1.m1[gm]",1,true) and d:find("@m.xu2.m1[gm]",1,true),
		"inside the block, for both copies")
	check(slot(m1,nil,1):match("^vth=") and slot(m1,nil,3):match("^vdsat="),"saved: vth and vdsat shown")
	local _,bmb = inner(u2)
	check(slot(bmb,nil,2):match("^gm=.+S$"),"inside the block through U2: gm shown")
	W2.unload()
	local listed = {}
	for _,an in ipairs(rigeda.annotators.list()) do listed[#listed + 1] = an.name end
	check(not table.concat(listed,","):find("waves"),"the plugin unloaded: its annotator gone")
	eq(rigeda.annotators.active(),nil,"no annotator active")
	rigeda.plugins.get = getPlugin
	rigeda.schematic().dirty = false
end)

test("hierarchy: the tree, going up, opening an instance",function()
	local _,PMG = loadPhase3Plugins()
	stdProject()
	local prj = rigeda.library()
	local own = prj
	for _,n in ipairs{"hinner","hmid","htop"} do
		if own:component(n) then files.removeTree(files.join(own.folder,n)) end
	end
	own:refresh()
	-- the inner block: a resistor between its ports
	local inner = assert(rigeda.openSchematic(assert(PMG.newSchematic("hinner"))))
	local B = builder(inner,"std")
	local r1 = B.place("R",0,0,"R1")
	B.label("A",r1,"1","port") B.label("B",r1,"2","port")
	assert(inner:save())
	assert(PMG.addSymbol("hinner"))
	-- the middle: two of it in series
	local mid = assert(rigeda.openSchematic(assert(PMG.newSchematic("hmid"))))
	B = builder(mid,"std")
	local a2 = B.place("hinner",400,0,"A2",nil,"proj")
	local a1 = B.place("hinner",0,0,"A1",nil,"proj")
	B.label("X",a1,"A","port") B.label("m",a1,"B") B.label("m",a2,"A") B.label("Y",a2,"B","port")
	B.place("SPICE",0,-300,nil,{TEXT = ".op"})
	assert(mid:save())
	assert(PMG.addSymbol("hmid"))
	-- the top: the middle once
	local top = assert(rigeda.openSchematic(assert(PMG.newSchematic("htop"))))
	B = builder(top,"std")
	local m1 = B.place("hmid",0,0,"M1",nil,"proj")
	B.label("in",m1,"X") B.label("out",m1,"Y")
	assert(top:save())
	local topRep = top.representation
	-- the tree
	local h = PMG.hierarchy(topRep)
	eq(#h,1,"the top: one part")
	eq(h[1].ref.."|"..tostring(h[1].sub and h[1].sub.component.name),"M1|hmid","M1, a block")
	local kids = h[1].children or {}
	eq(#kids,2,"inside it two parts")
	eq((kids[1] and kids[1].ref or "").."|"..(kids[2] and kids[2].ref or ""),"A1|A2","by reference")
	local leaf = kids[2] and kids[2].children and kids[2].children[1]
	check(leaf and leaf.ref == "R1" and not leaf.sub,"inside A2: R1, a part")
	eq(leaf and table.concat(leaf.path.ids,","),m1.id..","..a2.id..","..r1.id,"its path: the ids")
	eq(leaf and table.concat(leaf.path.refs,">"),"M1>A2>R1","and the references")
	eq(#PMG.children(own:component("hmid"):representation("schematic")),2,"children: the directive left out")
	-- descend twice (the path the way Descend makes it), then go up twice
	local s = assert(rigeda.openSchematic(own:component("hmid"),{path = top:instancePath(m1)}))
	eq(table.concat(s.path.refs,">"),"M1","the path's references")
	s = assert(rigeda.openSchematic(own:component("hinner"),{path = s:instancePath(s:instance("A2"))}))
	eq(table.concat(s.path.refs,">"),"M1>A2","descended again")
	local up,inst = rigeda.ascend()
	check(up and up.component.name == "hmid","up: the middle")
	eq(inst and inst.ref,"A2","the instance it was reached through")
	eq(up.path and table.concat(up.path.ids,","),m1.id,"its path: through M1")
	up,inst = rigeda.ascend()
	check(up and up.component.name == "htop","up again: the top")
	eq(inst and inst.ref,"M1","through M1")
	eq(up.path,nil,"the top has no path")
	local none,msg = rigeda.ascend()
	check(not none and tostring(msg):find("Not inside a block",1,true),"at the top: no way up: "..tostring(msg))
	-- open from the tree: a block (inside, as that copy), a part (its schematic, it selected)
	local sb = assert(PMG.openInstance(kids[1]))
	check(sb.component.name == "hinner" and table.concat(sb.path.refs,">") == "M1>A1","a block: its inside, as A1")
	local sp,ri = PMG.openInstance(leaf)
	check(sp and sp.component.name == "hinner" and table.concat(sp.path.refs,">") == "M1>A2","a part: the schematic it is in")
	eq(ri and ri.ref,"R1","and the part")
	eq(rigeda.parentOf(nil),nil,"parentOf without a path")
	-- going down and up: the project manager's goDown (the selected block) and goUp
	local ed = require("rigeda.editor")
	top = assert(rigeda.openSchematic(topRep))
	ed.detach() ed.attach()
	local none2,why = PMG.goDown()
	check(not none2 and why:find("Select a block",1,true),"down with nothing selected: "..tostring(why))
	ed.select({{kind = "instance",inst = top:instance("M1")}})
	local d1 = assert(PMG.goDown())
	check(d1.component.name == "hmid" and table.concat(d1.path.refs,">") == "M1","down into the selected block")
	local d2 = assert(PMG.goDown(d1:instance("A1")))
	eq(table.concat(d2.path.refs,">"),"M1>A1","down into a block given")
	local u1,ui = PMG.goUp()
	check(u1 and u1.component.name == "hmid" and ui and ui.ref == "A1","up: the block selected")
	check(ed.selection[1] and ed.selection[1].inst == ui,"it is the selection")
	PMG.goUp()
	local none3,why3 = PMG.goUp()
	check(not none3 and why3:find("At the top",1,true),"up at the top: "..tostring(why3))
	-- the right click Descend goes through rigeda.descend
	local mid1
	for _,it in ipairs(rigeda.schematic():contextMenu(rigeda.schematic():instance("M1"))) do
		if it.id == "descend" then it.action(rigeda.schematic():instance("M1")) mid1 = true end
	end
	check(mid1 and rigeda.schematic().component.name == "hmid" and rigeda.schematic().path,"right click Descend: as that copy")
	-- with changes: the asker is asked; staying keeps the schematic and its changes
	local asked = 0
	rigeda.leaveAsker = function() asked = asked + 1 return false end
	local here = rigeda.schematic()
	here:instance("A1"):setProperty("NOTE","x")
	check(here.dirty,"a change")
	local stay,swhy = rigeda.descend(here:instance("A1"))
	check(not stay and swhy == "Cancelled" and asked == 1,"down from a schematic with changes: asked, stays")
	eq(rigeda.schematic(),here,"still the same schematic")
	stay,swhy = rigeda.ascend()
	check(not stay and swhy == "Cancelled" and asked == 2 and here.dirty,"up: asked, stays, the change kept")
	-- the asker saves them: then it goes
	rigeda.leaveAsker = function(sc) asked = asked + 1 return sc:save() end
	local upd = assert(rigeda.ascend())
	check(upd.component.name == "htop" and asked == 3,"saved, then up")
	rigeda.leaveAsker = nil
	local back = assert(rigeda.openSchematic(own:component("hmid")))
	eq(back:instance("A1").properties.NOTE,"x","the change was saved")
	back:instance("A1"):setProperty("NOTE",nil)
	assert(back:save())
	-- closing the project: with changes the asker is asked (staying keeps it open); the listeners see no project
	local prjNow = rigeda.library()
	back:instance("A1"):setProperty("NOTE","y")
	rigeda.leaveAsker = function() return false end
	local cl,clwhy = PMG.closeProject()
	check(not cl and clwhy == "Cancelled" and rigeda.library() == prjNow and rigeda.schematic() == back,
		"close with changes, the asker says stay: still open")
	rigeda.leaveAsker = function() return true end		-- drop the change
	local heard
	rigeda.events.subscribe("libraryClosed",function(p) heard = {p,rigeda.library()} end,"closetest")
	check(PMG.closeProject() == true,"closed")
	rigeda.leaveAsker = nil
	check(rigeda.library() == nil and rigeda.schematic() == nil,"no project, no schematic")
	check(heard and heard[1] == prjNow and heard[2] == nil,"projectClosed gives the project; rigeda.library() is nil then")
	local again,awhy = PMG.closeProject()
	check(not again and awhy == "No project is open","closing again: "..tostring(awhy))
end)

test("tutorials: the bom and xyce plugins",function()
	-- a stand-in for Xyce (or the real one: XYCE=<Xyce program>): it writes a raw file and a log
	local fake = OUT.."/fakexyce"
	files.mkdirs(fake)
	files.writeFile(fake.."/xyce.lua",[[
local a = {...}
local raw,log,deck
for i = 1,#a do
	if a[i] == "-r" then raw = a[i+1] elseif a[i] == "-l" then log = a[i+1] else deck = a[i] end
end
local text = io.open(deck):read("a")
local f = io.open(log,"w")
f:write("*** Xyce stand-in\n")
if text:find("FAILME") then
	f:write("Netlist error in file "..deck.."\n at or near line 3\n Unrecognized fields for device R3\n",
		"Simulation aborted due to error.  There are 0 MSG_FATAL errors and 1 MSG_ERROR\n errors\n")
	f:close()
	os.exit(1)
end
f:write("***** Solution Summary *****\n")
f:close()
f = io.open(raw,"w")
f:write("Title: stand-in\nDate: x\nPlotname: Transient Analysis\nFlags: real\nNo. Variables: 2\nNo. Points: 2\n",
	"Variables:\n\t0\tTIME\ttime\n\t1\tV(OUT)\tvoltage\nValues:\n0\t0.0e+00\n\t0.0e+00\n1\t1.0e-03\n\t6.32e-01\n")
f:close()
]])
	local windows = package.config:sub(1,1) == "\\"
	local prog = fake..(windows and "/xyce.bat" or "/xyce.sh")
	local lua = arg[-1] or "lua"
	files.writeFile(prog,(windows and '@"' or '#!/bin/sh\n"')..lua..'" "'..fake..'/xyce.lua" '..(windows and "%*" or '"$@"').."\n")
	if not windows then os.execute('chmod +x "'..prog..'"') end
	local real = os.getenv("XYCE")
	rigeda.config.plugins = {
		{name = "properties",path = PLUGINDIR.."/properties"},
		{name = "projectmanager",path = PLUGINDIR.."/projectmanager"},
		{name = "netlister",path = PLUGINDIR.."/netlister"},
		{name = "ngspice",path = PLUGINDIR.."/ngspice"},
		{name = "bom",path = files.abs("../doc/tutorials/bom")},
		{name = "xyce",path = files.abs("../doc/tutorials/xyce"),settings = {xyce = real or prog}},
	}
	rigeda.config._DIR = OUT
	local failures = rigeda.loadPlugins()
	eq(#failures,0,"the plugins load: "..table.concat(failures,"; "))
	local BOM,XY = rigeda.plugins.get("bom"),rigeda.plugins.get("xyce")
	check(not BOM.list(),"no schematic: no list")
	-- the bill of materials
	stdProject()
	local sch = freshSchematic("tutrc")
	local function place(c,x,y,ref,props)
		local inst = assert(sch:place("std",c,nil,x,y))
		if ref then inst:setRef(ref) end
		for k,val in pairs(props or {}) do inst:setProperty(k,val) end
		return inst
	end
	local v1 = place("V",0,0,"V1",{DC = "0",TRAN = "PULSE(0 1 0 1n 1n 5m 10m)"})
	local r1 = place("R",200,100,"R1",{VALUE = "1k"})
	local c1 = place("C",400,0,"C1",{VALUE = "1u"})
	local extra = {		-- for the bill of materials only: taken away before the simulation
		place("R",600,100,"R2",{VALUE = "1k"}),
		place("R",800,100,"R3",{VALUE = "2k, 1%"}),
		place("C",1000,0,"C2"),			-- its value: the component's default (1p)
	}
	local spice = place("SPICE",0,-300,nil,{TEXT = ".tran 10u 3m"})
	local function pin(inst,p) return inst:port(p):position() end
	local function label(name,inst,p) local x,y = pin(inst,p) assert(sch:label(name,x,y)) end
	label("in",v1,"P") label("in",r1,"1") label("out",r1,"2") label("out",c1,"1")
	for _,g in ipairs{{v1,"N"},{c1,"2"}} do
		local x,y = pin(g[1],g[2])
		local gnd = assert(sch:place("std","GND",nil,x,y-60))
		local gx,gy = gnd:port("G"):position()
		assert(sch:wire{x,y,gx,gy})
	end
	local lines = assert(BOM.list())
	local got = {}
	for _,l in ipairs(lines) do got[#got + 1] = l.comp.." "..l.value.." "..l.count.." "..table.concat(l.refs," ") end
	eq(table.concat(got,"; "),"C 1p 1 C2; C 1u 1 C1; R 1k 2 R1 R2; R 2k, 1% 1 R3; V  1 V1",
		"one line for each component and value (no GND, no SPICE directive)")
	check(rigeda.help.text(BOM):find("write(",1,true),"help(bom) lists its functions")
	-- the method it adds to every part (the tutorial's step 8): the value, its own or the default
	eq(r1:value(),"1k","inst:value(): its own value")
	eq(extra[3]:value(),"1p","inst:value(): the component's default")
	check(rigeda.help.text("Instance:value"):find("its own or its component's default",1,true),
		"help(\"Instance:value\") shows the method's comment")
	rigeda.plugins.unload("bom")
	eq(rigeda.Instance.value,nil,"unloaded: the method is taken away")
	local theirs = function() return "theirs" end
	rigeda.Instance.value = theirs
	assert(rigeda.plugins.reload("bom"))
	eq(rigeda.Instance.value,theirs,"another plugin's value: bom leaves it")
	rigeda.Instance.value = nil
	assert(rigeda.plugins.reload("bom"))
	BOM = rigeda.plugins.get("bom")
	eq(r1:value(),"1k","reloaded: the method is there again")
	local file = assert(BOM.write())
	eq(file,files.join(sch.component.folder,"tutrc.bom.csv"),"the file beside the schematic")
	eq(files.readFile(file),"Component,Value,Count,References\nC,1p,1,C2\nC,1u,1,C1\nR,1k,2,R1 R2\n"..
		'R,"2k, 1%",1,R3\nV,,1,V1\n',"the CSV file")
	-- Xyce: the results come to onDone and to simulationDone
	for _,inst in ipairs(extra) do sch:remove(inst) end
	eq(XY.program(),real or prog,"the program from the setting")
	local sent
	rigeda.events.subscribe("simulationDone",function(_,res) sent = res end,"tuttest")
	local done
	local job = XY.start(sch,function(res,problems) done = {res,problems} end)
	check(job and rigeda.jobs.wait(job,60),"the Xyce job ends")
	local res = done and done[1]
	check(res,"simulated: "..table.concat(done and done[2] or {},"; "))
	if res then
		eq(sent,res,"simulationDone sent with the results")
		local tran = res:plot("tran")
		local vout,time = tran:get("out")
		check(vout and #vout == #time and #time >= 2,"v(out) and the time")
		eq(#res.problems,0,"no problems: "..table.concat(res.problems,"; "))
		-- the value at 1 ms: 1 - 1/e
		local best,bv
		for k,tk in ipairs(time) do
			if not best or math.abs(tk - 1e-3) < best then best,bv = math.abs(tk - 1e-3),vout[k] end
		end
		check(bv and math.abs(bv - (1 - math.exp(-1))) < 0.02,"v(out) at 1 ms: "..tostring(bv))
		check(files.isFile(res.deck) and res.deck:find("tutrc.xyce.cir",1,true),"the netlist in sim/")
	end
	-- a netlist Xyce refuses (the stand-in only): its error is reported
	if not real then
		spice:setProperty("TEXT","* FAILME\n.tran 10u 3m")
		done = nil
		job = XY.start(sch,function(r2,p2) done = {r2,p2} end)
		rigeda.jobs.wait(job,60)
		local p = done and done[2] or {}
		check(done and not done[1],"no results")
		eq(#p,2,"the error and no results: "..table.concat(p,"; "))
		check(table.concat(p,"\n"):find("at or near line 3 Unrecognized fields for device R3",1,true) and
			table.concat(p,"\n"):find("Xyce wrote no results",1,true),"its error is reported: "..table.concat(p,"; "))
	end
	rigeda.events.unsubscribeOwner("tuttest")
	sch.dirty = false
	rigeda.config = rigeda.settings.load()
end)

test("plugin reload",function()
	local PM = require("rigeda.pluginmanager")
	local gui = rigeda.gui
	local keep = {plugins = rigeda.config.plugins,dir = rigeda.config._DIR,user = rigeda.config._SAVEFILE}
	files.removeTree(OUT.."/rluser")
	writePlugin("ra",[[return {requires = {},
		init = function(R, s)
			R.gui.addMenu("&Tools", "RA "..tostring(s.x), function() end)
			R.gui.addPanel("RA", function() end)
			R.events.subscribe("ping", function() R.events.emit("trace", "ping:"..tostring(s.x)) end, "ra")
			R.events.emit("trace", "ra:"..tostring(s.x))
		end,
		unload = function(R) R.events.emit("trace", "ra-unload") end}]])
	writePlugin("rb",[[return {requires = {"ra"}, init = function(R) R.events.emit("trace", "rb") end}]])
	local trace = {}
	rigeda.events.subscribe("trace",function(x) trace[#trace + 1] = x end,"rltest")
	rigeda.plugins.reset()
	rigeda.config.plugins = {{name = "ra",path = "plugins/ra",settings = {x = 1}},{name = "rb",path = "plugins/rb"}}
	rigeda.config._DIR = OUT
	rigeda.config._SAVEFILE = OUT.."/rluser/config.lua"
	eq(#rigeda.loadPlugins(),0,"loaded")
	local function owned()
		local n = 0
		for _,list in ipairs{gui.menus,gui.panels} do
			for _,spec in ipairs(list) do if spec.owner == "ra" then n = n + 1 end end
		end
		return n
	end
	eq(owned(),2,"its menu item and page are marked as its own")
	trace = {}
	-- new settings apply at once: ra is reloaded, then rb that requires it
	assert(PM.setSettings("ra",{x = 2}))
	eq(table.concat(trace,","),"ra-unload,ra:2,rb","unloaded, initialized with the new settings, then rb")
	eq(owned(),2,"its menu item and page once, not twice")
	local label
	for _,spec in ipairs(gui.menus) do if spec.owner == "ra" then label = spec.label end end
	eq(label,"RA 2","the menu item of the new settings")
	trace = {}
	rigeda.events.emit("ping")
	eq(table.concat(trace,","),"ping:2","only the new subscription answers")
	-- reload without a change (the file is read again)
	writePlugin("ra",[[return {requires = {}, init = function(R, s) R.events.emit("trace", "ra v2:"..tostring(s.x)) end}]])
	trace = {}
	assert(PM.reload("ra"))
	eq(table.concat(trace,","),"ra-unload,ra v2:2,rb","the plugin's file read again")
	eq(owned(),0,"the new code adds no menu: none left")
	-- unload
	assert(rigeda.plugins.unload("rb"))
	eq(rigeda.plugins.get("rb"),nil,"unloaded")
	check(not PM.reload("rb"),"reload needs a loaded plugin")
	rigeda.events.unsubscribeOwner("rltest")
	rigeda.plugins.unload("ra")
	rigeda.config.plugins,rigeda.config._DIR,rigeda.config._SAVEFILE = keep.plugins,keep.dir,keep.user
end)

test("waveforms: plot object and API",function()
	loadPhase3Plugins()
	local NG = loadfile("../plugins/ngspice/init.lua")("ngspice","../plugins/ngspice")
	NG.init(rigeda,{})
	-- a 1 kHz sine of amplitude 1 around 0.5, two periods, and an AC plot
	local rows = {"Title: * w","Date: x","Plotname: Transient Analysis","Flags: real","No. Variables: 2",
		"No. Points: 401","Variables:","\t0\ttime\ttime","\t1\tv(s)\tvoltage","Values:"}
	for k = 0,400 do
		local tk = k*5e-6
		rows[#rows + 1] = k.."\t\t"..string.format("%.15e",tk)
		rows[#rows + 1] = "\t"..string.format("%.15e",0.5 + math.sin(2*math.pi*1000*tk))
	end
	rows[#rows + 1] = ""
	for _,l in ipairs{"Title: * w","Date: x","Plotname: AC Analysis","Flags: complex","No. Variables: 2",
		"No. Points: 2","Variables:","\t0\tfrequency\tfrequency","\t1\tv(s)\tvoltage","Values:",
		"0\t\t1.0e+01,0.0e+00","\t1.0e+00,0.0e+00","1\t\t1.0e+04,0.0e+00","\t0.0e+00,1.0e-01",""} do rows[#rows + 1] = l end
	local plots = NG.readRaw(table.concat(rows,"\n"))
	local results = {plots = plots,plot = function(self,kind)
		for k = #self.plots,1,-1 do if not kind or self.plots[k].kind == kind then return self.plots[k] end end
	end}
	local Plot = loadfile("../plugins/waves/plot.lua")()
	local p = Plot.new()
	p:setData(results)
	local tr,err = p:add("s",{plot = "tran"})
	check(tr and tr.x and #tr.x == 401,"a trace from the results: "..tostring(err))
	check(not p:add("nosuch",{plot = "tran"}),"a signal not in the results is not added")
	local function near(a,b,tol,msg) check(a and math.abs(a - b) <= tol,msg..": "..tostring(a)) end
	near(p:measure("s","max"),1.5,1e-3,"max")
	near(p:measure("s","min"),-0.5,1e-3,"min")
	near(p:measure("s","pp"),2,2e-3,"peak to peak")
	near(p:measure("s","avg"),0.5,1e-3,"average")
	near(p:measure("s","rms"),math.sqrt(0.25 + 0.5),1e-3,"rms")
	near(p:measure("s","period"),1e-3,1e-6,"period")
	near(p:measure("s","freq"),1000,1,"frequency")
	near(p:measure("s","at",0.25e-3),1.5,1e-3,"value at a time")
	near(p:measure("s","cross",0.5,"rise"),1e-3,1e-6,"the first rising crossing")
	near(p:measure("s","freq",nil,nil,1.2),1000,1,"frequency at a level given")
	-- a decaying ringing around 1 (an RLC step): its damped frequency, not a bias from the transient
	local ring = Plot.new()
	local rx,ry = {},{}
	for k = 0,900 do
		local tk = k*5e-6
		rx[#rx + 1],ry[#ry + 1] = tk,1 - 2*math.exp(-tk/2e-3)*math.cos(2*math.pi*1583*tk)
	end
	ring.list = {{signal = "r",x = rx,y = ry,color = {0,0,0}}}
	near(ring:measure("r","freq"),1583,5,"the damped frequency of a ringing")
	-- ranges and pixels
	local x1,x2,y1,y2 = p:ranges()
	check(x1 == 0 and math.abs(x2 - 2e-3) < 1e-12 and y1 < -0.5 and y2 > 1.5,"the ranges hold the data")
	local px,py = p:toPixel(1e-3,0.5,800,500)
	local bx,by = p:fromPixel(px,py,800,500)
	near(bx,1e-3,1e-12,"pixels back to x") near(by,0.5,1e-9,"pixels back to y")
	p:zoom(1e-3,0.5e-3)
	local z1,z2 = p:ranges()
	check(z1 == 0.5e-3 and z2 == 1e-3,"zoom (in either order)")
	near(p:measure("s","max"),0.5,1e-3,"measured over the range shown (0.5 to 1 ms: 0.5 down to -0.5 and back)")
	p:autoscale()
	p:setCursor(1,0.25e-3)
	local vals,cx = p:cursorValues(1)
	near(vals[1].value,1.5,1e-3,"the value at the cursor") eq(cx,0.25e-3,"the cursor's x")
	local cmds,blocks = p:script(800,500)
	local all = table.concat(cmds,"\n")
	check(all:find("set terminal luacmd size 800,500",1,true) and all:find("set xrange",1,true) and blocks["$T1"],
		"the gnuplot script and its data")
	check(not all:find("logscale",1,true),"a transient plot is linear")
	check(all:find("with lines lw 2",1,true),"a trace is a line by default")
	local dots = Plot.new()
	dots:add("d",{data = {x = {0,1,2},y = {1,0,1}},style = "points"})
	dots:add("e",{data = {x = {0,1,2},y = {0,1,0}},style = "linespoints"})
	local ds = table.concat(dots:script(800,500),"\n")
	check(ds:find("$T1 with points pt 7",1,true) and ds:find("$T2 with linespoints lw 2 pt 7",1,true),
		"style: points and linespoints")
	-- many points: gnuplot gets a few per pixel column, the peaks kept
	local manyx,manyy = {},{}
	for k = 1,400000 do
		manyx[k] = (k - 1)*5e-8
		manyy[k] = math.sin(2*math.pi*1000*manyx[k])
	end
	manyy[123457] = 5			-- a one-point spike
	manyy[200000] = 0/0		-- a NaN
	local big = Plot.new()
	big.list = {{signal = "b",x = manyx,y = manyy,color = {0,0,0}}}
	local t0 = os.clock()
	local _,bb = big:script(800,500)
	local secs = os.clock() - t0
	local nrows = select(2,bb["$T1"]:gsub("\n","")) + 1
	check(nrows < 4*800,"400000 points: "..nrows.." rows for gnuplot")
	check(secs < 2,"and quickly: "..string.format("%.2f s",secs))
	check(bb["$T1"]:find(" 5\n",1,true),"the spike is kept")
	check(not bb["$T1"]:find("nan",1,true),"no NaN")
	local idx = Plot.thin(manyx,manyy,0.005,0.01,700)
	check(manyx[idx[1]] < 0.005 and manyx[idx[#idx]] > 0.01,"zoomed: a point beyond each end of the range")
	check(#idx < 4*700 + 10,"zoomed: few points")
	eq(#Plot.thin({1,2,3},{4,5,6},1,3,100),3,"few points: all of them")
	-- the ranges: worked out once, and over a zoom only the points in it
	local rx1,rx2,_,ry2 = big:ranges()
	check(rx1 == 0 and math.abs(rx2 - manyx[#manyx]) < 1e-12 and ry2 > 5,"the ranges of 400000 points, the spike in")
	big:zoom(0.0001,0.0002)
	t0 = os.clock()
	local _,_,zy1,zy2 = big:ranges()
	check(os.clock() - t0 < 0.05,"zoomed: the y range quickly")
	local lo,hi = math.huge,-math.huge
	for k = 1,#manyx do
		if manyx[k] >= 0.0001 and manyx[k] <= 0.0002 and manyy[k] == manyy[k] then
			lo,hi = math.min(lo,manyy[k]),math.max(hi,manyy[k])
		end
	end
	local m = (hi - lo)*0.06
	check(math.abs(zy1 - (lo - m)) < 1e-9 and math.abs(zy2 - (hi + m)) < 1e-9,"zoomed: the y range of the points in it")
	big:autoscale()
	-- AC: in dB on a log frequency axis
	local q = Plot.new()
	q:setData(results)
	local at = q:add("s",{plot = "ac"})
	near(at.y[1],0,1e-9,"0 dB") near(at.y[2],-20,1e-9,"-20 dB")
	check(table.concat(q:script(800,500),"\n"):find("set logscale x",1,true),"AC on a log axis")
	near(Plot.new():setData(results):add("s",{plot = "ac",part = "phase"}).y[2],90,1e-9,"the phase")
	-- the part shown: every AC trace, and the ones added later
	eq(q:partShown(),"db","dB at the start")
	local _,_,dby1 = q:ranges()		-- the extents are kept: they must not outlive the part
	q:zoom(nil,nil,-30,0)
	check(q:setPart("phase"),"setPart")
	eq(q:partShown(),"phase","the phase is shown") near(at.y[2],90,1e-9,"the trace shows its phase")
	local _,_,phy1,phy2 = q:ranges()
	check(phy2 >= 90 and phy1 > dby1,"the y range of the phase, not the dB's or its zoom")
	check(table.concat(q:script(800,500),"\n"):find("(phase)",1,true),"the legend says phase")
	check(not q:setPart("nosuch") and q:partShown() == "phase","an unknown part is refused")
	q:clear()
	near(q:add("s",{plot = "ac"}).y[2],90,1e-9,"a trace added later shows the phase too")
	q:add("s",{plot = "ac",part = "db"})
	eq(q:partShown(),nil,"dB and phase together: no one part")
	q:setPart("db")
	eq(#q:traces(),1,"the same signal twice becomes one trace") near(q:traces()[1].y[2],-20,1e-9,"in dB")
	q:clear()
	local st = q:add("s",{plot = "tran"})
	local y5 = st.y[5]
	q:setPart("mag")
	eq(st.y[5],y5,"real values have no parts")
	check(not q:isXlog(),"a transient after an AC plot: a linear axis again")
	-- curves of one's own: fixed data, and worked out from the results (again for new results)
	local o = Plot.new()
	local line = o:add("line",{data = {x = {0,1,2},y = {0,2,4}}})
	check(line and line.x and #line.y == 3,"a curve of fixed data, without results")
	near(o:valueAt("line",1.5),3,1e-12,"its value between its points")
	near(o:measure("line","max"),4,1e-12,"measured like a signal")
	o:setData(results)
	local dbl,derr = o:add("double",{plot = "tran",compute = function(get)
		local v,t = get("s")
		local y = {}
		for k = 1,#v do y[k] = 2*v[k] end
		return t,y
	end})
	check(dbl and dbl.y and #dbl.y == 401,"a curve worked out from the results: "..tostring(derr))
	near(o:measure("double","max"),3,2e-3,"twice the signal: its max")
	local gain = o:add("gain",{plot = "ac",compute = function(get) local v,fr = get("s") return fr,v end})
	near(gain.y[2],-20,1e-9,"complex values, in dB")
	check(gain.complex and gain.kind == "ac","a complex curve of the AC plot")
	local tranOnly = {kind = "tran",get = function(_,name) if name == "s" then return {1,1},{0,1} end end}
	o:setData({plots = {tranOnly},plot = function(_,kind) if not kind or kind == "tran" then return tranOnly end end})
	eq(dbl.y and dbl.y[1],2,"worked out again from new results")
	check(gain.error and gain.error:find("no ac plot",1,true),"a curve whose plot is gone waits: "..tostring(gain.error))
	local bad,why = o:add("bad",{compute = function(get) return get("nosuch") end})
	check(not bad and tostring(why):find("nosuch",1,true),"a curve that fails is not added: "..tostring(why))
	local bad2,why2 = o:add("bad2",{data = {x = {1,2},y = {1}}})
	check(not bad2 and tostring(why2):find("same length",1,true),"x and y of different lengths are refused")
	-- the points as they were given: the tables changed afterwards (an x reused for the next curve) change nothing
	local xs,ys = {0,1,2},{3,4,5}
	local kept = o:add("kept",{data = {x = xs,y = ys}})
	for k = 4,6 do xs[k] = k end
	check(kept and #kept.x == 3 and #kept.y == 3,"a fixed curve keeps its points when its tables grow")
	o:setData(results)
	check(#kept.x == 3 and o:ranges(),"and is still drawn after new results")
	o:remove("kept")
	local color = line.color
	local line2 = o:add("line",{data = {x = {0,1},y = {5,5}}})
	local count = 0
	for _,t in ipairs(o:traces()) do if t.signal == "line" then count = count + 1 end end
	check(count == 1 and line2.y[1] == 5 and line2.color == color,"the same name replaces the curve, keeping its color")
	o:remove("line")
	for _,t in ipairs(o:traces()) do check(t.signal ~= "line","removed by its name") end
	-- the plugin's API, without a window
	local W = loadfile("../plugins/waves/init.lua")("waves","../plugins/waves")
	W.headless = true
	W.init(rigeda,{})
	eq(rigeda.waves,W,"rigeda.waves")
	rigeda.events.emit("simulationDone",nil,results)
	eq(W.results(),results,"it keeps the last results")
	W.add("s",{plot = "tran"})
	near(W.measure("s","pp"),2,2e-3,"waves.measure")
	near(W.value("s","freq"),1000,1,"waves.value")
	eq(#W.viewer().plot:measurements(),1,"the measurement is kept")
	local cval = W.cursor(1,0.75e-3)
	near(cval[1].value,-0.5,1e-3,"waves.cursor")
	W.clear() W.add("s",{plot = "ac"})
	check(W.part("phase"),"waves.part")
	near(W.value("s","at",1e9),90,1e-9,"waves.part: the value is the phase")
	W.clear() W.part("db")
	eq(W.eng(1.5e-3),"1.5m","engineering numbers")
	eq(W.eng(0.0005).."|"..W.eng(2200).."|"..W.eng(0).."|"..W.eng(-3e-9),"500u|2.2k|0|-3n","engineering numbers")
	eq(W.eng(-1.146e-61).."|"..W.eng(2e-15),"0|2f","numerical noise is 0; a femto is not")
	p:zoom(0,1e-3)
	local zs = table.concat(p:script(880,500),"\n")
	check(zs:find('"200u" 0.0002,',1,true) and zs:find('"1m" 0.001)',1,true),"ticks labelled 200u ... 1m")
	-- strips: the traces go in the strip in use; zoom and cursors shared by the strips of the same kind of plot
	W.clear()
	W.add("s",{plot = "tran"})
	local s2 = W.addStrip()
	local strips,active = W.strips()
	eq(#strips.."|"..active,"2|2","a strip added under the one in use, and in use")
	W.add("s",{plot = "tran"})
	eq(#s2.list.."|"..#strips[1].list,"1|1","each strip its traces")
	local s3 = W.addStrip()
	W.add("s",{plot = "ac"})
	W.strip(1)
	W.zoom(0,1e-3)
	local a1,a2 = strips[1]:ranges()
	eq(a1.."|"..a2,"0|0.001","the zoom is shared by the strips of the same plot")
	local c1 = s3:ranges()
	check(c1 > 1,"not by an AC strip: "..tostring(c1))
	W.cursor(1,0.5e-3)
	eq(tostring(strips[1].cursors[1]).."|"..tostring(s3.cursors[1]),"0.0005|nil","cursors shared the same way")
	W.strip(3)
	W.scale{ylog = true}
	check(s3:isYlog() and s3:isXlog() and not s2:isYlog(),"log y for the strip in use")
	W.part("mag")
	local _,_,ly1,ly2 = s3:ranges()
	check(ly1 > 0 and ly2 > ly1,"a log y range is above 0: "..ly1.." "..ly2)
	W.strip(1)
	W.scale{xlog = true}
	local lx1 = strips[1]:ranges()
	check(lx1 > 0 and strips[2]:isXlog(),"log x: above 0 (a transient starts at 0), for the strips sharing x: "..lx1)
	W.scale{xlog = false}
	W.removeStrip(2)
	strips,active = W.strips()
	eq(#strips.."|"..active.."|"..tostring(strips[2] == s3),"2|1|true","a strip removed")
	W.removeStrip(1) W.removeStrip(1)
	strips = W.strips()
	eq(#strips.."|"..#strips[1].list,"1|0","the last strip is only emptied")
	-- the strip a trace goes in
	local tr3 = W.add("s",{plot = "tran",strip = 3})
	strips,active = W.strips()
	check(tr3 and #strips == 3 and active == 1 and strips[3].list[1] == tr3 and #strips[1].list == 0,
		"strip = 3 adds the strips down to 3, the one in use stays")
	check(W.add("s",{plot = "ac",strip = 2}) and #strips[2].list == 1,"strip = 2")
	check(not W.add("s",{strip = 0}) and not W.add("s",{strip = 1.5}),"a strip is a whole number from 1")
	check(W.remove("s",3) and #strips[3].list == 0 and #strips[2].list == 1,"waves.remove(signal, n)")
	check(W.clear(2) and #strips[2].list == 0 and not W.clear(9),"waves.clear(n)")
	W.removeStrip(3) W.removeStrip(2)
	-- results open beside the last ones
	local raw = os.tmpname()
	local fh = io.open(raw,"wb")
	fh:write(table.concat(rows,"\n"))
	fh:close()
	local plugGet = rigeda.plugins.get
	rigeda.plugins.get = function(n) if n == "ngspice" then return NG end return plugGet(n) end
	local nm,lerr = W.load(raw)
	rigeda.plugins.get = plugGet
	check(nm and W.source(nm) and W.source(nm).plots[1].kind == "tran","waves.load: "..tostring(nm or lerr))
	check(W.results() == results,"loaded results are not the last results")
	eq(#W.sources(),2,"two results open")
	local own2 = W.add("s",{plot = "tran",source = nm})
	local last2 = W.add("s",{plot = "tran"})
	check(own2 and last2 and own2 ~= last2 and own2.source ~= nil,"the same signal of two results")
	local mixed = table.concat(W.viewer().plot:script(800,400),"\n")
	check(mixed:find("s ["..nm.."]",1,true),"the legend names the results of each trace")
	check(not W.add("s",{source = "nosuch"}),"results not open are refused")
	check(W.closeSource(nm) and #W.viewer().plot.list == 1 and #W.sources() == 1,"closed: its traces go")
	os.remove(raw)
	-- numbers as typed in the viewer
	local V = dofile("../plugins/waves/viewer.lua"){}
	eq(V.number("1.5m").."|"..V.number("2u").."|"..V.number("10kHz").."|"..V.number("1meg").."|"..V.number(" 1e-3 "),
		"0.0015|2e-06|10000.0|1000000.0|0.001","numbers with suffixes")
	check(V.number("") == nil and V.number("x1") == false,"empty, and not a number")
	W.unload()
	eq(rigeda.waves,nil,"unloaded")
	rigeda.events.unsubscribeOwner("waves")
end)

test("inside a sheet: a click selects the wire or the part there; the zone strip and the title block the sheet",function()
	local prj = stdProject()
	local SHEETS = files.abs("../libs/sheets")
	if not prj:library("sheets") then
		assert(prj:addLibrary{name = "sheets",path = SHEETS,pathMode = "relative",componentMode = "linked"})
		assert(prj:save())
	end
	local sch = freshSchematic("sheetclick")
	editor.detach()
	editor.attach()
	local sh = assert(sch:place("sheets","SheetA",nil,0,0))
	local x1,y1,x2,y2
	for _,o in ipairs(sh:shapes()) do
		if o.shape ~= "TEXT" then
			for k = 1,#o.x do
				x1,x2 = math.min(x1 or o.x[k],o.x[k]),math.max(x2 or o.x[k],o.x[k])
				y1,y2 = math.min(y1 or o.y[k],o.y[k]),math.max(y2 or o.y[k],o.y[k])
			end
		end
	end
	local cx,cy = math.floor((x1+x2)/2/10)*10,math.floor((y1+y2)/2/10)*10
	local r = assert(sch:place("std","R",nil,cx,cy))
	local px,py = r:port("2"):position()
	assert(sch:wire{px,py,px+200,py})
	local h = editor.hit(px+100,py)
	eq(h and h.kind,"wire","a wire inside the sheet: the wire")
	h = editor.hit(cx+300,cy+150)
	eq(h,nil,"the empty inside of the frame: nothing")
	local ax,ay = r:port("1"):position()
	h = editor.hit(math.floor((ax+px)/2),math.floor((ay+py)/2))
	check(h and h.kind == "instance" and h.inst == r,"inside the resistor: the resistor")
	eq(sch:attachAt(cx+300,cy+150).kind,"drawing","a slot put in the empty inside: the drawing's")
	h = editor.hit(x1,math.floor((y1+y2)/2))
	check(h and h.inst == sh,"on the frame's line: the sheet")
	h = editor.hit(x1+12,math.floor((y1+y2)/2))
	check(h and h.inst == sh,"in the zone strip between the frame and the inner border: the sheet")
	h = editor.hit(x2-35,y1+35)
	check(h and h.inst == sh,"in the title block: the sheet")
	sch.dirty = false
end)

test("sheets library",function()
	local _,PMG,NL = loadPhase3Plugins()
	local prj = stdProject()
	local SHEETS = files.abs("../libs/sheets")
	if not prj:library("sheets") then
		assert(prj:addLibrary{name = "sheets",path = SHEETS,pathMode = "relative",componentMode = "linked"})
		assert(prj:save())
	end
	local paper = require("rigeda.paper")
	local own = prj
	if own:component("sheet1") then files.removeTree(files.join(own.folder,"sheet1")) own:refresh() end
	local sch = freshSchematic("sheet1")
	check(sch.created and os.date("%Y-%m-%d",sch.created) == os.date("%Y-%m-%d"),"a new schematic has its creation date")
	local sh = assert(sch:place("sheets","SheetA",nil,0,0))
	eq(sh.properties.PROJECT,"proj","project name filled in")
	eq(sh.properties.SCHEMATIC,"sheet1","schematic name filled in")
	eq(sh.properties.CREATED,os.date("%Y-%m-%d"),"created date filled in")
	eq(sh.properties.MODIFIED,os.date("%Y-%m-%d"),"modified: the created date before the first save")
	eq(sh.properties.REVISION,"A","default revision")
	eq(sh.ref,nil,"a sheet has no reference")
	local texts = {}
	for _,t in ipairs(sh:propertyTexts()) do texts[#texts + 1] = t.data.text end
	check(table.concat(texts,"|"):find("Schematic: sheet1",1,true),"shown in the title block")
	-- the ruler origin on the paper's corner (the frame is 25 units inside) and the paper
	local xmin,_,_,ymax = paper.bounds{{kind = "instance",inst = sh}}
	local px,py = paper.toPaper(sch,xmin,ymax)
	check(math.abs(px - 6.35) < 1e-9 and math.abs(py - 6.35) < 1e-9,"the frame is 6.35 mm inside the paper's corner")
	eq(sch.data.paper.size,"LETTER","the paper of an A sheet")
	local opts = paper.printOptions(sch,sch.cnvobj)
	eq(opts.paper,"LETTER","printed on letter")
	check(math.abs((opts.area.xmax - opts.area.xmin) - 1100) < 1e-6,"the print area is the sheet: 11 inch")
	-- not annotated, not in the netlist
	local r = assert(sch:place("std","R",nil,300,-300))
	PMG.annotate(sch)
	eq(sh.ref,nil,"not annotated")
	eq(r.ref,"R1","the resistor is")
	local text,problems = NL.netlist(sch)
	check(not table.concat(problems,";"):find("SheetA",1,true) and not text:find("Sheet",1,true),"not in the netlist")
	-- saving fills in the modified date; reopening keeps it all and is not a change
	assert(sch:save())
	check(sch.modified and sch.modified >= sch.created,"saved: modified date")
	eq(sh.properties.MODIFIED,os.date("%Y-%m-%d"),"modified date shown")
	local created = sch.created
	sch = freshSchematic("sheet1")
	eq(sch.created,created,"the creation date is kept in the file")
	check(not sch.dirty,"opening does not change the schematic")
	local sh2
	for _,i in ipairs(sch:instances()) do if i.lib == "sheets" then sh2 = i end end
	eq(sh2.properties.SCHEMATIC,"sheet1","filled in after opening")
	eq(select(3,paper.origin(sch)),true,"origin kept")
end)

test("a library opens as a project",function()
	local LIB = OUT.."/libedit"
	files.removeTree(LIB)
	assert(files.copyTree(files.abs("../libs/basic"),LIB))
	local before = files.readFile(LIB.."/library.data.lua")
	local prj = assert(rigeda.openLibrary(LIB))
	eq(prj.name,"basic","named by its data file")
	eq(#prj:libraries(),1,"only its own library")
	local own = prj
	check((own == rigeda.library()),"the library is the project's own library")
	local r = assert(own:component("R"))
	eq(r:prefix(),"R","its library.lua answers")
	local sym = assert(rigeda.openSchematic(r:representation("symbol")))
	eq(sym.kind,"drawing","the symbol opens to edit")
	eq(files.readFile(LIB.."/library.data.lua"),before,"opening writes nothing")
	local c = assert(own:newComponent("RX"))
	check(files.isFile(LIB.."/RX/component.lua"),"a new component goes in the library")
	eq(c.library,own,"of the library")
	local empty = OUT.."/notalib"
	files.removeTree(empty)
	assert(files.mkdirs(empty))
	check(not rigeda.openLibrary(empty),"an empty folder is not a project")
end)

test("a project of before: project.lua becomes library.data.lua",function()
	local OLD = OUT.."/oldproject"
	files.removeTree(OLD)
	assert(files.mkdirs(OLD))
	assert(data.save(OLD.."/project.lua",{name = "old",data = {k = 1},libraries = {
		{name = "basic",path = files.rel(STDLIB,OLD),pathMode = "relative",componentMode = "linked"}}},"rigeda project"))
	files.writeFile(OLD.."/library.lua",require("rigeda.library").OLDCODE[1])	-- the one rigeda wrote
	local lib = assert(rigeda.openLibrary(OLD))
	eq(lib.name,"old","its name")
	eq(names(lib:libraries()),"old,basic","its list")
	eq(lib.data.k,1,"its data")
	check(not files.isFile(OLD.."/project.lua"),"project.lua is gone")
	check(not files.isFile(OLD.."/library.lua"),"the library.lua rigeda wrote is gone")
	local t = assert(data.loadTable(OLD.."/library.data.lua"))
	check(t.name == "old" and t.libraries[1].name == "basic" and t.pinTypes[1] == "passive","library.data.lua has it all")
	eq(lib:pinTypes()[2],"input","the pin types")
	-- a library.lua of its own stays
	rigeda.closeLibrary()
	local OWN = OUT.."/oldproject2"
	files.removeTree(OWN)
	assert(files.mkdirs(OWN))
	assert(data.save(OWN.."/project.lua",{name = "old2",libraries = {}},"rigeda project"))
	files.writeFile(OWN.."/library.lua","return {events = {}}\n")
	assert(rigeda.openLibrary(OWN))
	check(files.isFile(OWN.."/library.lua") and files.isFile(OWN.."/library.data.lua"),"its own library.lua stays")
	-- the data file holds no code
	files.writeFile(OWN.."/library.data.lua","{name = os.getenv('HOME')}\n")
	local bad = rigeda.library()
	bad:refresh()
	check(not data.loadTable(OWN.."/library.data.lua"),"a data file with code is refused")
	rigeda.closeLibrary()
end)

test("update a symbol with shapes after its property texts",function()
	local prj = assert(rigeda.openLibrary(PRJ))
	local own = prj
	if own:component("tb") then files.removeTree(files.join(own.folder,"tb")) own:refresh() end
	local c = assert(own:newComponent("tb",{prefix = "X"}))
	local doc = assert(rigeda.openSchematic(c:defaultRepresentation()))
	local dc = doc.cnvobj
	assert(dc:drawObj("RECT",{{x = 0,y = 0},{x = 40,y = 40}}))
	assert(dc:drawObj("TEXT",{{x = 50,y = 0}},{text = "$(ref)",format = "$(ref)"}))
	assert(dc:drawObj("BLOCKINGRECT",{{x = -10,y = -10},{x = 50,y = 50}}))
	assert(doc:save())
	local sch = freshSchematic("tbsch")
	local inst = assert(sch:place(own.name,"tb",nil,100,100))
	eq(#inst:propertyTexts(),1,"the property text")
	local ok,msg = sch:update(inst)
	check(ok,"updated: "..tostring(msg))
	eq(#inst:propertyTexts(),1,"the property text kept")
	eq(#inst:shapes(),3,"rectangle, text and blocking rectangle")
	assert(sch:save())
	sch = assert(rigeda.openSchematic("tbsch"))
	eq(#sch:instances()[1]:shapes(),3,"opens again")
end)

test("bad junctions are repaired",function()
	local sch = freshSchematic("junc")
	assert(sch:wire{0,0,100,0,100,100})
	assert(sch:wire{100,100,200,100})
	assert(sch:save())
	-- a junction at a plain bend in the file: lua-gl alone refuses to load it
	local file = sch.representation.file
	local t = assert(data.load(file))
	local d = tu.s2tr(t.drawing)
	d.conn[1].junction = {{x = 100,y = 0}}
	t.drawing = tu.t2sr(d)
	assert(data.save(file,t,"rigeda schematic"))
	sch = assert(rigeda.openSchematic("junc"))
	check(table.concat(sch.warnings,";"):find("repaired",1,true),"reported")
	check(sch.dirty,"a change to save")
	eq(#sch.cnvobj.drawn.conn[1].junction,0,"no junction at the bend")
	assert(sch:save())
	sch = assert(rigeda.openSchematic("junc"))
	check(not table.concat(sch.warnings,";"):find("repaired",1,true),"saved repaired")
	-- on the canvas, after an edit
	local cn = sch.cnvobj.drawn.conn[1]
	cn.junction = {{x = 100,y = 0}}
	eq(#sch:fixJunctions(),1,"one wire repaired")
	eq(#cn.junction,0,"bend has no junction")
	-- a real junction is kept or made
	assert(sch:wire{100,50,150,50})
	sch:fixJunctions()
	local j = {}
	for _,c in ipairs(sch.cnvobj.drawn.conn) do
		for _,p in ipairs(c.junction) do j[#j + 1] = p.x..","..p.y end
	end
	eq(table.concat(j," "),"100,50","the T has its junction")
end)

test("rectangles with no width or height",function()
	local prj = assert(rigeda.openLibrary(PRJ))
	local own = prj
	if own:component("flat") then files.removeTree(files.join(own.folder,"flat")) own:refresh() end
	local c = assert(own:newComponent("flat",{prefix = "X"}))
	local doc = assert(rigeda.openSchematic(c:defaultRepresentation()))
	local dc = doc.cnvobj
	check(not dc:drawObj("BLOCKINGRECT",{{x = 0,y = 20},{x = 40,y = 20}}),"no zero height blocking rectangle")
	check(not dc:drawObj("RECT",{{x = 10,y = 0},{x = 10,y = 40}}),"no zero width rectangle")
	assert(dc:drawObj("BLOCKINGRECT",{{x = 0,y = 0},{x = 40,y = 40}}))
	assert(doc:save())
	-- an old file can have one: flatten it in the file
	local file = c:defaultRepresentation().file
	local d = tu.s2tr(files.readFile(file))
	d.obj[1].y[2] = d.obj[1].y[1]
	assert(files.writeFile(file,tu.t2sr(d)))
	doc = assert(rigeda.openSchematic(c:defaultRepresentation()))
	check(table.concat(doc.warnings,";"):find("no width or height",1,true),"reported on opening")
	local o = doc.cnvobj.drawn.obj[1]
	local hit = doc.cnvobj:getObjFromXY(20,o.y[1])
	check(hit and hit[1] == o,"can be clicked (a line)")
	doc.cnvobj:removeObj(o)
	eq(#doc.cnvobj.drawn.obj,0,"and deleted")
end)

test("ports are pins, in schematics and symbols",function()
	local pinConfig = rigeda.config.pin
	rigeda.config.pin = {graphic = "line",length = 20,direction = "right"}
	local prj = rigeda.library() or assert(rigeda.openLibrary(PRJ))
	local own = prj
	if own:component("pblk") then files.removeTree(files.join(own.folder,"pblk")) own:refresh() end
	local c = assert(prj:newSchematic("pblk"))
	local sch = assert(rigeda.openSchematic(c))
	local p = assert(sch:addPort("IN",0,0))
	eq(p.name,"IN","named")
	eq(p.obj.shape,"LINE","carried by the pin line")
	check(p.obj.data.pinGraphic,"marked as the pin graphic")
	local t = sch:portText(p)
	check(t and t.data.text == "IN","with its name text")
	check(t.group and t.group == p.obj.group,"grouped with the graphic")
	-- a wire to the port: its net is named by the port and is a port of the schematic
	local r = assert(sch:place("std","R",nil,200,0))
	local x,y = r:port("1"):position()
	assert(sch:wire{0,0,x,y})
	local net
	for _,n in ipairs(sch:nets()) do
		if tu.inArray(n.hierPorts,"IN") then net = n end
	end
	check(net and net.properties.name == "IN","the net is named by the port")
	eq(#sch:ports(),1,"one port of the schematic (the resistor's pins are not)")
	-- the name hidden and shown again, renamed, undone
	assert(sch:showPortName(p,false))
	eq(sch:portText(p),nil,"name hidden")
	check(p.nameHidden,"remembered")
	assert(sch:showPortName(p,true))
	check(sch:portText(p),"name shown")
	assert(sch:renamePort(p,"VIN"))
	eq(sch:portText(p).data.text,"VIN","the text follows")
	sch:undoLast()
	eq(p.name,"IN","rename undone")
	-- another graphic: a circle, name and connection kept
	rigeda.config.pin = {graphic = "circle",size = 3}
	local oldLine = p.obj
	local np = assert(sch:changePortGraphic(p))
	eq(np.obj.shape,"ELLIPSE","now a circle")
	eq(np.name,"IN","same name")
	check(sch:portText(np),"name text kept")
	check(#np.conn > 0,"still connected")
	check(not tu.inArray(sch.cnvobj.drawn.obj,oldLine),"the old pin line is gone")
	assert(sch:save())
	-- the representation lists the port (for symbols and the netlister)
	local ports = c:representation("schematic"):ports()
	eq(#ports,1,"one port in the file")
	eq(ports[1].name,"IN","by name")
	-- an old file: a port label becomes a port carried by its text
	local file = c:representation("schematic").file
	local ofile = assert(data.load(file))
	local d = tu.s2tr(ofile.drawing)
	d.obj.ids = d.obj.ids + 1
	d.obj[#d.obj + 1] = {id = "O"..d.obj.ids,shape = "TEXT",x = {0},y = {100},data = {text = "OLD",hierPort = true},port = {},
		order = #d.order + 1}
	d.order[#d.order + 1] = {type = "object",item = d.obj[#d.obj]}
	ofile.drawing = tu.t2sr(d)
	assert(data.save(file,ofile,"rigeda schematic"))
	local found
	for _,e in ipairs(c:representation("schematic"):ports()) do found = found or e.name == "OLD" end
	check(found,"read from an old file")
	sch = assert(rigeda.openSchematic(c))
	check(table.concat(sch.warnings,";"):find("Port labels made ports",1,true),"converted on opening")
	local old
	for _,e in ipairs(sch:ports()) do if e.name == "OLD" then old = e.port end end
	check(old and old.obj.shape == "TEXT","carried by its text")
	check(not sch:showPortName(old,false),"its name cannot be hidden while it carries the port")
	rigeda.config.pin = {graphic = "line",length = 20,direction = "left"}
	local op = assert(sch:changePortGraphic(old))
	eq(op.obj.shape,"LINE","now a pin line")
	check(sch:portText(op),"the old text is its name text")
	assert(sch:showPortName(op,false))
	sch.dirty = false
	-- in a symbol the pins come with their names too
	if own:component("psym") then files.removeTree(files.join(own.folder,"psym")) own:refresh() end
	local sc = assert(own:newComponent("psym",{prefix = "X"}))
	local doc = assert(rigeda.openSchematic(sc:defaultRepresentation()))
	local pin = assert(doc:addPort("A",0,0))
	check(doc:portText(pin),"pin name text in a symbol")
	eq(#doc:ports(),1,"the pins of a drawing")
	rigeda.config.pin = pinConfig
end)

test("panning",function()
	local sch = freshSchematic("pan")
	editor.detach()
	editor.attach()
	local c = sch.cnvobj
	local vp = c.viewPort
	local x0,w = vp.xmin,vp.xmax - vp.xmin
	check(editor.key("panRight"),"arrow right")
	check(math.abs((vp.xmin - x0) - (w+1)/8) <= 1,"an eighth of the view to the right")
	eq(vp.xmax - vp.xmin,w,"same zoom")
	local y0 = vp.ymin
	editor.key("panUpBig")
	check(vp.ymin ~= y0,"up moves the view")
	editor.key("panDownBig")
	eq(vp.ymin,y0,"and back")
	-- middle button drag: the grabbed point stays under the mouse
	local gx,gy = c:sCoor2dCoor(200,150)
	GUIFW.button(c,c.MOUSE.BUTTON2,1,200,150,{})
	GUIFW.motion(c,260,110,{})
	local nx,ny = c:sCoor2dCoor(260,110)
	check(math.abs(nx - gx) <= 1 and math.abs(ny - gy) <= 1,"the grabbed point follows the mouse")
	GUIFW.button(c,c.MOUSE.BUTTON2,0,260,110,{})
	local before = vp.xmin
	GUIFW.motion(c,300,110,{})
	eq(vp.xmin,before,"released: no more panning")
end)

test("library blocking rectangles keep wires off the parts",function()
	local prj = stdProject()

	local SHEETS = files.abs("../libs/sheets")
	if not prj:library("sheets") then
		assert(prj:addLibrary{name = "sheets",path = SHEETS,pathMode = "relative",componentMode = "linked"})
		assert(prj:save())
	end
	local own = prj
	if own:component("blk1") then files.removeTree(files.join(own.folder,"blk1")) own:refresh() end
	local sch = freshSchematic("blk1")
	editor.detach()
	editor.attach()
	local c = sch.cnvobj
	-- R1 on the left, R2 in the way of a straight wire to R3 on the right
	local r1 = assert(sch:place("std","R",nil,0,0))
	local r2 = assert(sch:place("std","R",nil,100,40))
	local r3 = assert(sch:place("std","R",nil,200,0))
	local boxes = {}
	for _,inst in ipairs{r1,r2,r3} do
		local n = 0
		for _,o in ipairs(inst:shapes()) do
			if o.shape == "BLOCKINGRECT" then
				n = n + 1
				boxes[#boxes + 1] = {math.min(o.x[1],o.x[2]),math.min(o.y[1],o.y[2]),math.max(o.x[1],o.x[2]),math.max(o.y[1],o.y[2])}
			end
		end
		eq(n,1,"a resistor has a blocking rectangle")
	end
	local ax,ay = r1:port("1"):position()
	local bx,by = r3:port("1"):position()
	editor.router = "auto"
	editor.key("wire")
	moveTo(ax,ay) click(ax,ay)
	moveTo(bx,by) click(bx,by)
	editor.key("escape")
	editor.router = "manual"
	local wire
	for _,cn in ipairs(c.drawn.conn) do if #cn.segments > 0 then wire = cn end end
	check(wire,"a wire was drawn")
	local inside
	for _,sg in ipairs(wire and wire.segments or {}) do
		for _,b in ipairs(boxes) do
			for t = 0,1,0.05 do
				local x = sg.start_x + (sg.end_x - sg.start_x)*t
				local y = sg.start_y + (sg.end_y - sg.start_y)*t
				if x > b[1] and x < b[3] and y > b[2] and y < b[4] then inside = true end
			end
		end
	end
	check(wire and not inside,"the wire stays off the bodies")
	local atPin
	for _,p in ipairs(wire and wire.port or {}) do
		if p == c:getPortFromXY(bx,by)[1] then atPin = true end
	end
	check(atPin,"and ends at the pin")
	-- the sheets have two: the drawing area and the title block
	local sh = assert(sch:place("sheets","SheetA",nil,-400,600))
	local nb = 0
	for _,o in ipairs(sh:shapes()) do if o.shape == "BLOCKINGRECT" then nb = nb + 1 end end
	eq(nb,2,"a sheet has its drawing area and title block blocking rectangles")
	sch.dirty = false
end)

test("a sheet's blocking rectangles keep routed wires inside its border and off its title block",function()
	local prj = stdProject()
	local SHEETS = files.abs("../libs/sheets")
	if not prj:library("sheets") then
		assert(prj:addLibrary{name = "sheets",path = SHEETS,pathMode = "relative",componentMode = "linked"})
		assert(prj:save())
	end
	local sch = freshSchematic("blksheet")
	editor.detach()
	editor.attach()
	local c = sch.cnvobj
	local sh = assert(sch:place("sheets","SheetA",nil,0,0))
	local inner,tb
	for _,o in ipairs(sh:shapes()) do
		if o.shape == "BLOCKINGRECT" then
			local b = {math.min(o.x[1],o.x[2]),math.min(o.y[1],o.y[2]),math.max(o.x[1],o.x[2]),math.max(o.y[1],o.y[2])}
			if not inner or (b[3]-b[1]) > (inner[3]-inner[1]) then
				if inner then tb = inner end
				inner = b
			else
				tb = b
			end
		end
	end
	check(inner and tb,"the sheet's two blocking rectangles")
	-- from above the title block to left of it: a route through its corner would be as short as one around it
	local function snap(v) return math.floor(v/10)*10 end
	-- a resistor left of the title block and one above it: wired pin to pin
	local r1 = assert(sch:place("std","R",nil,snap(tb[1]-100),snap((tb[2]+tb[4])/2)))
	local r2 = assert(sch:place("std","R",nil,snap((tb[1]+tb[3])/2),snap(tb[4]+150)))
	local ax,ay = r1:port("1"):position()
	local bx,by = r2:port("2"):position()
	for _,v in ipairs{ay,by} do check(v,"pins placed") end
	local function route(router,x1,y1,x2,y2)
		local before = #c.drawn.conn
		editor.router = router
		editor.key("wire")
		moveTo(x1,y1) click(x1,y1)
		moveTo(x2,y2) click(x2,y2)
		editor.key("escape")
		editor.router = "manual"
		return #c.drawn.conn > before and c.drawn.conn[#c.drawn.conn] or nil
	end
	local function enters(wire,b)
		for _,sg in ipairs(wire and wire.segments or {}) do
			for t = 0,1,0.02 do
				local x = sg.start_x + (sg.end_x - sg.start_x)*t
				local y = sg.start_y + (sg.end_y - sg.start_y)*t
				if x > b[1] and x < b[3] and y > b[2] and y < b[4] then return true end
			end
		end
		return false
	end
	-- (one of the two L routes between them has its corner in the title block: down first from above it)
	check(bx > tb[1] and bx < tb[3] and ay > tb[2] and ay < tb[4],"an L route down first would go through it")
	for _,router in ipairs{"auto","guided"} do
		local w = route(router,bx,by,ax,ay)
		check(w,router..": a wire was drawn")
		check(w and not enters(w,tb),router..": the wire goes around the title block")
	end
	sch.dirty = false
end)

test("move and drag tools",function()
	local sch = freshSchematic("movedrag")
	editor.detach()
	editor.attach()
	local c = sch.cnvobj
	local r = assert(sch:place("std","R",nil,100,0))
	local px,py = r:port("1"):position()
	assert(sch:wire{px,py,px,py+60})
	local wire = c.drawn.conn[1]
	check(#wire.port > 0,"the wire is on the pin")
	-- drag: the wire follows
	editor.select({{kind = "instance",inst = r}})
	moveTo(100,0)	-- the selection follows the mouse from where it is
	assert(editor.startMove("drag"))
	check(editor.busy(),"dragging")
	moveTo(150,0)
	click(150,0)
	eq(editor.mode,"drag","the tool stays on")
	local nx,ny = r:port("1"):position()
	eq(nx,px+50,"dragged")
	local onPin
	for _,cn in ipairs(c.drawn.conn) do
		for _,sg in ipairs(cn.segments) do
			if (sg.start_x == nx and sg.start_y == ny) or (sg.end_x == nx and sg.end_y == ny) then onPin = true end
		end
	end
	check(onPin,"the wire followed the pin")
	editor.key("escape")
	sch:undoLast()
	eq(select(1,r:port("1"):position()),px,"drag undone")
	-- move: the wire stays where it was, the pin leaves it
	editor.key("escape")
	assert(editor.startMove("move"))
	click(100,0)	-- the tool picks the resistor (nothing was selected)
	check(editor.busy(),"moving")
	moveTo(100,-100)
	click(100,-100)
	local mx,my = r:port("1"):position()
	eq(my,py-100,"moved")
	local stays,still
	for _,cn in ipairs(c.drawn.conn) do
		for _,sg in ipairs(cn.segments) do
			if (sg.start_x == px and sg.start_y == py) or (sg.end_x == px and sg.end_y == py) then stays = true end
			if (sg.start_x == mx and sg.start_y == my) or (sg.end_x == mx and sg.end_y == my) then still = true end
		end
	end
	check(stays and not still,"the wire stayed where it was")
	eq(#r:port("1"):net().ports,1,"the pin is no longer on the wire")
	editor.key("escape")
	-- a property text alone, with the move tool
	local t = r:propertyTexts()[1]
	local ty = t.y[1]
	editor.select({{kind = "text",obj = t,inst = r}})
	assert(editor.startMove("move"))
	moveTo(300,300)
	click(300,300)
	check(t.y[1] ~= ty,"the text moved")
	eq(select(2,r:port("1"):position()),my,"the rest stayed")
	editor.key("escape")
	sch.dirty = false
end)

test("pin graphic of selected pins",function()
	local prj = rigeda.library() or assert(rigeda.openLibrary(PRJ))
	local own = prj
	if own:component("pgsym") then files.removeTree(files.join(own.folder,"pgsym")) own:refresh() end
	local c = assert(own:newComponent("pgsym",{prefix = "X"}))
	local doc = assert(rigeda.openSchematic(c:defaultRepresentation()))
	editor.detach()
	editor.attach()
	local pinConfig = rigeda.config.pin
	rigeda.config.pin = {graphic = "line",length = 20,direction = "right"}
	local p = assert(doc:addPort("1",0,0))
	editor.select({{kind = "object",obj = p.obj}})
	eq(#editor.selectedPorts(),1,"the pin of its line")
	eq(editor.changePinGraphic({graphic = "square",size = 4}),1,"changed")
	eq(doc.cnvobj.drawn.port[1].obj.shape,"FILLEDRECT","a square now")
	eq(editor.pinSettings().graphic,"line","the setting stays")
	rigeda.config.pin = pinConfig
	doc.dirty = false
end)

test("selection rectangle",function()
	local sch = freshSchematic("band")
	editor.detach()
	editor.attach()
	local c = sch.cnvobj
	local r1 = assert(sch:place("std","R",nil,100,0))
	local r2 = assert(sch:place("std","R",nil,300,0))
	local x1,y1 = r1:port("2"):position()
	local x2,y2 = r2:port("2"):position()
	assert(sch:wire{x1,y1,x1,y1-60,x2,y1-60,x2,y2})
	-- a rectangle around everything
	press(0,-200)
	moveTo(200,0)
	check(c.rubberBand,"the rectangle is shown while drawing")
	moveTo(400,200)
	release(400,200)
	eq(c.rubberBand,nil,"and gone after")
	local kinds = {}
	for _,it in ipairs(editor.selection) do kinds[it.kind] = (kinds[it.kind] or 0) + 1 end
	eq(kinds.instance,2,"both resistors")
	check((kinds.wire or 0) >= 3,"the wire segments")
	-- around one resistor only (its texts may stick out)
	press(60,-60)
	moveTo(140,60)
	release(140,60)
	eq(#editor.selection,1,"one item")
	eq(editor.selection[1].inst,r1,"the first resistor")
	-- Ctrl adds the second
	press(260,-60,{ctrl = true})
	moveTo(340,60,{ctrl = true})
	release(340,60,{ctrl = true})
	eq(#editor.selection,2,"added with Ctrl")
	-- a rectangle on empty space clears it
	press(600,600)
	moveTo(700,700)
	release(700,700)
	eq(#editor.selection,0,"nothing inside: nothing selected")
	-- a press on an item still drags it
	press(100,0)
	moveTo(100,-40)
	release(100,-40)
	eq(c.rubberBand,nil,"no rectangle when dragging")
	sch.dirty = false
end)

test("clicks walk down the group tree",function()
	local sch = freshSchematic("tree")
	editor.detach()
	editor.attach()
	local c = sch.cnvobj
	local r = assert(sch:place("std","R",nil,100,0))
	-- the library symbol: {graphics group, property texts}
	local any = r:shapes()[1]
	local top = c:getGroupPath(any)[1]
	local graphics
	for _,m in ipairs(top) do
		if not m.id then graphics = m end
	end
	check(graphics,"the instance's group has the graphics as a sub group")
	local t = r:propertyTexts()[1]
	local line
	for _,o in ipairs(c:getNodeObjects(graphics)) do
		if o.shape == "LINE" and not line then line = o end
	end
	local tx,ty = t.x[1]+2,t.y[1]+2
	local lx,ly = math.floor((line.x[1]+line.x[2])/2),math.floor((line.y[1]+line.y[2])/2)
	local function sel() return editor.selection[1] or {} end
	-- on the text: whole, text, whole
	click(tx,ty)
	eq(sel().kind,"instance","first click: the whole component")
	click(tx,ty)
	eq(sel().kind,"text","second click on the text: the text")
	eq(sel().obj,t,"that text")
	click(tx,ty)
	eq(sel().kind,"instance","third click on the text: the whole again")
	-- on the graphics: the graphics group, then the shape, then the whole
	click(lx,ly)
	eq(sel().kind,"group","second click on a shape: the graphics group")
	eq(sel().node,graphics,"that group")
	click(lx,ly)
	eq(sel().kind,"part","third click: the shape")
	eq(sel().obj,line,"that shape")
	click(lx,ly)
	eq(sel().kind,"instance","fourth click: the whole")
	-- a click on the graphics after the text: the whole
	click(tx,ty)
	eq(sel().kind,"text","the text again")
	click(lx,ly)
	eq(sel().kind,"instance","from the text to the graphics: the whole")
	-- drag the graphics group: the texts stay
	click(lx,ly)
	eq(sel().kind,"group","graphics selected")
	local t0 = t.x[1]..","..t.y[1]
	local l0 = line.x[1]
	press(lx,ly)
	moveTo(lx+20,ly)
	moveTo(lx+40,ly)
	release(lx+40,ly)
	eq(line.x[1]-l0,40,"the graphics moved")
	eq(t.x[1]..","..t.y[1],t0,"the texts stayed")
	sch:undoLast()
	eq(line.x[1],l0,"undone")
	-- a new property text joins the top of the tree
	local nt = assert(r:addText("$(VALUE)",300,300))
	eq(#c:getGroupPath(nt),2,"a new property text is at the top level")
	-- right click on a part still gives the component's menu
	local shown
	editor.showContextMenu = function(inst) shown = inst end
	rclick(lx,ly)
	eq(shown,r,"context menu of the component")
	editor.showContextMenu = nil
	-- deleting a part alone is refused
	click(700,500)
	click(lx,ly)
	click(lx,ly)
	click(lx,ly)
	eq(sel().kind,"part","a shape of the component")
	editor.key("delete")
	check(c:checkObj(line),"the shape of a component is not deleted alone")
	-- shapes of no instance: group, nest, click down, ungroup
	click(700,500)
	local a = c:drawObj("LINE",{{x = 500,y = 0},{x = 560,y = 0}})
	local b = c:drawObj("LINE",{{x = 500,y = 40},{x = 560,y = 40}})
	local n = c:drawObj("TEXT",{{x = 500,y = 80}},{text = "note"})
	editor.select({{kind = "object",obj = a},{kind = "object",obj = b}})
	check(editor.key("group"),"group two lines")
	eq(sel().kind,"group","the new group is selected")
	editor.select({sel(),{kind = "object",obj = n}})
	check(editor.key("group"),"group the group with a text")
	local root = c:getGroupPath(a)[1]
	eq(#root,2,"two members: the lines' group and the text")
	click(700,500)
	click(530,0)
	eq(sel().node,root,"first click: the whole")
	click(530,0)
	eq(sel().kind,"group","second click: the lines")
	click(530,0)
	eq(sel().obj,a,"third click: the line")
	click(700,500)
	click(530,0)
	check(editor.key("ungroup"),"ungroup")
	eq(#editor.selection,2,"the members are selected")
	eq(n.group,nil,"the text has no group")
	check(a.group and a.group == b.group,"the lines are still a group")
	sch.dirty = false
end)

-- The API section of each plugin's README is made from the source (tools/pluginreadme.lua): a changed comment needs
-- the READMEs made again
test("the plugins' READMEs: their API sections are as the source says",function()
	local windows = package.config:sub(1,1) == "\\"
	local lua = arg[-1] or "lua"
	if lua:find("[/\\]") then lua = files.abs(lua) end
	local p = io.popen((windows and "cd ..\\src && " or "cd ../src && ")..'"'..lua..'" ../tools/pluginreadme.lua check 2>&1')
	local out = p:read("a")
	local ok = p:close()
	check(ok and out:find("up to date",1,true),"the READMEs (from src: lua ../tools/pluginreadme.lua): "..out)
end)
print(string.format("\n%d passed, %d failed",passed,failed))
os.exit(failed == 0 and 0 or 1)
