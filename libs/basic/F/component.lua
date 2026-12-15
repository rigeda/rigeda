-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Current controlled current source (the controlling current flows in the voltage source VSENSE)",
	pins = {
		{
			name = "+",
			number = "1",
			port = "P",
			type = "passive",
		},
		{
			name = "-",
			number = "2",
			port = "N",
			type = "passive",
		},
	},
	prefix = "F",
	properties = {
		{
			default = "",
			description = "The voltage source whose current controls",
			name = "VSENSE",
			visible = true,
		},
		{
			default = "1",
			description = "Current gain",
			name = "GAIN",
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
