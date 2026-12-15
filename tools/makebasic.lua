-- Make the basic library libs/basic (rigeda library format): R, C, L, D, V, I, E, F, G, H, GND.
-- Run from tools/: lua makebasic.lua [preview folder]
-- The library is committed; run this again only to change it. With a preview folder, an SVG picture of every symbol is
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
		},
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
		},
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
		},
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
		},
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
		},plusMinus),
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
	},
	GND = {
		description = "Ground: its net is the ground net 0",
		prefix = "#GND",
		netName = "0",
		pins = {{number = "1",name = "GND",port = "G",type = "power"}},
		properties = {},
		symbol = {
			lines = {{-15,10,15,10},{-10,15,10,15},{-5,20,5,20}},
			pins = {{name = "G",0,10,0,0}},
		},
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
		elseif k == "texts" or k == "labels" then
			out[k] = points(list,{2})
		else
			out[k] = points(list,{2,4})
		end
	end
	return out
end

files.removeTree(LIB)
assert(files.mkdirs(LIB))
assert(data.save(LIB.."/library.lua",{
	name = "basic",
	description = "Basic circuit elements: R, C, L, diode, sources, controlled sources, ground",
	version = "0.1",
	pinTypes = {"passive","input","output","bidirectional","power","unspecified"},
},"rigeda library"))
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
		if k ~= "symbol" then
			manifest[k] = v
		end
	end
	assert(data.save(dir.."/component.lua",manifest,"rigeda component (rigeda library format)"))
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
