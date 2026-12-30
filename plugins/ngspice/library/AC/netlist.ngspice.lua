-- ngspice netlist guidance (plugins/netlister) of AC: its line at the bottom of the netlist (made by tools/makengspice.lua)
return {
	bottom = {{priority = 50, text = ".ac $(SWEEP) $(POINTS) $(FSTART) $(FSTOP)?( $(EXTRA))"}},
}
