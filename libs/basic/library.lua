-- rigeda library "basic": its data and its hooks. rigeda runs this file once, with the library and rigeda as its
-- arguments; each component describes itself in its component.lua. The components are made by tools/makebasic.lua;
-- this file is not.
local lib = ...

return {
	name = "basic",
	description = "Basic circuit elements: R, C, L, diode, sources, controlled sources, ground",
	version = "0.3",
	pinTypes = {"passive", "input", "output", "bidirectional", "power", "unspecified"},
	events = {
		-- Ground: the net of a GND pin is the ground net 0, unless a label names it
		netsComputed = function(_, nets)
			for _, n in ipairs(nets) do
				if not n.properties.name then
					for _, p in ipairs(n.ports) do
						if p.instance.lib == lib.name and p.instance.comp == "GND" then
							n.properties.name = "0"
							break
						end
					end
				end
			end
		end,
	},
}
