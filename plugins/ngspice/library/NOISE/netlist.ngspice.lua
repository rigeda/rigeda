-- ngspice netlist guidance (plugins/netlister) of NOISE: its line at the bottom of the netlist (made by tools/makengspice.lua)
return {
	bottom = {{priority = 50, text = ".noise v(%(1)) $(SOURCE) $(SWEEP) $(POINTS) $(FSTART) $(FSTOP)?( $(PTSPERSUM))"}},
}
