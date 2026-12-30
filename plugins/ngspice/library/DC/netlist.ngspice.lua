-- ngspice netlist guidance (plugins/netlister) of DC: its line at the bottom of the netlist (made by tools/makengspice.lua)
return {
	bottom = {{priority = 50, text = ".dc $(SOURCE) $(START) $(STOP) $(STEP)?( $(SOURCE2) $(START2) $(STOP2) $(STEP2))"}},
}
