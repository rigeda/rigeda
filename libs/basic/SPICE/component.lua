-- rigeda component (rigeda library format)
return {
	default = "symbol",
	description = "SPICE directive: a line for the netlist (.tran 1u 1m, .include models.lib, .param, ...)",
	pins = {},
	prefix = "#SPICE",
	properties = {
		{
			default = ".op",
			description = "The line (a directive)",
			name = "TEXT",
			visible = true,
		},
		{
			default = "bottom",
			description = "top (with the .include and .model lines) or bottom",
			name = "WHERE",
		},
		{
			default = "50",
			description = "Order among the lines of its place (lower first)",
			name = "ORDER",
		},
	},
	representations = {
		{
			file = "symbol.dia",
			name = "symbol",
		},
	},
}
