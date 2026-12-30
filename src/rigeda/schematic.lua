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
-- is data.format with every $(NAME) replaced by the instance's property NAME ($(ref) is the reference; ?( ... ) shows
-- only when every $() in it has a value, as in the netlister's templates). The core keeps
-- the text up to date when a property changes. Namespaces: $(<prefix><key>) with a prefix a plugin registered
-- (registerFormat; rigeda.formats) is a value its resolver gives, not a property: the waves plugin's $(@gm) is a
-- simulation result (back annotation). "|<printf format>" after the key formats a number (default: engineering
-- notation with the unit the resolver gives: 245.5uS). A text with a namespace value that is missing is empty
-- (hidden) until the value comes; Schematic:updateTexts recomputes the texts when the values change.
--
-- Annotation slots (doc/Plan.md 23): a text with data.slot = {n = <its number among the slots of the same
-- attachment>, attach = <what it is attached to>} shows what the active annotator gives for it (rigeda.annotators).
-- attach (slotAttach; old files: no attach, pin = <name> for a pin's slot):
--   {kind = "drawing"}                  the document it is in (the default; a part, when the drawing is placed)
--   {kind = "instance", id = <id>}      a placed part of the schematic
--   {kind = "pin", pin = <name>[, inst = <instance id>]}  a pin of a part, or a port of the document itself
--   {kind = "net"[, net = <name>]}      the net at the slot's anchor (anchorOf), as a net label; net: its name when
--                                       the schematic was saved (for the schematic placed as a part)
-- A slot can be in any document. Slots of a placed part (from its drawing) are empty until an annotator fills them;
-- the document's own slots show a marker (<1>, <D.1>, <R1.D.1>, <net.1>) when no annotator is on. Instance:slots()
-- and Schematic:slots() list them, Schematic:slotTarget what one is attached to, Schematic:attachAt what a slot put
-- at a point attaches to, Schematic:setSlotAttach changes it.
--
-- Anchors: a label, a net slot or a plugin's object (a probe) can keep a point of its own, data.anchor = {x =, y =,
-- from = {x =, y =}}, apart from where it is drawn: moving the text alone keeps the point (the editor). from is where
-- the object was (its first point) when the anchor was set: moved by anything else (paste, the API), the anchor goes
-- as far (anchorOf). Without data.anchor the anchor is the object's first point. A drawn object away from its anchor
-- shows a leader line to it (Schematic:leaders, lua-gl's cnvobj.leaders).
--
-- Instance paths: a schematic opened by descending into a block knows the path it was reached by (schematic.path =
-- {top = <the file of the top schematic>, ids = {<instance ids from the top down to the block>}});
-- Schematic:instancePath(inst) is the path of one of its instances, by which results name it.
--
-- Instance texts: Instance:addText, removeText and setTextFormat change which properties an instance shows and how. Updating an
-- instance from its library keeps its property texts (where they were moved, and the ones added) and adds the library's
-- texts of other formats.
--
-- Copy and paste: Schematic:copy gives a clip (the copied drawing and the records of the copied instances), and
-- Schematic:paste puts a clip in a schematic (the same or another one), with new instances that send "placed" with
-- {pasted = true}.
--
-- Labels: a TEXT object of the schematic with data.label (a net label) and its name in data.text. Its anchor point
-- (anchorOf: data.anchor, else its first coordinate) on a wire or a port gives that net the name. The text can be
-- moved away from it (the editor keeps the anchor). Labels with the same name join their nets.
-- Ports: named lua-gl ports, as the pins of a symbol (see Ports below); those of no instance are the ports of the
-- schematic, seen by the symbols that abstract it. (Old files had port labels, data.hierPort: opening makes them
-- ports carried by their text.)

local setmetatable = setmetatable
local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local table = table
local require = require
local string = string
local next = next
local math = math
local os = os
local pcall = pcall
local loadfile = loadfile
local _G = _G

local files = require("rigeda.files")
local data = require("rigeda.data")
local netnames = require("rigeda.netnames")
local undoM = require("rigeda.undo")
local tu = require("tableUtils")
local LGLC = require("lua-gl.constants")

local M = {}
package.loaded[...] = M
_ENV = M

local R = require("rigeda")
local Schematic,Instance,Port,Net = R.Schematic,R.Instance,R.Port,R.Net

FORMAT = "rigeda-schematic"
VERSION = 1

-- The data of a new, empty schematic file
function emptyFile()
	return {format = FORMAT,version = VERSION,drawing = "",instances = {},data = {},nextId = 1,created = os.time()}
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

-- Format namespaces: prefix (one punctuation character) -> resolver(inst, key): the value (a number, with its unit
-- as a second result, or a string), or nil when there is none
local resolvers = {}
-- Register a namespace of the property texts: $(<prefix><key>) is resolver(inst, key). Returns true or nil,msg
function registerFormat(prefix,resolver)
	if type(prefix) ~= "string" or not prefix:match("^%p$") or prefix == "$" or prefix == "(" or prefix == ")" then
		return nil,"A format prefix is one punctuation character (not $ or parentheses)"
	end
	if type(resolver) ~= "function" then
		return nil,"registerFormat needs a resolver function"
	end
	resolvers[prefix] = resolver
	return true
end
-- Remove a namespace of the property texts
function unregisterFormat(prefix)
	resolvers[prefix] = nil
end
-- The prefixes of the namespaces registered, sorted
function formatPrefixes()
	local out = {}
	for p in pairs(resolvers) do out[#out + 1] = p end
	table.sort(out)
	return out
end

local PREFIX = {[-5] = "f",[-4] = "p",[-3] = "n",[-2] = "u",[-1] = "m",[0] = "",[1] = "k",[2] = "M",[3] = "G",
	[4] = "T"}
-- An engineering number: 245.5u, 1.2k
function eng(v)
	if type(v) ~= "number" then return tostring(v) end
	if v ~= v or v == math.huge or v == -math.huge then return tostring(v) end
	if math.abs(v) < 5e-19 then return "0" end		-- (below a thousandth of a femto: numerical noise)
	local e = math.floor(math.log(math.abs(v),10)/3)
	e = math.max(-5,math.min(4,e))
	local m = v/10^(3*e)
	if math.abs(m) >= 999.95 and e < 4 then m,e = m/1000,e + 1 end
	return string.format("%.4g",m)..PREFIX[e]
end

-- Expand a display format for an instance. Unknown properties give "". ?( ... ) is shown only when every $() directly
-- in it has a value (an empty value is no value), as in the netlister's templates: .tran $(TSTEP) $(TSTOP)?( $(TMAX)).
-- A namespace value that is missing makes the whole text empty: returns the text and true when it is hidden so
function expand(format,inst)
	local hidden
	local function value(b)
		local name = b:sub(2,-2)
		local resolver = resolvers[name:sub(1,1)]
		if resolver then
			local key,fmt = name:sub(2):match("^(.-)|(.*)$")
			key = key or name:sub(2)
			local ok,v,unit = pcall(resolver,inst,key)
			if not ok or v == nil then
				hidden = true
				return ""
			end
			if type(v) == "number" then
				if fmt and fmt ~= "" then
					local okf,s = pcall(string.format,fmt,v)
					if okf then return s end
				end
				return eng(v)..(type(unit) == "string" and unit or "")
			end
			return tostring(v)
		end
		if name == "ref" then
			return inst.ref or inst.id
		end
		local v = inst.properties and inst.properties[name]
		if v == nil then
			return ""
		end
		return tostring(v)
	end
	local function run(str)
		local all = true
		str = str:gsub("%?(%b())",function(b)
			local t,ok = run(b:sub(2,-2))
			return ok and t or ""
		end)
		str = str:gsub("%$(%b())",function(b)
			local v = value(b)
			if v == nil or v == "" then all = false end
			return v or ""
		end)
		return str,all
	end
	local text = run(format)
	if hidden then
		return "",true
	end
	return text,false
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

-- x,y of the port on the canvas (nil when it is not drawn)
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

-- The pin of the port (Instance:pins), or nil
function Port:pin()
	for _,p in ipairs(self.instance:pins()) do
		if p.portName == self.name then
			return p
		end
	end
end

-- The pin type the library gives, or nil
function Port:type()
	local p = self:pin()
	return p and p.type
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

-- The library the instance is placed from: for an embedded one, the copy embedded with it (Schematic:embeddedLibrary);
-- else the one of the schematic's library's list. nil without one
function Instance:library()
	if self.embedded then
		local l = self.schematic:embeddedLibrary(self.lib)
		if l then return l end
	end
	return self.schematic.library and (self.schematic.library:library(self.lib))
end

-- What the instance's component says about itself (library.lua: Component); nil without one
function Instance:prefix()
	local c = self:component()
	return c and c:prefix()
end

-- The property definitions of its component ({} when the component is not found)
function Instance:propertyDefs()
	local c = self:component()
	return c and c:propertyDefs() or {}
end

-- The pins with the instance's ports: {{number=, name=, type=, portName=, port=<Port>}, ...}
function Instance:pins()
	local c = self:component()
	local out = {}
	for _,p in ipairs(c and c:pins() or {}) do
		out[#out + 1] = {number = tostring(p.number),name = p.name,type = p.type,portName = p.port,
			port = p.port and self:port(p.port)}
	end
	return out
end

-- A pin by number, else by name
function Instance:pin(key)
	key = tostring(key)
	local pins = self:pins()
	for _,p in ipairs(pins) do
		if p.number == key then
			return p
		end
	end
	for _,p in ipairs(pins) do
		if p.name == key then
			return p
		end
	end
end

-- The representation it was placed from, or nil,msg
function Instance:representation()
	local comp,msg = self:component()
	if not comp then
		return nil,msg
	end
	return comp:representation(self.rep)
end

-- The schematic to descend into (the inside of a block): the placed representation when it is a schematic, else the
-- component's schematic (the one named schematic first). nil when the component has none
function Instance:descend()
	local rep,msg = self:representation()
	if not rep then
		return nil,msg
	end
	if rep:kind() == "schematic" then
		return rep
	end
	return rep.component:schematics()[1]
end

-- Its ports (pins), in the order of the placed file
function Instance:ports()
	local out = {}
	for _,p in ipairs(self.portIds) do
		out[#out + 1] = newPort(self,p.name,p.id)
	end
	return out
end

-- The port (pin) with this name, or nil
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

-- What a slot (data.slot) is attached to: its attach, or for an old slot {kind = "pin", pin =} or {kind = "drawing"}
function slotAttach(slot)
	local a = type(slot) == "table" and slot.attach
	if type(a) == "table" and type(a.kind) == "string" then return a end
	if type(slot) == "table" and slot.pin then return {kind = "pin",pin = slot.pin} end
	return {kind = "drawing"}
end

-- Whether a lua-gl object is an annotation slot
function isSlot(o)
	return type(o) == "table" and o.shape == "TEXT" and type(o.data) == "table" and type(o.data.slot) == "table"
end

-- The entry of a slot object: {obj =, n =, attach =, pin = <the pin's name, for a pin's slot>}
local function slotEntry(o)
	local a = slotAttach(o.data.slot)
	return {obj = o,n = tonumber(o.data.slot.n) or 1,attach = a,pin = a.kind == "pin" and a.pin or nil}
end

-- The marker a slot shows in its document: <1>, <D.1>, <R1.D.1>, <R1:1>, <net.1>. sch: for the references
local function slotMarkerOf(slot,sch)
	local a = slotAttach(slot)
	local n = tostring(slot.n or 1)
	local function ref(id)
		local inst = sch and sch.insts and sch:instance(id)
		return tostring(inst and inst.ref or id)
	end
	if a.kind == "pin" then
		return "<"..(a.inst and (ref(a.inst)..".") or "")..tostring(a.pin).."."..n..">"
	elseif a.kind == "instance" then
		return "<"..ref(a.id)..":"..n..">"
	elseif a.kind == "net" then
		return "<net."..n..">"
	end
	return "<"..n..">"
end
slotMarker = slotMarkerOf

-- What a slot of a placed part is attached to (Schematic:slotTarget's target): the part, a pin of it, or for a
-- schematic placed as a part what the slot is attached to inside it (inner: the instance id there; net: its name)
local function partSlotTarget(inst,e)
	local a = e.attach
	local sch = inst.schematic
	local path = sch.instancePath and sch:instancePath(inst)
	local t = {sch = sch,inst = inst,blockPath = path}
	local function inner(id)
		local p = {top = path.top,ids = {},refs = {}}
		for i,v in ipairs(path.ids) do p.ids[i] = v end
		for i,v in ipairs(path.refs or {}) do p.refs[i] = v end
		p.ids[#p.ids + 1] = id
		p.refs[#p.refs + 1] = id
		return p
	end
	if a.kind == "pin" then
		t.kind,t.pin = "pin",a.pin
		if a.inst then t.inner,t.path = a.inst,inner(a.inst) else t.path = path end
	elseif a.kind == "instance" and a.id then
		t.kind,t.inner,t.path = "instance",a.id,inner(a.id)
	elseif a.kind == "net" then
		t.kind,t.name,t.path = "net",a.net,path		-- (a net inside the placed schematic: its name there)
	else
		t.kind,t.path = "instance",path
	end
	return t
end

-- Recompute the property texts (a slot: what the active annotator gives it)
function Instance:updateTexts()
	local ann
	for _,o in ipairs(self:propertyTexts()) do
		if type(o.data.slot) == "table" then
			ann = ann or require("rigeda.annotators")
			local e = slotEntry(o)
			o.data.text = ann.active() and ann.text(partSlotTarget(self,e),{n = e.n,attach = e.attach,pin = e.pin}) or ""
		else
			o.data.text = (expand(o.data.format,self))
		end
	end
end

-- The annotation slots of the instance (from its drawing): {{obj =, n =, attach =, pin = <a pin's slot: its
-- name>}, ...}
function Instance:slots()
	local out = {}
	for _,o in ipairs(self:propertyTexts()) do
		if type(o.data.slot) == "table" then
			out[#out + 1] = slotEntry(o)
		end
	end
	return out
end

-- What a slot of the part is attached to (as Schematic:slotTarget gives it)
function Instance:slotTarget(entry)
	return partSlotTarget(self,entry.obj and entry or slotEntry(entry))
end

-- Where a new property text goes: under the instance's texts, or right of its shapes
-- (y is up on the canvas: under is a smaller y. The texts keep the spacing of the instance's two lowest texts)
local function newTextPlace(inst)
	local cnvobj = inst.schematic.cnvobj
	local gx,gy = cnvobj.grid.grid_x,cnvobj.grid.grid_y
	local texts = {}
	local x2,y1
	for _,o in ipairs(inst:shapes()) do
		if o.shape == "TEXT" then
			-- (a slot is where its symbol put it: no part of the column)
			if not (type(o.data) == "table" and o.data.slot) then
				texts[#texts + 1] = {x = o.x[1],y = o.y[1]}
			end
		else
			for k = 1,#o.x do
				x2 = math.max(x2 or o.x[k],o.x[k])
				y1 = math.min(y1 or o.y[k],o.y[k])
			end
		end
	end
	if #texts > 0 then
		table.sort(texts,function(a,b) return a.y < b.y end)
		local low = texts[1]
		local step = texts[2] and texts[2].y - low.y or 0
		if step <= 0 or step > 6*gy then step = 2*gy end
		return low.x,low.y - step		-- (not snapped: the column and the spacing of the texts it continues)
	end
	return cnvobj:snap((x2 or 0)+gx,y1 or 0)
end

-- Set the object list of an instance, recorded for undo
local function setObjs(inst,objs)
	local before = inst.objs
	inst.objs = objs
	local back
	back = function()
		inst.objs = before
		return function()
			inst.objs = objs
			return back
		end
	end
	inst.schematic.undo:func(back)
end

-- Show properties on the schematic: add a property text with the display format (for example "$(VALUE)" or
-- "C=$(VALUE)"), at x,y (default: under the instance's other texts). It joins the instance's group. Can be undone.
-- Returns the TEXT object or nil,msg
function Instance:addText(format,x,y)
	local sch = self.schematic
	local cnvobj = sch.cnvobj
	if type(format) ~= "string" then
		return nil,"addText needs a format"
	end
	local exact
	if not x then
		x,y = newTextPlace(self)
		exact = true		-- (in the column of the instance's texts, which need not be on the grid)
	end
	local shapes = self:shapes()
	return sch.undo:group(function()
		local snap = cnvobj.grid.snapGrid
		if exact then cnvobj.grid.snapGrid = false end
		local o,msg = cnvobj:drawObj("TEXT",{{x = x,y = y}},{text = (expand(format,self)),format = format})
		cnvobj.grid.snapGrid = snap
		if not o then
			return nil,msg
		end
		local objs = table.move(self.objs,1,#self.objs,1,{})
		objs[#objs + 1] = o.id
		setObjs(self,objs)
		if #shapes > 0 then
			cnvobj:groupObjects({o},shapes[1])	-- at the top of the instance's group tree
		end
		sch.dirty = true
		R.events.emit("propertyTextsChanged",self)
		cnvobj:refresh()
		return o
	end)
end

-- Change the display format of a property text of the instance (it stays where it is). Can be undone
function Instance:setTextFormat(obj,format)
	local sch = self.schematic
	local cnvobj = sch.cnvobj
	local id = type(obj) == "table" and obj.id or obj
	if not tu.inArray(self.objs,id) then
		return nil,"The text is not one of the instance's"
	end
	if type(format) ~= "string" then
		return nil,"setTextFormat needs a format"
	end
	local o = cnvobj:getObjFromID(id)
	local old = o.data.format
	if old == format then
		return o
	end
	local function set(f)
		local t = cnvobj:getObjFromID(id)
		if t then
			t.data.format = f
		end
		self:updateTexts()
		sch.dirty = true
		R.events.emit("propertyTextsChanged",self)
		cnvobj:refresh()
	end
	set(format)
	local back
	back = function()
		set(old)
		return function()
			set(format)
			return back
		end
	end
	sch.undo:func(back)
	return o
end

-- Remove a property text of the instance (a TEXT object of its propertyTexts). Can be undone
function Instance:removeText(obj)
	local sch = self.schematic
	local cnvobj = sch.cnvobj
	local id = type(obj) == "table" and obj.id or obj
	local objs = {}
	for _,oid in ipairs(self.objs) do
		if oid ~= id then
			objs[#objs + 1] = oid
		end
	end
	if #objs == #self.objs then
		return nil,"The text is not one of the instance's"
	end
	return sch.undo:group(function()
		cnvobj:removeObj(cnvobj:getObjFromID(id))
		setObjs(self,objs)
		sch.dirty = true
		R.events.emit("propertyTextsChanged",self)
		cnvobj:refresh()
		return true
	end)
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

-- The value of a property (nil when it has none)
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

-- Set the reference (R1, U2 ...): updates its texts, can be undone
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

-- The name of the net: its name property (from its labels), else config.netPrefix and its number (_autoN2: a prefix
-- unlike the names users give, as N2 or a bus N[1:10]). The number can change when the schematic changes
function Net:name()
	local prefix = R.config.netPrefix
	if type(prefix) ~= "string" or prefix == "" then
		prefix = "_autoN"
	end
	return self.properties.name or (prefix..self.number)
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
-- changed are updated. Returns the schematic or nil,msg. read: the canvas is only for reading the schematic (the
-- netlister's): it is erased, not set up for editing (no canvas hooks, no canvasReset event).
-- sch.created and sch.modified are the dates (os.time) of the file, or of the file's last change when it has none
function open(rep,cnvobj,library,read)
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
		library = library,		-- the library it is in: its parts are found through its list
		component = rep.component,
		representation = rep,
		cnvobj = cnvobj,
		insts = {},
		data = t.data or {},
		nextId = t.nextId or 1,
		dirty = false,
		warnings = {},
		kind = "schematic",
		created = t.created or files.mtime(rep.file),
		modified = t.modified or files.mtime(rep.file),
	},R.meta.Schematic)
	if read then
		cnvobj:erase()
		R.applyColors(cnvobj)
	else
		R.resetCanvas(cnvobj)
	end
	local objMap,connMap,portMap = {},{},{}	-- id in the file -> id on the canvas
	local repaired
	if t.drawing and t.drawing ~= "" then
		t.drawing,repaired = repairDrawing(t.drawing)
		if repaired then
			sch.warnings[#sch.warnings + 1] = "Junctions of the wires "..table.concat(repaired,", ").." repaired (a junction "..
				"is where 3 or more wire ends meet): save to keep it"
		end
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
		if R.schematic() == sch then
			sch:applyNetStyles()
			-- lua-gl does not redraw after every operation (a wire just drawn): show the new looks
			cnvobj:refresh()
		end
		R.events.emit("schematicChanged",sch)
	end)
	sch.updated = {}
	sch.undo:without(function()
		-- Old port labels (data.hierPort) become ports carried by their text, which shows their name
		local converted = {}
		for _,o in ipairs(cnvobj.drawn.obj) do
			if o.shape == "TEXT" and type(o.data) == "table" and o.data.hierPort then
				local p = cnvobj:addPort(o.x[1],o.y[1],o.id)
				if p then
					p.name = o.data.text
					o.data.hierPort = nil
					o.data.portName = true
					converted[#converted + 1] = p.name
				end
			end
		end
		if #converted > 0 then
			sch.dirty = true
			sch.warnings[#sch.warnings + 1] = "Port labels made ports (save to keep it): "..table.concat(converted,", ")
		end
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
	if repaired then
		sch.dirty = true
	end
	if #sch.updated > 0 then
		sch.dirty = true
		local refs = {}
		for _,inst in ipairs(sch.updated) do
			refs[#refs + 1] = inst.ref or inst.id
		end
		sch.warnings[#sch.warnings + 1] = "Updated from their libraries: "..table.concat(refs,", ")
	end
	if not read then
		sch:updateSlots()
		cnvobj.leaders = function() return sch:leaders() end
	end
	return sch
end

-- The junctions of the connectors in conns (lua-gl connector structures) made again from their segments: a junction
-- is where 3 or more segment ends meet (lua-gl's rule; load refuses a drawing that breaks it). Returns the ids of
-- the connectors whose junctions changed
function fixJunctions(conns)
	local changed = {}
	for _,cn in ipairs(conns or {}) do
		local count,order = {},{}
		local function add(x,y)
			local k = x..","..y
			if not count[k] then
				order[#order + 1] = {x = x,y = y,k = k}
				count[k] = 0
			end
			count[k] = count[k] + 1
		end
		for _,s in ipairs(cn.segments or {}) do
			add(s.start_x,s.start_y)
			add(s.end_x,s.end_y)
		end
		local want = {}
		for _,p in ipairs(order) do
			if count[p.k] > 2 then
				want[p.k] = true
			end
		end
		local same = true
		local have = {}
		for _,j in ipairs(cn.junction or {}) do
			local k = j.x..","..j.y
			have[k] = true
			if not want[k] then same = false end
		end
		for k in pairs(want) do
			if not have[k] then same = false end
		end
		if not same then
			local j = {}
			for _,p in ipairs(order) do
				if want[p.k] then
					j[#j + 1] = {x = p.x,y = p.y}
				end
			end
			cn.junction = j
			changed[#changed + 1] = cn.id
		end
	end
	return changed
end

-- The drawing string str with its connectors' junctions repaired (fixJunctions): str, or the repaired string and the
-- ids of the connectors repaired
function repairDrawing(str)
	local t = tu.s2tr(str)
	if not t or not t.conn then
		return str
	end
	local changed = fixJunctions(t.conn)
	if #changed == 0 then
		return str
	end
	return tu.t2sr(t),changed
end

-- Repair the junctions of the connectors on the canvas (after an edit). Returns the ids repaired
function Schematic:fixJunctions()
	local changed = fixJunctions(self.cnvobj.drawn.conn)
	if #changed > 0 then
		R.report("warning","Junctions of "..table.concat(changed,", ").." repaired (a junction is where 3 or more wire ends meet)")
		self.cnvobj:refresh()
	end
	return changed
end

-- Open a drawing representation (a .dia file: a symbol) for editing on the canvas cnvobj (which is reset). The
-- returned object is a Schematic with kind "drawing": it has no instances, the drawing tools and undo work as in a
-- schematic, and save writes the lua-gl drawing back to the file. Returns it or nil,msg
function openDrawing(rep,cnvobj,library)
	if rep:kind() ~= "drawing" then
		return nil,rep.name.." of "..rep.component.name.." is not a drawing"
	end
	local str
	if files.isFile(rep.file) then
		local msg
		str,msg = rep:read()
		if not str then
			return nil,msg
		end
	end
	local sch = setmetatable({
		kind = "drawing",
		library = library,		-- the library it is in: its parts are found through its list
		component = rep.component,
		representation = rep,
		cnvobj = cnvobj,
		insts = {},
		data = {},
		nextId = 1,
		dirty = false,
		warnings = {},
		updated = {},
	},R.meta.Schematic)
	R.resetCanvas(cnvobj)
	if str and str ~= "" then
		local t = tu.s2tr(str)
		if not t then
			return nil,rep.file.." is not a lua-gl drawing"
		end
		if #(t.obj or {}) > 0 or #(t.conn or {}) > 0 then
			local repaired
			str,repaired = repairDrawing(str)
			if repaired then
				sch.warnings[#sch.warnings + 1] = "Junctions of the wires "..table.concat(repaired,", ").." repaired: save to keep it"
				sch.dirty = true
			end
			local ok,msg = cnvobj:load(str,0,0,0,0)
			if not ok then
				return nil,"Cannot load "..rep.file..": "..tostring(msg)
			end
			-- Rectangles with no width or height (drawing one is refused now): shown as lines, to delete or redraw
			local flat = {}
			for _,o in ipairs(cnvobj.drawn.obj) do
				if o.shape:find("RECT") and (o.x[1] == o.x[2] or o.y[1] == o.y[2]) then
					flat[#flat + 1] = (o.shape == "BLOCKINGRECT" and "blocking rectangle at " or "rectangle at ")..
						o.x[1]..","..o.y[1].." - "..o.x[2]..","..o.y[2]
				end
			end
			if #flat > 0 then
				sch.warnings[#sch.warnings + 1] = "Rectangles with no width or height (shown as lines; delete or redraw "..
					"them): "..table.concat(flat,"; ")
			end
		end
	end
	sch.undo = undoM.new(cnvobj,function()
		sch.dirty = true
		R.events.emit("schematicChanged",sch)
	end)
	sch:updateSlots()
	cnvobj.leaders = function() return sch:leaders() end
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

-- Recompute every property text (when the values of a format namespace changed, e.g. new results). Not a change of
-- the schematic: no undo step, not dirty
function Schematic:updateTexts()
	for _,inst in ipairs(self:instances()) do
		inst:updateTexts()
	end
	self:updateSlots()
	if self.cnvobj then self.cnvobj:refresh() end
end

------------------------------------------------------------------------------------------------------------------------
-- Anchors and the document's own annotation slots

-- The anchor of an object: data.anchor (gone as far as the object went since it was set, when it was moved by
-- something else than the editor), else its first point. x,y
function anchorOf(obj)
	local a = type(obj.data) == "table" and type(obj.data.anchor) == "table" and obj.data.anchor
	if not (a and tonumber(a.x) and tonumber(a.y)) then
		return obj.x[1],obj.y[1]
	end
	local f = a.from
	if type(f) == "table" and tonumber(f.x) and tonumber(f.y) then
		return a.x + (obj.x[1] - f.x),a.y + (obj.y[1] - f.y)
	end
	return a.x,a.y
end

-- Whether an object names a point of its own (a label, a net slot, an object with data.anchor)
function isAnchored(o)
	local d = type(o) == "table" and type(o.data) == "table" and o.data
	if not d then return false end
	if type(d.anchor) == "table" then return true end
	if o.shape == "TEXT" and (d.label or d.hierPort) then return true end
	return isSlot(o) and slotAttach(d.slot).kind == "net"
end

-- Set the anchor of an object to x,y (from: where the object is now), as an undo step (in the running undo group).
-- pinned: no from (the anchor stays wherever the object goes: while the editor moves it)
function Schematic:setAnchor(obj,x,y,pinned)
	local cnvobj = self.cnvobj
	local id = obj.id
	local old = type(obj.data.anchor) == "table" and tu.copyTable(obj.data.anchor,{},true) or nil
	local function value()
		local a = {x = x,y = y}
		if not pinned then a.from = {x = obj.x[1],y = obj.y[1]} end
		return a
	end
	local new = value()
	local function set(v)
		local o = cnvobj:getObjFromID(id)
		if o and type(o.data) == "table" then
			o.data.anchor = v and tu.copyTable(v,{},true) or nil
		end
	end
	set(new)
	self.dirty = true
	if self.undo then
		local back
		back = function()
			set(old)
			return function()
				set(new)
				return back
			end
		end
		self.undo:func(back)
	end
end

-- The document's own annotation slots (not those of its parts): {{obj =, n =, attach =, pin =}, ...}
function Schematic:slots()
	local inPart = {}
	for _,inst in ipairs(self.insts or {}) do
		for _,id in ipairs(inst.objs or {}) do inPart[id] = true end
	end
	local out = {}
	for _,o in ipairs(self.cnvobj.drawn.obj) do
		if isSlot(o) and not inPart[o.id] then
			out[#out + 1] = slotEntry(o)
		end
	end
	return out
end

-- The net at x,y among nets (Schematic:nets): of a wire segment through the point, else of a port there
local function netAtIn(nets,x,y)
	local function onSegment(s)
		local x1,y1,x2,y2 = s.start_x,s.start_y,s.end_x,s.end_y
		if x < math.min(x1,x2) or x > math.max(x1,x2) or y < math.min(y1,y2) or y > math.max(y1,y2) then
			return false
		end
		return (x2-x1)*(y-y1) == (y2-y1)*(x-x1)
	end
	for _,net in ipairs(nets) do
		for _,s in ipairs(net.segments) do
			if onSegment(s) then return net end
		end
	end
	for _,net in ipairs(nets) do
		for _,p in ipairs(net.ports) do
			local px,py = p:position()
			if px == x and py == y then return net end
		end
	end
	for _,net in ipairs(nets) do
		for _,p in ipairs(net.otherPorts or {}) do
			if p.x == x and p.y == y then return net end
		end
	end
end

-- What a slot (an entry of Schematic:slots or Instance:slots, or its object) is attached to, for the annotators:
--   {kind = "schematic", sch =, path =}              the document itself (a slot attached to the drawing)
--   {kind = "instance", sch =, inst =, path =}       a part (inner: for a slot inside a schematic placed as a part,
--                                                    the id of the part inside it; blockPath: the placed one's path)
--   {kind = "pin", sch =, inst =, pin =, path =}     a pin of a part (path: the part's)
--   {kind = "port", sch =, pin =, net =}             a port of the document itself, and its net
--   {kind = "net", sch =, net = <Net>, name =}       the net at the slot's anchor (net nil: none there); in a
--                                                    placed schematic only name, and path the placed part's
-- nil when what it names is not there (a part deleted). nets: Schematic:nets(), when known
function Schematic:slotTarget(entry,nets)
	if not entry.attach then entry = slotEntry(entry) end
	local inst = self:instanceOfObject(entry.obj)
	if inst then return partSlotTarget(inst,entry) end
	local a = entry.attach
	if a.kind == "pin" then
		if a.inst then
			local i = self:instance(a.inst)
			if not i or i.ref == a.inst and i.id ~= a.inst then return nil end
			return {kind = "pin",sch = self,inst = i,pin = a.pin,path = self:instancePath(i)}
		end
		local t = {kind = "port",sch = self,pin = a.pin}
		for _,e in ipairs(self:ports()) do
			if e.name == a.pin then
				t.net = netAtIn(nets or self:nets(),e.port.x,e.port.y)
				break
			end
		end
		return t
	elseif a.kind == "instance" then
		local i = a.id and self:instance(a.id)
		if not i then return nil end
		return {kind = "instance",sch = self,inst = i,path = self:instancePath(i)}
	elseif a.kind == "net" then
		local x,y = anchorOf(entry.obj)
		local net = netAtIn(nets or self:nets(),x,y)
		return {kind = "net",sch = self,net = net,name = net and net:name() or nil}
	end
	local top = self.path and self.path.top or (self.representation and self.representation.file)
	return {kind = "schematic",sch = self,path = {top = top,ids = {},refs = {}}}
end

-- The texts of the document's own slots: what the active annotator gives (a schematic), else their markers
function Schematic:updateSlots()
	if not self.cnvobj then return end
	local own = self:slots()
	if #own == 0 then return end
	local ann = require("rigeda.annotators")
	local on = self.kind ~= "drawing" and ann.active()
	local nets = on and self:nets()
	for _,e in ipairs(own) do
		if on then
			local t = self:slotTarget(e,nets)
			e.obj.data.text = t and ann.text(t,{n = e.n,attach = e.attach,pin = e.pin}) or ""
		else
			e.obj.data.text = slotMarkerOf(e.obj.data.slot,self)
		end
	end
end

-- What a slot put at x,y attaches to: the pin (port) there, else the net of a wire there, else the part there
-- (Schematic:shapeAt: a shape of it; except: the slot itself), else the drawing. Returns an attach table (see
-- Annotation slots)
function Schematic:attachAt(x,y,except)
	local cnvobj = self.cnvobj
	for _,p in ipairs(cnvobj:getPortFromXY(x,y) or {}) do
		if p.x == x and p.y == y then
			for _,inst in ipairs(self:instances()) do
				for _,pp in ipairs(inst.portIds or {}) do
					if pp.id == p.id then return {kind = "pin",inst = inst.id,pin = pp.name} end
				end
			end
			if p.name then return {kind = "pin",pin = p.name} end
		end
	end
	local conns,info = cnvobj:getConnFromXY(x,y)
	if conns and #conns > 0 and info and info[1] and #info[1].seg > 0 then
		return {kind = "net"}
	end
	local h = self:shapeAt(x,y,except)
	local inst = h and h.obj and self:instanceOfObject(h.obj)
	if inst then return {kind = "instance",id = inst.id} end
	return {kind = "drawing"}
end

local CLOSED = {RECT = true,FILLEDRECT = true,ELLIPSE = true,FILLEDELLIPSE = true,IMAGE = true,TEXT = true}
local function segDist(x1,y1,x2,y2,px,py)
	local dx,dy = x2-x1,y2-y1
	local l2 = dx*dx + dy*dy
	local t = l2 > 0 and math.max(0,math.min(1,((px-x1)*dx + (py-y1)*dy)/l2)) or 0
	return math.sqrt((px-(x1+t*dx))^2 + (py-(y1+t*dy))^2)
end
local function edgeDist(a1,b1,a2,b2,px,py)
	return math.min(segDist(a1,b1,a2,b1,px,py),segDist(a2,b1,a2,b2,px,py),segDist(a2,b2,a1,b2,px,py),
		segDist(a1,b2,a1,b1,px,py))
end
-- What is at x,y (a click): one rule for every shape and wire. A shape is there when the point is on its line (within
-- half a grid step) or inside it when it is closed (a rectangle, an ellipse, a filled shape, a picture, a text's box);
-- a wire segment when the point is on it. Of those, the closest: the distance to its line (inside a closed shape: to
-- its edge); of equal ones the smaller. Four lines drawn as a box are four lines: their inside is nothing's.
-- Blocking rectangles count only when they are shown, and only on their edges. Returns {obj =} or {conn =, seg =},
-- or nil. except: an object left out (a text being put down)
function Schematic:shapeAt(x,y,except)
	local c = self.cnvobj
	local showBlocking = c.viewOptions and c.viewOptions.showBlockingRect
	local near = {}
	for _,o in ipairs(c:getObjFromXY(x,y) or {}) do near[o] = true end
	local best,bd,ba
	local function consider(item,d,area)
		if not best or d < bd or (d == bd and area < ba) then best,bd,ba = item,d,area end
	end
	for _,o in ipairs(c.drawn.obj) do
		if o ~= except and (o.shape ~= "BLOCKINGRECT" or showBlocking) then
			local a1,b1,a2,b2
			if o.shape == "TEXT" then
				if o.data and o.data.text and o.data.text ~= "" then a1,b1,a2,b2 = c:textBounds(o) end
			else
				for k = 1,#o.x do
					a1,a2 = math.min(a1 or o.x[k],o.x[k]),math.max(a2 or o.x[k],o.x[k])
					b1,b2 = math.min(b1 or o.y[k],o.y[k]),math.max(b2 or o.y[k],o.y[k])
				end
			end
			if a1 then
				if a1 > a2 then a1,a2 = a2,a1 end
				if b1 > b2 then b1,b2 = b2,b1 end
				local inside = CLOSED[o.shape] and x >= a1 and x <= a2 and y >= b1 and y <= b2
				if inside and o.shape:find("ELLIPSE") then
					local rx,ry = (a2-a1)/2,(b2-b1)/2
					inside = rx > 0 and ry > 0 and ((x-(a1+rx))/rx)^2 + ((y-(b1+ry))/ry)^2 <= 1
				end
				if near[o] or inside then
					local d = 0
					if o.shape == "LINE" then
						d = segDist(o.x[1],o.y[1],o.x[2],o.y[2],x,y)
					elseif o.shape:find("RECT") or o.shape == "IMAGE" or o.shape == "TEXT" then
						d = edgeDist(a1,b1,a2,b2,x,y)
					end
					consider({obj = o},d,(a2-a1)*(b2-b1))
				end
			end
		end
	end
	local conns,info = c:getConnFromXY(x,y)
	for i,cn in ipairs(conns or {}) do
		for _,k in ipairs(info[i] and info[i].seg or {}) do
			local sg = cn.segments[k]
			if sg then consider({conn = cn,seg = k},segDist(sg.start_x,sg.start_y,sg.end_x,sg.end_y,x,y),0) end
		end
	end
	return best
end

-- The next free number among the document's slots attached as attach (the same kind, pin, part)
function Schematic:nextSlotNumber(attach,except)
	local function key(a)
		return a.kind.."|"..tostring(a.inst or a.id or "").."|"..tostring(a.pin or "")
	end
	local k,n = key(attach),0
	for _,e in ipairs(self:slots()) do
		if e.obj ~= except and key(e.attach) == k and e.n > n then n = e.n end
	end
	return n + 1
end

-- Attach a slot of the document (its object) to attach (nil: to what is at its point, Schematic:attachAt): it takes
-- the next free number there. A net slot's anchor is where the slot is. One undo step
function Schematic:setSlotAttach(obj,attach)
	if not isSlot(obj) then return nil,"Not an annotation slot" end
	if self:instanceOfObject(obj) then return nil,"A slot of a part comes from its drawing: change it there" end
	attach = attach or self:attachAt(obj.x[1],obj.y[1],obj)
	local cnvobj = self.cnvobj
	local id = obj.id
	local old = tu.copyTable(obj.data.slot,{},true)
	local oldAnchor = type(obj.data.anchor) == "table" and tu.copyTable(obj.data.anchor,{},true) or nil
	local new = {n = self:nextSlotNumber(attach,obj),attach = tu.copyTable(attach,{},true)}
	local function set(slot,anchor)
		local o = cnvobj:getObjFromID(id)
		if not o then return end
		o.data.slot = tu.copyTable(slot,{},true)
		o.data.anchor = anchor and tu.copyTable(anchor,{},true) or nil
		self:updateSlots()
		self.dirty = true
		cnvobj:refresh()
	end
	set(new,nil)
	local back
	back = function()
		set(old,oldAnchor)
		return function()
			set(new,nil)
			return back
		end
	end
	self.undo:func(back)
	return new
end

-- The leader lines of the objects drawn away from their anchors: from the anchor to the nearest point of the
-- object's box ({{x1,y1,x2,y2}, ...}: lua-gl's cnvobj.leaders)
function Schematic:leaders()
	local cnvobj = self.cnvobj
	local out = {}
	for _,o in ipairs(cnvobj.drawn.obj) do
		if type(o.data) == "table" and type(o.data.anchor) == "table" then
			local ax,ay = anchorOf(o)
			local x1,y1,x2,y2
			if o.shape == "TEXT" then
				if o.data.text ~= "" then x1,y1,x2,y2 = cnvobj:textBounds(o) end
			else
				for k = 1,#o.x do
					x1,x2 = math.min(x1 or o.x[k],o.x[k]),math.max(x2 or o.x[k],o.x[k])
					y1,y2 = math.min(y1 or o.y[k],o.y[k]),math.max(y2 or o.y[k],o.y[k])
				end
			end
			if x1 then
				if x1 > x2 then x1,x2 = x2,x1 end
				if y1 > y2 then y1,y2 = y2,y1 end
				local nx,ny = math.max(x1,math.min(x2,ax)),math.max(y1,math.min(y2,ay))
				if nx ~= ax or ny ~= ay then
					out[#out + 1] = {ax,ay,nx,ny}
				end
			end
		end
	end
	return out
end

-- The path of an instance of this schematic from the top schematic it was reached from (see Instance paths):
-- {top = <file>, ids = {...}, refs = {...}} (refs: the references of those instances, for showing where it is); the
-- top is this schematic when it was not reached by descending
function Schematic:instancePath(inst)
	local base = self.path
	local ids,refs = {},{}
	for i,id in ipairs(base and base.ids or {}) do
		ids[i] = id
		refs[i] = base.refs and base.refs[i] or id
	end
	ids[#ids + 1] = inst.id
	refs[#refs + 1] = inst.ref or inst.id
	return {top = base and base.top or (self.representation and self.representation.file),ids = ids,refs = refs}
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
		local l = self:embeddedLibrary(lib) or (self.library and self.library:library(lib))
		return require("rigeda.library").newComponent(l,folder,comp,true)
	end
	if not self.library then
		return nil,"No library"
	end
	local l,msg = self.library:library(lib)
	if not l then
		return nil,msg
	end
	return l:component(comp)
end

-- The library the embedded copies of lib's components belong to: the copy of its library.lua, library.data.lua (and
-- its other own files) embedded with them, so an embedded part needs nothing of the library it came from. nil when there is no
-- such copy (components embedded before the library's files were copied with them: they use their library of the
-- list)
function Schematic:embeddedLibrary(lib)
	self._embLibs = self._embLibs or {}
	if self._embLibs[lib] == nil then
		local folder = files.join(self:embeddedFolder(),lib)
		local copied = files.isFile(files.join(folder,"library.lua")) or files.isFile(files.join(folder,"library.data.lua"))
		self._embLibs[lib] = copied and require("rigeda.library").at(folder,lib) or false
	end
	return self._embLibs[lib] or nil
end

-- Copy the library's component into the embedded folder (all its files), with the library's own files (library.lua,
-- menu.lua ...: the files of its folder, not its components). The instances already placed keep their drawing until
-- updated (Schematic:update). Returns true or nil,msg
function Schematic:embed(lib,comp)
	local l,msg = self.library:library(lib)
	if not l then
		return nil,msg
	end
	local c
	c,msg = l:component(comp)
	if not c then
		return nil,msg
	end
	local libDst = files.join(self:embeddedFolder(),lib)
	local ok
	ok,msg = files.mkdirs(libDst)
	if not ok then
		return nil,msg
	end
	for _,f in ipairs(files.list(l.folder,"file")) do
		ok,msg = files.writeFile(files.join(libDst,f),files.readFile(files.join(l.folder,f)))
		if not ok then
			return nil,msg
		end
	end
	if self._embLibs then self._embLibs[lib] = nil end		-- made again from the copy
	local dst = files.join(libDst,comp)
	files.removeTree(dst)
	return files.copyTree(c.folder,dst)
end

-- The drawing of a representation as a table, its string, and the port names in file order
local function readDrawing(rep)
	if rep:kind() == "file" then
		return nil,"Only drawings and schematics can be placed; "..rep.name.." is neither"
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
	if #objs > 1 then
		cnvobj:groupObjects(objs)	-- the drawing's own groups become sub groups (nothing changes if it is one group)
	end
end

-- Place a component: library name, component name, representation name (nil: the default one) at x,y (the origin of
-- the drawing goes to x,y; without x,y the middle of the view). interactive: the instance follows the mouse until a
-- click (the editor keeps the undo group open until then). Components of libraries with componentMode "embedded" are
-- copied into the embedded folder first (once; Schematic:embed updates the copy).
-- Returns the instance or nil,msg
function Schematic:place(lib,comp,repName,x,y,interactive)
	local opts = {}
	if type(interactive) == "table" then
		opts,interactive = interactive,interactive.interactive
	end
	if self.kind == "drawing" then
		return nil,"Components are placed in schematics, not in drawings"
	end
	if not self.library then
		return nil,"No library"
	end
	local l,msg = self.library:library(lib)
	if not l then
		return nil,msg
	end
	local embedded
	if opts.embedded ~= nil then
		embedded = opts.embedded and true or false
	else
		embedded = l.componentMode == "embedded"
	end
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
		-- what the component says a new part has: its properties' default values and the reference <prefix>?
		for _,d in ipairs(c:propertyDefs()) do
			if d.default ~= nil and d.default ~= "" and inst.properties[d.name] == nil then
				inst:setProperty(d.name,d.default)
			end
		end
		if not inst.ref and c:prefix() then
			inst:setRef(c:prefix().."?")
		end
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
	-- The instance's property texts stay; the library's texts with the same formats are left out. The slots are the
	-- symbol's (no texts of the instance's own): the library's come in, the instance's go
	local kept,keptFormats = {},{}
	for _,o in ipairs(inst:propertyTexts()) do
		if type(o.data.slot) ~= "table" then
			kept[#kept + 1] = o
			keptFormats[o.data.format] = true
		end
	end
	local drop = {}
	for _,o in ipairs(parsed.obj or {}) do
		if o.shape == "TEXT" and type(o.data) == "table" and o.data.format and not o.data.slot and
				keptFormats[o.data.format] then
			drop[o] = true
		end
	end
	if next(drop) then
		local function filter(list)
			local out = {}
			for k,v in pairs(list) do
				if type(k) ~= "number" then
					out[k] = v
				end
			end
			for _,v in ipairs(list) do
				if not drop[v] and not (type(v) == "table" and drop[v.item]) then
					out[#out + 1] = v
				end
			end
			return out
		end
		parsed.obj = filter(parsed.obj)
		parsed.order = filter(parsed.order)
		-- the items after a dropped text move up in the drawing order: their order indexes follow
		for i,e in ipairs(parsed.order) do
			e.item.order = i
		end
		local function prune(node)
			local out = {}
			for _,m in ipairs(node) do
				if m.id then
					if not drop[m] then
						out[#out + 1] = m
					end
				else
					local sub = prune(m)
					if #sub > 0 then
						out[#out + 1] = sub
					end
				end
			end
			return out
		end
		for k,g in ipairs(parsed.group or {}) do
			parsed.group[k] = filter(g)
			if g.tree then
				parsed.group[k].tree = prune(g.tree)
			end
			for _,o in ipairs(parsed.group[k]) do
				o.group = parsed.group[k]
			end
		end
	end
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
		local keptIds = {}
		for _,o in ipairs(kept) do
			keptIds[o.id] = true
		end
		for _,o in ipairs(inst:shapes()) do
			if not keptIds[o.id] then
				cnvobj:removeObj(o)
			end
		end
		local nPorts = #cnvobj.drawn.port
		local res,items = cnvobj:load(tu.t2sr(parsed),0,0,0,0)
		if not res then
			return nil,"Cannot load "..rep.file..": "..tostring(items)
		end
		local rec = {}
		fillFromLoad(self,rec,items,parsed,nPorts,fit)
		if #kept > 0 then
			local objs = {}
			for _,id in ipairs(rec.objs) do
				objs[#objs + 1] = cnvobj:getObjFromID(id)
			end
			local first = objs[1]
			for _,o in ipairs(kept) do
				rec.objs[#rec.objs + 1] = o.id
				objs[#objs + 1] = o
				-- out of what is left of the old group
				while o.group do
					cnvobj:ungroupObjects(o)
				end
			end
			if first and first.group then
				cnvobj:groupObjects(kept,first)		-- at the top of the instance's group tree
			else
				cnvobj:groupObjects(objs)
			end
		end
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

-- Copy items of the schematic. sel = {instances = {inst, ...}, objects = {lua-gl objects: labels, ports},
-- segments = {{conn=, seg=<index>}, ...}}. Returns the clip: {drawing=, ports=<the copy's port ids in order>,
-- instances=<records with the copy's ids>, embeddedFolder=, x=, y=<the grid point in the middle of the copy>}
-- or nil,msg
function Schematic:copy(sel)
	local cnvobj = self.cnvobj
	local items = {}
	for _,inst in ipairs(sel.instances or {}) do
		for _,o in ipairs(inst:shapes()) do
			items[#items + 1] = o
		end
	end
	for _,o in ipairs(sel.objects or {}) do
		items[#items + 1] = o
	end
	for _,s in ipairs(sel.segments or {}) do
		items[#items + 1] = {conn = s.conn,seg = s.seg}
	end
	if #items == 0 then
		return nil,"Nothing to copy"
	end
	local drawn,map = cnvobj:copy(items,true)
	local copyId = {}	-- id on the canvas -> id in the copy
	for new,old in pairs(map) do
		copyId[old] = new
	end
	local recs = {}
	for _,inst in ipairs(sel.instances or {}) do
		local rec = tu.copyTable(record(inst),{},true)
		local objs,conns = {},{}
		for _,id in ipairs(inst.objs) do
			objs[#objs + 1] = copyId[id]
		end
		for _,id in ipairs(inst.conns) do
			conns[#conns + 1] = copyId[id]
		end
		rec.objs,rec.conns = objs,conns
		for _,p in ipairs(rec.ports) do
			p.id = copyId[p.id]
		end
		recs[#recs + 1] = rec
	end
	local x1,y1,x2,y2
	local function ext(x,y)
		x1,x2 = math.min(x1 or x,x),math.max(x2 or x,x)
		y1,y2 = math.min(y1 or y,y),math.max(y2 or y,y)
	end
	for _,o in ipairs(drawn.obj) do
		for k = 1,#o.x do
			ext(o.x[k],o.y[k])
		end
	end
	for _,c in ipairs(drawn.conn) do
		for _,s in ipairs(c.segments) do
			ext(s.start_x,s.start_y)
			ext(s.end_x,s.end_y)
		end
	end
	local x,y = cnvobj:snap(math.floor((x1+x2)/2),math.floor((y1+y2)/2))
	local ports = {}
	for k,p in ipairs(drawn.port) do
		ports[k] = p.id
	end
	return {
		drawing = tu.t2sr(drawn),
		ports = ports,
		instances = recs,
		embeddedFolder = self:embeddedFolder(),
		x = x,
		y = y,
	}
end

-- Put a clip (Schematic:copy) in the schematic with its middle at x,y. interactive: it follows the mouse until a
-- click, like an interactive place. The instances are new ones (new ids) with the properties and references of the
-- copied ones; each sends "placed" with {pasted = true} so that plugins can renumber them. Embedded components the
-- schematic does not have yet are copied from the clip's schematic (or else from the library).
-- Returns the array of new instances and the lua-gl items, or nil,msg
function Schematic:paste(clip,x,y,interactive)
	if self.kind == "drawing" and #clip.instances > 0 then
		return nil,"Components cannot be pasted in a drawing"
	end
	for _,rec in ipairs(clip.instances) do
		if rec.embedded then
			local dst = files.join(self:embeddedFolder(),rec.lib,rec.comp)
			if not files.isFile(files.join(dst,"component.lua")) then
				local src = files.join(clip.embeddedFolder,rec.lib,rec.comp)
				local ok,msg
				if files.isFile(files.join(src,"component.lua")) then
					ok,msg = files.copyTree(src,dst)
				else
					ok,msg = self:embed(rec.lib,rec.comp)
				end
				if not ok then
					return nil,"Cannot embed "..rec.lib.."/"..rec.comp..": "..tostring(msg)
				end
			end
		end
	end
	local cnvobj = self.cnvobj
	return self.undo:group(function()
		local nPorts = #cnvobj.drawn.port
		local items,IDMAP
		if interactive then
			local res = table.pack(cnvobj:load(clip.drawing,nil,nil,clip.x,clip.y,true))
			if not res[1] then
				return nil,"Cannot paste: "..tostring(res[2])
			end
			items,IDMAP = res[res.n-1],res[res.n]
		else
			local ok
			ok,items,IDMAP = cnvobj:load(clip.drawing,x,y,clip.x,clip.y)
			if not ok then
				return nil,"Cannot paste: "..tostring(items)
			end
		end
		local newId = {}	-- id in the clip -> id on the canvas
		for new,old in pairs(IDMAP) do
			newId[old] = new
		end
		for k,pid in ipairs(clip.ports) do
			newId[pid] = cnvobj.drawn.port[nPorts + k].id
		end
		local insts = {}
		local pastedId = {}		-- the copied instance's id -> the pasted one's
		for _,r in ipairs(clip.instances) do
			local rec = tu.copyTable(r,{},true)
			rec.id = "I"..self.nextId
			pastedId[r.id] = rec.id
			self.nextId = self.nextId + 1
			local objs,conns,shapes = {},{},{}
			for _,id in ipairs(rec.objs) do
				if newId[id] then
					objs[#objs + 1] = newId[id]
					shapes[#shapes + 1] = cnvobj:getObjFromID(newId[id])
				end
			end
			for _,id in ipairs(rec.conns) do
				if newId[id] then
					conns[#conns + 1] = newId[id]
				end
			end
			rec.objs,rec.conns = objs,conns
			for _,p in ipairs(rec.ports) do
				p.id = newId[p.id]
			end
			if #shapes > 1 then
				cnvobj:groupObjects(shapes)
			end
			local inst = newInstance(self,rec)
			register(self,inst)
			recordRegister(self,inst,true)
			insts[#insts + 1] = inst
		end
		-- the pasted slots attached to a part copied with them: attached to the pasted part
		for _,o in ipairs(items or {}) do
			if isSlot(o) then
				local a = o.data.slot.attach
				if type(a) == "table" and (pastedId[a.id or false] or pastedId[a.inst or false]) then
					a = tu.copyTable(a,{},true)
					if a.id then a.id = pastedId[a.id] or a.id end
					if a.inst then a.inst = pastedId[a.inst] or a.inst end
					o.data.slot = {n = o.data.slot.n,attach = a}
				end
			end
		end
		for _,inst in ipairs(insts) do
			inst:updateTexts()
			R.events.emit("placed",self,inst,{pasted = true})
		end
		self:updateSlots()
		self.dirty = true
		cnvobj:refresh()
		return insts,items
	end)
end

-- The visual attributes of an item (an object, a segment or a connector) to restore later: a copy of its own vattr
local function attrOf(item)
	return item.vattr and tu.copyTable(item.vattr,{},true) or false
end

local function setAttr(cnvobj,item,isSeg,vattr)
	if not vattr then
		item.vattr = nil
		cnvobj.attributes.visualAttr[item] = nil
		return true
	end
	if isSeg then
		return cnvobj.setSegVisualAttr(cnvobj,item,vattr,-1)
	end
	return cnvobj.setObjVisualAttr(cnvobj,item,vattr,-1)
end

-- Change the look of items: lua-gl objects (shapes, texts, labels), wire segments {conn=, seg=<index>} and
-- connectors. changes: {color = {r,g,b}, width = <line width>, lineStyle = <cnvobj.GRAPHICS.CONTINUOUS, DASHED, ...>,
-- fillStyle = <cnvobj.GRAPHICS.SOLID, HOLLOW, ...>, size = <text size>, typeface = <font name>} or reset = true for the
-- default look. Each item takes the fields that apply to it (the color is the line, fill or text color). One undo
-- step. Returns the number of items changed or nil,msg
function Schematic:setAttributes(items,changes)
	local cnvobj = self.cnvobj
	local done = {}
	for _,it in ipairs(items) do
		local item,isSeg = it,false
		if it.conn and it.seg then
			item = type(it.seg) == "number" and it.conn.segments[it.seg] or it.seg
			isSeg = true
		elseif it.segments then
			isSeg = true
		end
		if item then
			local new = false
			if not changes.reset then
				new = tu.copyTable((cnvobj:getVisualAttr(item)),{},true)
				local kind = new.typeface and "text" or new.bopa and "filled" or "line"
				if changes.color then new.color = {changes.color[1],changes.color[2],changes.color[3]} end
				if kind == "line" then
					new.width = changes.width or new.width
					if changes.lineStyle and tu.inArray(LGLC.LINESTYLES,changes.lineStyle) then
						new.style = changes.lineStyle
					end
				elseif kind == "filled" then
					if changes.fillStyle and tu.inArray(LGLC.FILLSTYLES,changes.fillStyle) then
						new.style = changes.fillStyle
					end
				else
					new.size = changes.size or new.size
					new.typeface = changes.typeface or new.typeface
				end
			end
			done[#done + 1] = {item = item,isSeg = isSeg,old = attrOf(item),new = new}
		end
	end
	if #done == 0 then
		return 0
	end
	for _,d in ipairs(done) do
		local ok,msg = self.undo:without(setAttr,cnvobj,d.item,d.isSeg,d.new)
		if not ok then
			for _,u in ipairs(done) do
				if u == d then break end
				self.undo:without(setAttr,cnvobj,u.item,u.isSeg,u.old)
			end
			return nil,msg
		end
	end
	local function apply(which)
		for _,d in ipairs(done) do
			self.undo:without(setAttr,cnvobj,d.item,d.isSeg,d[which])
		end
		self.dirty = true
		cnvobj:refresh()
	end
	local back
	back = function()
		apply("old")
		return function()
			apply("new")
			return back
		end
	end
	self.undo:func(back)
	self.dirty = true
	cnvobj:refresh()
	return #done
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

-- Add a net label at x,y. Returns the TEXT object. (Kind "port" adds a port: Schematic:addPort, returning the port)
function Schematic:label(name,x,y,kind)
	if kind == "port" then
		return self:addPort(name,x,y)
	end
	local d = {text = name,label = true}
	local o,msg = self.cnvobj:drawObj("TEXT",{{x = x,y = y}},d)
	if not o then
		return nil,msg
	end
	self.dirty = true
	self.cnvobj:refresh()
	return o
end

------------------------------------------------------------------------------------------------------------------------
-- Ports (pins): named lua-gl ports, the same in drawings (the pins of a symbol) and schematics (the ports of the
-- schematic: the named ports of no instance). A port is carried by its graphic (lua-gl gives every port one shape:
-- port.obj): the pin graphic of the settings (config.pin), drawn with data.pinGraphic, or a shape of the drawing. Its
-- name is shown by a TEXT with data.portName (grouped with the graphic), which can be hidden (port.nameHidden).

local PINSHAPES = {square = "FILLEDRECT",box = "RECT",dot = "FILLEDELLIPSE",circle = "ELLIPSE"}
local DIRECTIONS = {right = {1,0},left = {-1,0},up = {0,-1},down = {0,1}}
local TURNS = {right = "down",down = "left",left = "up",up = "right"}

-- The pin graphic settings (config.pin, or spec when given) with their defaults
function pinSettings(spec)
	local p = spec or R.config.pin or {}
	return {
		graphic = p.graphic or "line",
		length = tonumber(p.length) or 20,
		direction = DIRECTIONS[p.direction] and p.direction or "right",
		size = tonumber(p.size) or 2,
		onShape = p.onShape and true or false,
		showName = p.showName ~= false,
	}
end

-- Turn the pin line of the settings (right, down, left, up). Returns the new direction
function turnPin()
	R.config.pin = R.config.pin or {}
	R.config.pin.direction = TURNS[pinSettings().direction]
	return R.config.pin.direction
end

-- Draw the pin graphic of the settings (or of spec) for a pin at x,y. Returns the object, or nil (graphic "none")
local function drawPinGraphic(cnvobj,x,y,spec)
	local p = pinSettings(spec)
	local snap = cnvobj.grid.snapGrid
	cnvobj.grid.snapGrid = false	-- sizes that are not on the grid stay as they are
	local o
	if p.graphic == "line" then
		local d = DIRECTIONS[p.direction]
		o = cnvobj:drawObj("LINE",{{x = x,y = y},{x = x+d[1]*p.length,y = y+d[2]*p.length}},{pinGraphic = true})
	elseif PINSHAPES[p.graphic] then
		o = cnvobj:drawObj(PINSHAPES[p.graphic],{{x = x-p.size,y = y-p.size},{x = x+p.size,y = y+p.size}},
			{pinGraphic = true})
	end
	cnvobj.grid.snapGrid = snap
	return o
end

-- The name TEXT of a port: a TEXT with data.portName and the port's name, the nearest to the port. nil if hidden
function Schematic:portText(port)
	local best,bd
	for _,o in ipairs(self.cnvobj.drawn.obj) do
		if o.shape == "TEXT" and type(o.data) == "table" and o.data.portName and o.data.text == port.name then
			local d = (o.x[1]-port.x)^2 + (o.y[1]-port.y)^2
			if not bd or d < bd then
				best,bd = o,d
			end
		end
	end
	return best
end

-- Where the name text of a port goes: above a horizontal pin line, beside a vertical one, else above right of the
-- port (y grows upwards on the screen)
local function portTextPlace(port)
	local o = port.obj
	if o and o.shape == "LINE" and #o.x == 2 then
		if o.y[1] == o.y[2] then
			return math.min(o.x[1],o.x[2])+2,o.y[1]+4
		elseif o.x[1] == o.x[2] then
			return o.x[1]+3,math.floor((o.y[1]+o.y[2])/2)
		end
	end
	return port.x+4,port.y+4
end

-- Group the object o with member: o joins the group node member is in, or a new group of the two
local function joinGroupOf(c,o,member)
	if member.group then
		local path = c:getGroupPath(member)
		c:groupObjects({o},path[#path-1])
	else
		c:groupObjects({member,o})
	end
end

-- Put the name text of port (grouped with its graphic). Returns the text
local function addPortText(self,port)
	local c = self.cnvobj
	local tx,ty = portTextPlace(port)
	local snap = c.grid.snapGrid
	c.grid.snapGrid = false
	local t = c:drawObj("TEXT",{{x = tx,y = ty}},{text = port.name,portName = true})
	c.grid.snapGrid = snap
	if t and port.obj then
		joinGroupOf(c,t,port.obj)
	end
	return t
end

-- Add a port named name at x,y, carried by the shape on (opts.on) or by the pin graphic of the settings, with its
-- name text (unless the settings hide names: pin.showName = false). One undo step. Returns the lua-gl port or nil,msg
function Schematic:addPort(name,x,y,opts)
	opts = opts or {}
	if type(name) ~= "string" or name == "" then
		return nil,"A port needs a name"
	end
	local c = self.cnvobj
	local port,msg
	self.undo:group(function()
		local target = opts.on or drawPinGraphic(c,x,y)
		if not target then
			msg = "No shape to carry the port (the pin graphic is none: click on a shape)"
			return
		end
		port,msg = c:addPort(x,y,target.id)
		if not port then
			return
		end
		port.name = name
		if pinSettings().showName and not opts.noText then
			addPortText(self,port)
		else
			port.nameHidden = true
		end
	end)
	if not port then
		return nil,msg or "Cannot put a port at "..x..","..y
	end
	self.dirty = true
	c:refresh()
	return port
end

-- The ports of the document itself: in a drawing all its named ports, in a schematic the named ports of no instance.
-- {port=, name=}, in drawing order
function Schematic:ports()
	local own = {}
	for _,inst in ipairs(self:instances()) do
		for _,p in ipairs(inst.portIds) do
			if p.id then own[p.id] = true end
		end
	end
	local out = {}
	for _,p in ipairs(self.cnvobj.drawn.port) do
		if p.name and not own[p.id] then
			out[#out + 1] = {port = p,name = p.name}
		end
	end
	return out
end

-- The ports an object stands for: those it carries, and for a port's name text that port
function Schematic:portsOf(obj)
	local out = {}
	for _,p in ipairs(obj.port or {}) do
		out[#out + 1] = p
	end
	if obj.shape == "TEXT" and type(obj.data) == "table" and obj.data.portName then
		for _,e in ipairs(self:ports()) do
			if self:portText(e.port) == obj and not tu.inArray(out,e.port) then
				out[#out + 1] = e.port
			end
		end
	end
	return out
end

-- Show or hide the name text of a port (like a property text). One undo step
function Schematic:showPortName(port,on)
	local t = self:portText(port)
	if on and not t then
		self.undo:group(function()
			addPortText(self,port)
			port.nameHidden = nil
		end)
	elseif not on and t then
		if port.obj == t then
			return nil,"The name of "..port.name.." carries the port: change its graphic first (Edit > Pin > Change the graphic)"
		end
		self.undo:group(function()
			self.cnvobj:removeObj(t)
			port.nameHidden = true
		end)
	end
	self.dirty = true
	self.cnvobj:refresh()
	return true
end

-- Rename a port and its name text. One undo step
function Schematic:renamePort(port,name)
	if type(name) ~= "string" or name == "" then
		return nil,"A port needs a name"
	end
	local t = self:portText(port)
	local old = port.name
	if old == name then
		return true
	end
	local function set(v)
		port.name = v
		if t then t.data.text = v end
		self.dirty = true
		self.cnvobj:refresh()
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
	return true
end

-- Give a port the pin graphic of the settings (or of spec: {graphic=, length=, direction=, size=}) in place of the one
-- it has (a pin graphic is deleted; a shape of the drawing stays). Its name, name text and connections stay. One undo
-- step. Returns the new lua-gl port
function Schematic:changePortGraphic(port,spec)
	local c = self.cnvobj
	local name,hidden,x,y,old = port.name,port.nameHidden,port.x,port.y,port.obj
	local text = self:portText(port)
	local np,msg
	self.undo:group(function()
		local g = drawPinGraphic(c,x,y,spec)
		if not g then
			msg = "The pin graphic is none: a port needs a shape"
			return
		end
		c:removePort(port)
		np,msg = c:addPort(x,y,g.id)
		if not np then
			return
		end
		np.name,np.nameHidden = name,hidden
		if old and type(old.data) == "table" and old.data.pinGraphic and #(old.port or {}) == 0 then
			c:removeObj(old)
		end
		if text then
			-- the name text stays (also when it was the carrier: an old port label) and joins the new graphic
			joinGroupOf(c,g,text)
		elseif not hidden then
			addPortText(self,np)
		end
	end)
	if not np then
		return nil,msg
	end
	self.dirty = true
	c:refresh()
	return np
end

-- The labels and ports of the schematic: {obj=, name=, x=, y=, port=<boolean>}
function Schematic:labels()
	local out = {}
	for _,o in ipairs(self.cnvobj.drawn.obj) do
		if o.shape == "TEXT" and type(o.data) == "table" and (o.data.label or o.data.hierPort) then
			local x,y = anchorOf(o)
			out[#out + 1] = {obj = o,name = o.data.text,x = x,y = y,port = o.data.hierPort or false}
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

-- The nets: the ports joined by wires (connectors), by touching and by names (doc/Plan.md 19). Names come from labels
-- and from the ports of the schematic (named ports of no instance); a name may be a bus (rigeda.netnames).
-- Each connector is cut into stretches, its branches between junctions (points where 3 or more segment ends meet).
-- A label names the stretches its anchor is on, a port of the schematic those it is on. A stretch without a name
-- takes the names around its unnamed region (the unnamed stretches joined at junctions), less the names inside a
-- wider one of them: a bus and its own members around a region make it the bus. Stretches meeting at a junction join
-- unless their names have different widths (a bus and its tap). Equal names join wherever they are (D[3] is D3).
-- A group whose names are all buses of the same width is a bus; its signals (by position, across its names) are nets.
-- Every other group is a net; one whose names have different widths has mixed = true (for the plugins to report).
-- Returns nets, buses. Each net:
-- {number=, properties={name=}, ports=<Port>, otherPorts=<lua-gl ports of no instance>, wires=<connectors>,
--  segments=<the wire segments>, labels=<its names: the signals of its labels and its buses' signals>,
--  hierPorts=<names of the schematic's ports on it>, names=<all its names, when several>, mixed=,
--  buses=<{bus=, index=}: the buses it is a signal of>}.
-- Each bus: {name=, names=<its names>, signals=<the signals of name>, nets=<the net of each signal>, ports=,
--  otherPorts=, wires=, segments=, hierPorts=} (ports, segments, ... as for nets).
-- Unconnected ports are nets of their own. Sends netsComputed(sch, nets, buses) before returning them.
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
	local function onSegment(s,x,y)
		local x1,y1,x2,y2 = s.start_x,s.start_y,s.end_x,s.end_y
		if (x2-x1)*(y-y1) ~= (y2-y1)*(x-x1) then
			return false
		end
		return x >= math.min(x1,x2) and x <= math.max(x1,x2) and y >= math.min(y1,y2) and y <= math.max(y1,y2)
	end

	-- Stretches
	local stretches = {}	-- all of them, in connector order
	local stretchesOf = {}	-- conn -> its stretches
	local junctionsOf = {}	-- conn -> array of {stretches meeting at a junction}
	for _,c in ipairs(drawn.conn) do
		local segs = c.segments
		local ends,keys = {},{}		-- "x,y" -> segment indices ending there; the keys in order
		for i,s in ipairs(segs) do
			for _,k in ipairs({s.start_x..","..s.start_y,s.end_x..","..s.end_y}) do
				if not ends[k] then
					ends[k] = {}
					keys[#keys + 1] = k
				end
				ends[k][#ends[k] + 1] = i
			end
		end
		local sp = {}
		for i = 1,#segs do
			sp[i] = i
		end
		local function sfind(i)
			while sp[i] ~= i do
				sp[i] = sp[sp[i]]
				i = sp[i]
			end
			return i
		end
		for _,k in ipairs(keys) do
			local list = ends[k]
			if #list == 2 then
				local a,b = sfind(list[1]),sfind(list[2])
				if a ~= b then
					sp[b] = a
				end
			end
		end
		local mine,byRoot,of = {},{},{}
		for i = 1,#segs do
			local r = sfind(i)
			if not byRoot[r] then
				byRoot[r] = {conn = c,segs = {},names = {}}
				mine[#mine + 1] = byRoot[r]
			end
			byRoot[r].segs[#byRoot[r].segs + 1] = segs[i]
			of[i] = byRoot[r]
		end
		if #segs == 0 then	-- a connector joining two ports on top of each other
			mine[1] = {conn = c,segs = {},names = {}}
		end
		local juncs = {}
		for _,k in ipairs(keys) do
			local list = ends[k]
			if #list > 2 then
				local at = {}
				for _,i in ipairs(list) do
					if not tu.inArray(at,of[i]) then
						at[#at + 1] = of[i]
					end
				end
				juncs[#juncs + 1] = at
			end
		end
		for _,st in ipairs(mine) do
			stretches[#stretches + 1] = st
			parent[st] = st
		end
		stretchesOf[c] = mine
		junctionsOf[c] = juncs
	end
	-- The stretches a point is on
	local function stretchesAt(x,y,conns)
		local out = {}
		for _,c in ipairs(conns or drawn.conn) do
			for _,st in ipairs(stretchesOf[c] or {}) do
				if #st.segs == 0 then
					local p = c.port[1]
					if p and p.x == x and p.y == y then
						out[#out + 1] = st
					end
				else
					for _,s in ipairs(st.segs) do
						if onSegment(s,x,y) then
							out[#out + 1] = st
							break
						end
					end
				end
			end
		end
		return out
	end

	-- Ports join the stretches they are on
	for _,p in ipairs(drawn.port) do
		parent[p] = p
	end
	for _,c in ipairs(drawn.conn) do
		for _,p in ipairs(c.port) do
			if parent[p] then
				local on = stretchesAt(p.x,p.y,{c})
				if #on == 0 then
					on = {stretchesOf[c][1]}
				end
				for _,st in ipairs(on) do
					union(st,p)
				end
			end
		end
	end
	-- Labels join the stretches and ports at their anchor and name those stretches; the ports of the schematic name
	-- the stretches they are on
	local labels = self:labels()
	for _,l in ipairs(labels) do
		parent[l] = l
		for _,st in ipairs(stretchesAt(l.x,l.y)) do
			union(st,l)
			if not tu.inArray(st.names,l.name) then
				st.names[#st.names + 1] = l.name
			end
		end
		for _,p in ipairs(cnvobj:getPortFromXY(l.x,l.y) or {}) do
			if p.x == l.x and p.y == l.y then
				union(p,l)
			end
		end
	end
	local own = self:ports()
	for _,e in ipairs(own) do
		for _,c in ipairs(e.port.conn or {}) do
			for _,st in ipairs(stretchesAt(e.port.x,e.port.y,{c})) do
				if not tu.inArray(st.names,e.name) then
					st.names[#st.names + 1] = e.name
				end
			end
		end
	end

	-- Names: widths, keys (equal signal lists join), the common width of a set (nil when mixed or empty)
	local widthCache = {}
	local function width(name)
		if not widthCache[name] then
			widthCache[name] = netnames.width(name)
		end
		return widthCache[name]
	end
	local function key(name)
		return table.concat(netnames.signals(name),"\0")
	end
	local function commonWidth(names)
		local w
		for _,n in ipairs(names) do
			if w and width(n) ~= w then
				return nil
			end
			w = width(n)
		end
		return w
	end
	-- The names of an unnamed region: those around it less the ones inside a wider one of them
	local function resolve(around)
		local out = {}
		for _,n in ipairs(around) do
			local inside
			for _,m in ipairs(around) do
				if width(m) > width(n) and netnames.contains(m,n) then
					inside = true
					break
				end
			end
			if not inside then
				out[#out + 1] = n
			end
		end
		return out
	end
	-- Join the stretches of each connector at its junctions
	for _,c in ipairs(drawn.conn) do
		local mine = stretchesOf[c]
		local nb = {}
		for _,at in ipairs(junctionsOf[c]) do
			for _,a in ipairs(at) do
				nb[a] = nb[a] or {}
				for _,b in ipairs(at) do
					if a ~= b and not tu.inArray(nb[a],b) then
						nb[a][#nb[a] + 1] = b
					end
				end
			end
		end
		local eff,seen = {},{}
		for _,st in ipairs(mine) do
			if #st.names > 0 then
				eff[st] = st.names
			end
		end
		for _,st in ipairs(mine) do
			if not eff[st] and not seen[st] then
				local region,around,stack = {},{},{st}
				seen[st] = true
				while #stack > 0 do
					local s = table.remove(stack)
					region[#region + 1] = s
					for _,n in ipairs(nb[s] or {}) do
						if #n.names > 0 then
							for _,name in ipairs(n.names) do
								if not tu.inArray(around,name) then
									around[#around + 1] = name
								end
							end
						elseif not seen[n] then
							seen[n] = true
							stack[#stack + 1] = n
						end
					end
				end
				local names = resolve(around)
				for _,s in ipairs(region) do
					eff[s] = names
				end
			end
		end
		for _,at in ipairs(junctionsOf[c]) do
			for i = 2,#at do
				for j = 1,i-1 do
					local wa,wb = commonWidth(eff[at[i]]),commonWidth(eff[at[j]])
					if not (wa and wb and wa ~= wb) then
						union(at[i],at[j])
					end
				end
			end
		end
	end
	-- Equal names join
	local byName = {}
	local function nameJoins(name,x)
		local k = key(name)
		if byName[k] then
			union(byName[k],x)
		else
			byName[k] = x
		end
	end
	for _,l in ipairs(labels) do
		nameJoins(l.name,l)
	end
	for _,e in ipairs(own) do
		nameJoins(e.name,e.port)
	end

	-- The names of each group, and which groups are buses
	local groupNames = {}	-- root -> array of names
	local function addName(x,name)
		local r = find(x)
		groupNames[r] = groupNames[r] or {}
		if not tu.inArray(groupNames[r],name) then
			groupNames[r][#groupNames[r] + 1] = name
		end
	end
	for _,l in ipairs(labels) do
		addName(l,l.name)
	end
	for _,e in ipairs(own) do
		addName(e.port,e.name)
	end
	local isBus = {}		-- root -> true
	for r,names in pairs(groupNames) do
		table.sort(names)
		local w = commonWidth(names)
		if w and w > 1 then
			isBus[r] = true
		end
	end

	-- Signals: the groups that are not buses, joined by the signals buses alias (D[7:0] with A[7:0]: D3 is A3)
	local parent2 = {}
	local function find2(x)
		if not parent2[x] then
			parent2[x] = x
		end
		while parent2[x] ~= x do
			parent2[x] = parent2[parent2[x]]
			x = parent2[x]
		end
		return x
	end
	local function union2(a,b)
		a,b = find2(a),find2(b)
		if a ~= b then
			parent2[b] = a
		end
	end
	local sigEl = {}	-- signal -> the group of no bus named by it, or a table standing for it
	local function signalOf(s)
		if not sigEl[s] then
			sigEl[s] = {signal = s}
		end
		return sigEl[s]
	end
	for r,names in pairs(groupNames) do
		if not isBus[r] then
			for _,n in ipairs(names) do
				local s = netnames.signal(n)
				if s or width(n) == 1 then
					union2(r,signalOf(s or n))
				end
			end
		end
	end
	local busRoots = {}
	for r in pairs(isBus) do
		busRoots[#busRoots + 1] = r
	end
	for _,r in ipairs(busRoots) do
		local names = groupNames[r]
		local first = netnames.signals(names[1])
		for k = 2,#names do
			for i,s in ipairs(netnames.signals(names[k])) do
				union2(signalOf(first[i]),signalOf(s))
			end
		end
	end

	-- Nets and buses, in the order of the ports, the stretches and the labels
	local nets,netOf,buses,busOf = {},{},{},{}
	local function netFor2(r2)
		if not netOf[r2] then
			netOf[r2] = newNet(self,#nets + 1)
			netOf[r2].segments = {}
			netOf[r2].buses = {}
			nets[#nets + 1] = netOf[r2]
		end
		return netOf[r2]
	end
	local function busFor(r)
		if not busOf[r] then
			local names = groupNames[r]
			local b = {kind = "bus",name = names[1],names = names,signals = netnames.signals(names[1]),nets = {},
				ports = {},otherPorts = {},wires = {},segments = {},hierPorts = {}}
			busOf[r] = b
			buses[#buses + 1] = b
		end
		return busOf[r]
	end
	local function itemFor(x)
		local r = find(x)
		if isBus[r] then
			return busFor(r)
		end
		return netFor2(find2(r))
	end
	local function addNew(list,v)
		if not tu.inArray(list,v) then
			list[#list + 1] = v
		end
	end
	local portOf = {}
	for _,inst in ipairs(self:instances()) do
		for _,p in ipairs(inst:ports()) do
			portOf[p.id] = p
		end
	end
	for _,p in ipairs(drawn.port) do
		local n = itemFor(p)
		if portOf[p.id] then
			n.ports[#n.ports + 1] = portOf[p.id]
		else
			n.otherPorts[#n.otherPorts + 1] = p
		end
	end
	for _,st in ipairs(stretches) do
		local n = itemFor(st)
		addNew(n.wires,st.conn)
		for _,s in ipairs(st.segs) do
			n.segments[#n.segments + 1] = s
		end
	end
	for _,l in ipairs(labels) do
		local n = itemFor(l)
		if l.port then
			addNew(n.hierPorts,l.name)
		end
	end
	for _,e in ipairs(own) do
		addNew(itemFor(e.port).hierPorts,e.name)
	end
	-- The names of the nets: the signals of their groups' names (a malformed name as written) and of their buses
	for r,names in pairs(groupNames) do
		if not isBus[r] then
			local n = netFor2(find2(r))
			for _,name in ipairs(names) do
				addNew(n.labels,netnames.signal(name) or name)
			end
			if not commonWidth(names) then
				n.mixed = true
			end
		end
	end
	table.sort(buses,function(a,b) return a.name < b.name end)
	for _,b in ipairs(buses) do
		for i,s in ipairs(b.signals) do
			local n = netFor2(find2(signalOf(s)))
			b.nets[i] = n
			n.buses[#n.buses + 1] = {bus = b,index = i}
			addNew(n.labels,s)
			for k = 2,#b.names do
				local other = netnames.signals(b.names[k])[i]
				if other then
					addNew(n.labels,other)
				end
			end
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
	-- Plugins can name the nets labels do not name (a ground symbol), or add properties
	R.events.emit("netsComputed",self,nets,buses)
	return nets,buses
end

-- Net styles (doc/Plan.md 19): how wires look, from the names of their nets. The rules are the library's
-- (library.data.lua netStyles) followed by the application's (config.netStyles), each an array of
--   {match = <glob or array of globs>, bus = <true: buses only, false: plain nets only>, color = {r,g,b},
--    width = <line width>, style = "CONTINUOUS" | "DASHED" | "DOTTED" | "DASH_DOT" | "DASH_DOT_DOT"}
-- A rule applies to a net or a bus when one of its globs (* any text, ? one character; no match: every name) matches
-- one of its names (a net's: its signals and its name, <netPrefix><number> without labels; a bus's: its names) and bus
-- allows it. Each attribute comes from the first rule that applies and gives it (so the library's rules come first
-- and the application's give what they leave). The styles are only display (lua-gl setStyle): a wire's own
-- attributes (Edit > Attributes) come first.

-- The net style rules for a library (default: the current one): its own, then the application's
function netStyleRules(prj)
	prj = prj or R.library()
	local out = {}
	for _,list in ipairs{prj and prj.netStyles or {},R.config.netStyles or {}} do
		for _,r in ipairs(list) do
			out[#out + 1] = r
		end
	end
	return out
end

local globCache = {}
local function globPattern(g)
	if not globCache[g] then
		globCache[g] = "^"..g:gsub("[%^%$%(%)%%%.%[%]%+%-]","%%%0"):gsub("%*",".*"):gsub("%?",".").."$"
	end
	return globCache[g]
end

local STYLES = {CONTINUOUS = true,DASHED = true,DOTTED = true,DASH_DOT = true,DASH_DOT_DOT = true}

-- The attributes the rules give a net or bus with names (bus: true for a bus), or nil. cache: key -> attributes
local function styleFor(rules,names,bus,cache)
	local hit = {}
	for i,r in ipairs(rules) do
		if type(r) == "table" and (r.bus == nil or (r.bus and true or false) == bus) then
			local globs = r.match
			if type(globs) == "string" then
				globs = {globs}
			end
			local ok = globs == nil
			for _,g in ipairs(globs or {}) do
				for _,n in ipairs(names) do
					if type(g) == "string" and n:match(globPattern(g)) then
						ok = true
						break
					end
				end
				if ok then break end
			end
			if ok then
				hit[#hit + 1] = i
			end
		end
	end
	if #hit == 0 then
		return nil
	end
	local key = table.concat(hit,",")
	if cache[key] == nil then
		local a = {}
		for _,i in ipairs(hit) do
			local r = rules[i]
			if a.color == nil and type(r.color) == "table" and #r.color == 3 then
				a.color = r.color
			end
			if a.width == nil and tonumber(r.width) and tonumber(r.width) > 0 then
				a.width = tonumber(r.width)
			end
			if a.style == nil and type(r.style) == "string" and STYLES[r.style:upper()] then
				a.style = r.style:upper()
			end
		end
		cache[key] = next(a) and a or false
	end
	return cache[key] or nil
end

-- Give the wires of the schematic the looks of the net style rules (nets, buses: from Schematic:nets() when not
-- given). The canvas is refreshed by the caller
function Schematic:applyNetStyles(nets,buses)
	local cnvobj = self.cnvobj
	cnvobj:clearStyles()
	local rules = netStyleRules(self.library)
	if #rules == 0 then
		return
	end
	if not nets then
		nets,buses = self:nets()
	end
	local cache = {}
	local function apply(item,names,bus)
		local a = styleFor(rules,names,bus,cache)
		if a then
			for _,s in ipairs(item.segments or {}) do
				cnvobj:setStyle(s,a)
			end
		end
	end
	for _,n in ipairs(nets) do
		local names = {}
		for _,l in ipairs(n.labels) do
			names[#names + 1] = l
		end
		-- its name: a net without labels is <netPrefix><number>, so * applies to it too
		local nm = tostring(n:name())
		if not tu.inArray(names,nm) then
			names[#names + 1] = nm
		end
		apply(n,names,false)
	end
	for _,b in ipairs(buses or {}) do
		apply(b,b.names,true)
	end
end

-- Write the schematic file. Returns true or nil,msg. sch.modified becomes now, then "saving"(sch) is sent (so a
-- library can update texts that show it) and the file is written
function Schematic:save()
	if self.kind == "drawing" then
		local ok,msg = files.writeFile(self.representation.file,self.cnvobj:save())
		if not ok then
			return nil,msg
		end
		self.dirty = false
		R.events.emit("saved",self)
		return true
	end
	self.modified = os.time()
	R.events.emit("saving",self)
	local t = emptyFile()
	t.created = self.created
	t.modified = self.modified
	-- the annotation slots are written without what an annotator shows in them (doc/Plan.md 23): the parts' empty,
	-- the schematic's own with their markers; a net slot keeps the name of its net (for the schematic placed as a part)
	local shown = {}
	for _,inst in ipairs(self:instances()) do
		for _,sl in ipairs(inst:slots()) do
			shown[sl.obj] = sl.obj.data.text
			sl.obj.data.text = ""
		end
	end
	local own = self:slots()
	local nets
	for _,e in ipairs(own) do
		shown[e.obj] = e.obj.data.text
		if e.attach.kind == "net" and e.obj.data.slot.attach then
			nets = nets or self:nets()
			local tg = self:slotTarget(e,nets)
			e.obj.data.slot.attach.net = tg and tg.name or nil
		end
		e.obj.data.text = slotMarkerOf(e.obj.data.slot,self)
	end
	t.drawing = self.cnvobj:save()
	for o,txt in pairs(shown) do o.data.text = txt end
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

-- Undo the last change (as Edit > Undo)
function Schematic:undoLast()
	return self.undo:undo()
end

-- Redo the last change undone (as Edit > Redo)
function Schematic:redoLast()
	return self.undo:redo()
end

-- The right click menu of an item that is not an instance (editor.hit's item: a wire {kind = "wire", conn =, seg =}, a
-- label, a shape {obj =} ..., with x, y where it was clicked): for a slot of the document the core's (attach it again),
-- then what the itemMenu listeners put in it. Each item: {label =, action = function(item) end} (label "-": a separator)
function Schematic:itemMenu(item)
	local items = {}
	-- a slot of the document: attach it again
	local o = item.obj
	if o and isSlot(o) and not self:instanceOfObject(o) then
		local a = slotAttach(o.data.slot)
		items[#items + 1] = {label = "Annotation slot "..slotMarkerOf(o.data.slot,self)..": attach to what it is on",
			action = function()
				local ok,msg = self:setSlotAttach(o)
				if not ok then R.report("error",msg) end
			end}
		if a.kind ~= "drawing" then
			items[#items + 1] = {label = "Annotation slot: attach to the drawing",action = function()
				local ok,msg = self:setSlotAttach(o,{kind = "drawing"})
				if not ok then R.report("error",msg) end
			end}
		end
	end
	R.gui.collectItems("itemMenu",items,item,items)
	return items
end

-- The net at x,y: the net of a wire segment through that point, else of a port there; nil if none
function Schematic:netAt(x,y)
	return netAtIn(self:nets(),x,y)
end

-- The right click menu of an instance: the core's items, then whatever the contextMenu listeners do to the list.
-- Each item: {id=, label=, action=function(inst) end, path=, checked=, radio=} (rigeda.gui.contextItems); an item a
-- plugin adds is marked with it (owner =, ownerTitle =): it goes in the plugin's submenu unless it gives a path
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
	if inst:descend() then
		table.insert(items,1,{id = "descend",label = "Descend",action = function(i)
			-- the block is reached through this instance: its values (back annotation) are this copy's. A schematic
			-- with changes asks first (rigeda.leaveAsker)
			local s,msg = R.descend(i)
			if not s and msg ~= "Cancelled" then R.report("error",tostring(msg)) end
		end})
	end
	-- menu.lua of the part's library folder, then of its component's folder: function(inst, items, rigeda) changes the
	-- items (run in the library's environment)
	local c = inst:component()
	if c then
		local libFolder = c.library and c.library.folder
		for _,file in ipairs{libFolder and files.join(libFolder,"menu.lua") or false,files.join(c.folder,"menu.lua")} do
			if file and files.isFile(file) then
				local env = setmetatable({},{__index = c.library and c.library:env() or _G})
				local chunk,msg = loadfile(file,"t",env)
				local ok,f = false,msg
				if chunk then ok,f = pcall(chunk) end
				if ok and type(f) == "function" then
					ok,msg = pcall(f,inst,items,R)
					if not ok then R.report("error",file..": "..tostring(msg)) end
				elseif not ok then
					R.report("error",file..": "..tostring(f))
				end
			end
		end
	end
	return R.gui.collectItems("contextMenu",items,inst,items)
end

return M
