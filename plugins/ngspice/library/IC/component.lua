-- rigeda component (rigeda library format): IC of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .ic: the initial voltage of the net of its pin (with uic, or for the operating point)",
	pins = {
		{
			name = "1",
			number = "1",
			port = "1",
			type = "passive",
		},
	},
	prefix = "#IC",
	properties = {
		{
			default = "0",
			description = "The voltage",
			name = "VALUE",
			visible = true,
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
