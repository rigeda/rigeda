-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Diode",
	pins = {
		{
			name = "A",
			number = "1",
			port = "A",
			type = "passive",
		},
		{
			name = "K",
			number = "2",
			port = "K",
			type = "passive",
		},
	},
	prefix = "D",
	properties = {
		{
			default = "D",
			description = "Model name",
			name = "MODEL",
			visible = true,
		},
		{
			default = "",
			description = "Area factor",
			name = "AREA",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
