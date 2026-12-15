-- Schematics, instances, ports and nets.
--
-- A schematic file (*.sch) is a data file:
--   {format = "rigeda-schematic", version = 1,
--    drawing = <lua-gl save string of the whole canvas>,
--    instances = {{id=, lib=, comp=, rep=, embedded=, ref=, properties=, data=, objs=, conns=, ports={{name=,id=}}}},
--    data = {[plugin] = ...}, nextId = <number>}
-- objs, conns and the port ids are the lua-gl IDs of the instance's items in the drawing.
--
-- Property texts: a TEXT object of a representation's drawing with data.format is the display of properties. Its text
-- is data.format with every $(NAME) replaced by the instance's property NAME ($(ref) is the reference). The core keeps
-- the text up to date when a property changes.

local setmetatable = setmetatable
local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local table = table
local require = require

local files = require("rigeda.files")
local data = require("rigeda.data")
local tu = require("tableUtils")

local M = {}
package.loaded[...] = M
_ENV = M

local R = require("rigeda")
local Schematic,Instance,Port,Net = R.Schematic,R.Instance,R.Port,R.Net

FORMAT = "rigeda-schematic"
VERSION = 1

function emptyFile()
	return {format = FORMAT,version = VERSION,drawing = "",instances = {},data = {},nextId = 1}
end

------------------------------------------------------------------------------------------------------------------------
-- Property texts

-- Expand a display format for an instance. Unknown properties give ""
function expand(format,inst)
	return (format:gsub("%$(%b())",function(b)
		local name = b:sub(2,-2)
		if name == "ref" then
			return inst.ref or inst.id
		end
		local v = inst.properties[name]
		if v == nil then
			return ""
		end
		return tostring(v)
	end))
end

------------------------------------------------------------------------------------------------------------------------
-- Port

local function newPort(inst,name,id)
	return setmetatable({instance = inst,name = name,id = id},R.meta.Port)
end

-- The lua-gl port
function Port:lg()
	return self.instance.schematic.cnvobj:getPortFromID(self.id)
end

function Port:position()
	local p = self:lg()
	if p then
		return p.x,p.y
	end
end

-- The net of the port
function Port:net()
	for _,n in ipairs(self.instance.schematic:nets()) do
		for _,p in ipairs(n.ports) do
			if p.id == self.id then
				return n
			end
		end
	end
end

-- "R1.A": the reference (or id) of the instance and the port name
function Port:fullName()
	return (self.instance.ref or self.instance.id).."."..self.name
end

------------------------------------------------------------------------------------------------------------------------
-- Instance

local function newInstance(sch,rec)
	local inst = setmetatable({
		schematic = sch,
		id = rec.id,
		lib = rec.lib,
		comp = rec.comp,
		rep = rec.rep,
		embedded = rec.embedded or false,
		ref = rec.ref,
		properties = rec.properties or {},
		data = rec.data or {},
		objs = rec.objs or {},
		conns = rec.conns or {},
		portIds = rec.ports or {},
	},R.meta.Instance)
	return inst
end

-- The saved form of the instance
local function record(inst)
	return {
		id = inst.id,
		lib = inst.lib,
		comp = inst.comp,
		rep = inst.rep,
		embedded = inst.embedded,
		ref = inst.ref,
		properties = inst.properties,
		data = inst.data,
		objs = inst.objs,
		conns = inst.conns,
		ports = inst.portIds,
	}
end

-- The component the instance is placed from: the library's, or the embedded copy. nil,msg if it cannot be found
function Instance:component()
	return self.schematic:resolve(self.lib,self.comp,self.embedded)
end

function Instance:representation()
	local comp,msg = self:component()
	if not comp then
		return nil,msg
	end
	return comp:representation(self.rep)
end

-- The representation this instance's representation abstracts (the schematic of a hierarchical block), or nil
function Instance:descend()
	local rep,msg = self:representation()
	if not rep then
		return nil,msg
	end
	return rep:abstracted()
end

function Instance:ports()
	local out = {}
	for _,p in ipairs(self.portIds) do
		out[#out + 1] = newPort(self,p.name,p.id)
	end
	return out
end

function Instance:port(name)
	for _,p in ipairs(self.portIds) do
		if p.name == name then
			return newPort(self,p.name,p.id)
		end
	end
end

-- The lua-gl objects of the instance (the ones that still exist)
function Instance:shapes()
	local cnvobj = self.schematic.cnvobj
	local out = {}
	for _,id in ipairs(self.objs) do
		local o = cnvobj:getObjFromID(id)
		if o then
			out[#out + 1] = o
		end
	end
	return out
end

-- The TEXT objects that display properties
function Instance:propertyTexts()
	local out = {}
	for _,o in ipairs(self:shapes()) do
		if o.shape == "TEXT" and type(o.data) == "table" and o.data.format then
			out[#out + 1] = o
		end
	end
	return out
end

-- Recompute the property texts
function Instance:updateTexts()
	for _,o in ipairs(self:propertyTexts()) do
		o.data.text = expand(o.data.format,self)
	end
end

-- True while any of its objects is on the canvas
function Instance:alive()
	local cnvobj = self.schematic.cnvobj
	for _,id in ipairs(self.objs) do
		if cnvobj:getObjFromID(id) then
			return true
		end
	end
	return false
end

function Instance:getProperty(name)
	return self.properties[name]
end

-- Set a property (nil removes it). Sends propertyChanged and updates the property texts
function Instance:setProperty(name,value)
	local old = self.properties[name]
	if old == value then
		return
	end
	self.properties[name] = value
	self:updateTexts()
	self.schematic.dirty = true
	R.events.emit("propertyChanged",self,name,old,value)
	self.schematic.cnvobj:refresh()
end

function Instance:setRef(ref)
	local old = self.ref
	self.ref = ref
	self:updateTexts()
	self.schematic.dirty = true
	R.events.emit("propertyChanged",self,"ref",old,ref)
	self.schematic.cnvobj:refresh()
end

------------------------------------------------------------------------------------------------------------------------
-- Net

local function newNet(sch,num)
	return setmetatable({schematic = sch,number = num,properties = {},ports = {},otherPorts = {},wires = {}},R.meta.Net)
end

-- The name of the net: its name property, else N<number>
function Net:name()
	return self.properties.name or ("N"..self.number)
end

------------------------------------------------------------------------------------------------------------------------
-- Schematic

-- Open the schematic representation rep on the canvas cnvobj (which is erased). Returns the schematic or nil,msg
function open(rep,cnvobj,project)
	if rep:kind() ~= "schematic" then
		return nil,rep.name.." of "..rep.component.name.." is not a schematic"
	end
	local t,msg = data.load(rep.file)
	if not t then
		return nil,msg
	end
	if t.format ~= FORMAT then
		return nil,rep.file.." is not a rigeda schematic"
	end
	local sch = setmetatable({
		project = project,
		component = rep.component,
		representation = rep,
		cnvobj = cnvobj,
		insts = {},
		data = t.data or {},
		nextId = t.nextId or 1,
		dirty = false,
		warnings = {},
	},R.meta.Schematic)
	cnvobj:erase()
	R.applyColors(cnvobj)
	local objMap,connMap,portMap = {},{},{}	-- id in the file -> id on the canvas
	if t.drawing and t.drawing ~= "" then
		local parsed = tu.s2tr(t.drawing)
		local nPorts = #cnvobj.drawn.port
		local ok,items,IDMAP = cnvobj:load(t.drawing,0,0,0,0)
		if not ok then
			return nil,"Cannot load the drawing of "..rep.file..": "..tostring(items)
		end
		for new,old in pairs(IDMAP) do
			if new:sub(1,1) == "O" then
				objMap[old] = new
			else
				connMap[old] = new
			end
		end
		-- load appends the ports in the order of the file
		for k,p in ipairs(parsed.port or {}) do
			portMap[p.id] = cnvobj.drawn.port[nPorts + k].id
		end
	end
	for _,rec in ipairs(t.instances or {}) do
		local inst = newInstance(sch,rec)
		local objs = {}
		for _,id in ipairs(inst.objs) do
			objs[#objs + 1] = objMap[id]
		end
		inst.objs = objs
		local conns = {}
		for _,id in ipairs(inst.conns) do
			conns[#conns + 1] = connMap[id]
		end
		inst.conns = conns
		for _,p in ipairs(inst.portIds) do
			p.id = portMap[p.id]
		end
		if #objs > 0 then
			sch.insts[#sch.insts + 1] = inst
		else
			sch.warnings[#sch.warnings + 1] = "Instance "..tostring(rec.ref or rec.id).." has no objects in the drawing; dropped"
		end
	end
	return sch
end

-- Forget the instances whose objects were all removed from the canvas
function Schematic:prune()
	for i = #self.insts,1,-1 do
		if not self.insts[i]:alive() then
			table.remove(self.insts,i)
		end
	end
end

-- The instances of the schematic
function Schematic:instances()
	self:prune()
	return self.insts
end

-- An instance by its id or reference
function Schematic:instance(key)
	for _,inst in ipairs(self:instances()) do
		if inst.id == key or inst.ref == key then
			return inst
		end
	end
end

-- The instance that owns a lua-gl object (or object ID)
function Schematic:instanceOfObject(obj)
	local id = type(obj) == "table" and obj.id or obj
	for _,inst in ipairs(self:instances()) do
		for _,oid in ipairs(inst.objs) do
			if oid == id then
				return inst
			end
		end
	end
end

-- The folder of the embedded copies of this schematic
function Schematic:embeddedFolder()
	return files.join(self.component.folder,"embedded")
end

-- The component comp of library lib: the embedded copy if embedded, else the library's. Returns it or nil,msg
function Schematic:resolve(lib,comp,embedded)
	if embedded then
		local folder = files.join(self:embeddedFolder(),lib,comp)
		if not files.isFile(files.join(folder,"component.lua")) then
			return nil,"The embedded copy of "..lib.."/"..comp.." is missing: "..folder
		end
		local l = self.project and self.project:library(lib)
		return require("rigeda.project").newComponent(l,folder,comp,true)
	end
	if not self.project then
		return nil,"No project"
	end
	local l,msg = self.project:library(lib)
	if not l then
		return nil,msg
	end
	return l:component(comp)
end

-- Copy the library's component into the embedded folder (all its files). Returns true or nil,msg
function Schematic:embed(lib,comp)
	local l,msg = self.project:library(lib)
	if not l then
		return nil,msg
	end
	local c
	c,msg = l:component(comp)
	if not c then
		return nil,msg
	end
	local dst = files.join(self:embeddedFolder(),lib,comp)
	files.removeTree(dst)
	return files.copyTree(c.folder,dst)
end

-- Place a component: library name, component name, representation name (nil: the default one) at x,y (the origin of
-- the drawing goes to x,y; without x,y the middle of the view). Components of libraries with componentMode "embedded"
-- are copied into the embedded folder first (once; Schematic:embed updates the copy).
-- Returns the instance or nil,msg
function Schematic:place(lib,comp,repName,x,y)
	local l,msg = self.project and self.project:library(lib)
	if not l then
		return nil,msg or "No project"
	end
	local embedded = l.componentMode == "embedded"
	if embedded and not files.isFile(files.join(self:embeddedFolder(),lib,comp,"component.lua")) then
		local ok
		ok,msg = self:embed(lib,comp)
		if not ok then
			return nil,msg
		end
	end
	local c
	c,msg = self:resolve(lib,comp,embedded)
	if not c then
		return nil,msg
	end
	if c.error then
		return nil,"Component "..comp..": "..c.error
	end
	if c.folder == self.component.folder then
		return nil,"A schematic cannot contain itself"
	end
	local rep
	if repName then
		rep,msg = c:representation(repName)
	else
		rep,msg = c:defaultRepresentation()
	end
	if not rep then
		return nil,msg or ("Component "..comp.." has no representation")
	end
	if rep:kind() ~= "drawing" then
		return nil,"Only drawings can be placed; "..rep.name.." is a schematic"
	end
	local str
	str,msg = rep:drawing()
	if not str then
		return nil,"Cannot read "..rep.file..": "..tostring(msg)
	end
	local parsed = tu.s2tr(str)
	if not parsed then
		return nil,rep.file.." is not a lua-gl drawing"
	end
	local cnvobj = self.cnvobj
	local nPorts = #cnvobj.drawn.port
	local ok,items,IDMAP = cnvobj:load(str,x,y,0,0)
	if not ok then
		return nil,"Cannot load "..rep.file..": "..tostring(items)
	end
	local id = "I"..self.nextId
	self.nextId = self.nextId + 1
	local rec = {id = id,lib = lib,comp = comp,rep = rep.name,embedded = embedded,objs = {},conns = {},ports = {}}
	local objs = {}
	for _,it in ipairs(items) do
		if it.id then
			rec.objs[#rec.objs + 1] = it.id
			objs[#objs + 1] = it
		elseif not tu.inArray(rec.conns,it.conn.id) then
			rec.conns[#rec.conns + 1] = it.conn.id
		end
	end
	for k,p in ipairs(parsed.port or {}) do
		rec.ports[k] = {name = p.name or p.id,id = cnvobj.drawn.port[nPorts + k].id}
	end
	if #objs > 1 and not objs[1].group then
		cnvobj:groupObjects(objs)
	end
	local inst = newInstance(self,rec)
	self.insts[#self.insts + 1] = inst
	inst:updateTexts()
	self.dirty = true
	R.events.emit("placed",self,inst)
	cnvobj:refresh()
	return inst
end

-- Remove an instance and its objects
function Schematic:remove(inst)
	local cnvobj = self.cnvobj
	for _,o in ipairs(inst:shapes()) do
		cnvobj:removeObj(o)
	end
	for i = #self.insts,1,-1 do
		if self.insts[i] == inst then
			table.remove(self.insts,i)
		end
	end
	self.dirty = true
	R.events.emit("deleted",self,inst)
	cnvobj:refresh()
	return true
end

-- The wires: lua-gl connectors
function Schematic:wires()
	return table.move(self.cnvobj.drawn.conn,1,#self.cnvobj.drawn.conn,1,{})
end

-- The nets: the ports joined by wires (connectors) and by touching. Each net: {number=, properties=, ports=<Port>,
-- otherPorts=<lua-gl ports that belong to no instance>, wires=<connectors>}. Unconnected ports are nets of their own.
function Schematic:nets()
	local drawn = self.cnvobj.drawn
	local parent = {}
	local function find(x)
		while parent[x] and parent[x] ~= x do
			parent[x] = parent[parent[x]] or parent[x]
			x = parent[x]
		end
		return x
	end
	local function union(a,b)
		a,b = find(a),find(b)
		if a ~= b then
			parent[b] = a
		end
	end
	for _,p in ipairs(drawn.port) do
		parent[p] = p
	end
	for _,c in ipairs(drawn.conn) do
		parent[c] = parent[c] or c
		for _,p in ipairs(c.port) do
			if parent[p] then
				union(c,p)
			end
		end
	end
	-- The instance port of each lua-gl port id
	local portOf = {}
	for _,inst in ipairs(self:instances()) do
		for _,p in ipairs(inst:ports()) do
			portOf[p.id] = p
		end
	end
	local nets,netOf = {},{}
	local function netFor(x)
		local r = find(x)
		if not netOf[r] then
			netOf[r] = newNet(self,#nets + 1)
			nets[#nets + 1] = netOf[r]
		end
		return netOf[r]
	end
	for _,p in ipairs(drawn.port) do
		local n = netFor(p)
		if portOf[p.id] then
			n.ports[#n.ports + 1] = portOf[p.id]
		else
			n.otherPorts[#n.otherPorts + 1] = p
		end
	end
	for _,c in ipairs(drawn.conn) do
		local n = netFor(c)
		n.wires[#n.wires + 1] = c
	end
	return nets
end

-- Add a wire through the points {x1,y1,x2,y2,...} (straight segments between them). Returns the lua-gl result
function Schematic:wire(points)
	local segs = {}
	for i = 1,#points-3,2 do
		segs[#segs + 1] = {start_x = points[i],start_y = points[i+1],end_x = points[i+2],end_y = points[i+3]}
	end
	local res,msg = self.cnvobj:drawConnector(segs)
	if res then
		self.dirty = true
		self.cnvobj:refresh()
	end
	return res,msg
end

-- Write the schematic file. Returns true or nil,msg
function Schematic:save()
	local t = emptyFile()
	t.drawing = self.cnvobj:save()
	t.data = self.data
	t.nextId = self.nextId
	for _,inst in ipairs(self:instances()) do
		t.instances[#t.instances + 1] = record(inst)
	end
	local ok,msg = data.save(self.representation.file,t,"rigeda schematic")
	if not ok then
		return nil,msg
	end
	self.dirty = false
	R.events.emit("saved",self)
	return true
end

-- The right click menu of an instance: the core's items, then whatever the contextMenu listeners do to the list.
-- Each item: {label=, action=function(inst) end}
function Schematic:contextMenu(inst)
	local items = {
		{id = "delete",label = "Delete",action = function(i) i.schematic:remove(i) end},
	}
	local rep = inst:representation()
	if rep and rep:abstracted() then
		table.insert(items,1,{id = "descend",label = "Descend",action = function(i)
			local r = i:descend()
			if r then
				R.openSchematic(r)
			end
		end})
	end
	R.events.emit("contextMenu",inst,items)
	return items
end

return M
