-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "NPN bipolar transistor",
	pins = {
		{
			name = "C",
			number = "1",
			port = "C",
			type = "passive",
		},
		{
			name = "B",
			number = "2",
			port = "B",
			type = "passive",
		},
		{
			name = "E",
			number = "3",
			port = "E",
			type = "passive",
		},
	},
	prefix = "Q",
	properties = {
		{
			default = "NPN",
			description = "Model name (NPN: the default model)",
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
