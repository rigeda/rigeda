-- rigeda component (rigeda library format): NODESET of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .nodeset: a first guess of the voltage of the net of its pin (helps the operating point)",
	pins = {
		{
			name = "1",
			number = "1",
			port = "1",
			type = "passive",
		},
	},
	prefix = "#NODESET",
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
