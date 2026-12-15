-- ngspice netlist guidance (plugins/netlister)
return {
	template = "$(ref) %(1) %(2) %(3) %(4) $(MODEL)?( W=$(W))?( L=$(L))",
	-- the default model needs its .model line; another model comes from an .include (a SPICE directive)
	lua = function(inst, nets, out)
		if inst.properties.MODEL == "NMOS" then
			out:top(20, ".model NMOS NMOS level=1")
		end
	end,
}
