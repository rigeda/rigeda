-- Values of devices and pins in ngspice's results, by instance path (back annotation, doc/Plan.md 22). Made by
-- init.lua; adds to the results:
--   results:deviceName(path)          ngspice's name of the instance's device: m1, m.x1.m3 (inside the block X1);
--                                     nil when the results are not of the path's top schematic
--   results:node(path, pin)           the node at a pin (number or name): out, x1.mid, 0
--   results:annotation(path, key, at) a value and its unit ("V", "A", "S" ... or ""), or nil. key: a device value
--                                     (gm, vth, vdsat, id ... as the device's model names them, or an alias), v.<pin>
--                                     (the pin's voltage) or i.<pin> (the current into the device at the pin). at:
--                                     {kind = "op"} | {kind = "tran" | "dc" | "ac", x = <time, sweep value,
--                                     frequency>} (default: the operating point); complex values give their magnitude
--   results:vectors(path, key)        the vectors to .save for the key (the netlist of the results' run)
--   results:deviceValues(path)        the device values in the results (saved), sorted
-- The path is {top = <schematic file>, ids = {<instance ids from the top>}} (Schematic:instancePath); the names come
-- from the netlister (its third result). Pin currents follow the device's terminals (the order of the pins in its
-- netlist template): two terminal devices (R, C, L, D, V and I sources) their current; a MOS
-- (the drain id, the source -id, the gate ig, the bulk ib); a BJT ic, ib, ie.

return function(env)
local D = {}

-- Other names of device values: models name some differently
D.ALIASES = {
	m = {vt = {"vth","von"},vth = {"vth","von"},von = {"von","vth"},ids = {"id"},vdsat = {"vdsat"}},
}

-- The values a device of a kind usually has, to choose from (the Annotate command): by the first letter of its name
D.COMMON = {
	m = {"id","gm","gds","gmbs","vth","vdsat","vgs","vds","vbs","cgg","cgs","cgd"},
	q = {"ic","ib","gm","gpi","gmu","go","vbe","vce"},
	d = {"id","gd","cd"},
	r = {"i","p"},
	c = {"i","p"},
	l = {"i","p"},
	v = {"i","p"},
	i = {"v","p"},
}

local function pathKey(path) return table.concat(path.ids or {},".") end

-- The netlister's record of each instance on the path, from the top: {rec, rec, ...}, or nil
local function walk(res,path)
	local names = res.names
	if not names or not path or path.top ~= names.top then return nil end
	local file,recs = names.top,{}
	for i,id in ipairs(path.ids or {}) do
		local rec = names[file] and names[file][id]
		if not rec then return nil end
		recs[i] = rec
		if i < #path.ids then
			if not rec.sub then return nil end
			file = rec.sub
		end
	end
	return #recs > 0 and recs or nil
end

function D.deviceName(res,path)
	local recs = walk(res,path)
	if not recs then return nil end
	local last = recs[#recs]
	if last.sub then return nil end		-- a block is no device
	local name = last.name:lower()
	if #recs == 1 then return name end
	local calls = {}
	for i = 1,#recs - 1 do calls[i] = recs[i].name:lower() end
	return name:sub(1,1).."."..table.concat(calls,".").."."..name
end

-- The pin number (a string, as Instance:pins gives it) of a pin given by number or name
local function pinNumber(rec,pin)
	local s = tostring(pin)
	if rec.nets and rec.nets[s] then return s end
	return rec.pins and rec.pins[s]
end

function D.node(res,path,pin)
	local recs = walk(res,path)
	if not recs then return nil end
	local last = recs[#recs]
	local net
	if last.sub then
		-- a block: its pins are its subcircuit's ports, its nets those of the call in their order
		local s = tostring(pin)
		for k,pname in ipairs(last.ports or {}) do
			if pname == s or pname:lower() == s:lower() then net = last.nets[k] break end
		end
	else
		local n = pinNumber(last,pin)
		net = n and last.nets and last.nets[n]
	end
	if not net or net:find(" ") then return nil end		-- (a bus pin: several nets)
	-- going up: a net that is a pin of its subcircuit is the caller's net there
	local level = #recs - 1
	while level >= 1 do
		local call = recs[level]
		local pos
		for k,pname in ipairs(call.ports or {}) do
			if pname == net then pos = k break end
		end
		if not pos then break end
		net = call.nets[pos]
		level = level - 1
	end
	if net == "0" then return "0" end
	if level == 0 then return net:lower() end
	local calls = {}
	for i = 1,level do calls[i] = recs[i].name:lower() end
	return table.concat(calls,".").."."..net:lower()
end

-- The terminal (1, 2 ...) of a pin: its place in the device's line
local function terminal(rec,n)
	for k,t in ipairs(rec.terms or {}) do
		if t == n then return k end
	end
end

-- The alternatives for a key: each a list of {vec =, sign =} summed (one item mostly); the first found is used
local function alternatives(res,path,key)
	local dev = D.deviceName(res,path)
	local kind,pin = key:match("^([vi])%.(.+)$")
	if kind == "v" then
		local node = D.node(res,path,pin)
		if not node then return {} end
		if node == "0" then return {{zero = true}} end
		return {{{vec = "v("..node..")",sign = 1}}}
	end
	if not dev then return {} end
	local letter = dev:sub(1,1)
	if kind == "i" then
		local recs = walk(res,path)
		local rec = recs[#recs]
		local t = terminal(rec,pinNumber(rec,pin))
		if not t then return {} end
		local function at(p,sign) return {{vec = "@"..dev.."["..p.."]",sign = sign}} end
		if letter == "r" or letter == "c" or letter == "l" or letter == "v" or letter == "i" or letter == "b" or
			letter == "d" then
			local p = letter == "d" and "id" or letter == "i" and "c" or "i"
			local sign = t == 1 and 1 or -1
			local out = {at(p,sign)}
			if letter == "v" and #path.ids == 1 then out[#out + 1] = {{vec = "i("..dev..")",sign = sign}} end
			return out
		elseif letter == "m" then
			-- drain id, source -id (gate and bulk leakage left out; BSIM4 has no is, ig, ib), gate ig, bulk ib
			if t == 1 then return {at("id",1)} end
			if t == 3 then return {at("id",-1),at("is",1)} end
			local own = ({nil,"ig",nil,"ib"})[t]
			return own and {at(own,1)} or {}
		elseif letter == "q" then
			local own = ({"ic","ib","ie"})[t]
			return own and {at(own,1)} or {}
		end
		return {}
	end
	local out = {}
	local names = (D.ALIASES[letter] and D.ALIASES[letter][key:lower()]) or {key:lower()}
	for _,p in ipairs(names) do out[#out + 1] = {{vec = "@"..dev.."["..p.."]",sign = 1}} end
	return out
end

local UNITS = {voltage = "V",current = "A",admittance = "S",capacitance = "F",impedance = "Ohm",time = "s"}

-- The variable of a plot by a vector name (as saved: @m1[gm], v(@m1[vth]), i(@m1[id])): index and unit
local function findVar(pl,vec)
	vec = vec:lower()
	local tries = vec:sub(1,1) == "@" and {vec,"v("..vec..")","i("..vec..")"} or {vec}
	for _,t in ipairs(tries) do
		for i,v in ipairs(pl.vars) do
			if v.name:lower() == t then return i,UNITS[v.type] or "" end
		end
	end
end

local function real(v) return type(v) == "table" and v[1] or v end
local function mag(v)
	if type(v) == "table" then return math.sqrt(v[1]*v[1] + v[2]*v[2]) end
	return v
end

-- The value of variable i of a plot at x (linear between points)
local function valueAt(pl,i,x)
	local ys = pl.values[i]
	if not ys or #ys == 0 then return nil end
	if not x or #ys == 1 then return mag(ys[1]) end
	local xs = pl.values[1]
	local n = #xs
	local first,lastx = real(xs[1]),real(xs[n])
	local up = lastx >= first
	if (up and (x < first or x > lastx)) or (not up and (x > first or x < lastx)) then return nil end
	local lo,hi = 1,n
	while hi - lo > 1 do
		local mid = (lo + hi)//2
		local xm = real(xs[mid])
		if (xm <= x) == up then lo = mid else hi = mid end
	end
	local x1,x2 = real(xs[lo]),real(xs[hi])
	local y1,y2 = mag(ys[lo]),mag(ys[hi])
	if x2 == x1 then return y1 end
	return y1 + (x - x1)/(x2 - x1)*(y2 - y1)
end

function D.annotation(res,path,key,at)
	at = at or {kind = "op"}
	local pl = res:plot(at.kind)
	if not pl then return nil end
	for _,alt in ipairs(alternatives(res,path,key)) do
		if alt.zero then return 0,"V" end
		local sum,unit,ok = 0,nil,true
		for _,part in ipairs(alt) do
			local i,u = findVar(pl,part.vec)
			if not i then ok = false break end
			local v = valueAt(pl,i,at.kind ~= "op" and at.x or nil)
			if v == nil then ok = false break end
			sum = sum + part.sign*v
			unit = unit or u
		end
		if ok and #alt > 0 then return sum,unit end
	end
	return nil
end

-- (the first alternative only: asking for a value the model lacks makes ngspice warn)
function D.vectors(res,path,key)
	local out = {}
	local alt = alternatives(res,path,key)[1] or {}
	for _,part in ipairs(alt) do
		if part.vec then out[#out + 1] = part.vec end
	end
	return out
end

function D.deviceValues(res,path)
	local dev = D.deviceName(res,path)
	if not dev then return {} end
	local seen,out = {},{}
	local pat = "^@"..dev:gsub("%p","%%%0").."%[(.-)%]$"
	for _,pl in ipairs(res.plots or {}) do
		for _,v in ipairs(pl.vars) do
			local n = v.name:lower():gsub("^[vi]%((.*)%)$","%1")
			local p = n:match(pat)
			if p and not seen[p] then
				seen[p] = true
				out[#out + 1] = p
			end
		end
	end
	table.sort(out)
	return out
end

D.pathKey = pathKey

-- Give the results these functions
function D.attach(Results)
	Results.deviceName = D.deviceName
	Results.node = D.node
	Results.annotation = D.annotation
	Results.vectors = D.vectors
	Results.deviceValues = D.deviceValues
end

return D
end
