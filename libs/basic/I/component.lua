-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Current source (the current flows from + through the source to -)",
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
	prefix = "I",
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
			description = "Transient function, for example PULSE(0 1m 0 1n 1n 1u 2u)",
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
