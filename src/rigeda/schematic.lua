-- Schematics, instances, ports, labels and nets.
--
-- A schematic file (*.sch) is a data file:
--   {format = "rigeda-schematic", version = 1,
--    drawing = <lua-gl save string of the whole canvas>,
--    instances = {{id=, lib=, comp=, rep=, embedded=, ref=, properties=, data=, objs=, conns=, ports={{name=,id=}},
--                  fit = {x={...}, y={...}}, hash=}},
--    data = {[plugin] = ...}, nextId = <number>}
-- objs, conns and the port ids are the lua-gl IDs of the instance's items in the drawing. fit holds the coordinates in
-- the component's drawing of the instance's points (the points of its non text objects, then its ports): comparing
-- them with the points on the canvas gives the instance's placement (Instance:transform). hash identifies the version
-- of the drawing the instance was made from: a linked instance whose library drawing changed is updated on opening.
--
-- Property texts: a TEXT object of a representation's drawing with data.format is the display of properties. Its text
-- is data.format with every $(NAME) replaced by the instance's property NAME ($(ref) is the reference). The core keeps
-- the text up to date when a property changes.
--
-- Labels: a TEXT object of the schematic with data.label (a net label) or data.hierPort (a port of the schematic, seen
-- by the symbols that abstract it) and its name in data.text. Its anchor point (its first coordinate) on a wire or a
-- port gives that net the name. Labels with the same name join their nets.

local setmetatable = setmetatable
local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local table = table
local require = require
local string = string
local next = next

local files = require("rigeda.files")
local data = require("rigeda.data")
local undoM = require("rigeda.undo")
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

-- FNV-1a hash of a string, as 8 hex digits
function hash(s)
	local h = 2166136261
	for i = 1,#s do
		h = ((h ~ s:byte(i)) * 16777619) & 0xffffffff
	end
	return string.format("%08x",h)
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
		fit = rec.fit,
		hash = rec.hash,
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
		fit = inst.fit,
		hash = inst.hash,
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

-- The lua-gl objects of the instance (the ones that exist)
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

-- Set a property (or the reference with name "ref") without recording it
local function setValue(inst,name,value)
	local old
	if name == "ref" then
		old = inst.ref
		inst.ref = value
	else
		old = inst.properties[name]
		inst.properties[name] = value
	end
	inst:updateTexts()
	inst.schematic.dirty = true
	R.events.emit("propertyChanged",inst,name,old,value)
	inst.schematic.cnvobj:refresh()
	return old
end

local function recordValue(inst,name,old,new)
	local function back()
		setValue(inst,name,old)
		return function()
			setValue(inst,name,new)
			return back
		end
	end
	inst.schematic.undo:func(back)
end

-- Set a property (nil removes it). Sends propertyChanged, updates the property texts, can be undone
function Instance:setProperty(name,value)
	if name == "ref" then
		return self:setRef(value)
	end
	local old = self.properties[name]
	if old == value then
		return
	end
	setValue(self,name,value)
	recordValue(self,name,old,value)
end

function Instance:setRef(ref)
	local old = self.ref
	if old == ref then
		return
	end
	setValue(self,"ref",ref)
	recordValue(self,"ref",old,ref)
end

-- The points of the instance on the canvas, in the order of fit: points of its non text objects, then its ports
local function canvasPoints(inst)
	local cnvobj = inst.schematic.cnvobj
	local xs,ys = {},{}
	for _,id in ipairs(inst.objs) do
		local o = cnvobj:getObjFromID(id)
		if not o then
			return nil
		end
		if o.shape ~= "TEXT" then
			for k = 1,#o.x do
				xs[#xs + 1],ys[#ys + 1] = o.x[k],o.y[k]
			end
		end
	end
	for _,p in ipairs(inst.portIds) do
		local lp = cnvobj:getPortFromID(p.id)
		if not lp then
			return nil
		end
		xs[#xs + 1],ys[#ys + 1] = lp.x,lp.y
	end
	return xs,ys
end

-- The points of a parsed drawing in the order of fit (objs: the parsed objects in instance order)
local function filePoints(parsed)
	local xs,ys = {},{}
	for _,o in ipairs(parsed.obj or {}) do
		if o.shape ~= "TEXT" then
			for k = 1,#o.x do
				xs[#xs + 1],ys[#ys + 1] = o.x[k],o.y[k]
			end
		end
	end
	for _,p in ipairs(parsed.port or {}) do
		xs[#xs + 1],ys[#ys + 1] = p.x,p.y
	end
	return {x = xs,y = ys}
end

-- The 8 orthogonal linear maps {a,b,c,d}: x' = a*x+b*y, y' = c*x+d*y. Identity first
local LINEAR = {{1,0,0,1},{0,-1,1,0},{-1,0,0,-1},{0,1,-1,0},{-1,0,0,1},{1,0,0,-1},{0,1,1,0},{0,-1,-1,0}}

-- The placement of the instance: {a,b,c,d,tx,ty} mapping the component drawing's coordinates to the canvas
-- (x' = a*x+b*y+tx, y' = c*x+d*y+ty), or nil,msg when it cannot be found
function Instance:transform()
	if not self.fit then
		return nil,"Instance "..(self.ref or self.id).." has no placement data"
	end
	local cx,cy = canvasPoints(self)
	local fx,fy = self.fit.x,self.fit.y
	if not cx or #cx ~= #fx or #fx == 0 then
		return nil,"Instance "..(self.ref or self.id).." does not match its placement data"
	end
	for _,L in ipairs(LINEAR) do
		local a,b,c,d = L[1],L[2],L[3],L[4]
		local tx,ty = cx[1]-(a*fx[1]+b*fy[1]),cy[1]-(c*fx[1]+d*fy[1])
		local ok = true
		for k = 2,#fx do
			if a*fx[k]+b*fy[k]+tx ~= cx[k] or c*fx[k]+d*fy[k]+ty ~= cy[k] then
				ok = false
				break
			end
		end
		if ok then
			return {a,b,c,d,tx,ty}
		end
	end
	return nil,"Instance "..(self.ref or self.id).." was changed in a way that is not a move, rotation or flip"
end

------------------------------------------------------------------------------------------------------------------------
-- Net

local function newNet(sch,num)
	return setmetatable({schematic = sch,number = num,properties = {},ports = {},otherPorts = {},wires = {},labels = {},
		hierPorts = {}},R.meta.Net)
end

-- The name of the net: its name property (from its labels), else N<number>
function Net:name()
	return self.properties.name or ("N"..self.number)
end

------------------------------------------------------------------------------------------------------------------------
-- Schematic

local function register(sch,inst)
	for _,i in ipairs(sch.insts) do
		if i == inst then
			return
		end
	end
	sch.insts[#sch.insts + 1] = inst
	sch.dirty = true
end

local function unregister(sch,inst)
	for k = #sch.insts,1,-1 do
		if sch.insts[k] == inst then
			table.remove(sch.insts,k)
		end
	end
	sch.dirty = true
end

-- Record adding (add = true) or removing an instance
local function recordRegister(sch,inst,add)
	local undoAdd,undoRemove
	undoAdd = function()
		unregister(sch,inst)
		return function()
			register(sch,inst)
			return undoAdd
		end
	end
	undoRemove = function()
		register(sch,inst)
		return function()
			unregister(sch,inst)
			return undoRemove
		end
	end
	sch.undo:func(add and undoAdd or undoRemove)
end

-- Open the schematic representation rep on the canvas cnvobj (which is reset). Linked instances whose library drawing
-- changed are updated. Returns the schematic or nil,msg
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
	R.resetCanvas(cnvobj)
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
	-- Undo starts now: what follows (updating linked instances) is part of opening
	sch.undo = undoM.new(cnvobj,function()
		sch.dirty = true
		R.events.emit("schematicChanged",sch)
	end)
	sch.updated = {}
	sch.undo:without(function()
		for _,inst in ipairs(sch.insts) do
			if not inst.embedded and inst.hash then
				local r = inst:representation()
				local s = r and r:drawing()
				if s and hash(s) ~= inst.hash then
					local ok,err = sch:update(inst)
					if ok then
						sch.updated[#sch.updated + 1] = inst
					else
						sch.warnings[#sch.warnings + 1] = "Cannot update "..(inst.ref or inst.id).." from its library: "..tostring(err)
					end
				end
			end
		end
	end)
	if #sch.updated > 0 then
		sch.dirty = true
		local refs = {}
		for _,inst in ipairs(sch.updated) do
			refs[#refs + 1] = inst.ref or inst.id
		end
		sch.warnings[#sch.warnings + 1] = "Updated from their libraries: "..table.concat(refs,", ")
	end
	return sch
end

-- Stop the schematic (its canvas is reused)
function Schematic:close()
	if self.undo then
		self.undo:close()
	end
end

-- The instances of the schematic (those with objects on the canvas)
function Schematic:instances()
	local out = {}
	for _,inst in ipairs(self.insts) do
		if inst:alive() then
			out[#out + 1] = inst
		end
	end
	return out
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

-- Copy the library's component into the embedded folder (all its files). The instances already placed keep their
-- drawing until updated (Schematic:update). Returns true or nil,msg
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

-- The drawing of a representation as a table, its string, and the port names in file order
local function readDrawing(rep)
	if rep:kind() ~= "drawing" then
		return nil,"Only drawings can be placed; "..rep.name.." is a schematic"
	end
	local str,msg = rep:drawing()
	if not str then
		return nil,"Cannot read "..rep.file..": "..tostring(msg)
	end
	local parsed = tu.s2tr(str)
	if not parsed then
		return nil,rep.file.." is not a lua-gl drawing"
	end
	return parsed,str
end

-- Fill the record fields of an instance from a load: items and the parsed drawing (before it was moved)
local function fillFromLoad(sch,rec,items,parsed,nPorts,fit)
	local cnvobj = sch.cnvobj
	rec.objs,rec.conns,rec.ports = {},{},{}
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
	rec.fit = fit
	if #objs > 1 and not objs[1].group then
		cnvobj:groupObjects(objs)
	end
end

-- Place a component: library name, component name, representation name (nil: the default one) at x,y (the origin of
-- the drawing goes to x,y; without x,y the middle of the view). interactive: the instance follows the mouse until a
-- click (the editor keeps the undo group open until then). Components of libraries with componentMode "embedded" are
-- copied into the embedded folder first (once; Schematic:embed updates the copy).
-- Returns the instance or nil,msg
function Schematic:place(lib,comp,repName,x,y,interactive)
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
	local parsed,str = readDrawing(rep)
	if not parsed then
		return nil,str
	end
	local fit = filePoints(parsed)
	local cnvobj = self.cnvobj
	return self.undo:group(function()
		local nPorts = #cnvobj.drawn.port
		local items
		if interactive then
			local res = table.pack(cnvobj:load(str,nil,nil,0,0,true))
			if not res[1] then
				return nil,"Cannot load "..rep.file..": "..tostring(res[2])
			end
			items = res[res.n-1]
		else
			local ok,its = cnvobj:load(str,x,y,0,0)
			if not ok then
				return nil,"Cannot load "..rep.file..": "..tostring(its)
			end
			items = its
		end
		local id = "I"..self.nextId
		self.nextId = self.nextId + 1
		local rec = {id = id,lib = lib,comp = comp,rep = rep.name,embedded = embedded,hash = hash(str)}
		fillFromLoad(self,rec,items,parsed,nPorts,fit)
		local inst = newInstance(self,rec)
		register(self,inst)
		recordRegister(self,inst,true)
		inst:updateTexts()
		R.events.emit("placed",self,inst)
		cnvobj:refresh()
		return inst
	end)
end

-- Remove an instance and its objects
function Schematic:remove(inst)
	local cnvobj = self.cnvobj
	self.undo:group(function()
		for _,o in ipairs(inst:shapes()) do
			cnvobj:removeObj(o)
		end
		unregister(self,inst)
		recordRegister(self,inst,false)
	end)
	R.events.emit("deleted",self,inst)
	cnvobj:refresh()
	return true
end

-- Replace the drawing of an instance with the current one of its component (library or embedded copy), keeping its
-- placement, properties and connections at ports that did not move. Returns true or nil,msg
function Schematic:update(inst)
	local T,msg = inst:transform()
	if not T then
		return nil,msg
	end
	local rep
	rep,msg = inst:representation()
	if not rep then
		return nil,msg
	end
	local parsed,str = readDrawing(rep)
	if not parsed then
		return nil,str
	end
	local fit = filePoints(parsed)
	local a,b,c,d,tx,ty = T[1],T[2],T[3],T[4],T[5],T[6]
	local function tr(x,y)
		return a*x+b*y+tx,c*x+d*y+ty
	end
	for _,o in ipairs(parsed.obj or {}) do
		for k = 1,#o.x do
			o.x[k],o.y[k] = tr(o.x[k],o.y[k])
		end
	end
	for _,p in ipairs(parsed.port or {}) do
		p.x,p.y = tr(p.x,p.y)
	end
	for _,cn in ipairs(parsed.conn or {}) do
		for _,s in ipairs(cn.segments) do
			s.start_x,s.start_y = tr(s.start_x,s.start_y)
			s.end_x,s.end_y = tr(s.end_x,s.end_y)
		end
		for _,j in ipairs(cn.junction or {}) do
			j.x,j.y = tr(j.x,j.y)
		end
	end
	local cnvobj = self.cnvobj
	local old = {objs = inst.objs,conns = inst.conns,portIds = inst.portIds,fit = inst.fit,hash = inst.hash}
	local function setFields(f)
		inst.objs,inst.conns,inst.portIds,inst.fit,inst.hash = f.objs,f.conns,f.portIds,f.fit,f.hash
	end
	local ok,err = self.undo:group(function()
		for _,o in ipairs(inst:shapes()) do
			cnvobj:removeObj(o)
		end
		local nPorts = #cnvobj.drawn.port
		local res,items = cnvobj:load(tu.t2sr(parsed),0,0,0,0)
		if not res then
			return nil,"Cannot load "..rep.file..": "..tostring(items)
		end
		local rec = {}
		fillFromLoad(self,rec,items,parsed,nPorts,fit)
		local new = {objs = rec.objs,conns = rec.conns,portIds = rec.ports,fit = fit,hash = hash(str)}
		setFields(new)
		local back
		back = function()
			setFields(old)
			return function()
				setFields(new)
				return back
			end
		end
		self.undo:func(back)
		return true
	end)
	if not ok then
		return nil,err
	end
	inst:updateTexts()
	self.dirty = true
	cnvobj:refresh()
	return true
end

-- The wires: lua-gl connectors
function Schematic:wires()
	return table.move(self.cnvobj.drawn.conn,1,#self.cnvobj.drawn.conn,1,{})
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

-- Remove wire segments: list of {conn=<connector>, seg=<index>}
function Schematic:removeSegments(segList)
	self.cnvobj:removeSegments(segList)
	self.dirty = true
	self.cnvobj:refresh()
	return true
end

-- Add a net label (kind "label", the default) or a port of the schematic (kind "port") at x,y.
-- Returns the TEXT object
function Schematic:label(name,x,y,kind)
	local d = {text = name}
	if kind == "port" then
		d.hierPort = true
	else
		d.label = true
	end
	local o,msg = self.cnvobj:drawObj("TEXT",{{x = x,y = y}},d)
	if not o then
		return nil,msg
	end
	self.dirty = true
	self.cnvobj:refresh()
	return o
end

-- The labels and ports of the schematic: {obj=, name=, x=, y=, port=<boolean>}
function Schematic:labels()
	local out = {}
	for _,o in ipairs(self.cnvobj.drawn.obj) do
		if o.shape == "TEXT" and type(o.data) == "table" and (o.data.label or o.data.hierPort) then
			out[#out + 1] = {obj = o,name = o.data.text,x = o.x[1],y = o.y[1],port = o.data.hierPort or false}
		end
	end
	return out
end

-- Rename a label or port (its TEXT object). Can be undone
function Schematic:renameLabel(obj,name)
	local old = obj.data.text
	if old == name then
		return
	end
	local cnvobj = self.cnvobj
	local id = obj.id
	local function set(v)
		local o = cnvobj:getObjFromID(id)
		if o then
			o.data.text = v
		end
		self.dirty = true
		cnvobj:refresh()
	end
	set(name)
	local back
	back = function()
		set(old)
		return function()
			set(name)
			return back
		end
	end
	self.undo:func(back)
end

-- The nets: the ports joined by wires (connectors), by touching and by labels of the same name. Each net:
-- {number=, properties={name=}, ports=<Port>, otherPorts=<lua-gl ports of no instance>, wires=<connectors>,
--  labels=<label names>, hierPorts=<names of the schematic's ports on it>, names=<all its label names, when several>}.
-- Unconnected ports are nets of their own.
function Schematic:nets()
	local cnvobj = self.cnvobj
	local drawn = cnvobj.drawn
	local parent = {}
	local function find(x)
		while parent[x] ~= x do
			parent[x] = parent[parent[x]]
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
		parent[c] = c
	end
	for _,c in ipairs(drawn.conn) do
		for _,p in ipairs(c.port) do
			if parent[p] then
				union(c,p)
			end
		end
	end
	-- Labels: attach to the wires and ports at their anchor, then join the same names
	local labels = self:labels()
	local byName = {}
	for _,l in ipairs(labels) do
		parent[l] = l
		local conns = cnvobj:getConnFromXY(l.x,l.y,0)
		for _,c in ipairs(conns or {}) do
			union(c,l)
		end
		for _,p in ipairs(cnvobj:getPortFromXY(l.x,l.y) or {}) do
			if p.x == l.x and p.y == l.y then
				union(p,l)
			end
		end
		if byName[l.name] then
			union(byName[l.name],l)
		else
			byName[l.name] = l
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
	for _,l in ipairs(labels) do
		local n = netFor(l)
		if not tu.inArray(n.labels,l.name) then
			n.labels[#n.labels + 1] = l.name
		end
		if l.port and not tu.inArray(n.hierPorts,l.name) then
			n.hierPorts[#n.hierPorts + 1] = l.name
		end
	end
	for _,n in ipairs(nets) do
		if #n.labels > 0 then
			table.sort(n.labels)
			n.properties.name = n.labels[1]
			if #n.labels > 1 then
				n.names = n.labels
			end
		end
	end
	return nets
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

function Schematic:undoLast()
	return self.undo:undo()
end

function Schematic:redoLast()
	return self.undo:redo()
end

-- The right click menu of an instance: the core's items, then whatever the contextMenu listeners do to the list.
-- Each item: {id=, label=, action=function(inst) end}
function Schematic:contextMenu(inst)
	local items = {
		{id = "delete",label = "Delete",action = function(i) i.schematic:remove(i) end},
		{id = "update",label = "Update from library",action = function(i)
			if i.embedded then
				local ok,msg = i.schematic:embed(i.lib,i.comp)
				if not ok then
					return R.report("error",msg)
				end
			end
			local ok,msg = i.schematic:update(i)
			if not ok then
				R.report("error",msg)
			end
		end},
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
