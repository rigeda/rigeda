-- ngspice netlist guidance (plugins/netlister)
return {
	template = "$(ref) %(1) %(2)?( DC $(DC))?( AC $(AC))?( $(TRAN))",
}
