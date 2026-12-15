-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "Voltage controlled current source",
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
		{
			name = "C+",
			number = "3",
			port = "CP",
			type = "input",
		},
		{
			name = "C-",
			number = "4",
			port = "CN",
			type = "input",
		},
	},
	prefix = "G",
	properties = {
		{
			default = "1m",
			description = "Transconductance",
			name = "GM",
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
