-- rigeda component (rigeda library format): LIB of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .lib: a section of a library file (a corner: tt, ss, ff ...)",
	pins = {},
	prefix = "#LIB",
	properties = {
		{
			default = "models.lib",
			description = "The file",
			name = "FILE",
			visible = true,
		},
		{
			default = "tt",
			description = "The section",
			name = "SECTION",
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
