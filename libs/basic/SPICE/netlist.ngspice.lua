-- ngspice netlist guidance (plugins/netlister): the TEXT goes to the top or the bottom of the netlist
return {
	lua = function(inst, nets, out)
		local p = inst.properties
		if p.TEXT and p.TEXT ~= "" then
			if p.WHERE == "top" then
				out:top(tonumber(p.ORDER) or 50, p.TEXT)
			else
				out:bottom(tonumber(p.ORDER) or 50, p.TEXT)
			end
		end
		return {}
	end,
}
