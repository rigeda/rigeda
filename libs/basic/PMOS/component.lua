-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "P channel MOSFET, 4 pins (drain, gate, source, bulk)",
	pins = {
		{
			name = "D",
			number = "1",
			port = "D",
			type = "passive",
		},
		{
			name = "G",
			number = "2",
			port = "G",
			type = "passive",
		},
		{
			name = "S",
			number = "3",
			port = "S",
			type = "passive",
		},
		{
			name = "B",
			number = "4",
			port = "B",
			type = "passive",
		},
	},
	prefix = "M",
	properties = {
		{
			default = "PMOS",
			description = "Model name (PMOS: the default level 1 model)",
			name = "MODEL",
			visible = true,
		},
		{
			default = "20u",
			description = "Channel width",
			format = "W=$(W)",
			name = "W",
			visible = true,
		},
		{
			default = "1u",
			description = "Channel length",
			format = "L=$(L)",
			name = "L",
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
