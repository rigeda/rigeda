-- shipconfig.lua: the config.lua a package ships, made from rigeda's own. It adds what the packages bring beside
-- rigeda: the switchcap plugin (after waves, which shows its results) and its library (offered by the project
-- manager, a path relative to the package folder), and, if given, the ngspice that comes in the package.
-- > lua tools/shipconfig.lua <config.lua> <the package's config.lua> [<ngspice setting>]
-- or, from Lua: dofile("tools/shipconfig.lua")(text, {ngspice = "ngspice"}) -> the shipped text
-- The package has switchcap's repository as the folder switchcap (src, rigeda/plugin, rigeda/library, LICENSE,
-- README.md): its plugin finds switchcap itself at ../../src from its folder.

local function replaceOnce(text, old, new, what)
	local a, b = text:find(old, 1, true)
	assert(a and not text:find(old, b + 1, true), "config.lua: " .. what .. " was not found once")
	return text:sub(1, a - 1) .. new .. text:sub(b + 1)
end

local function ship(text, opts)
	opts = opts or {}
	local nl = text:find("\r\n", 1, true) and "\r\n" or "\n"
	-- the library: after the ngspice library the project manager offers
	local lib = '{name = "ngspice", path = "plugins/ngspice/library"},'
	local libLine = text:match("([^\r\n]*" .. lib:gsub("%p", "%%%0") .. "[^\r\n]*)")
	assert(libLine, "config.lua: the ngspice library entry was not found")
	local indent = libLine:match("^%s*")
	text = replaceOnce(text, libLine, libLine .. nl .. indent
		.. '{name = "switchcap", path = "switchcap/rigeda/library"},\t-- switched capacitor parts (switchcap plugin)',
		"the ngspice library entry")
	-- the plugin: after waves
	local waves = text:match("([^\r\n]*{name = \"waves\", path = \"plugins/waves\"[^\r\n]*)")
	assert(waves, "config.lua: the waves entry was not found")
	indent = waves:match("^%s*")
	text = replaceOnce(text, waves, waves .. nl .. indent
		.. "-- switched capacitor circuits: AC and transient from the charges, phase by phase (no SPICE run)" .. nl
		.. indent .. '{name = "switchcap", path = "switchcap/rigeda/plugin", settings = {}},', "the waves entry")
	if opts.ngspice then
		text = replaceOnce(text, '{name = "ngspice", path = "plugins/ngspice", settings = {}}',
			'{name = "ngspice", path = "plugins/ngspice", settings = {ngspice = "' .. opts.ngspice .. '"}}',
			"the ngspice entry")
	end
	return text
end

local inPath, outPath, ngspice = ...
if inPath then
	local f = assert(io.open(inPath, "rb"))
	local text = f:read("a")
	f:close()
	f = assert(io.open(assert(outPath, "usage: lua shipconfig.lua <config.lua> <output> [<ngspice>]"), "wb"))
	f:write(ship(text, {ngspice = ngspice}))
	f:close()
	return
end
return ship
