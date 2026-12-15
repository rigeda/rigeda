-- Properties plugin: a panel with the properties of the selected instance. Each row is a property: its value, whether
-- the instance shows it on the schematic, and the display format of the text that shows it ($(NAME) is the value).
-- The rows are the reference, the properties the component defines (when the library plugin gives propertyDefs) and
-- the other properties of the instance. Every change is one undo step.
--
-- Plugin functions (rigeda.plugins.get("properties")), usable without a window:
--   rows(inst)                      {{name=, value=, shown=<boolean>, format=, text=<TEXT object>, def=}, ...}
--   setValue(inst, name, value)     "" removes the property ("ref": the reference)
--   setShown(inst, name, on[, format])
--   setFormat(inst, name, format)   changes the text that shows the property (or adds one)
--   addProperty(inst, name, value), removeProperty(inst, name)   (removing also removes its texts)
local name = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Property editor: values of the selected instance and which of them it shows",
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
-- Panel (wx)

-- The instance the panel shows: the first selected instance (or the instance of a selected property text)
local function current()
	local editor = require("rigeda.editor")
	for _,s in ipairs(editor.selection) do
		if (s.kind == "instance" or s.kind == "text") and s.inst:alive() then
			return s.inst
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
	local filling,stale = false,true

	local function fill()
		stale = false
		filling = true
		inst = current()
		rows = inst and P.rows(inst) or {}
		if grid:GetNumberRows() > 0 then
			grid:DeleteRows(0,grid:GetNumberRows())
		end
		if inst then
			title:SetLabel((inst.ref or inst.id).."  ("..inst.lib.."/"..inst.comp.."/"..inst.rep..")")
			grid:AppendRows(#rows)
			for i,r in ipairs(rows) do
				grid:SetRowLabelValue(i-1,r.name)
				grid:SetCellValue(i-1,0,r.value ~= nil and tostring(r.value) or "")
				grid:SetCellValue(i-1,1,r.shown and "1" or "")
				grid:SetCellValue(i-1,2,r.format or "")
			end
		else
			title:SetLabel("No instance selected")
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
		if filling or not inst then return end
		local row,col = event:GetRow(),event:GetCol()
		local r = rows[row+1]
		if not r then return end
		local v = grid:GetCellValue(row,col)
		if col == 0 then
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
	P.panel = {panel = pnl,grid = grid,title = title,fill = fill,instance = function() return inst end}
	pnl:Connect(wx.wxEVT_IDLE,function(event)
		if stale and not grid:IsCellEditControlEnabled() then
			fill()
		end
		event:Skip()
	end)
	fill()
	return pnl
end

function P.init(rigeda)
	R = rigeda
	if wx then
		R.gui.addPanel("Properties",panel)
	end
end

return P
