-- rigeda component (rigeda library format): SWCLK of the ngspice library
return {
	default = "symbol",
	description = "Switch closed by its own clock: closed for DUTY of each period 1/FS, starting at DELAY",
	pins = {
		{name = "1", number = "1", port = "1", type = "passive"},
		{name = "2", number = "2", port = "2", type = "passive"},
	},
	prefix = "S",
	properties = {
		{default = "1meg", description = "Clock frequency", name = "FS", visible = true},
		{default = "0.05", description = "Fraction of each period the switch is closed", name = "DUTY"},
		{default = "0", description = "Time of the first closing", name = "DELAY"},
		{default = "100", description = "On resistance (ohm)", name = "RON"},
	},
	representations = {
		{file = "symbol.dia", name = "symbol"},
	},
}
