-- rigeda component (rigeda library format): TF of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .tf: the small signal transfer function from the source SOURCE to the net of its pin",
	pins = {
		{
			name = "1",
			number = "1",
			port = "1",
			type = "passive",
		},
	},
	prefix = "#TF",
	properties = {
		{
			default = "V1",
			description = "The input source",
			name = "SOURCE",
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
