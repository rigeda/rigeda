-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Voltage source",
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
	prefix = "V",
	properties = {
		{
			default = "0",
			description = "DC value",
			format = "DC $(DC)",
			name = "DC",
			visible = true,
		},
		{
			default = "",
			description = "AC magnitude (and phase)",
			name = "AC",
		},
		{
			default = "",
			description = "Transient function, for example SIN(0 1 1k)",
			name = "TRAN",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
