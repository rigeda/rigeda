-- ngspice netlist guidance (plugins/netlister) of TF: its line at the bottom of the netlist (made by tools/makengspice.lua)
return {
	bottom = {{priority = 50, text = ".tf v(%(1)) $(SOURCE)"}},
}
