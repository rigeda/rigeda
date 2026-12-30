-- ngspice netlist guidance (plugins/netlister) of TRAN: its line at the bottom of the netlist (made by tools/makengspice.lua)
return {
	bottom = {{priority = 50, text = ".tran $(TSTEP) $(TSTOP)?( $(TSTART))?( $(TMAX))?( $(UIC))?( $(EXTRA))"}},
}
