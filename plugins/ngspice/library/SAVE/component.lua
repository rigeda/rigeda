-- rigeda component (rigeda library format): SAVE of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .save: save the voltage of the net of its pin (a deck with a .save saves only what is listed)",
	pins = {
		{
			name = "1",
			number = "1",
			port = "1",
			type = "passive",
		},
	},
	prefix = "#SAVE",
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
