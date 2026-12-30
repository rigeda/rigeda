-- rigeda component (rigeda library format): DC of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .dc: sweep a source (or temp) from START to STOP by STEP, and optionally a second one",
	pins = {},
	prefix = "#DC",
	properties = {
		{
			default = "V1",
			description = "The source swept (or temp)",
			name = "SOURCE",
			visible = true,
		},
		{
			default = "0",
			description = "Start value",
			name = "START",
			visible = true,
		},
		{
			default = "1",
			description = "Stop value",
			name = "STOP",
			visible = true,
		},
		{
			default = "0.01",
			description = "Step",
			name = "STEP",
			visible = true,
		},
		{
			default = "",
			description = "A second source (the outer sweep): with START2, STOP2 and STEP2",
			name = "SOURCE2",
		},
		{
			default = "",
			name = "START2",
		},
		{
			default = "",
			name = "STOP2",
		},
		{
			default = "",
			name = "STEP2",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
