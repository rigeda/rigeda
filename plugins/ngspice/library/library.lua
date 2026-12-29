-- rigeda library "ngspice": parts for ngspice that the basic library does not have (a switch with its own clock ...).
-- It lives with the ngspice plugin; parts are added to it as they are needed. rigeda runs this file once; each
-- component describes itself in its component.lua.
return {
	name = "ngspice",
	description = "Parts for ngspice that the basic library does not have: SWCLK, a switch closed by its own clock",
	version = "0.1",
	pinTypes = {"passive", "input", "output", "bidirectional", "power", "unspecified"},
}
