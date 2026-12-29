-- rigeda library "ngspice": parts for ngspice that the basic library does not have (a switch with its own clock ...).
-- It lives with the ngspice plugin; parts are added to it as they are needed. rigeda runs this file with the library
-- and rigeda as its arguments.
local lib = ...
local kit = require("rigeda.libkit")
return kit.standard(lib, {
	name = "ngspice",
	description = "Parts for ngspice that the basic library does not have: SWCLK, a switch closed by its own clock",
	version = "0.1",
	pinTypes = {"passive", "input", "output", "bidirectional", "power", "unspecified"},
})
