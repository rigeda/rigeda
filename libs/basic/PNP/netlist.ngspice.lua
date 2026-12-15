-- ngspice netlist guidance (plugins/netlister)
return {
	template = "$(ref) %(1) %(2) %(3) $(MODEL)?( $(AREA))",
	-- the default model needs its .model line; another model comes from an .include (a SPICE directive)
	lua = function(inst, nets, out)
		if inst.properties.MODEL == "PNP" then
			out:top(20, ".model PNP PNP")
		end
	end,
}
