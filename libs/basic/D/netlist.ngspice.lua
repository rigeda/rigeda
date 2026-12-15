-- ngspice netlist guidance (plugins/netlister)
return {
	template = "$(ref) %(1) %(2) $(MODEL)?( $(AREA))",
	-- the default model needs its .model line; another model comes from an .include (a SPICE directive)
	lua = function(inst, nets, out)
		if inst.properties.MODEL == "D" then
			out:top(20, ".model D D")
		end
	end,
}
