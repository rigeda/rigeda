-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Ground: its net is the ground net 0",
	netName = "0",
	pins = {
		{
			name = "GND",
			number = "1",
			port = "G",
			type = "power",
		},
	},
	prefix = "#GND",
	properties = {},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
