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
-- Settings: autoAnnotate (true), libraries = {{name=, path=}, ...}: libraries offered by the browser that the project
-- does not have yet (paths relative to the configuration file); placing from one adds it to the project.
-- Plugin functions (rigeda.plugins.get("library")): libraries(), addToProject(name), place(lib, comp[, rep]),
-- annotate(sch, opts)
local name,folder = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "rigeda library format: pins, pin types, property definitions, annotation, library browser",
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
-- Libraries offered: the project's and the configured ones

-- {name=, path=, inProject=<boolean>, library=<Library or nil>} for the project's libraries and the configured ones
function P.libraries()
	local out = {}
	local prj = R.project()
	local have = {}
	if prj then
		for _,l in ipairs(prj:libraries()) do
			out[#out + 1] = {name = l.name,path = l.folder,inProject = true,library = l}
			have[l.name] = true
			have[R.files.norm(l.folder):lower()] = true
		end
	end
	for _,spec in ipairs(settings.libraries or {}) do
		local path = R.files.abs(spec.path,R.config._DIR)
		if not have[spec.name] and not have[path:lower()] then
			out[#out + 1] = {name = spec.name,path = path,inProject = false}
		end
	end
	return out
end

-- Add a configured library to the project (with the configuration's defaults) and save the project
function P.addToProject(lname)
	local prj = R.project()
	if not prj then
		return nil,"No project is open"
	end
	if prj:library(lname) then
		return prj:library(lname)
	end
	for _,l in ipairs(P.libraries()) do
		if l.name == lname and not l.inProject then
			local lib,msg = prj:addLibrary{name = l.name,path = l.path}
			if not lib then
				return nil,msg
			end
			if msg then
				R.report("warning",msg)
			end
			local ok,err = prj:save()
			if not ok then
				return nil,err
			end
			R.events.emit("libraryAdded",prj,lib)
			return lib
		end
	end
	return nil,"No library "..tostring(lname)
end

-- The component of an offered library (also one not in the project yet)
local function offeredComponent(lname,cname)
	for _,l in ipairs(P.libraries()) do
		if l.name == lname then
			if l.library then
				return l.library:component(cname)
			end
			local comp = require("rigeda.project").newComponent(nil,R.files.join(l.path,cname),cname)
			if comp.error then
				return nil,comp.error
			end
			return comp
		end
	end
	return nil,"No library "..tostring(lname)
end
P.offeredComponent = offeredComponent

-- The components of an offered library
function P.components(lname)
	for _,l in ipairs(P.libraries()) do
		if l.name == lname then
			if l.library then
				return l.library:components()
			end
			local out = {}
			for _,d in ipairs(R.files.list(l.path,"directory")) do
				if R.files.isFile(R.files.join(l.path,d,"component.lua")) then
					out[#out + 1] = require("rigeda.project").newComponent(nil,R.files.join(l.path,d),d)
				end
			end
			return out
		end
	end
	return {}
end

-- Place a component interactively (the editor), adding its library to the project first if needed
function P.place(lname,cname,rep)
	local ok,msg = P.addToProject(lname)
	if not ok then
		return nil,msg
	end
	return require("rigeda.editor").place(lname,cname,rep)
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
-- Library browser (wx)

local function browser(parent)
	local wxgui = require("rigeda.wxgui")
	local panel = wx.wxPanel(parent,wx.wxID_ANY)
	local sizer = wx.wxBoxSizer(wx.wxVERTICAL)
	local search = wx.wxTextCtrl(panel,wx.wxID_ANY,"")
	search:SetHint("Search")
	local split = wx.wxSplitterWindow(panel,wx.wxID_ANY)
	local tree = wx.wxTreeCtrl(split,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,
		wx.wxTR_HAS_BUTTONS + wx.wxTR_LINES_AT_ROOT + wx.wxTR_HIDE_ROOT)
	local lower = wx.wxPanel(split,wx.wxID_ANY)
	local lsizer = wx.wxBoxSizer(wx.wxVERTICAL)
	local LGL = require("lua-gl")
	local para = R.canvasParameters()
	para.parent = lower
	para.width,para.height = 240,180
	para.gridVisibility = false
	para.logger = nil
	local preview = assert(LGL.new(para))
	R.applyColors(preview)
	local info = wx.wxTextCtrl(lower,wx.wxID_ANY,"",wx.wxDefaultPosition,wx.wxSize(-1,90),
		wx.wxTE_MULTILINE + wx.wxTE_READONLY)
	local placeButton = wx.wxButton(lower,wx.wxID_ANY,"Place")
	lsizer:Add(preview.cnv,1,wx.wxEXPAND)
	lsizer:Add(info,0,wx.wxEXPAND)
	lsizer:Add(placeButton,0,wx.wxEXPAND)
	lower:SetSizer(lsizer)
	split:SplitHorizontally(tree,lower,-260)
	split:SetMinimumPaneSize(60)
	sizer:Add(search,0,wx.wxEXPAND)
	sizer:Add(split,1,wx.wxEXPAND)
	panel:SetSizer(sizer)

	local itemData = {}
	local selected
	local function fill()
		tree:DeleteAllItems()
		itemData = {}
		selected = nil
		local root = tree:AddRoot("Libraries")
		local filter = search:GetValue():lower()
		for _,l in ipairs(P.libraries()) do
			local li = tree:AppendItem(root,l.name..(l.inProject and "" or "  (not in the project)"))
			local any
			for _,c in ipairs(P.components(l.name)) do
				local text = c.name.."  "..c:description()
				local rep = c:defaultRepresentation()
				local placeable = rep and rep:kind() == "drawing"
				if placeable and (filter == "" or text:lower():find(filter,1,true)) then
					local ci = tree:AppendItem(li,c.name..(c:description() ~= "" and ("  - "..c:description()) or ""))
					itemData[ci:GetValue()] = {lib = l.name,comp = c}
					any = true
				end
			end
			if any and (filter ~= "" or l.inProject) then
				tree:Expand(li)
			end
		end
	end
	local function show(d)
		selected = d
		-- Not R.resetCanvas: the editor's canvas hooks are for the schematic's canvas only
		preview:erase()
		R.applyColors(preview)
		if not d then
			info:SetValue("")
			preview:refresh()
			return
		end
		local c = d.comp
		local rep = c:defaultRepresentation()
		local s = rep and rep:kind() == "drawing" and rep:drawing()
		if s then
			preview:load(s,0,0,0,0)
			-- Property texts with the default values
			local fake = {ref = c:prefix().."?",properties = {}}
			for _,d2 in ipairs(c:propertyDefs()) do
				fake.properties[d2.name] = d2.default
			end
			local expand = require("rigeda.schematic").expand
			for _,o in ipairs(preview.drawn.obj) do
				if o.shape == "TEXT" and type(o.data) == "table" and o.data.format then
					o.data.text = expand(o.data.format,fake)
				end
			end
		end
		wxgui.fitView(preview)
		local lines = {c.name..": "..c:description()}
		local pins = {}
		for _,p in ipairs(c:pins()) do
			pins[#pins + 1] = p.number.."="..p.name..(p.type and (" ("..p.type..")") or "")
		end
		if #pins > 0 then
			lines[#lines + 1] = "Pins: "..table.concat(pins,", ")
		end
		local props = {}
		for _,d2 in ipairs(c:propertyDefs()) do
			props[#props + 1] = d2.name..(d2.default ~= nil and d2.default ~= "" and ("="..d2.default) or "")
		end
		if #props > 0 then
			lines[#lines + 1] = "Properties: "..table.concat(props,", ")
		end
		info:SetValue(table.concat(lines,"\n"))
	end
	local function placeSelected()
		if not selected then return end
		if not R.schematic() then
			R.report("warning","Open a schematic to place "..selected.comp.name.." in")
			return
		end
		local inst,msg = P.place(selected.lib,selected.comp.name)
		if not inst then
			R.report("error",msg)
			return
		end
		R.canvas.cnv:SetFocus()
	end
	tree:Connect(wx.wxEVT_COMMAND_TREE_SEL_CHANGED,function(event)
		local ok,err = pcall(show,itemData[event:GetItem():GetValue()])
		if not ok then R.report("error",err) end
	end)
	tree:Connect(wx.wxEVT_COMMAND_TREE_ITEM_ACTIVATED,function(event)
		if itemData[event:GetItem():GetValue()] then
			local ok,err = pcall(placeSelected)
			if not ok then R.report("error",err) end
		end
	end)
	placeButton:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		local ok,err = pcall(placeSelected)
		if not ok then R.report("error",err) end
	end)
	search:Connect(wx.wxEVT_COMMAND_TEXT_UPDATED,function() fill() end)
	-- For scripts: the widgets and the functions of the browser
	P.browser = {panel = panel,tree = tree,search = search,preview = preview,info = info,fill = fill,
		show = function(lname,cname)
			local c = offeredComponent(lname,cname)
			show(c and {lib = lname,comp = c})
		end,
		place = placeSelected}
	for _,ev in ipairs{"projectOpened","projectClosed","libraryAdded"} do
		R.events.subscribe(ev,function() fill() show(nil) end,name)
	end
	R.events.subscribe("libraryAdded",function() wxgui.refreshTree() end,name)
	fill()
	return panel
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
	if wx then
		R.gui.addPanel("Libraries",browser)
	end
end

return P
