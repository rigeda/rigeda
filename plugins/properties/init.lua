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
local name = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Property editor: values of the selected instance and which of them it shows; the selected net",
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

function P.addProperty(inst,pname,value)
	if type(pname) ~= "string" or not pname:match("^[%w_]+$") or pname == "ref" then
		return nil,"A property name has letters, digits and _"
	end
	inst:setProperty(pname,value or "")
	return true
end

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

-- What the panel shows: the first selected instance (or the instance of a selected property text), else the net of
-- the first selected wire or net label (nil,seg)
function P.selected()
	local editor = require("rigeda.editor")
	for _,s in ipairs(editor.selection) do
		if s.inst and s.inst:alive() then
			return s.inst
		end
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
		local item,isBus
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
		if grid:GetNumberRows() > 0 then
			grid:DeleteRows(0,grid:GetNumberRows())
		end
		grid:AppendRows(#rows)
		-- a net's values are broken into lines to fit the Value column
		local valueWidth = grid:GetColSize(0) - 8
		for i,r in ipairs(rows) do
			local value = r.value ~= nil and tostring(r.value) or ""
			grid:SetRowLabelValue(i-1,r.name)
			grid:SetCellValue(i-1,0,(seg and not r.edit) and wrap(value,valueWidth) or value)
			grid:SetCellValue(i-1,1,r.shown and "1" or "")
			grid:SetCellValue(i-1,2,r.format or "")
			-- a net's rows are information, but its name
			grid:SetReadOnly(i-1,0,seg ~= nil and not r.edit)
			grid:SetReadOnly(i-1,1,seg ~= nil)
			grid:SetReadOnly(i-1,2,seg ~= nil)
			if seg then
				grid:AutoSizeRow(i-1,false)
			end
		end
		if inst then
			title:SetLabel((inst.ref or inst.id).."  ("..inst.lib.."/"..inst.comp.."/"..inst.rep..")")
		elseif seg then
			title:SetLabel((isBus and "Bus " or "Net ")..(isBus and item.name or item:name()))
		else
			title:SetLabel("No instance or net selected")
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
		if filling or not (inst or seg) then return end
		local row,col = event:GetRow(),event:GetCol()
		local r = rows[row+1]
		if not r then return end
		local v = grid:GetCellValue(row,col)
		if seg then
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
