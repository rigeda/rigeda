-- rigeda library "basic": its data and its code, what its components mean. rigeda runs this file with the library
-- and rigeda as its arguments (doc/Plan.md 5.2). The components are made by tools/makebasic.lua; this file is not.
local lib = ...
local kit = require("rigeda.libkit")

-- The component.lua fields (description, prefix, pins, properties) read the standard way
local L = kit.standard(lib, {
	name = "basic",
	description = "Basic circuit elements: R, C, L, diode, sources, controlled sources, ground",
	version = "0.2",
	pinTypes = {"passive", "input", "output", "bidirectional", "power", "unspecified"},
})

-- Ground: the net of a GND pin is the ground net 0, unless a label names it
function L.events.netsComputed(_, nets)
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
end

return L
