-- ngspice netlist guidance (plugins/netlister) of SWCLK: a voltage controlled switch and its own clock source
return {
	template = "$(ref) %(1) %(2) clk_$(ref) 0 sw_$(ref)\n"..
		"Vclk_$(ref) clk_$(ref) 0 PULSE(0 1 $(DELAY) 1n 1n {$(DUTY)/$(FS)-1n} {1/$(FS)})",
	top = {{priority = 20, text = ".model sw_$(ref) sw vt=0.5 vh=0.1 ron=$(RON) roff=1e12"}},
}
