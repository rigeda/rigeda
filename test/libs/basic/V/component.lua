-- rigeda component
return {
	description = "Voltage source",
	pins = {
		{
			name = "+",
			number = "1",
			port = "P",
		},
		{
			name = "-",
			number = "2",
			port = "N",
		},
	},
	prefix = "V",
	properties = {
		{
			default = "1",
			name = "DC",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
