-- Make the test library test/libs/basic. Run from test/: lua makelib.lua
-- The library is committed; run this again only to change it.
require("submodsearcher")
package.path = "../tools/?.lua;"..package.path
local files = require("rigeda.files")
local data = require("rigeda.data")
local symbols = require("symbols")

local LIB = "libs/basic"

local comps = {
	R = {
		manifest = {
			representations = {{name = "symbol",file = "symbol.dia"}},
			description = "Resistor",
			prefix = "R",
			pins = {{number = "1",name = "A",port = "A"},{number = "2",name = "B",port = "B"}},
			properties = {{name = "VALUE",default = "1k"}},
		},
		symbol = {
			rects = {{-10,-20,10,20}},
			blocking = {{-10,-20,10,20}},		-- over the body: a click inside selects the part
			pins = {{name = "A",0,20,0,40},{name = "B",0,-20,0,-40}},
			texts = {{20,10,"$(ref)"},{20,-10,"$(VALUE)"}},
		},
		extra = {["datasheet.bin"] = (function() local t = {} for i = 0,255 do t[#t+1] = string.char(i) end return table.concat(t) end)()},
	},
	V = {
		manifest = {
			representations = {{name = "symbol",file = "symbol.dia"}},
			description = "Voltage source",
			prefix = "V",
			pins = {{number = "1",name = "+",port = "P"},{number = "2",name = "-",port = "N"}},
			properties = {{name = "DC",default = "1"}},
		},
		symbol = {
			ellipses = {{-20,-20,20,20}},
			blocking = {{-20,-20,20,20}},
			pins = {{name = "P",0,20,0,40},{name = "N",0,-20,0,-40}},
			texts = {{30,10,"$(ref)"},{30,-10,"DC $(DC)"}},
		},
	},
	GND = {
		manifest = {
			representations = {{name = "symbol",file = "symbol.dia"}},
			description = "Ground",
			prefix = "#GND",
			pins = {{number = "1",name = "G",port = "G"}},
		},
		symbol = {
			lines = {{-20,-10,20,-10}},
			pins = {{name = "G",0,-10,0,0}},
		},
	},
}

files.mkdirs(LIB)
data.saveTable(LIB.."/library.data.lua",{name = "basic",description = "Test library of rigeda",libraries = {}},
	"rigeda library data")
for name,c in pairs(comps) do
	local dir = LIB.."/"..name
	files.mkdirs(dir)
	assert(data.save(dir.."/component.lua",c.manifest,"rigeda component"))
	symbols.write(dir.."/symbol.dia",c.symbol)
	for f,s in pairs(c.extra or {}) do
		files.writeFile(dir.."/"..f,s)
	end
end
print("Made "..LIB)
