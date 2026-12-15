-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Resistor",
	pins = {
		{
			name = "1",
			number = "1",
			port = "1",
			type = "passive",
		},
		{
			name = "2",
			number = "2",
			port = "2",
			type = "passive",
		},
	},
	prefix = "R",
	properties = {
		{
			default = "1k",
			description = "Resistance",
			name = "VALUE",
			visible = true,
		},
		{
			default = "",
			description = "First order temperature coefficient",
			name = "TC1",
		},
		{
			default = "",
			description = "Second order temperature coefficient",
			name = "TC2",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
