-- rigeda component (rigeda library format): OPTIONS of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .options: simulator options (method=gear, reltol=1e-4, klu ...)",
	pins = {},
	prefix = "#OPTIONS",
	properties = {
		{
			default = "method=gear",
			description = "The options",
			name = "TEXT",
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
