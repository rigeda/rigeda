-- The code of the project's library: what its components mean. It reads the component.lua fields in the
-- standard way (rigeda.libkit); change or add to it for the project's own needs.
local lib, rigeda = ...
local kit = require("rigeda.libkit")
return kit.standard(lib, {
	pinTypes = {"passive", "input", "output", "bidirectional", "power", "unspecified"},
})
