-- ngspice netlist guidance (plugins/netlister) of IC: its line at the bottom of the netlist (made by tools/makengspice.lua)
return {
	bottom = {{priority = 50, text = ".ic v(%(1))=$(VALUE)"}},
}
