-- rigeda component (rigeda library format): AC of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .ac: small signal analysis from FSTART to FSTOP",
	pins = {},
	prefix = "#AC",
	properties = {
		{
			default = "dec",
			description = "dec, oct or lin",
			name = "SWEEP",
		},
		{
			default = "10",
			description = "Points per decade or octave (lin: in all)",
			name = "POINTS",
			visible = true,
		},
		{
			default = "1",
			description = "Start frequency",
			name = "FSTART",
			visible = true,
		},
		{
			default = "1g",
			description = "Stop frequency",
			name = "FSTOP",
			visible = true,
		},
		{
			default = "",
			description = "More of the line, written at its end",
			name = "EXTRA",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
