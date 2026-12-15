-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Inductor",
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
	prefix = "L",
	properties = {
		{
			default = "1u",
			description = "Inductance",
			name = "VALUE",
			visible = true,
		},
		{
			default = "",
			description = "Initial current",
			name = "IC",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
