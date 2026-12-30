-- ngspice netlist guidance (plugins/netlister) of SAVE: its line at the bottom of the netlist (made by tools/makengspice.lua)
return {
	bottom = {{priority = 50, text = ".save v(%(1))?( $(EXTRA))"}},
}
