-- rigeda component (rigeda library format): INCLUDE of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .include: a file of models or subcircuits (absolute, or relative to the deck: the sim folder)",
	pins = {},
	prefix = "#INCLUDE",
	properties = {
		{
			default = "models.lib",
			description = "The file",
			name = "FILE",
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
