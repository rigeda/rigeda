-- Properties plugin: a panel with the properties of the selected instance (or of the selected wire's net). Each
-- row is a property: its value, whether the instance shows it on the schematic, and the display format of the text
-- that shows it ($(NAME) is the value).
-- The rows are the reference, the properties the component defines (as its library's code defines them) and
-- the other properties of the instance. Every change is one undo step.
--
-- Plugin functions (rigeda.plugins.get("properties")), usable without a window:
--   rows(inst)                      {{name=, value=, shown=<boolean>, format=, text=<TEXT object>, def=}, ...}
--   setValue(inst, name, value)     "" removes the property ("ref": the reference)
--   setShown(inst, name, on[, format])
--   setFormat(inst, name, format)   changes the text that shows the property (or adds one)
--   addProperty(inst, name, value), removeProperty(inst, name)   (removing also removes its texts)
-- A selected wire or net label shows its net (or bus) instead: its name (editable), its other names, its signals,
-- the buses it is a signal of and its pins.
--   selected()                      what the panel shows: the selected instance, or nil and the wire segment whose
--                                   net it shows
--   netAt(sch, seg)                 the net or bus a wire segment is on, and true for a bus
--   segmentAt(sch, x, y)            a wire segment through x,y (a label's anchor), or nil
--   netRows(sch, seg)               {{name=, value=, edit=<true for the name>}, ...}, and the net or bus
--   setNetName(sch, seg, name)      renames the labels that carry the net's name (one undo step); a net no label
--                                   names gets a label on the segment; "" removes the labels. A name that comes from
--                                   a port of the schematic (rename the port) or from a part (a ground symbol) is not
--                                   changed here. true or nil,msg
-- Anything else selected shows its own rows: a pin (in a symbol: its name, number, type, position; the name editable,
-- and whether it is shown), a text (its text, editable), a shape (its kind, points, look), a group, several items.
--   item()                          what the panel shows when it is no instance and no net: the selection's first
--                                   item, the number of items
--   itemRows(sch, item[, count])    the title and the rows of an editor selection item: {{name=, value=,
--                                   set = function(v) (editable), shown = <boolean>, setShown = function(on)}, ...}
--   setText(sch, obj, text)         a text's text (a property text in a drawing: its format). One undo step
--   setPinField(sch, port, field, value)   in a symbol: a pin's "number" or "type" (one of the library's pin types,
--                                   "" for none) in its component's component.lua; pins that followed the symbol are
--                                   listed from then on. One undo step. true or nil,msg
local name = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Property editor: values of the selected instance and which of them it shows; the selected net, pin, "..
		"text or shape",
	requires = {},
}

local R

local function escape(s)
	return (s:gsub("%p","%%%0"))
end

-- The property texts of inst that show the property pname
local function textsOf(inst,pname)
	local out = {}
	local pat = "%$%("..escape(pname).."%)"
	for _,o in ipairs(inst:propertyTexts()) do
		if o.data.format:find(pat) then
			out[#out + 1] = o
		end
	end
	return out
end

local function defsOf(inst)
	return inst.propertyDefs and inst:propertyDefs() or {}
end

function P.rows(inst)
	local rows = {}
	local function add(pname,value,def)
		local t = textsOf(inst,pname)[1]
		rows[#rows + 1] = {name = pname,value = value,shown = t ~= nil,format = t and t.data.format,text = t,def = def}
	end
	add("ref",inst.ref)
	local done = {ref = true}
	for _,d in ipairs(defsOf(inst)) do
		if not done[d.name] then
			done[d.name] = true
			add(d.name,inst.properties[d.name],d)
		end
	end
	local rest = {}
	for k in pairs(inst.properties) do
		if not done[k] then
			rest[#rest + 1] = k
		end
	end
	table.sort(rest)
	for _,k in ipairs(rest) do
		add(k,inst.properties[k])
	end
	return rows
end

function P.setValue(inst,pname,value)
	if value == "" then
		value = nil
	end
	if pname == "ref" then
		inst:setRef(value)
	else
		inst:setProperty(pname,value)
	end
end

-- The default format of a property: the definition's, else $(NAME)
local function defaultFormat(inst,pname)
	for _,d in ipairs(defsOf(inst)) do
		if d.name == pname and d.format then
			return d.format
		end
	end
	return "$("..pname..")"
end

-- Show a property on the schematic (on: a text with format, default the component's format or "$(NAME)", if it
-- has none yet) or hide it (its texts removed, one undo step). Returns the text shown
function P.setShown(inst,pname,on,format)
	local texts = textsOf(inst,pname)
	if on then
		if #texts == 0 then
			return inst:addText(format or defaultFormat(inst,pname))
		end
		return texts[1]
	end
	return inst.schematic.undo:group(function()
		for _,o in ipairs(texts) do
			inst:removeText(o)
		end
		return true
	end)
end

function P.setFormat(inst,pname,format)
	if not format or format == "" then
		return P.setShown(inst,pname,false)
	end
	local t = textsOf(inst,pname)[1]
	if not t then
		return inst:addText(format)
	end
	return inst:setTextFormat(t,format)
end

-- A new property of an instance (a name of letters, digits and _; value default ""). true, or nil and why
function P.addProperty(inst,pname,value)
	if type(pname) ~= "string" or not pname:match("^[%w_]+$") or pname == "ref" then
		return nil,"A property name has letters, digits and _"
	end
	inst:setProperty(pname,value or "")
	return true
end

-- Remove a property of an instance and the texts that show it (one undo step)
function P.removeProperty(inst,pname)
	return inst.schematic.undo:group(function()
		for _,o in ipairs(textsOf(inst,pname)) do
			inst:removeText(o)
		end
		inst:setProperty(pname,nil)
		return true
	end)
end

------------------------------------------------------------------------------------------------------------------------
-- Nets

local function onSegment(seg,x,y)
	local dx,dy = seg.end_x-seg.start_x,seg.end_y-seg.start_y
	local px,py = x-seg.start_x,y-seg.start_y
	if dx*py-dy*px ~= 0 then return false end
	local t = dx*px+dy*py
	return t >= 0 and t <= dx*dx+dy*dy
end

function P.segmentAt(sch,x,y)
	for _,conn in ipairs(sch.cnvobj.drawn.conn) do
		for _,seg in ipairs(conn.segments) do
			if onSegment(seg,x,y) then
				return seg
			end
		end
	end
end

function P.netAt(sch,seg)
	local nets,buses = sch:nets()
	for _,b in ipairs(buses or {}) do
		for _,sg in ipairs(b.segments) do
			if sg == seg then return b,true end
		end
	end
	for _,n in ipairs(nets) do
		for _,sg in ipairs(n.segments or {}) do
			if sg == seg then return n,false end
		end
	end
end

local function pinNames(item)
	local out = {}
	for _,p in ipairs(item.ports) do
		out[#out + 1] = p:fullName()
	end
	table.sort(out)
	return table.concat(out,", ")
end

function P.netRows(sch,seg)
	local item,isBus = P.netAt(sch,seg)
	if not item then
		return nil
	end
	local rows = {}
	local function add(n,v,edit)
		if v and v ~= "" then
			rows[#rows + 1] = {name = n,value = v,edit = edit}
		end
	end
	if isBus then
		rows[1] = {name = "name",value = item.name,edit = true}
		add("names",#item.names > 1 and table.concat(item.names,", "))
		add("signals",#item.signals.." ("..table.concat(item.signals," ")..")")
	else
		rows[1] = {name = "name",value = item:name(),edit = true}
		add("names",item.names and table.concat(item.names,", "))
		local bs = {}
		for _,bi in ipairs(item.buses or {}) do
			bs[#bs + 1] = bi.bus.name.." #"..bi.index
		end
		add("buses",table.concat(bs,", "))
		add("problem",item.mixed and "names of different widths")
	end
	add("ports",table.concat(item.hierPorts,", "))
	add("pins",pinNames(item))
	return rows,item,isBus
end

local function signalKey(nm)
	return table.concat(R.netnames.signals(nm),"\0")
end

function P.setNetName(sch,seg,new)
	local item,isBus = P.netAt(sch,seg)
	if not item then
		return nil,"The wire is on no net"
	end
	new = (new or ""):match("^%s*(.-)%s*$")
	local old = isBus and item.name or item:name()
	if new == old then
		return true
	end
	-- the labels that carry the name (as signals: D[3] is D3)
	local key = signalKey(old)
	local labels = {}
	for _,l in ipairs(sch:labels()) do
		if not l.port and signalKey(l.name) == key then
			labels[#labels + 1] = l.obj
		end
	end
	if #labels == 0 then
		for _,hp in ipairs(item.hierPorts) do
			if signalKey(hp) == key then
				return nil,"The name "..old.." is the port "..hp.." of the schematic: rename the port"
			end
		end
		-- a name no label gives, from a part (a ground symbol names its net)
		if not isBus and #item.labels == 0 and item.properties.name then
			return nil,"The name "..old.." comes from a part on the net (a ground symbol): it cannot be renamed here"
		end
		if new == "" then
			return true
		end
		-- a label on the segment, at its middle (on the grid when that is still on it)
		local mx,my = (seg.start_x+seg.end_x)/2,(seg.start_y+seg.end_y)/2
		local sx,sy = sch.cnvobj:snap(mx,my)
		if onSegment(seg,sx,sy) then
			mx,my = sx,sy
		end
		local o,msg = sch:label(new,mx,my)
		if not o then
			return nil,msg
		end
		return true
	end
	return sch.undo:group(function()
		for _,o in ipairs(labels) do
			if new == "" then
				sch.cnvobj:removeObj(o)
			else
				sch:renameLabel(o,new)
			end
		end
		return true
	end)
end

------------------------------------------------------------------------------------------------------------------------
-- Panel (wx)

-- What the panel shows: the first instance selected whole, else the net of the first selected wire or net label
-- (nil,seg). An item inside an instance (a group, a shape, a pin, a property text: the clicks after the first) shows
-- itself (itemRows)
function P.selected()
	local editor = require("rigeda.editor")
	for _,s in ipairs(editor.selection) do
		if s.kind == "instance" and s.inst and s.inst:alive() then
			return s.inst
		end
	end
	for _,s in ipairs(editor.selection) do
		if s.inst then return end		-- a part of an instance: itemRows
	end
	local sch = R.schematic()
	if not sch or sch.kind == "drawing" then return end
	for _,s in ipairs(editor.selection) do
		if s.kind == "wire" and s.seg then
			-- the editor's wire items hold the segment's index in its connector
			local seg = type(s.seg) == "number" and s.conn and s.conn.segments[s.seg] or s.seg
			if type(seg) == "table" then return nil,seg end
		elseif s.kind == "label" and s.obj and s.obj.x then
			local seg = P.segmentAt(sch,s.obj.x[1],s.obj.y[1])
			if seg then return nil,seg end
		end
	end
end

-- What the panel shows when the selection has no instance and no net: its first item, and how many there are
function P.item()
	local editor = require("rigeda.editor")
	local sel = editor.selection or {}
	return sel[1],#sel
end

function P.setText(sch,obj,text)
	if type(obj) ~= "table" or obj.shape ~= "TEXT" then return nil,"Not a text" end
	local d = obj.data or {}
	local cnvobj = sch.cnvobj
	local id = obj.id
	local isFormat = d.format ~= nil and sch.kind == "drawing"
	local old = isFormat and d.format or d.text
	if old == text then return true end
	local function set(v)
		local o = cnvobj:getObjFromID(id)
		if o then
			o.data = o.data or {}
			if isFormat then o.data.format = v end
			o.data.text = v
		end
		sch.dirty = true
		cnvobj:refresh()
	end
	set(text)
	local back
	back = function()
		set(old)
		return function()
			set(text)
			return back
		end
	end
	sch.undo:func(back)
	R.events.emit("schematicChanged",sch)
	return true
end

function P.setPinField(sch,portName,field,value)
	local comp = sch and sch.kind == "drawing" and sch.component
	if not comp then return nil,"Pins are changed in a symbol (its drawing)" end
	value = tostring(value or "")
	if field == "type" and value ~= "" then
		local types = comp.library and comp.library:pinTypes() or {}
		local ok = #types == 0
		for _,t in ipairs(types) do if t == value then ok = true end end
		if not ok then
			return nil,value.." is not a pin type of the library "..comp.library.name.." ("..table.concat(types,", ")..")"
		end
	elseif field == "number" then
		if value == "" then return nil,"A pin needs a number" end
	elseif field ~= "type" then
		return nil,"Not a pin field: "..tostring(field)
	end
	local function copy(list)
		if type(list) ~= "table" then return false end
		local out = {}
		for i,p in ipairs(list) do
			out[i] = {}
			for k,v in pairs(p) do out[i][k] = v end
		end
		return out
	end
	local before = copy(comp.manifest.pins)
	local pins = {}
	for _,p in ipairs(comp:pins()) do
		pins[#pins + 1] = {number = tostring(p.number),name = p.name,type = p.type,port = p.port or p.name}
	end
	local pin
	for _,p in ipairs(pins) do
		if p.port == portName or (not pin and p.name == portName) then pin = p end
	end
	if not pin then return nil,"The component has no pin "..tostring(portName) end
	if field == "number" then
		for _,p in ipairs(pins) do
			if p ~= pin and p.number == value then return nil,"Pin number "..value.." is "..tostring(p.name).."'s" end
		end
		pin.number = value
	else
		pin.type = value ~= "" and value or nil
	end
	local ok,msg = comp:setFields({pins = pins})
	if not ok then return nil,msg end
	local after = copy(pins)
	local back
	back = function()
		comp:setFields({pins = copy(before)})
		return function()
			comp:setFields({pins = copy(after)})
			return back
		end
	end
	sch.undo:func(back)
	return true
end

local SHAPES = {LINE = "Line",RECT = "Rectangle",FILLEDRECT = "Filled rectangle",BLOCKINGRECT = "Blocking rectangle",
	ELLIPSE = "Ellipse",FILLEDELLIPSE = "Filled ellipse",ARC = "Arc",FILLEDARC = "Sector",TEXT = "Text",IMAGE = "Picture"}

local function points(o)
	local t = {}
	for k = 1,#(o.x or {}) do t[#t + 1] = o.x[k]..","..o.y[k] end
	return table.concat(t,"  ")
end

-- The look of an object, as words: line color, width, style; fill; text size and font
local function look(sch,o)
	local ok,a = pcall(sch.cnvobj.getVisualAttr,sch.cnvobj,o)
	if not ok or type(a) ~= "table" then return nil end
	local parts = {}
	if type(a.color) == "table" then parts[#parts + 1] = "color "..table.concat(a.color,",") end
	if a.width then parts[#parts + 1] = "width "..a.width end
	if a.size then parts[#parts + 1] = "size "..a.size end
	if a.typeface then parts[#parts + 1] = a.typeface end
	return #parts > 0 and table.concat(parts,", ") or nil
end

function P.itemRows(sch,item,count)
	local rows = {}
	local function row(rname,value,set) rows[#rows + 1] = {name = rname,value = value,set = set} end
	if not sch or not item then return "Nothing selected",rows end
	if count and count > 1 then
		local kinds = {}
		for _,it in ipairs(require("rigeda.editor").selection or {}) do
			local k = it.kind == "object" and it.obj and (SHAPES[it.obj.shape] or it.obj.shape) or it.kind
			kinds[k] = (kinds[k] or 0) + 1
		end
		local names = {}
		for k in pairs(kinds) do names[#names + 1] = k end
		table.sort(names)
		for _,k in ipairs(names) do row(k,kinds[k]) end
		return count.." items selected",rows
	end
	local cnvobj = sch.cnvobj
	local of = item.inst and ("  (of "..(item.inst.ref or item.inst.id)..")") or ""
	if item.kind == "group" then
		local objs = cnvobj:getNodeObjects(item.node)
		local kinds,ports = {},0
		for _,o in ipairs(objs) do
			local k = SHAPES[o.shape] or o.shape
			kinds[k] = (kinds[k] or 0) + 1
			ports = ports + #(o.port or {})
		end
		local names = {}
		for k in pairs(kinds) do names[#names + 1] = k end
		table.sort(names)
		for _,k in ipairs(names) do row(k,kinds[k]) end
		if ports > 0 then row("Pins",ports) end
		return "Group of "..#objs.." items"..of,rows
	end
	local o = item.obj
	if not o then return "Nothing to show",rows end
	-- a pin (in a symbol: the object that carries a port, or a port's name text)
	local ports = sch:portsOf(o)
	if #ports == 1 and item.inst then
		-- a pin of a placed part: as its symbol has it (read only), and the net it is on
		local p,inst = ports[1],item.inst
		row("Name",p.name)
		for _,d in ipairs(inst:pins()) do
			if d.portName == p.name then
				row("Number",d.number)
				row("Type",d.type)
			end
		end
		local ip = inst:port(p.name)
		local net = ip and ip:net()
		local alone = not net or (#(net.ports or {}) <= 1 and #(net.segments or {}) == 0)
		row("Net",alone and "(not connected)" or net:name())
		row("Position",p.x..","..p.y)
		return "Pin "..p.name..of,rows
	end
	if #ports == 1 then
		local p = ports[1]
		row("Name",p.name,function(v) return sch:renamePort(p,v) end)
		rows[#rows].shown = sch:portText(p) ~= nil
		rows[#rows].setShown = function(on) return sch:showPortName(p,on) end
		local comp = sch.kind == "drawing" and sch.component
		for _,d in ipairs(comp and comp:pins() or {}) do
			if d.port == p.name or (not d.port and d.name == p.name) then
				-- its number and type: in the component's component.lua (the type one of the library's)
				row("Number",d.number,function(v) return P.setPinField(sch,p.name,"number",v) end)
				row("Type",d.type or "",function(v) return P.setPinField(sch,p.name,"type",v) end)
				local types = comp.library and comp.library:pinTypes() or {}
				if #types > 0 then
					local ch = {""}
					for _,t in ipairs(types) do ch[#ch + 1] = t end
					rows[#rows].choices = ch
				end
			end
		end
		row("Position",p.x..","..p.y)
		return "Pin "..p.name,rows
	end
	if o.shape == "TEXT" and type(o.data) == "table" and type(o.data.slot) == "table" then
		local sl = o.data.slot
		local SCH = require("rigeda.schematic")
		local a = SCH.slotAttach(sl)
		local inPart = item.inst ~= nil
		local to
		-- (inside a part, the ids are those of the schematic placed as the part)
		local function refOf(id)
			if inPart then return tostring(id).." inside it" end
			return tostring((sch:instance(id) or {}).ref or id)
		end
		if a.kind == "pin" then
			to = "pin "..tostring(a.pin)..(a.inst and (" of "..refOf(a.inst)) or "")
		elseif a.kind == "instance" then
			to = "the part "..(a.id and refOf(a.id) or "")
		elseif a.kind == "net" then
			local tg = not inPart and sch.kind ~= "drawing" and sch:slotTarget(o)
			to = "the net "..(tg and tg.name or a.net or "at its point")
		else
			to = inPart and "the part" or "the drawing"
		end
		row("Slot",sl.n)
		row("Of",to)
		row("Shows",sch.kind == "drawing" and "(what the active annotator gives)" or (o.data.text ~= "" and o.data.text or
			"(nothing now)"))
		row("Position",points(o))
		return "Annotation slot"..of,rows
	end
	if o.shape == "TEXT" and item.inst and type(o.data) == "table" and o.data.format then
		-- a property text of a placed part: its format (as the Format column), what it shows
		local inst = item.inst
		row("Format",o.data.format,function(v) return inst:setTextFormat(o,v) end)
		row("Shows",o.data.text)
		row("Position",points(o))
		local lk = look(sch,o)
		if lk then row("Look",lk) end
		return "Property text"..of,rows
	end
	if o.shape == "TEXT" then
		local d = o.data or {}
		if d.format and sch.kind == "drawing" then
			row("Text",d.format,function(v) return P.setText(sch,o,v) end)
		else
			row("Text",d.text,function(v) return P.setText(sch,o,v) end)
		end
		row("Position",points(o))
		local lk = look(sch,o)
		if lk then row("Look",lk) end
		return d.format and "Property text" or "Text",rows
	end
	row("Shape",SHAPES[o.shape] or o.shape)
	row("Points",points(o))
	local lk = look(sch,o)
	if lk then row("Look",lk) end
	return (SHAPES[o.shape] or o.shape)..of,rows
end

local function panel(parent)
	local pnl = wx.wxPanel(parent,wx.wxID_ANY)
	local sizer = wx.wxBoxSizer(wx.wxVERTICAL)
	local title = wx.wxStaticText(pnl,wx.wxID_ANY,"")
	local grid = wx.wxGrid(pnl,wx.wxID_ANY)
	grid:CreateGrid(0,3)
	grid:SetColLabelValue(0,"Value")
	grid:SetColLabelValue(1,"Show")
	grid:SetColLabelValue(2,"Format")
	grid:SetColFormatBool(1)
	grid:SetColSize(0,90)
	grid:SetColSize(1,40)
	grid:SetColSize(2,110)
	grid:SetRowLabelSize(80)
	-- Compact: rows and the header as high as the text, labels in the normal font, left aligned
	local h = grid:GetCharHeight() + 4
	grid:SetDefaultRowSize(h,true)
	grid:SetColLabelSize(h)
	grid:SetLabelFont(grid:GetDefaultCellFont())
	grid:SetRowLabelAlignment(wx.wxALIGN_LEFT,wx.wxALIGN_CENTRE)
	grid:SetColLabelAlignment(wx.wxALIGN_LEFT,wx.wxALIGN_CENTRE)
	grid:SetCellHighlightPenWidth(1)
	local desc = wx.wxStaticText(pnl,wx.wxID_ANY,"")
	local buttons = wx.wxBoxSizer(wx.wxHORIZONTAL)
	local addB = wx.wxButton(pnl,wx.wxID_ANY,"Add...")
	local removeB = wx.wxButton(pnl,wx.wxID_ANY,"Remove")
	buttons:Add(addB,1,wx.wxEXPAND)
	buttons:Add(removeB,1,wx.wxEXPAND)
	sizer:Add(title,0,wx.wxEXPAND + wx.wxALL,2)
	sizer:Add(grid,1,wx.wxEXPAND)
	sizer:Add(desc,0,wx.wxEXPAND + wx.wxALL,4)
	sizer:Add(buttons,0,wx.wxEXPAND)
	pnl:SetSizer(sizer)

	local inst,rows = nil,{}
	local seg		-- the wire segment whose net is shown (no instance selected)
	local other		-- the item shown when it is no instance and no net
	local filling,stale = false,true

	-- Long values do not run over the next columns
	grid:SetDefaultCellOverflow(false)
	-- text broken into lines at spaces to fit width pixels in the grid's font
	local function wrap(text,width)
		local dc = wx.wxClientDC(grid)
		dc:SetFont(grid:GetDefaultCellFont())
		local lines,line = {},nil
		for word in text:gmatch("%S+") do
			local try = line and (line.." "..word) or word
			if line and dc:GetTextExtent(try) > width then
				lines[#lines + 1] = line
				line = word
			else
				line = try
			end
		end
		lines[#lines + 1] = line
		dc:delete()
		return table.concat(lines,"\n")
	end

	local function fill()
		stale = false
		filling = true
		inst,seg = P.selected()
		other = nil
		local item,isBus,otherTitle
		if inst then
			rows = P.rows(inst)
		elseif seg then
			rows,item,isBus = P.netRows(R.schematic(),seg)
			if not rows then
				seg,rows = nil,{}
			end
		else
			rows = {}
		end
		if not inst and not seg then
			local it,n = P.item()
			if it then
				other = it
				otherTitle,rows = P.itemRows(R.schematic(),it,n)
			end
		end
		if grid:GetNumberRows() > 0 then
			grid:DeleteRows(0,grid:GetNumberRows())
		end
		grid:AppendRows(#rows)
		-- a net's values are broken into lines to fit the Value column
		local valueWidth = grid:GetColSize(0) - 8
		for i,r in ipairs(rows) do
			local value = r.value ~= nil and tostring(r.value) or ""
			grid:SetRowLabelValue(i-1,r.name)
			grid:SetCellValue(i-1,0,((seg and not r.edit) or (other and not r.set)) and wrap(value,valueWidth) or value)
			grid:SetCellValue(i-1,1,r.shown and "1" or "")
			grid:SetCellValue(i-1,2,r.format or "")
			-- a net's rows are information, but its name; another item's rows those with a set function
			grid:SetReadOnly(i-1,0,(seg ~= nil and not r.edit) or (other ~= nil and not r.set))
			grid:SetReadOnly(i-1,1,seg ~= nil or (other ~= nil and not r.setShown))
			grid:SetReadOnly(i-1,2,seg ~= nil or other ~= nil)
			if other and r.choices and r.set then
				grid:SetCellEditor(i-1,0,wx.wxGridCellChoiceEditor(r.choices))
			end
			if seg or other then
				grid:AutoSizeRow(i-1,false)
			end
		end
		if inst then
			title:SetLabel((inst.ref or inst.id).."  ("..inst.lib.."/"..inst.comp.."/"..inst.rep..")")
		elseif seg then
			title:SetLabel((isBus and "Bus " or "Net ")..(isBus and item.name or item:name()))
		elseif other then
			title:SetLabel(otherTitle)
		else
			title:SetLabel("Nothing selected")
		end
		desc:SetLabel("")
		addB:Enable(inst ~= nil)
		removeB:Enable(inst ~= nil)
		filling = false
	end

	local function guarded(f,...)
		local ok,err = pcall(f,...)
		if not ok then
			R.report("error",err)
		end
		stale = true
	end

	grid:Connect(wx.wxEVT_GRID_CELL_CHANGED,function(event)
		if filling or not (inst or seg or other) then return end
		local row,col = event:GetRow(),event:GetCol()
		local r = rows[row+1]
		if not r then return end
		local v = grid:GetCellValue(row,col)
		if other then
			guarded(function()
				local ok,msg
				if col == 0 and r.set then ok,msg = r.set(v)
				elseif col == 1 and r.setShown then ok,msg = r.setShown(v == "1") end
				if ok == nil and msg then R.report("error",msg) end
			end)
		elseif seg then
			if r.edit and col == 0 then
				guarded(function()
					local ok,msg = P.setNetName(R.schematic(),seg,v)
					if not ok then R.report("error",msg) end
				end)
			end
		elseif col == 0 then
			guarded(P.setValue,inst,r.name,v)
		elseif col == 1 then
			guarded(P.setShown,inst,r.name,v == "1")
		else
			guarded(P.setFormat,inst,r.name,v)
		end
	end)
	grid:Connect(wx.wxEVT_GRID_SELECT_CELL,function(event)
		local r = rows[event:GetRow()+1]
		desc:SetLabel(r and r.def and r.def.description or "")
		event:Skip()
	end)
	addB:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		if not inst then return end
		local pname = wx.wxGetTextFromUser("Property name","Add property","",pnl)
		if pname == "" then return end
		local value = wx.wxGetTextFromUser("Value of "..pname,"Add property","",pnl)
		guarded(function()
			local ok,msg = P.addProperty(inst,pname,value)
			if not ok then R.report("error",msg) end
		end)
	end)
	removeB:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		if not inst then return end
		local row = grid:GetGridCursorRow()
		local r = rows[row+1]
		if r and r.name ~= "ref" then
			guarded(P.removeProperty,inst,r.name)
		end
	end)
	-- Refill when idle after a change (not inside the grid's own events)
	local function mark() stale = true end
	for _,ev in ipairs{"selectionChanged","propertyChanged","propertyTextsChanged","schematicChanged",
			"schematicOpened","schematicClosed","deleted","placed"} do
		R.events.subscribe(ev,mark,name)
	end
	-- For scripts: the widgets
	P.panel = {panel = pnl,grid = grid,title = title,fill = fill,instance = function() return inst end,
		segment = function() return seg end}
	-- the Value column made wider or narrower: the lines again
	grid:Connect(wx.wxEVT_GRID_COL_SIZE,function(event)
		if seg then stale = true end
		event:Skip()
	end)
	pnl:Connect(wx.wxEVT_IDLE,function(event)
		if stale and not grid:IsCellEditControlEnabled() then
			fill()
		end
		event:Skip()
	end)
	fill()
	return pnl
end

-- The plugin's start: rigeda calls it when the plugin loads. Adds the Properties page
function P.init(rigeda)
	R = rigeda
	if wx then
		R.gui.addPanel("Properties",panel)
	end
end

return P
