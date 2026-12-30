-- Make the SPICE directive parts of the ngspice library (plugins/ngspice/library): one for each analysis and directive
-- (.op, .tran, .ac, .dc, .noise, .tf, .ic, .nodeset, .save, .options, .temp, .param, .include, .lib), each
-- writing its line from its properties. The parts about a net (.ic, .nodeset, .save, .noise, .tf) have a pin: put it
-- on the net. The basic library's SPICE part stays for any other line. (No .meas: ngspice runs no .meas in batch
-- mode with a raw file, as the ngspice plugin runs it.)
-- Run from tools/: lua makengspice.lua
-- The parts are committed; run this again only to change them. Other components of the library (SWCLK) stay.
require("submodsearcher")
local files = require("rigeda.files")
local data = require("rigeda.data")
local symbols = require("symbols")

local LIB = "../plugins/ngspice/library"

-- The symbols are written with y growing downwards and turned (flipY) as in makebasic.lua
local function plain(display)
	-- (a blocking rectangle over the box: a click on it selects the part)
	return {rects = {{0,-6,8,2}},blocking = {{0,-6,8,2}},texts = {{12,0,display}}}
end
local function onNet(display)
	-- a pin down to its port at 0,0 (on the net), a small box, the line right of it
	return {
		pins = {{name = "1",0,10,0,0}},
		rects = {{-6,10,6,22}},
		blocking = {{-6,10,6,22}},
		texts = {{10,20,display}},
	}
end
local NETPIN = {{number = "1",name = "1",port = "1",type = "passive"}}

local function prop(name,default,description,visible)
	return {name = name,default = default,description = description,visible = visible or nil}
end
local EXTRA = prop("EXTRA","","More of the line, written at its end")

-- Each: description, prefix, pins, properties, display (the symbol's text), line, where (top or bottom), priority
local comps = {
	OP = {
		description = "SPICE .op: the operating point",
		properties = {EXTRA},
		line = ".op?( $(EXTRA))",
	},
	TRAN = {
		description = "SPICE .tran: transient analysis from TSTART to TSTOP, output every TSTEP, internal step at most TMAX",
		properties = {
			prop("TSTEP","1u","Output step (the first argument)",true),
			prop("TSTOP","1m","End time",true),
			prop("TSTART","0","Start of the output (needed before TMAX)"),
			prop("TMAX","","Largest internal step (empty: ngspice chooses)"),
			prop("UIC","","uic: use the initial conditions, no operating point first"),
			EXTRA,
		},
		line = ".tran $(TSTEP) $(TSTOP)?( $(TSTART))?( $(TMAX))?( $(UIC))?( $(EXTRA))",
	},
	AC = {
		description = "SPICE .ac: small signal analysis from FSTART to FSTOP",
		properties = {
			prop("SWEEP","dec","dec, oct or lin"),
			prop("POINTS","10","Points per decade or octave (lin: in all)",true),
			prop("FSTART","1","Start frequency",true),
			prop("FSTOP","1g","Stop frequency",true),
			EXTRA,
		},
		line = ".ac $(SWEEP) $(POINTS) $(FSTART) $(FSTOP)?( $(EXTRA))",
	},
	DC = {
		description = "SPICE .dc: sweep a source (or temp) from START to STOP by STEP, and optionally a second one",
		properties = {
			prop("SOURCE","V1","The source swept (or temp)",true),
			prop("START","0","Start value",true),
			prop("STOP","1","Stop value",true),
			prop("STEP","0.01","Step",true),
			prop("SOURCE2","","A second source (the outer sweep): with START2, STOP2 and STEP2"),
			prop("START2",""),
			prop("STOP2",""),
			prop("STEP2",""),
		},
		line = ".dc $(SOURCE) $(START) $(STOP) $(STEP)?( $(SOURCE2) $(START2) $(STOP2) $(STEP2))",
	},
	NOISE = {
		description = "SPICE .noise: the noise at the net of its pin, referred to the input source SOURCE",
		pins = NETPIN,
		properties = {
			prop("SOURCE","V1","The input source",true),
			prop("SWEEP","dec","dec, oct or lin"),
			prop("POINTS","10","Points per decade or octave (lin: in all)",true),
			prop("FSTART","1","Start frequency",true),
			prop("FSTOP","1g","Stop frequency",true),
			prop("PTSPERSUM","","Points per summary (empty: none)"),
		},
		display = ".noise $(SOURCE) $(SWEEP) $(POINTS) $(FSTART) $(FSTOP)",
		line = ".noise v(%(1)) $(SOURCE) $(SWEEP) $(POINTS) $(FSTART) $(FSTOP)?( $(PTSPERSUM))",
	},
	TF = {
		description = "SPICE .tf: the small signal transfer function from the source SOURCE to the net of its pin",
		pins = NETPIN,
		properties = {prop("SOURCE","V1","The input source",true)},
		display = ".tf $(SOURCE)",
		line = ".tf v(%(1)) $(SOURCE)",
	},
	IC = {
		description = "SPICE .ic: the initial voltage of the net of its pin (with uic, or for the operating point)",
		pins = NETPIN,
		properties = {prop("VALUE","0","The voltage",true)},
		display = ".ic $(VALUE)",
		line = ".ic v(%(1))=$(VALUE)",
	},
	NODESET = {
		description = "SPICE .nodeset: a first guess of the voltage of the net of its pin (helps the operating point)",
		pins = NETPIN,
		properties = {prop("VALUE","0","The voltage",true)},
		display = ".nodeset $(VALUE)",
		line = ".nodeset v(%(1))=$(VALUE)",
	},
	SAVE = {
		description = "SPICE .save: save the voltage of the net of its pin (a deck with a .save saves only what is listed)",
		pins = NETPIN,
		properties = {EXTRA},
		display = ".save?( $(EXTRA))",
		line = ".save v(%(1))?( $(EXTRA))",
	},
	OPTIONS = {
		description = "SPICE .options: simulator options (method=gear, reltol=1e-4, klu ...)",
		properties = {prop("TEXT","method=gear","The options",true)},
		line = ".options $(TEXT)",
		where = "top",priority = 30,
	},
	TEMP = {
		description = "SPICE .temp: the circuit's temperature (degrees C)",
		properties = {prop("TEMP","27","Temperature",true)},
		line = ".temp $(TEMP)",
		where = "top",priority = 30,
	},
	PARAM = {
		description = "SPICE .param: a parameter that values can use as {NAME}",
		properties = {prop("NAME","p1","Its name",true),prop("VALUE","1","Its value (a number or an expression)",true)},
		line = ".param $(NAME)=$(VALUE)",
		where = "top",priority = 15,
	},
	INCLUDE = {
		description = "SPICE .include: a file of models or subcircuits (absolute, or relative to the deck: the sim folder)",
		properties = {prop("FILE","models.lib","The file",true)},
		line = ".include $(FILE)",
		where = "top",priority = 10,
	},
	LIB = {
		description = "SPICE .lib: a section of a library file (a corner: tt, ss, ff ...)",
		properties = {prop("FILE","models.lib","The file",true),prop("SECTION","tt","The section",true)},
		line = ".lib $(FILE)?( $(SECTION))",
		where = "top",priority = 10,
	},
}

-- Negate the y coordinates of a spec (as makebasic.lua's flipY, for the pieces used here)
local function flipY(spec)
	local out = {}
	for k,list in pairs(spec) do
		out[k] = {}
		for _,t in ipairs(list) do
			local n = {}
			for key,v in pairs(t) do n[key] = v end
			n[2] = -n[2]
			if k ~= "texts" then n[4] = -n[4] end
			out[k][#out[k] + 1] = n
		end
	end
	return out
end

local names = {}
for name in pairs(comps) do names[#names + 1] = name end
table.sort(names)
for _,name in ipairs(names) do
	local c = comps[name]
	local dir = LIB.."/"..name
	files.removeTree(dir)
	assert(files.mkdirs(dir))
	local manifest = {
		default = "symbol",
		representations = {{name = "symbol",file = "symbol.dia"}},
		description = c.description,
		prefix = "#"..name,
		pins = c.pins or {},
		properties = c.properties,
	}
	assert(data.save(dir.."/component.lua",manifest,"rigeda component (rigeda library format): "..name..
		" of the ngspice library (made by tools/makengspice.lua)"))
	local section = c.where == "top" and "top" or "bottom"
	local guidance = "-- ngspice netlist guidance (plugins/netlister) of "..name..": its line at the "..section..
		" of the netlist (made by tools/makengspice.lua)\nreturn {\n\t"..section.." = {{priority = "..
		(c.priority or 50)..", text = "..string.format("%q",c.line).."}},\n}\n"
	assert(files.writeFile(dir.."/netlist.ngspice.lua",guidance))
	local display = c.display or c.line
	local spec = c.pins and onNet(display) or plain(display)
	symbols.write(dir.."/symbol.dia",flipY(spec))
end
print("Made in "..LIB..": "..table.concat(names," "))
