-- Connections plugin: an annotator (rigeda.annotators, doc/Plan.md 23) that shows in a pin's first annotation slot
-- how many pins of other parts its net reaches. It shows that the slots take any information, not only simulation
-- results. Tools > Connections > Annotate connection counts turns it on (the slots are cleared and it fills them) or
-- off; the counts follow the wiring.
--
-- Plugin functions (rigeda.plugins.get("connections")), usable without a window:
--   annotate(on)          this annotator on or off
--   annotating()          whether it is the active annotator
--   count(port)           how many pins of other parts the net of a port (Instance:port) reaches
local pluginName = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Connections: a pin's annotation slot shows how many pins of other parts its net reaches",
	requires = {},
}

local NAME = "connections"
local R
local counts		-- {sch =, byPort = {[port id] = count}} of the open schematic, made again after a change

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
	local byPort = {}
	for _,key in ipairs(order) do
		local ports = groups[key]
		for _,p in ipairs(ports) do
			local n = 0
			for _,q in ipairs(ports) do
				if q.instance ~= p.instance then n = n + 1 end
			end
			byPort[p.id] = n
		end
	end
	counts = {sch = sch,byPort = byPort}
	return byPort
end

function P.count(port)
	local sch = port and port.instance and port.instance.schematic
	if not sch then return nil end
	return countsOf(sch)[port.id] or 0
end

-- The annotator: a pin's first slot
local function text(inst,slot)
	if not slot.pin or slot.n ~= 1 then return nil end
	local sch = inst.schematic
	if not sch or sch.kind == "drawing" then return nil end
	local port = inst:port(slot.pin)
	if not port then return nil end
	return tostring(P.count(port))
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
