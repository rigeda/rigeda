-- ngspice netlist guidance (plugins/netlister) of PARAM: its line at the top of the netlist (made by tools/makengspice.lua)
return {
	top = {{priority = 15, text = ".param $(NAME)=$(VALUE)"}},
}
