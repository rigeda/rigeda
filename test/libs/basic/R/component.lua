-- rigeda component
return {
	description = "Resistor",
	pins = {
		{
			name = "A",
			number = "1",
			port = "A",
		},
		{
			name = "B",
			number = "2",
			port = "B",
		},
	},
	prefix = "R",
	properties = {
		{
			default = "1k",
			name = "VALUE",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
