-- ngspice netlist guidance (plugins/netlister) of LIB: its line at the top of the netlist (made by tools/makengspice.lua)
return {
	top = {{priority = 10, text = ".lib $(FILE)?( $(SECTION))"}},
}
