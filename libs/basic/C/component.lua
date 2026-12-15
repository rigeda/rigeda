-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Capacitor",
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
	prefix = "C",
	properties = {
		{
			default = "1p",
			description = "Capacitance",
			name = "VALUE",
			visible = true,
		},
		{
			default = "",
			description = "Initial voltage",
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
