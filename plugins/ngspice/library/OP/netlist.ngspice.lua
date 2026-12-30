-- ngspice netlist guidance (plugins/netlister) of OP: its line at the bottom of the netlist (made by tools/makengspice.lua)
return {
	bottom = {{priority = 50, text = ".op?( $(EXTRA))"}},
}
