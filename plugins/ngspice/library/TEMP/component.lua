-- rigeda component (rigeda library format): TEMP of the ngspice library (made by tools/makengspice.lua)
return {
	default = "symbol",
	description = "SPICE .temp: the circuit's temperature (degrees C)",
	pins = {},
	prefix = "#TEMP",
	properties = {
		{
			default = "27",
			description = "Temperature",
			name = "TEMP",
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
