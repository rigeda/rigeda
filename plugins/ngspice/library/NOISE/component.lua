-- rigeda component (rigeda library format): NOISE of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .noise: the noise at the net of its pin, referred to the input source SOURCE",
	pins = {
		{
			name = "1",
			number = "1",
			port = "1",
			type = "passive",
		},
	},
	prefix = "#NOISE",
	properties = {
		{
			default = "V1",
			description = "The input source",
			name = "SOURCE",
			visible = true,
		},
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
			description = "Points per summary (empty: none)",
			name = "PTSPERSUM",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
