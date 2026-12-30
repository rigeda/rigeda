-- rigeda component (rigeda library format): PARAM of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .param: a parameter that values can use as {NAME}",
	pins = {},
	prefix = "#PARAM",
	properties = {
		{
			default = "p1",
			description = "Its name",
			name = "NAME",
			visible = true,
		},
		{
			default = "1",
			description = "Its value (a number or an expression)",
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
