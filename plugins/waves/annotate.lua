-- Back annotation (doc/Plan.md 23), part of the waves plugin: the waves annotator fills the annotation slots
-- (rigeda.annotators) with simulation results. What a slot shows is the annotator's setting, by what it is attached
-- to: a part, by the kind of device (the SPICE netlist's device letter: M: vth, gm, vdsat; Q: ic, gm; D: id; R, C, L,
-- V: the current); a pin, its voltage (the first slot) and the current into it (the second); a net or a port of the
-- schematic, its voltage (the first slot: at a pin of a part on it); the schematic itself, the annotation point (the
-- first slot: op, tran 1m). The values come from the results (results:annotation, the ngspice plugin's devices.lua)
-- at the annotation point; a value that is missing (not simulated, not saved, a net inside a block placed as its
-- schematic) leaves its slot empty, and values beyond the slots there are dropped.
--
-- The annotation point: the operating point, or an x (time, sweep value, frequency) of an analysis; by default (auto)
-- the operating point when the results have one, else the end of the last analysis. It can follow cursor 1 of the
-- waveform viewer. Reset empties the slots until the next simulation. The point and the following are one for the
-- session (going up and down the hierarchy keeps them); nothing is saved in the schematics.
-- With the setting saveAnnotated the simulation saves what the slots would show, the open schematic's and those
-- inside its blocks for every copy (simulationPrepare).
--
-- Made by init.lua with env = {R =, results = function() <the last results> end, settings = function() end};
-- returns the module (functions below).

return function(env)
local R = env.R
local A = {}

A.NAME = "waves"		-- its name among the annotators

-- What a slot shows: the device values of a kind (by the device letter), and a pin's slots
A.KINDS = {m = {"vth","gm","vdsat"},q = {"ic","gm"},d = {"id"},r = {"i"},c = {"i"},l = {"i"},v = {"i"},
	j = {"id","gm"},b = {"i"},e = {"i"},f = {"i"},g = {"i"},h = {"i"}}
A.PINS = {"v","i"}

local function kinds()
	local s = env.settings() or {}
	return type(s.annotateKinds) == "table" and s.annotateKinds or A.KINDS
end
local function pinKeys()
	local s = env.settings() or {}
	return type(s.annotatePins) == "table" and s.annotatePins or A.PINS
end

local SUFFIX = {f = 1e-15,p = 1e-12,n = 1e-9,u = 1e-6,m = 1e-3,k = 1e3,meg = 1e6,g = 1e9,t = 1e12}

-- A number as SPICE writes it: 1m, 2.5u, 3meg, 1e-3
function A.number(s)
	s = tostring(s):lower():gsub("%s","")
	local n = tonumber(s)
	if n then return n end
	local num,suf = s:match("^([%d%.eE%+%-]+)(%a+)$")
	n = num and tonumber(num)
	if not n then return nil end
	for k,f in pairs(SUFFIX) do
		if suf:sub(1,#k) == k and (k ~= "m" or suf:sub(1,3) ~= "meg") then return n*f end
	end
	return nil
end

-- The session's annotation: point = nil (auto) | false (reset) | {kind =, x =}; follow = cursor 1
local state = {}

function A.state() return state end

local function liveResults()
	local res = env.results()
	if res and type(res.annotation) == "function" and res.top then return res end
end

-- Whether the waves annotator is the active one (filling the slots)
function A.active() return R.annotators.active() == A.NAME end

-- The point in use: the chosen one, or auto from the results. nil when reset or nothing to annotate at
function A.point(res)
	if state.point == false then return nil end
	if type(state.point) == "table" then return state.point end
	res = res or liveResults()
	if not res then return nil end
	if res:plot("op") then return {kind = "op"} end
	local pl = res.plots and res.plots[#res.plots]
	if not pl or not pl.values or not pl.values[1] then return nil end
	local xs = pl.values[1]
	local x = xs[#xs]
	return {kind = pl.kind,x = type(x) == "table" and x[1] or x}
end

-- A short text of the point: "the operating point", "tran at 1m"
function A.describe(pt)
	if not pt then return "none" end
	if pt.kind == "op" then return "the operating point" end
	return tostring(pt.kind).." at "..R.formats.eng(pt.x)
end

-- The key of a part's slot n for a device name (by its letter), or nil
local function deviceKey(dev,n)
	if not dev then return nil end
	local list = kinds()[dev:sub(1,1):lower()]
	return list and list[n]
end

-- A pin of a part on a net (a Net of Schematic:nets), to read its voltage at: the part's path and the pin's name
local function pinOn(net,pathOf)
	for _,p in ipairs(net and net.ports or {}) do
		if p.instance and p.name then return pathOf(p.instance),p.name end
	end
end

-- The results path and key of a slot (and a label for the text), or nil. target: Schematic:slotTarget's; pathOf(inst):
-- the path of a part of target.sch (default its instancePath); deviceName(path): the netlist's name of a device
local function slotKey(target,slot,deviceName,pathOf)
	pathOf = pathOf or function(i) return target.sch:instancePath(i) end
	local kind = target.kind
	if kind == "pin" then
		local k = pinKeys()[slot.n]
		return target.path,k and (k.."."..target.pin),nil
	elseif kind == "net" or kind == "port" then
		if slot.n ~= 1 or not target.net then return nil end		-- (a net in a placed schematic: no Net)
		local path,pin = pinOn(target.net,pathOf)
		if not path then return nil end
		return path,"v."..pin,nil
	elseif kind == "instance" then
		local key = deviceKey(deviceName(target.path),slot.n)
		if not key then return nil end
		if key == "i" then return target.path,"i.1","I" end		-- a two terminal device's current: into its first pin
		return target.path,key,key
	end
end

-- A short text of the point: op, tran 1m
local function short(pt)
	if pt.kind == "op" then return "op" end
	return tostring(pt.kind).." "..R.formats.eng(pt.x)
end

-- The text of a slot (the annotator's function: target as Schematic:slotTarget gives it), or nil
function A.text(target,slot)
	local res = liveResults()
	local sch = target and target.sch
	if not res or not sch or sch.kind == "drawing" then return nil end
	local pt = A.point(res)
	if not pt then return nil end
	if target.kind == "schematic" then
		if slot.n ~= 1 or target.path.top ~= res.top then return nil end
		return short(pt)
	end
	local path,key,label = slotKey(target,slot,function(p) return res:deviceName(p) end)
	if not key or not path or path.top ~= res.top then return nil end
	local v,u = res:annotation(path,key,pt)
	if v == nil then return nil end
	local t = R.formats.eng(v)..(u or "")
	return label and (label.."="..t) or t
end

-- The slots of the open schematic shown again (after new results, another point), when this annotator is the one
local function refresh()
	if A.active() then R.annotators.refresh() end
end

-- How many slots a schematic has: its parts' and its own
function A.slotCount(sch)
	if not sch or sch.kind == "drawing" then return 0 end
	local n = #sch:slots()
	for _,inst in ipairs(sch:instances()) do n = n + #inst:slots() end
	return n
end

-- Say when there is nothing to show: no slots in the open schematic or its parts. Returns true then
function A.hintNoSlots(what)
	local sch = R.schematic()
	if sch and sch.kind ~= "drawing" and A.slotCount(sch) == 0 then
		local msg = what.." "..sch.component.name.." and its parts have no annotation slots: add them to the symbols "..
			"or to the schematic (Draw > Annotation slot)"
		R.gui.message(msg)
		R.report("info",msg)
		return true
	end
end

-- Annotate (on) or not: the waves annotator fills the slots, or they empty
function A.annotate(on)
	if on then
		local ok,msg = R.annotators.activate(A.NAME)
		if not ok then return nil,msg end
	else
		R.annotators.deactivate(A.NAME)
	end
	return true
end

-- Annotate at this point ({kind = "op"} or {kind =, x =}; nil: auto)
function A.setPoint(pt)
	state.point = pt
	refresh()
	return true
end

-- Empty the slots until the next simulation (or another point)
function A.reset()
	state.point = false
	state.follow = nil
	refresh()
	return true
end

-- Follow cursor 1 of the waveform viewer (on: true) or not
function A.follow(on)
	state.follow = on and true or nil
	return true
end

-- The viewer's cursor 1 moved to x on a plot of this kind (tran, dc ...)
function A.cursorMoved(n,x,kind)
	if n ~= 1 or not x or not state.follow then return end
	state.point = {kind = kind or "tran",x = x}
	refresh()
end

-- After a simulation (or results opened): a reset annotation shows again
function A.simulationDone()
	if state.point == false then state.point = nil end
	refresh()
end

-- Before a simulation: ask to save what the slots would show (setting saveAnnotated), the open schematic's and those
-- inside its blocks, for every copy of a block (its instance path). A block's schematic is read once for each copy
-- (readSchematic keeps one schematic at a time: each is done before the next is read)
A.MAXDEPTH = 20
function A.prepare(sch,request)
	if not env.settings().saveAnnotated or not sch or sch.kind == "drawing" then return end
	local top = sch.path and sch.path.top or (sch.representation and sch.representation.file)
	local queue = {{sch = sch,ids = {}}}
	local first = true
	while #queue > 0 do
		local item = table.remove(queue,1)
		local s = item.sch
		if not first then s = R.readSchematic(item.rep) end
		if s then
			local function path(inst)
				if first then return sch:instancePath(inst) end
				local ids = {}
				for i,id in ipairs(item.ids) do ids[i] = id end
				ids[#ids + 1] = inst.id
				return {top = top,ids = ids}
			end
			local function deviceName(p) return request.deviceName and request:deviceName(p) end
			-- the path of a target: its part's in this copy (inside a placed schematic: one more id)
			local function retarget(t)
				if t.inst and not first then
					local p = path(t.inst)
					if t.inner then
						p = {top = p.top,ids = {table.unpack(p.ids)}}
						p.ids[#p.ids + 1] = t.inner
					end
					t.path = p
				end
				return t
			end
			local nets
			local function want(t,slot)
				if not t or t.kind == "schematic" then return end
				local p,key = slotKey(retarget(t),slot,deviceName,path)
				if p and key then request:save(p,key) end
			end
			for _,inst in ipairs(s:instances()) do
				for _,e in ipairs(inst:slots()) do
					want(inst:slotTarget(e),e)
				end
			end
			for _,e in ipairs(s:slots()) do
				nets = nets or s:nets()
				want(s:slotTarget(e,nets),e)
			end
			if #item.ids < A.MAXDEPTH then
				for _,inst in ipairs(s:instances()) do
					local r = type(inst.descend) == "function" and inst:descend()
					if r then queue[#queue + 1] = {rep = r,ids = path(inst).ids} end
				end
			end
		end
		first = false
	end
end

-- Annotate at an x the user types (kind and x: "tran 1m", "dc 0.9", "op")
function A.askPoint()
	local okG,G = pcall(require,"rigeda.wxgui")
	local cur = A.point()
	local text = wx.wxGetTextFromUser("Annotate at: op (the operating point), or an analysis and an x, e.g. tran 1m, "..
		"dc 0.9 (empty: auto)","Back annotation",cur and (cur.kind == "op" and "op" or (cur.kind.." "..
		R.formats.eng(cur.x))) or "",okG and G.frame or wx.NULL)
	if text == nil then return end
	text = text:gsub("^%s+",""):gsub("%s+$","")
	if text == "" then
		A.setPoint(nil)
	elseif text:lower() == "op" then
		A.setPoint({kind = "op"})
	else
		local kind,xs = text:match("^(%a+)%s+(%S+)$")
		local x = xs and A.number(xs)
		if not x then
			R.report("warning","Not a point: "..text.." (write op, or an analysis and an x: tran 1m)")
			return
		end
		A.setPoint({kind = kind:lower(),x = x})
	end
	R.gui.message("Annotating at "..A.describe(A.point())..(A.active() and "" or " (turn Annotate on to see it)"))
end

return A
end
