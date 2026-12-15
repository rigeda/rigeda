-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Current controlled voltage source (the controlling current flows in the voltage source VSENSE)",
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
	prefix = "H",
	properties = {
		{
			default = "",
			description = "The voltage source whose current controls",
			name = "VSENSE",
			visible = true,
		},
		{
			default = "1k",
			description = "Transresistance",
			name = "TRANSRES",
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
