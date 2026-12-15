-- Headless tests of the rigeda core. Run from test/: lua run.lua
-- Writes its projects in test/out (deleted at the start).
require("submodsearcher")
package.loaded["lua-gl.guifw"] = require("lua-gl.guifw_headless")

local rigeda = require("rigeda")
local files = rigeda.files
local data = rigeda.data
local symbols = require("symbols")

local OUT = files.abs("out")
files.removeTree(OUT)
assert(files.mkdirs(OUT))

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
test("files",function()
	eq(files.norm("a\\b/./c/../d/"),"a/b/d","norm")
	eq(files.norm("C:\\x\\..\\y"),"C:/y","norm drive")
	eq(files.rel("C:/a/b/c","C:/a/d"),"../b/c","rel")
	eq(files.rel("c:/A/b","C:/a"),"b","rel ignores case on Windows")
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
	files.writeFile(OUT.."/user.lua",[[return {grid = {visible = false}}]])
	local cfg = assert(rigeda.loadConfig(OUT.."/config.lua",OUT.."/user.lua"))
	eq(cfg.colors.wire[3],3,"file overrides a color")
	eq(cfg.colors.text[1],0,"other colors keep the default")
	eq(cfg.grid.x,5,"grid x from the file")
	eq(cfg.grid.y,10,"grid y default")
	eq(cfg.grid.visible,false,"user file overrides")
	eq(#cfg.plugins,1,"plugins list")
	eq(cfg._DIR,OUT,"_DIR is the folder of the file")
	check(not rigeda.loadConfig(OUT.."/missing.lua"),"a missing file is an error")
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
	local prj = assert(rigeda.newProject(PRJ,"proj"))
	check(not rigeda.newProject(PRJ,"again"),"no second project in a folder")
	local lib,w = assert(prj:addLibrary{name = "basic",path = "libs/basic"})
	eq(lib.storedPath,"../../libs/basic","relative path stored")
	eq(w,nil,"no warning")
	eq(lib.componentMode,"linked","default componentMode")
	lib = assert(prj:addLibrary{name = "basicE",path = LIBDIR,pathMode = "absolute",componentMode = "embedded"})
	eq(lib.storedPath,LIBDIR,"absolute path stored")
	check(not prj:addLibrary{name = "basic",path = "libs/basic"},"duplicate library name refused")
	check(not prj:addLibrary{name = "x",path = "nowhere"},"missing folder refused")
	check(not prj:addLibrary{name = "proj",path = "libs/basic"},"a library cannot have the project's name")
	assert(prj:save())
	prj = assert(rigeda.openProject(PRJ))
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
	eq(rigeda.project(),prj,"current project")
end)

-- A symbol for the schematic amp of the project: amp/symbol.dia abstracts amp/schematic.sch
local function addAmpSymbol(prj)
	local comp = assert(prj:newSchematic("amp"))
	symbols.write(comp:path("symbol.dia"),{
		rects = {{-30,-30,30,30}},
		pins = {{name = "IN",-30,0,-50,0},{name = "OUT",30,0,50,0},{name = "G",0,-30,0,-50}},
		texts = {{0,40,"$(ref)"}},
	})
	local m = comp.manifest
	m.representations[#m.representations + 1] = {name = "symbol",file = "symbol.dia",abstracts = "schematic"}
	m.default = "symbol"
	assert(data.save(comp:path("component.lua"),m))
	prj:ownLibrary():refresh()
	return prj:ownLibrary():component("amp")
end

test("schematic",function()
	local prj = assert(rigeda.openProject(PRJ))
	local top = assert(prj:newSchematic("top"))
	check(not prj:newSchematic("top"),"no second top")
	eq(top:representation("schematic"):kind(),"schematic","new schematic representation")
	local sch = assert(rigeda.openSchematic("top"))
	eq(#sch:instances(),0,"empty")
	local col = rigeda.config.colors
	eq(sch.cnvobj.getDefVisualAttr(1).color,col.component,"component color applied after erase")
	eq(sch.cnvobj.getDefVisualAttr(4).color,col.wire,"wire color applied")
	eq(sch.cnvobj.getDefVisualAttr(6).size,rigeda.config.text.size,"text size applied")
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
	check(n and n:name():match("^N%d+$"),"automatic net name")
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
	local prj = assert(rigeda.openProject(PRJ))
	local amp = addAmpSymbol(prj)
	eq(names(amp:representations()),"schematic,symbol","amp representations")
	local sym = amp:representation("symbol")
	eq(sym:abstracted(),amp:representation("schematic"),"symbol abstracts schematic")
	eq(names(amp:representation("schematic"):abstractions()),"symbol","abstractions")
	local sch = assert(rigeda.openSchematic("top"))
	local a = assert(sch:place("proj","amp",nil,400,300))
	eq(a.rep,"symbol","default representation placed")
	eq(a:descend().file,amp:representation("schematic").file,"descend gives the schematic")
	eq(names(a:ports()),"IN,OUT,G","block ports")
	check(not sch:place("proj","amp","schematic",0,0),"a schematic cannot be placed")
	-- context menu
	local items = sch:contextMenu(a)
	eq(names(items,"id"),"descend,delete","core items")
	items[1].action(a)
	eq(rigeda.schematic().representation.file,amp:representation("schematic").file,"descend opens the block")
	local inner = rigeda.schematic()
	check(not inner:place("proj","amp",nil,0,0),"a schematic cannot contain itself")
end)

test("context menu control",function()
	local prj = assert(rigeda.openProject(PRJ))
	local sch = assert(rigeda.openSchematic("top"))
	rigeda.events.subscribe("contextMenu",function(inst,items)
		if inst.comp == "R" then
			for i = #items,1,-1 do
				if items[i].id == "delete" then
					table.remove(items,i)
				end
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

print(string.format("\n%d passed, %d failed",passed,failed))
os.exit(failed == 0 and 0 or 1)
