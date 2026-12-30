-- rigeda component (rigeda library format): OP of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .op: the operating point",
	pins = {},
	prefix = "#OP",
	properties = {
		{
			default = "",
			description = "More of the line, written at its end",
			name = "EXTRA",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
