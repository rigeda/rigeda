-- Headless tests of the rigeda core. Run from test/: lua run.lua
-- Writes its projects in test/out (deleted at the start).
require("submodsearcher")
package.loaded["lua-gl.guifw"] = require("lua-gl.guifw_headless")

local rigeda = require("rigeda")
local files = rigeda.files
local data = rigeda.data
local symbols = require("symbols")
local tu = require("tableUtils")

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
	eq(names(items,"id"),"descend,delete,update","core items")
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
	local prj = assert(rigeda.openProject(PRJ))
	if not prj:ownLibrary():component(name) then
		assert(prj:newSchematic(name))
	end
	return assert(rigeda.openSchematic(name)),prj
end

test("undo",function()
	local sch = freshSchematic("undo")
	local r = assert(sch:place("basic","R",nil,100,100))
	r:setRef("R1")
	r:setProperty("VALUE","22k")
	eq(r:propertyTexts()[2].data.text,"22k","text before undo")
	check(sch:undoLast(),"undo property")
	eq(r.properties.VALUE,nil,"property undone")
	eq(r:propertyTexts()[2].data.text,"","text undone")
	check(sch:undoLast(),"undo ref")
	eq(r.ref,nil,"ref undone")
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
	local prj = assert(rigeda.openProject(PRJ))
	if not prj:library("lc") then
		assert(prj:addLibrary{name = "lc",path = LC})
		assert(prj:save())
	end
	local sch = freshSchematic("linked")
	local r = assert(sch:place("lc","R",nil,100,100))
	local e = assert(sch:place("basicE","R",nil,300,100))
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
	eq(netOf(sch,r,"B"):name():match("^N%d+$") ~= nil,true,"unlabelled net")
	assert(sch:save())
	eq(names(sch.representation:ports()),"gnd","ports of the schematic representation")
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
	eq(editor.selection[1] and editor.selection[1].kind,"text","property text selected")
	press(tx+2,ty+2)
	moveTo(tx+12,ty+2)
	moveTo(tx+42,ty+22)
	release(tx+42,ty+22)
	eq((t.x[1]-tx)..","..(t.y[1]-ty),"40,20","text moved")
	eq(tf(v),"1,0,0,1,100,0","the instance did not move")
	-- label with a click on the wire
	editor.startLabel("out")
	click(450,200)
	eq(netOf(sch,r,"B"):name(),"out","label put with the mouse")
	eq(editor.mode,"select","back to select")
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
	-- right click ends a wire without a menu
	shown = nil
	editor.key("wire")
	moveTo(600,300)
	click(600,300)
	moveTo(700,300)
	rclick(700,300)
	eq(shown,nil,"no menu when ending a wire")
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
	local x = assert(editor.place("basic","GND"))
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

print(string.format("\n%d passed, %d failed",passed,failed))
os.exit(failed == 0 and 0 or 1)
