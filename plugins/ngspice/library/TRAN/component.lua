-- rigeda component (rigeda library format): TRAN of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .tran: transient analysis from TSTART to TSTOP, output every TSTEP, internal step at most TMAX",
	pins = {},
	prefix = "#TRAN",
	properties = {
		{
			default = "1u",
			description = "Output step (the first argument)",
			name = "TSTEP",
			visible = true,
		},
		{
			default = "1m",
			description = "End time",
			name = "TSTOP",
			visible = true,
		},
		{
			default = "0",
			description = "Start of the output (needed before TMAX)",
			name = "TSTART",
		},
		{
			default = "",
			description = "Largest internal step (empty: ngspice chooses)",
			name = "TMAX",
		},
		{
			default = "",
			description = "uic: use the initial conditions, no operating point first",
			name = "UIC",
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
