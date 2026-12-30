-- ngspice netlist guidance (plugins/netlister) of NODESET: its line at the bottom of the netlist (made by tools/makengspice.lua)
return {
	bottom = {{priority = 50, text = ".nodeset v(%(1))=$(VALUE)"}},
}
