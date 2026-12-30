-- Connections plugin: an annotator (rigeda.annotators, doc/Plan.md 23) that shows in a pin's first annotation slot
-- how many pins of other parts its net reaches, and in a net's (or a port's) first slot how many pins of parts it
-- has. It shows that the slots take any information, not only simulation results. Tools > Connections > Annotate
-- connection counts turns it on (the slots are cleared and it fills them) or off; the counts follow the wiring.
--
-- Plugin functions (rigeda.plugins.get("connections")), usable without a window:
--   annotate(on)          this annotator on or off
--   annotating()          whether it is the active annotator
--   count(port)           how many pins of other parts the net of a port (Instance:port) reaches
--   netPins(net)          how many pins of parts a net (Schematic:nets) has (nets of the same name as one)
local pluginName = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Connections: a pin's annotation slot shows how many pins of other parts its net reaches",
	requires = {},
}

local NAME = "connections"
local R
local counts		-- {sch =, byPort = {[port id] = count}, byName = {[net name] = pins}} of the open schematic, made
					-- again after a change

-- The count of every port of a schematic: the ports of other instances on its net (nets of the same name are one:
-- the ground symbols each make a net the library names 0)
local function countsOf(sch)
	if counts and counts.sch == sch then return counts.byPort end
	local groups,order = {},{}
	for _,net in ipairs(sch:nets()) do
		local nm = net.name and net:name()
		local key = (nm and nm ~= "") and ("name:"..nm) or net
		if not groups[key] then
			groups[key] = {}
			order[#order + 1] = key
		end
		for _,p in ipairs(net.ports) do table.insert(groups[key],p) end
	end
	local byPort,byName = {},{}
	for _,key in ipairs(order) do
		local ports = groups[key]
		if type(key) == "string" then byName[key:sub(6)] = #ports end
		for _,p in ipairs(ports) do
			local n = 0
			for _,q in ipairs(ports) do
				if q.instance ~= p.instance then n = n + 1 end
			end
			byPort[p.id] = n
		end
	end
	counts = {sch = sch,byPort = byPort,byName = byName}
	return byPort,byName
end

function P.count(port)
	local sch = port and port.instance and port.instance.schematic
	if not sch then return nil end
	return countsOf(sch)[port.id] or 0
end

function P.netPins(net)
	local sch = net and net.schematic
	if not sch then return nil end
	local _,byName = countsOf(sch)
	return byName[net:name()] or #net.ports
end

-- The annotator: the first slot of a pin of a part (in the open schematic, not inside a placed schematic), of a net
-- or of a port of the schematic
local function text(target,slot)
	if slot.n ~= 1 or not target then return nil end
	local sch = target.sch
	if not sch or sch.kind == "drawing" then return nil end
	if target.kind == "pin" and target.inst and not target.inner then
		local port = target.inst:port(target.pin)
		return port and tostring(P.count(port)) or nil
	elseif (target.kind == "net" or target.kind == "port") and target.net then
		return tostring(P.netPins(target.net))
	end
	return nil
end

function P.annotating()
	return R.annotators.active() == NAME
end

function P.annotate(on)
	if on then return R.annotators.activate(NAME) end
	R.annotators.deactivate(NAME)
	return true
end

function P.unload()
	if R and R.annotators then R.annotators.unregister(NAME) end
	counts = nil
end

function P.init(rigeda)
	R = rigeda
	R.annotators.register(NAME,{label = "Connection counts",text = text})
	-- the wiring changed, another schematic: the counts again (and shown, when this annotator is on)
	for _,ev in ipairs{"schematicChanged","schematicOpened","schematicClosed","placed","deleted"} do
		R.events.subscribe(ev,function()
			counts = nil
			if P.annotating() then R.annotators.refresh() end
		end,pluginName)
	end
	R.gui.addMenu(nil,"&Annotate connection counts",function()
		local on = not P.annotating()
		P.annotate(on)
		R.gui.message(on and "A pin's first annotation slot shows how many pins of other parts its net reaches" or
			"Connection counts are off")
	end,{checked = function() return P.annotating() end})
end

return P
