-- Make the basic library libs/basic (rigeda library format): R, C, L, D, V, I, E, F, G, H, GND, NPN, PNP, NMOS,
-- PMOS, NMOS3, PMOS3 and SPICE (a directive line), with their ngspice netlist guidance (netlist.ngspice.lua).
-- Run from tools/: lua makebasic.lua [preview folder]
-- The library is committed; run this again only to change it.
-- library.lua, the library's code, is not made here. With a preview folder, an SVG picture of every symbol is
-- written there too (made with the headless backend, for checking the drawings).
require("submodsearcher")
local files = require("rigeda.files")
local data = require("rigeda.data")
local symbols = require("symbols")

local LIB = "../libs/basic"
local PREVIEW = arg[1]

-- Pieces of drawings. They are written with y growing downwards (pin 1 at the top is (0,-40)) and turned to lua-gl's
-- y upwards by flipY before they are written
local function vpins(n1,n2,inner)
	inner = inner or 20
	return {{name = n1,0,-inner,0,-40},{name = n2,0,inner,0,40}}
end
local function join(...)
	local out = {}
	for _,t in ipairs{...} do
		for k,v in pairs(t) do
			out[k] = out[k] or {}
			for _,x in ipairs(v) do
				out[k][#out[k] + 1] = x
			end
		end
	end
	return out
end
-- Inductor bumps: 4 half circles bulging right between y=-20 and y=20
local function coil()
	local arcs = {}
	for i = 0,3 do
		local y1 = -20+i*10
		arcs[#arcs + 1] = {-5,y1,5,y1+10,0,y1+10,0,y1}
	end
	return arcs
end
-- A diamond (controlled sources) and the control pins on the left
local diamond = {polys = {{0,-20,20,0,0,20,-20,0,0,-20}}}
local controlPins = {
	pins = {{name = "CP",-20,-20,-40,-20},{name = "CN",-20,20,-40,20}},
	lines = {{-34,-28,-28,-28},{-31,-31,-31,-25},{-34,28,-28,28}},	-- + and - of the control pins
}
local plusMinus = {lines = {{-4,-10,4,-10},{0,-14,0,-6},{-4,10,4,10}}}
local arrow = {lines = {{0,-12,0,12},{-5,5,0,12},{5,5,0,12}}}
-- Current sense mark of F and H: an arrow on the left showing the controlling current
local senseMark = {lines = {{-30,-10,-30,10},{-34,4,-30,10},{-26,4,-30,10}}}


-- ngspice netlist guidance (netlist.ngspice.lua) of a component: a template, and a .model line for the default model
local function spice(template,defaultModel,modelLine)
	local s = "-- ngspice netlist guidance (plugins/netlister)\nreturn {\n\ttemplate = "..string.format("%q",template)..",\n"
	if defaultModel then
		s = s.."\t-- the default model needs its .model line; another model comes from an .include (a SPICE directive)\n"..
			"\tlua = function(inst, nets, out)\n"..
			"\t\tif inst.properties.MODEL == "..string.format("%q",defaultModel).." then\n"..
			"\t\t\tout:top(20, "..string.format("%q",modelLine)..")\n"..
			"\t\tend\n\tend,\n"
	end
	return s.."}\n"
end

-- Transistors. BJT: collector up, base left, emitter down
local function bjt(pnp)
	return join({
		lines = {{0,-15,0,15},{0,-6,20,-20},{0,6,20,20}},
		pins = {{name = "C",20,-20,20,-40},{name = "B",0,0,-20,0},{name = "E",20,20,20,40}},
	},pnp and {lines = {{3,14,1,7},{1,7,8,6}}} or {lines = {{12,19,20,20},{20,20,15,13}}})
end
-- MOS: drain up, gate left, source down, bulk right (4 pins) or the arrow on the source (3 pins)
local function mos(p,bulk)
	local s = {
		lines = {{-6,-15,-6,15},{0,-15,0,-7},{0,-4,0,4},{0,7,0,15},{0,-11,20,-11},{0,11,20,11}},
		pins = {{name = "D",20,-11,20,-40},{name = "G",-6,0,-30,0},{name = "S",20,11,20,40}},
	}
	if bulk then
		s.pins[4] = {name = "B",0,0,40,0}
		s.lines[#s.lines + 1] = p and {28,-4,34,0} or {6,-4,0,0}
		s.lines[#s.lines + 1] = p and {28,4,34,0} or {6,4,0,0}
	else
		s.lines[#s.lines + 1] = {0,0,20,0}
		s.lines[#s.lines + 1] = {20,0,20,11}
		s.lines[#s.lines + 1] = p and {14,-4,20,0} or {6,-4,0,0}
		s.lines[#s.lines + 1] = p and {14,4,20,0} or {6,4,0,0}
	end
	return s
end
local function transistorPins(names,types)
	local out = {}
	for i,n in ipairs(names) do
		out[i] = {number = tostring(i),name = n,port = n,type = types and types[i] or "passive"}
	end
	return out
end

-- The texts of a MOS symbol at x: reference, model, W, L
local function mosTexts(x)
	return {{x,-20,"$(ref)"},{x,-4,"$(MODEL)"},{x,12,"W=$(W)"},{x,28,"L=$(L)"}}
end

-- The annotation slots of a part in the column of its texts at x, from y down (doc/Plan.md 23: an annotator fills
-- them, the waves plugin with results): n of them
local function partSlots(x,y,n)
	local out = {}
	for i = 1,n do out[i] = {x,y + 16*(i-1),i} end
	return out
end

-- Two annotation slots for every pin, at its end and out of the symbol (y down here): past the end of a vertical pin,
-- right of it; above a pin to the left; past the end of a pin to the right, over and under its line
local function pinSlots(pins)
	local out = {}
	for _,p in ipairs(pins or {}) do
		local x1,y1,x2,y2 = p[1],p[2],p[3],p[4]
		if x1 == x2 then
			local away = y2 < y1 and -1 or 1		-- from the body out
			out[#out + 1] = {x2 + 4,y2 + away*10,1,p.name}
			out[#out + 1] = {x2 + 4,y2 + away*22,2,p.name}
		elseif x2 < x1 then
			out[#out + 1] = {x2,y2 - 18,1,p.name}
			out[#out + 1] = {x2,y2 - 6,2,p.name}
		else
			out[#out + 1] = {x2 + 4,y2 - 8,1,p.name}
			out[#out + 1] = {x2 + 4,y2 + 8,2,p.name}
		end
	end
	return out
end

local comps = {
	R = {
		description = "Resistor",
		prefix = "R",
		pins = {{number = "1",name = "1",port = "1",type = "passive"},{number = "2",name = "2",port = "2",type = "passive"}},
		properties = {
			{name = "VALUE",default = "1k",visible = true,description = "Resistance"},
			{name = "TC1",default = "",description = "First order temperature coefficient"},
			{name = "TC2",default = "",description = "Second order temperature coefficient"},
		},
		symbol = {
			rects = {{-6,-20,6,20}},
			pins = vpins("1","2"),
			texts = {{12,-4,"$(ref)"},{12,12,"$(VALUE)"}},
			slots = partSlots(12,28,1),
		},
		ngspice = spice("$(ref) %(1) %(2) $(VALUE)?( TC1=$(TC1))?( TC2=$(TC2))"),
	},
	C = {
		description = "Capacitor",
		prefix = "C",
		pins = {{number = "1",name = "1",port = "1",type = "passive"},{number = "2",name = "2",port = "2",type = "passive"}},
		properties = {
			{name = "VALUE",default = "1p",visible = true,description = "Capacitance"},
			{name = "IC",default = "",description = "Initial voltage"},
		},
		symbol = {
			lines = {{-15,-4,15,-4},{-15,4,15,4}},
			pins = vpins("1","2",4),
			texts = {{18,-4,"$(ref)"},{18,12,"$(VALUE)"}},
			slots = partSlots(18,28,1),
		},
		ngspice = spice("$(ref) %(1) %(2) $(VALUE)?( IC=$(IC))"),
	},
	L = {
		description = "Inductor",
		prefix = "L",
		pins = {{number = "1",name = "1",port = "1",type = "passive"},{number = "2",name = "2",port = "2",type = "passive"}},
		properties = {
			{name = "VALUE",default = "1u",visible = true,description = "Inductance"},
			{name = "IC",default = "",description = "Initial current"},
		},
		symbol = {
			arcs = coil(),
			pins = vpins("1","2"),
			texts = {{12,-4,"$(ref)"},{12,12,"$(VALUE)"}},
			slots = partSlots(12,28,1),
		},
		ngspice = spice("$(ref) %(1) %(2) $(VALUE)?( IC=$(IC))"),
	},
	D = {
		description = "Diode",
		prefix = "D",
		pins = {{number = "1",name = "A",port = "A",type = "passive"},{number = "2",name = "K",port = "K",type = "passive"}},
		properties = {
			{name = "MODEL",default = "D",visible = true,description = "Model name"},
			{name = "AREA",default = "",description = "Area factor"},
		},
		symbol = {
			polys = {{-10,-8,10,-8,0,8,-10,-8}},
			lines = {{-10,8,10,8}},
			pins = vpins("A","K",8),
			texts = {{16,-4,"$(ref)"},{16,12,"$(MODEL)"}},
			slots = partSlots(16,28,1),
		},
		ngspice = spice("$(ref) %(1) %(2) $(MODEL)?( $(AREA))","D",".model D D"),
	},
	V = {
		description = "Voltage source",
		prefix = "V",
		pins = {{number = "1",name = "+",port = "P",type = "passive"},{number = "2",name = "-",port = "N",type = "passive"}},
		properties = {
			{name = "DC",default = "0",visible = true,format = "DC $(DC)",description = "DC value"},
			{name = "AC",default = "",description = "AC magnitude (and phase)"},
			{name = "TRAN",default = "",description = "Transient function, for example SIN(0 1 1k)"},
		},
		symbol = join({
			ellipses = {{-20,-20,20,20}},
			pins = vpins("P","N"),
			texts = {{26,-4,"$(ref)"},{26,12,"DC $(DC)"}},
			slots = partSlots(26,28,1),
		},plusMinus),
		ngspice = spice("$(ref) %(1) %(2)?( DC $(DC))?( AC $(AC))?( $(TRAN))"),
	},
	I = {
		description = "Current source (the current flows from + through the source to -)",
		prefix = "I",
		pins = {{number = "1",name = "+",port = "P",type = "passive"},{number = "2",name = "-",port = "N",type = "passive"}},
		properties = {
			{name = "DC",default = "0",visible = true,format = "DC $(DC)",description = "DC value"},
			{name = "AC",default = "",description = "AC magnitude (and phase)"},
			{name = "TRAN",default = "",description = "Transient function, for example PULSE(0 1m 0 1n 1n 1u 2u)"},
		},
		symbol = join({
			ellipses = {{-20,-20,20,20}},
			pins = vpins("P","N"),
			texts = {{26,-4,"$(ref)"},{26,12,"DC $(DC)"}},
		},arrow),
		ngspice = spice("$(ref) %(1) %(2)?( DC $(DC))?( AC $(AC))?( $(TRAN))"),
	},
	E = {
		description = "Voltage controlled voltage source",
		prefix = "E",
		pins = {
			{number = "1",name = "+",port = "P",type = "passive"},{number = "2",name = "-",port = "N",type = "passive"},
			{number = "3",name = "C+",port = "CP",type = "input"},{number = "4",name = "C-",port = "CN",type = "input"},
		},
		properties = {{name = "GAIN",default = "1",visible = true,description = "Voltage gain"}},
		symbol = join(diamond,controlPins,plusMinus,{
			pins = vpins("P","N"),
			texts = {{26,-4,"$(ref)"},{26,12,"$(GAIN)"}},
		}),
		ngspice = spice("$(ref) %(1) %(2) %(3) %(4) $(GAIN)"),
	},
	G = {
		description = "Voltage controlled current source",
		prefix = "G",
		pins = {
			{number = "1",name = "+",port = "P",type = "passive"},{number = "2",name = "-",port = "N",type = "passive"},
			{number = "3",name = "C+",port = "CP",type = "input"},{number = "4",name = "C-",port = "CN",type = "input"},
		},
		properties = {{name = "GM",default = "1m",visible = true,description = "Transconductance"}},
		symbol = join(diamond,controlPins,arrow,{
			pins = vpins("P","N"),
			texts = {{26,-4,"$(ref)"},{26,12,"$(GM)"}},
		}),
		ngspice = spice("$(ref) %(1) %(2) %(3) %(4) $(GM)"),
	},
	F = {
		description = "Current controlled current source (the controlling current flows in the voltage source VSENSE)",
		prefix = "F",
		pins = {{number = "1",name = "+",port = "P",type = "passive"},{number = "2",name = "-",port = "N",type = "passive"}},
		properties = {
			{name = "VSENSE",default = "",visible = true,description = "The voltage source whose current controls"},
			{name = "GAIN",default = "1",visible = true,description = "Current gain"},
		},
		symbol = join(diamond,arrow,senseMark,{
			pins = vpins("P","N"),
			texts = {{26,-12,"$(ref)"},{26,4,"$(VSENSE)"},{26,20,"$(GAIN)"}},
		}),
		ngspice = spice("$(ref) %(1) %(2) $(VSENSE) $(GAIN)"),
	},
	H = {
		description = "Current controlled voltage source (the controlling current flows in the voltage source VSENSE)",
		prefix = "H",
		pins = {{number = "1",name = "+",port = "P",type = "passive"},{number = "2",name = "-",port = "N",type = "passive"}},
		properties = {
			{name = "VSENSE",default = "",visible = true,description = "The voltage source whose current controls"},
			{name = "TRANSRES",default = "1k",visible = true,description = "Transresistance"},
		},
		symbol = join(diamond,plusMinus,senseMark,{
			pins = vpins("P","N"),
			texts = {{26,-12,"$(ref)"},{26,4,"$(VSENSE)"},{26,20,"$(TRANSRES)"}},
		}),
		ngspice = spice("$(ref) %(1) %(2) $(VSENSE) $(TRANSRES)"),
	},
	GND = {
		description = "Ground: its net is the ground net 0 (library.lua)",
		prefix = "#GND",
		pins = {{number = "1",name = "GND",port = "G",type = "power"}},
		properties = {},
		symbol = {
			lines = {{-15,10,15,10},{-10,15,10,15},{-5,20,5,20}},
			pins = {{name = "G",0,10,0,0}},
		},
		ngspice = spice(""),		-- no line: its net is 0 (library.lua)
	},
	NPN = {
		description = "NPN bipolar transistor",
		prefix = "Q",
		pins = transistorPins({"C","B","E"}),
		properties = {
			{name = "MODEL",default = "NPN",visible = true,description = "Model name (NPN: the default model)"},
			{name = "AREA",default = "",description = "Area factor"},
		},
		symbol = join(bjt(false),{texts = {{26,-4,"$(ref)"},{26,12,"$(MODEL)"}},slots = partSlots(26,28,2)}),
		ngspice = spice("$(ref) %(1) %(2) %(3) $(MODEL)?( $(AREA))","NPN",".model NPN NPN"),
	},
	PNP = {
		description = "PNP bipolar transistor",
		prefix = "Q",
		pins = transistorPins({"C","B","E"}),
		properties = {
			{name = "MODEL",default = "PNP",visible = true,description = "Model name (PNP: the default model)"},
			{name = "AREA",default = "",description = "Area factor"},
		},
		symbol = join(bjt(true),{texts = {{26,-4,"$(ref)"},{26,12,"$(MODEL)"}},slots = partSlots(26,28,2)}),
		ngspice = spice("$(ref) %(1) %(2) %(3) $(MODEL)?( $(AREA))","PNP",".model PNP PNP"),
	},
	NMOS = {
		description = "N channel MOSFET, 4 pins (drain, gate, source, bulk)",
		prefix = "M",
		pins = transistorPins({"D","G","S","B"}),
		properties = {
			{name = "MODEL",default = "NMOS",visible = true,description = "Model name (NMOS: the default level 1 model)"},
			{name = "W",default = "10u",visible = true,format = "W=$(W)",description = "Channel width"},
			{name = "L",default = "1u",visible = true,format = "L=$(L)",description = "Channel length"},
		},
		symbol = join(mos(false,true),{texts = mosTexts(84),slots = partSlots(84,44,3)}),
		ngspice = spice("$(ref) %(1) %(2) %(3) %(4) $(MODEL)?( W=$(W))?( L=$(L))","NMOS",".model NMOS NMOS level=1"),
	},
	PMOS = {
		description = "P channel MOSFET, 4 pins (drain, gate, source, bulk)",
		prefix = "M",
		pins = transistorPins({"D","G","S","B"}),
		properties = {
			{name = "MODEL",default = "PMOS",visible = true,description = "Model name (PMOS: the default level 1 model)"},
			{name = "W",default = "20u",visible = true,format = "W=$(W)",description = "Channel width"},
			{name = "L",default = "1u",visible = true,format = "L=$(L)",description = "Channel length"},
		},
		symbol = join(mos(true,true),{texts = mosTexts(84),slots = partSlots(84,44,3)}),
		ngspice = spice("$(ref) %(1) %(2) %(3) %(4) $(MODEL)?( W=$(W))?( L=$(L))","PMOS",".model PMOS PMOS level=1"),
	},
	NMOS3 = {
		description = "N channel MOSFET, 3 pins: the bulk is the source",
		prefix = "M",
		pins = transistorPins({"D","G","S"}),
		properties = {
			{name = "MODEL",default = "NMOS",visible = true,description = "Model name (NMOS: the default level 1 model)"},
			{name = "W",default = "10u",visible = true,format = "W=$(W)",description = "Channel width"},
			{name = "L",default = "1u",visible = true,format = "L=$(L)",description = "Channel length"},
		},
		symbol = join(mos(false,false),{texts = mosTexts(26),slots = partSlots(26,44,3)}),
		ngspice = spice("$(ref) %(1) %(2) %(3) %(3) $(MODEL)?( W=$(W))?( L=$(L))","NMOS",".model NMOS NMOS level=1"),
	},
	PMOS3 = {
		description = "P channel MOSFET, 3 pins: the bulk is the source",
		prefix = "M",
		pins = transistorPins({"D","G","S"}),
		properties = {
			{name = "MODEL",default = "PMOS",visible = true,description = "Model name (PMOS: the default level 1 model)"},
			{name = "W",default = "20u",visible = true,format = "W=$(W)",description = "Channel width"},
			{name = "L",default = "1u",visible = true,format = "L=$(L)",description = "Channel length"},
		},
		symbol = join(mos(true,false),{texts = mosTexts(26),slots = partSlots(26,44,3)}),
		ngspice = spice("$(ref) %(1) %(2) %(3) %(3) $(MODEL)?( W=$(W))?( L=$(L))","PMOS",".model PMOS PMOS level=1"),
	},
	SPICE = {
		description = "SPICE directive: a line for the netlist (.tran 1u 1m, .include models.lib, .param, ...)",
		prefix = "#SPICE",
		pins = {},
		properties = {
			{name = "TEXT",default = ".op",visible = true,description = "The line (a directive)"},
			{name = "WHERE",default = "bottom",description = "top (with the .include and .model lines) or bottom"},
			{name = "ORDER",default = "50",description = "Order among the lines of its place (lower first)"},
		},
		symbol = {
			rects = {{0,-6,8,2}},
			texts = {{12,0,"$(TEXT)"}},
		},
		ngspice = [==[-- ngspice netlist guidance (plugins/netlister): the TEXT goes to the top or the bottom of the netlist
return {
	lua = function(inst, nets, out)
		local p = inst.properties
		if p.TEXT and p.TEXT ~= "" then
			if p.WHERE == "top" then
				out:top(tonumber(p.ORDER) or 50, p.TEXT)
			else
				out:bottom(tonumber(p.ORDER) or 50, p.TEXT)
			end
		end
		return {}
	end,
}
]==],
	},
}

-- Negate the y coordinates of a spec (an arc's ends swap: the flip reverses its direction)
local function flipY(spec)
	local out = {}
	local function points(list,yIndexes)
		local res = {}
		for _,t in ipairs(list) do
			local n = {}
			for k,v in pairs(t) do
				n[k] = v
			end
			for _,i in ipairs(yIndexes) do
				n[i] = -n[i]
			end
			res[#res + 1] = n
		end
		return res
	end
	for k,list in pairs(spec) do
		if k == "polys" then
			out[k] = {}
			for _,p in ipairs(list) do
				local n = {}
				for i = 1,#p do
					n[i] = i % 2 == 0 and -p[i] or p[i]
				end
				out[k][#out[k] + 1] = n
			end
		elseif k == "arcs" then
			out[k] = {}
			for _,a in ipairs(points(list,{2,4,6,8})) do
				a[5],a[6],a[7],a[8] = a[7],a[8],a[5],a[6]
				out[k][#out[k] + 1] = a
			end
		elseif k == "texts" or k == "labels" or k == "slots" then
			out[k] = points(list,{2})
		else
			out[k] = points(list,{2,4})
		end
	end
	return out
end

-- The blocking rectangle of a symbol: the box of its shapes and pins (not its texts), so that the pin ends are on its
-- edges: the routers keep wires off the body and let them end at the pins. nil for a symbol without shapes
local function blocking(name,spec)
	local xmin,ymin,xmax,ymax
	local function add(x,y)
		xmin,xmax = math.min(xmin or x,x),math.max(xmax or x,x)
		ymin,ymax = math.min(ymin or y,y),math.max(ymax or y,y)
	end
	for _,k in ipairs{"rects","filledRects","ellipses","filledEllipses","lines","pins"} do
		for _,r in ipairs(spec[k] or {}) do
			add(r[1],r[2]) add(r[3],r[4])
		end
	end
	for _,p in ipairs(spec.polys or {}) do
		for i = 1,#p-1,2 do add(p[i],p[i+1]) end
	end
	for _,a in ipairs(spec.arcs or {}) do
		add(a[1],a[2]) add(a[3],a[4])
	end
	if not xmin or xmin == xmax or ymin == ymax then
		return nil
	end
	for _,p in ipairs(spec.pins or {}) do
		local x,y = p[3],p[4]
		if x ~= xmin and x ~= xmax and y ~= ymin and y ~= ymax then
			print("Warning: pin "..p.name.." of "..name.." is inside its blocking rectangle")
		end
	end
	return {xmin,ymin,xmax,ymax}
end

-- The components are made again; library.lua (the library's code, written by hand) stays
assert(files.mkdirs(LIB))
for _,d in ipairs(files.list(LIB,"directory")) do
	files.removeTree(LIB.."/"..d)
end
local names = {}
for name in pairs(comps) do
	names[#names + 1] = name
end
table.sort(names)
for _,name in ipairs(names) do
	local c = comps[name]
	local dir = LIB.."/"..name
	assert(files.mkdirs(dir))
	local manifest = {representations = {{name = "symbol",file = "symbol.dia"}},default = "symbol"}
	for k,v in pairs(c) do
		if k ~= "symbol" and k ~= "ngspice" then
			manifest[k] = v
		end
	end
	if c.ngspice then
		assert(files.writeFile(dir.."/netlist.ngspice.lua",c.ngspice))
	end
	assert(data.save(dir.."/component.lua",manifest,"rigeda component (rigeda library format)"))
	-- every pin gets two annotation slots (not the ground and the directive: no pins to annotate)
	if c.symbol.pins and #c.symbol.pins > 0 and name ~= "GND" then
		c.symbol.slots = c.symbol.slots or {}
		for _,sl in ipairs(pinSlots(c.symbol.pins)) do c.symbol.slots[#c.symbol.slots + 1] = sl end
	end
	local box = blocking(name,c.symbol)
	if box then
		c.symbol.blocking = {box}
	end
	local sym = flipY(c.symbol)
	symbols.write(dir.."/symbol.dia",sym)
	if PREVIEW then
		files.mkdirs(PREVIEW)
		local cnv = symbols.canvas(sym)
		local attr = cnv.getDefVisualAttr(6)
		attr.align = cnv.GRAPHICS.BASE_LEFT
		cnv.setDefVisualAttr(attr,6)
		cnv.viewPort = {xmin = -60,ymin = -60,xmax = 59}
		local GUIFW = require("lua-gl.guifw")
		local ctx = GUIFW.newContext(400,400)
		require("lua-gl.render").render(cnv,ctx)
		local f = assert(io.open(PREVIEW.."/"..name..".svg","w"))
		f:write(GUIFW.toSVG(ctx))
		f:close()
	end
end
print("Made "..LIB..": "..table.concat(names," "))
