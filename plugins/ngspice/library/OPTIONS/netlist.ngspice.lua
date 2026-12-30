-- ngspice netlist guidance (plugins/netlister) of OPTIONS: its line at the top of the netlist (made by tools/makengspice.lua)
return {
	top = {{priority = 30, text = ".options $(TEXT)"}},
}
