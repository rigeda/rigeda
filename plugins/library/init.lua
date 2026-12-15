-- Library plugin: the rigeda library format (doc/Plan.md 5.2).
--
-- component.lua, besides the representations the core reads:
--   description = "Resistor",
--   prefix = "R",                         reference prefix: R1, R2, ...
--   pins = {{number = "1", name = "A", type = "passive", port = "P1"}, ...}   port: the port name in the drawings
--   properties = {{name = "VALUE", default = "1k", visible = true, format = "$(VALUE)", description = "..."}, ...}
--   netName = "0",                         (optional) the net of the component's pins gets this name (ground, supplies)
-- library.lua: name, description, version, pinTypes = {"passive", "input", ...}
-- menu.lua in a library folder or a component folder (optional): returns function(inst, items, rigeda) that changes the
-- right click menu items of the library's (or the component's) instances: the library's runs first, then the
-- component's.
--
-- API added to the core classes:
--   Component:description(), prefix(), pins(), propertyDefs(), propertyDef(name), netName()
--   Library:pinTypes()
--   Instance:prefix(), pins() -> {{number=, name=, type=, portName=, port=<Port>}}, pin(number or name),
--            propertyDefs(), refnum()
--   Port:pin(), Port:type()
--   Schematic:annotate(opts)     references for the instances without one (or with "R?", or a repeated one);
--                                opts.all renumbers all. One undo step. Returns the number of references set
--   Net names: a net with a pin of a component with netName gets that name when no label names it
-- Placing a component sets its properties to their defaults and gives it a reference (settings.autoAnnotate, on by
-- default); a pasted instance keeps its reference unless another instance has it.
--
-- Settings: autoAnnotate (true).
-- Plugin functions (rigeda.plugins.get("library")): annotate(sch, opts)
-- The project manager plugin shows the libraries and places from them; this plugin gives the library format.
local name,folder = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "rigeda library format: pins, pin types, property definitions, annotation, menus",
	requires = {},
}

local DEFAULT_PIN_TYPES = {"passive","input","output","bidirectional","power","unspecified"}

local R,settings

------------------------------------------------------------------------------------------------------------------------
-- API extensions

local function extend()
	local Component,Library,Instance,Port,Schematic = R.Component,R.Library,R.Instance,R.Port,R.Schematic

	function Component:description()
		return self.manifest.description or ""
	end

	function Component:prefix()
		return self.manifest.prefix or "U"
	end

	function Component:netName()
		return self.manifest.netName
	end

	-- The pins: from the manifest, or one per port of the default representation (numbered in port order)
	function Component:pins()
		local out = {}
		if type(self.manifest.pins) == "table" then
			for _,p in ipairs(self.manifest.pins) do
				out[#out + 1] = {number = tostring(p.number),name = p.name or tostring(p.number),type = p.type,
					port = p.port or p.name}
			end
			return out
		end
		local rep = self:defaultRepresentation()
		for k,p in ipairs(rep and rep:ports() or {}) do
			out[#out + 1] = {number = tostring(k),name = p.name,port = p.name}
		end
		return out
	end

	function Component:propertyDefs()
		return type(self.manifest.properties) == "table" and self.manifest.properties or {}
	end

	function Component:propertyDef(pname)
		for _,d in ipairs(self:propertyDefs()) do
			if d.name == pname then
				return d
			end
		end
	end

	function Library:pinTypes()
		local t = self:info().pinTypes
		return type(t) == "table" and t or DEFAULT_PIN_TYPES
	end

	function Instance:prefix()
		local c = self:component()
		return c and c:prefix() or "U"
	end

	function Instance:propertyDefs()
		local c = self:component()
		return c and c:propertyDefs() or {}
	end

	-- The pins with the instance's ports
	function Instance:pins()
		local c = self:component()
		local out = {}
		for _,p in ipairs(c and c:pins() or {}) do
			out[#out + 1] = {number = p.number,name = p.name,type = p.type,portName = p.port,port = self:port(p.port)}
		end
		return out
	end

	function Instance:pin(key)
		key = tostring(key)
		for _,p in ipairs(self:pins()) do
			if p.number == key then
				return p
			end
		end
		for _,p in ipairs(self:pins()) do
			if p.name == key then
				return p
			end
		end
	end

	-- The number of the reference (R12 -> 12), or nil
	function Instance:refnum()
		local n = self.ref and self.ref:match("(%d+)$")
		return n and tonumber(n)
	end

	function Port:pin()
		for _,p in ipairs(self.instance:pins()) do
			if p.portName == self.name then
				return p
			end
		end
	end

	function Port:type()
		local p = self:pin()
		return p and p.type
	end

	function Schematic:annotate(opts)
		return P.annotate(self,opts)
	end

	-- Net names from components with netName (ground)
	R.events.subscribe("netsComputed",function(sch,nets)
		for _,n in ipairs(nets) do
			if not n.properties.name then
				for _,p in ipairs(n.ports) do
					local c = p.instance:component()
					local nn = c and c:netName()
					if nn then
						n.properties.name = nn
						break
					end
				end
			end
		end
	end,name)
end

------------------------------------------------------------------------------------------------------------------------
-- Annotation

local function escape(s)
	return (s:gsub("%p","%%%0"))
end

-- A point of the instance for sorting: its first port, else its first shape point
local function where(inst)
	local p = inst:ports()[1]
	if p then
		local x,y = p:position()
		if x then return x,y end
	end
	local o = inst:shapes()[1]
	if o then
		return o.x[1],o.y[1]
	end
	return 0,0
end

-- Give references. opts.all: renumber every instance; opts.only: an array of instances to look at (the others keep
-- theirs). Returns the number of references set
function P.annotate(sch,opts)
	opts = opts or {}
	local insts = sch:instances()
	-- Top to bottom (y up), then left to right
	local pos = {}
	for _,inst in ipairs(insts) do
		pos[inst] = {where(inst)}
	end
	table.sort(insts,function(a,b)
		local pa,pb = pos[a],pos[b]
		if pa[2] ~= pb[2] then
			return pa[2] > pb[2]
		end
		if pa[1] ~= pb[1] then
			return pa[1] < pb[1]
		end
		return a.id < b.id
	end)
	local only
	if opts.only then
		only = {}
		for _,i in ipairs(opts.only) do
			only[i] = true
		end
	end
	local used = {}	-- prefix -> {[number] = true}
	local todo = {}
	local seen = {}
	local function number(inst)
		local prefix = inst:prefix()
		used[prefix] = used[prefix] or {}
		return prefix,inst.ref and tonumber(inst.ref:match("^"..escape(prefix).."(%d+)$"))
	end
	local function claim(inst)
		local prefix,n = number(inst)
		if n then
			used[prefix][n] = true
		end
		if inst.ref then
			seen[inst.ref] = true
		end
	end
	-- The instances not looked at keep their references, then the others in order: the first of a reference keeps it
	if only then
		for _,inst in ipairs(insts) do
			if not only[inst] then
				claim(inst)
			end
		end
	end
	for _,inst in ipairs(insts) do
		if not only or only[inst] then
			local _,n = number(inst)
			if n and not opts.all and not seen[inst.ref] then
				claim(inst)
			else
				todo[#todo + 1] = inst
			end
		end
	end
	local count = 0
	sch.undo:group(function()
		for _,inst in ipairs(todo) do
			local prefix = inst:prefix()
			local n = 1
			while used[prefix][n] do
				n = n + 1
			end
			used[prefix][n] = true
			local ref = prefix..n
			if inst.ref ~= ref then
				inst:setRef(ref)
				count = count + 1
			end
		end
	end)
	return count
end

------------------------------------------------------------------------------------------------------------------------
-- Placing

local function onPlaced(sch,inst,info)
	local c = inst:component()
	if not c then return end
	if not (info and info.pasted) then
		for _,d in ipairs(c:propertyDefs()) do
			if d.default ~= nil and d.default ~= "" and inst.properties[d.name] == nil then
				inst:setProperty(d.name,d.default)
			end
		end
	end
	if settings.autoAnnotate ~= false then
		P.annotate(sch,{only = {inst}})
	end
end

------------------------------------------------------------------------------------------------------------------------
-- Right click menus from menu.lua files

local function menuFunction(file)
	if not R.files.isFile(file) then return end
	local chunk,msg = loadfile(file,"t",setmetatable({},{__index = _G}))
	if not chunk then
		R.report("error",msg)
		return
	end
	local ok,f = pcall(chunk)
	if not ok then
		R.report("error",file..": "..tostring(f))
		return
	end
	return type(f) == "function" and f or nil
end

local function onContextMenu(inst,items)
	local c = inst:component()
	if not c then return end
	local files = {}
	local lib = R.project() and R.project():library(inst.lib)
	if lib then
		files[#files + 1] = R.files.join(lib.folder,"menu.lua")
	end
	files[#files + 1] = R.files.join(c.folder,"menu.lua")
	for _,file in ipairs(files) do
		local f = menuFunction(file)
		if f then
			local ok,msg = pcall(f,inst,items,R)
			if not ok then
				R.report("error",file..": "..tostring(msg))
			end
		end
	end
end

------------------------------------------------------------------------------------------------------------------------

function P.init(rigeda,s)
	R = rigeda
	settings = s or {}
	extend()
	R.events.subscribe("placed",onPlaced,name)
	R.events.subscribe("contextMenu",onContextMenu,name)
	R.gui.addMenu("&Tools","&Annotate",function()
		local sch = R.schematic()
		if sch then
			R.report("info",P.annotate(sch).." references set")
		end
	end)
	R.gui.addMenu("&Tools","Annotate &all again",function()
		local sch = R.schematic()
		if sch then
			R.report("info",P.annotate(sch,{all = true}).." references set")
		end
	end)
end

return P
