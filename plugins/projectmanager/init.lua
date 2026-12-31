-- Project manager plugin: a window of its own with the project and its libraries, in two tabs:
--   Project and libraries: one tree. Project <name>: the project's components (its schematics and blocks), open;
--            Libraries (closed): the libraries the project links components from (how: linked or embedded, relative
--            or absolute path), then those of the configuration it does not have yet (placing from one adds it);
--   Hierarchy: each schematic of the project with its parts, a block's parts below it (read when it is opened in the
--            tree); double click a block to open its inside as that copy, a part to open its schematic with it
--            selected.
--
--  * New and open projects (a library folder opens as a project too: right click a library > Edit the library as a
--    project); the project's components (its schematics and blocks) and their representations: open a
--    schematic, or open a drawing (a symbol) to edit it with the drawing tools of the main window.
--  * The libraries of the project, with how they are kept (linked or embedded, relative or absolute path): add,
--    change, remove. The libraries of the settings (the application's libraries, there without a project too) that
--    the project does not have yet are offered: placing from one adds it to the project. Add library without a
--    project adds to the application's libraries; with a project it asks which (right click: remove from them).
--  * Every file of a component's folder is listed under it (the one placed marked): drawings and schematics open in
--    rigeda, any file opens in the system's program (right click), Add a file copies files in (datasheets, models).
--  * Search, a preview of the selected component (property texts with the default values), its pins and properties
--    (what its component.lua says), Place. Right click a component > Component settings: its description, reference
--    prefix, placed representation, properties and pins (the fields of its component.lua).
--  * Numbering, a convenience (the user normally gives references), in Tools > Project manager and in the window's
--    References menu: Number the references gives the instances of the open schematic without a number one
--    (R? -> R3), Number all the references again renumbers all, Check the references lists the repeated ones. A
--    reference set that another instance of the schematic has (typed, or pasted) is reported
--    (settings.checkReferences).
--  * The window's menus (Project, New, Selected, Hierarchy, References) have every command of its bar, and Close the
--    project.
--  * New schematic, new component (in the project or a library), a representation added to a component, a symbol
--    for a schematic (a drawing beside it, placed by default).
--
-- Settings: libraries = {{name=, path=}, ...} (paths relative to the configuration file), openAtStart (true),
--   checkReferences (true).
-- Plugin functions (rigeda.plugins.get("projectmanager")), usable without a window:
--   libraries()                      {{name=, path=, inProject=, library=}, ...}: the project's, then the offered ones
--   usedLibraries()                  the linked libraries of the project (first under Libraries)
--   components(libName)              the components of one of them
--   component(libName, compName)
--   addToProject(libName[, opts])    add an offered library to the project (and save the project): opts =
--                                    {pathMode = "relative"|"absolute", componentMode = "linked"|"embedded"}; the
--                                    window asks when they are not given, else it is an error
--   addAppLibrary(libName, path)     add a library to the application's libraries (the settings; saved in the user
--                                    configuration): offered in every project, and without one
--   removeAppLibrary(libName)        take it out of them (its folder stays)
--   componentFields(comp)            the settings of a component as the dialog shows them: {description=, prefix=,
--                                    default=, properties = {...}, pins = {...} or false (they follow the ports)}
--   setComponentFields(comp, fields) write them to its component.lua (Component:setFields)
--   settingsDialog(comp[, parent])   the Component settings dialog (wx, not shown): {dlg=, controls=, buttons=,
--                                    ok = function() -> true or nil,msg (checks and writes)}; right click a component
--                                    > Component settings
--   appLibrary(libName)              its settings entry {name=, path=}, or nil
--   place(libName, compName[, rep[, opts]])  place interactively (adds an offered library first: opts as addToProject)
--   newSchematic(name), newComponent(libName, name[, spec]), addSymbol(compName)   (project components)
--   annotate(sch[, opts])            references for the instances without a number; opts.all renumbers all, opts.only
--                                    = {inst, ...} numbers only those. One undo step. Returns the number set
--   repeatedReferences(sch)          {[ref] = {inst, ...}} of the references more than one instance has
--   sameReference(inst)              the other instances of the schematic with inst's reference
--   children(rep)                    the parts of a schematic (representation), by reference: {{id=, ref=, comp=,
--                                    lib=, sub = <the schematic of a block> or nil}, ...} (not the ones whose reference
--                                    starts with #: directives, grounds)
--   hierarchy(rep[, depth])          the tree of a schematic: children(rep), each with path = <its instance path
--                                    {top=, ids=, refs=}> and a block's children = {...} (recursive = true for a block
--                                    inside itself, or past depth, default 20)
--   openInstance(entry)              opens a block of the tree inside (as that copy: its path), or for a part the
--                                    schematic it is in with the part selected; returns the schematic, the instance
--   closeProject()                   close the project (the open schematic with changes asks first); true, or
--                                    nil,msg. In the window's Project menu, on its bar, in Tools > Project manager
--   goUp()                           up a level, out of the block descended into: the schematic above, the block
--                                    selected (rigeda.ascend). Returns the schematic and the block, or nil,msg
--   goDown([inst])                   down into a block (default: the one selected): its inside as that copy
--                                    (rigeda.descend). Both ask first when the schematic has changes (save, drop, stay).
--                                    On the plugin bar (up and down arrows), in Tools > Project manager (Alt+Up,
--                                    Alt+Down) and on the project manager's own bar
--   show()                           the window (wx)
--   treeState(tree), restoreTree(tree, state[, opts])   what a wx tree has open, selected and in view, and opening
--                                    it again after a rebuild: the window's trees keep it when they are made again
--                                    (a save, a library change ...)
local name = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Project manager: projects, libraries, components, preview and placing (a window of its own)",
	requires = {},
}

local R,settings

------------------------------------------------------------------------------------------------------------------------
-- Libraries: the project's and the offered ones

function P.libraries()
	local out = {}
	local prj = R.library()
	local have = {}
	if prj then
		for _,l in ipairs(prj:libraries()) do
			out[#out + 1] = {name = l.name,path = l.folder,inProject = true,library = l}
			have[l.name] = true
			have[R.files.norm(l.folder):lower()] = true
		end
	end
	for _,spec in ipairs(settings.libraries or {}) do
		local path = R.resolvePath(spec.path)
		if not have[spec.name] and not have[path:lower()] and R.files.isDir(path) then
			out[#out + 1] = {name = spec.name,path = path,inProject = false}
		end
	end
	return out
end

-- The application's libraries: the settings' list (the plugin's entry in the configuration, saved in config.lua)
function P.appLibrary(lname)
	for _,spec in ipairs(settings.libraries or {}) do
		if spec.name == lname then return spec end
	end
end

local function saveSettings()
	-- the settings table is the configuration entry's (an entry without settings gets this one)
	for _,e in ipairs(R.config.plugins or {}) do
		if e.name == name and e.settings ~= settings then e.settings = settings end
	end
	return R.saveConfig({"plugins"})
end

function P.addAppLibrary(lname,path)
	lname = tostring(lname or ""):match("^%s*(.-)%s*$")
	if lname == "" then return nil,"A library needs a name" end
	if not path or not R.files.isDir(path) then return nil,"No folder "..tostring(path) end
	path = R.files.norm(R.files.abs(path))
	for _,spec in ipairs(settings.libraries or {}) do
		if spec.name == lname then return nil,"The application has a library named "..lname.." already" end
		if R.resolvePath(spec.path):lower() == path:lower() then
			return nil,"The application has this folder already, as the library "..spec.name
		end
	end
	settings.libraries = settings.libraries or {}
	table.insert(settings.libraries,{name = lname,path = path})
	local ok,msg = saveSettings()
	if not ok then
		table.remove(settings.libraries)
		return nil,msg
	end
	return true
end

-- Take a library out of the application's libraries (the settings, saved); its folder stays. true, or nil and why
function P.removeAppLibrary(lname)
	for i,spec in ipairs(settings.libraries or {}) do
		if spec.name == lname then
			table.remove(settings.libraries,i)
			local ok,msg = saveSettings()
			if not ok then
				table.insert(settings.libraries,i,spec)
				return nil,msg
			end
			return true
		end
	end
	return nil,"The application has no library named "..tostring(lname)
end

-- The libraries the project links its components from: those of the project (not the project itself) that are linked.
-- A library whose components are embedded is not listed: its components are copied into the project
function P.usedLibraries()
	local out = {}
	for _,l in ipairs(P.libraries()) do
		if l.library and not (l.library == R.library()) and l.library.componentMode == "linked" then
			out[#out + 1] = l
		end
	end
	return out
end

local function offered(lname)
	for _,l in ipairs(P.libraries()) do
		if l.name == lname then
			return l
		end
	end
end

-- The components of a library (the project's or an offered one), {} when there is none of that name
function P.components(lname)
	local l = offered(lname)
	if not l then
		return {}
	end
	if l.library then
		return l.library:components()
	end
	return P.offeredLibrary(l):components()
end

-- The Library object of an offered library (not in the project): its code answers for its components
local offeredLibs = {}
-- The library of an entry of the application's libraries ({name =, path =}), read once and kept: it is not
-- in the project
function P.offeredLibrary(l)
	local key = R.files.norm(l.path):lower()
	if not offeredLibs[key] then
		offeredLibs[key] = require("rigeda.library").at(l.path,l.name)
	end
	return offeredLibs[key]
end

------------------------------------------------------------------------------------------------------------------------
-- Numbering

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

local annotating	-- no reference checks while annotating

function P.annotate(sch,opts)
	opts = opts or {}
	local insts = {}
	for _,inst in ipairs(sch:instances()) do
		if inst:prefix() then		-- the library gives references to it
			insts[#insts + 1] = inst
		end
	end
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
	-- An array of instances (a reference that is a range, R[1:10]) keeps its reference; its copies' numbers are taken
	local function copies(inst)
		if inst.ref and R.netnames.isRange(inst.ref) then
			local list = R.netnames.expand(inst.ref)
			if list and #list > 1 then
				return list
			end
		end
	end
	local function claim(inst)
		local prefix,n = number(inst)
		if n then
			used[prefix][n] = true
		end
		for _,r in ipairs(copies(inst) or {}) do
			local k = tonumber(r:match("^"..escape(prefix).."(%d+)$"))
			if k then
				used[prefix][k] = true
			end
			seen[r] = true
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
			if copies(inst) then
				claim(inst)
			elseif n and not opts.all and not seen[inst.ref] then
				claim(inst)
			else
				todo[#todo + 1] = inst
			end
		end
	end
	local count = 0
	annotating = true
	local ok,msg = pcall(sch.undo.group,sch.undo,function()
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
	annotating = nil
	if not ok then
		error(msg,0)
	end
	return count
end

-- A reference with a number: not empty and not ending in ? (R? is not numbered yet)
local function numbered(ref)
	return type(ref) == "string" and ref ~= "" and not ref:find("?",1,true)
end

function P.sameReference(inst)
	local out = {}
	if numbered(inst.ref) then
		for _,i in ipairs(inst.schematic:instances()) do
			if i ~= inst and i.ref == inst.ref then
				out[#out + 1] = i
			end
		end
	end
	return out
end

function P.repeatedReferences(sch)
	local by = {}
	for _,i in ipairs(sch:instances()) do
		if numbered(i.ref) then
			by[i.ref] = by[i.ref] or {}
			table.insert(by[i.ref],i)
		end
	end
	local out = {}
	for ref,list in pairs(by) do
		if #list > 1 then
			out[ref] = list
		end
	end
	return out
end

local function checkReference(inst)
	if settings.checkReferences == false or annotating or inst.schematic.undo.applying then return end
	local others = P.sameReference(inst)
	if #others > 0 then
		R.report("warning",inst.ref.." is already used in this schematic"..(#others > 1 and (" ("..#others.." times)") or "")
			.." (Tools > Project manager > Number the references gives a free number)")
	end
end

local function checkAll(sch)
	local rep = P.repeatedReferences(sch)
	local refs = {}
	for ref in pairs(rep) do
		refs[#refs + 1] = ref
	end
	table.sort(refs)
	if #refs == 0 then
		R.report("info","Every reference is used once")
	else
		R.report("warning","Repeated references: "..table.concat(refs,", "))
	end
	return refs
end

-- The numbering commands on the open schematic (Tools > Project manager, and the window's References menu): number
-- the references (all: all again), check them
local function openSchematicOrSay()
	local sch = R.schematic()
	if not sch or sch.kind == "drawing" then
		R.report("info","Open a schematic first: the references are numbered in the open schematic")
		return nil
	end
	return sch
end
local function numberCommand(all)
	local sch = openSchematicOrSay()
	if sch then R.report("info",P.annotate(sch,all and {all = true} or nil).." references set") end
end
local function checkCommand()
	local sch = openSchematicOrSay()
	if sch then checkAll(sch) end
end

-- A component of a library (as components gives them), or nil and why
function P.component(lname,cname)
	for _,c in ipairs(P.components(lname)) do
		if c.name == cname then
			return c
		end
	end
	return nil,"No component "..tostring(cname).." in "..tostring(lname)
end

-- How a library is kept is the user's choice, never assumed: opts = {pathMode=, componentMode=}; without them the
-- window asks (P.modeAsker), and without a window it is an error. opts.into: the library whose list it goes in
-- (default: the project, the library worked on)
function P.addToProject(lname,opts)
	opts = opts or {}
	local prj = opts.into or R.library()
	if not prj then
		return nil,"No project is open"
	end
	if prj:library(lname) then
		return prj:library(lname)
	end
	local l = offered(lname)
	if not l then
		return nil,"No library "..tostring(lname)
	end
	local pm,cm = opts.pathMode,opts.componentMode
	if not (pm and cm) then
		if not P.modeAsker then
			return nil,"Adding the library "..lname.." to the project needs pathMode (relative or absolute) and "..
				"componentMode (linked or embedded)"
		end
		pm,cm = P.modeAsker(lname,pm,cm)
		if not (pm and cm) then
			return nil,"Cancelled"
		end
	end
	local lib,msg = prj:addLibrary{name = l.name,path = l.path,pathMode = pm,componentMode = cm}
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

function P.place(lname,cname,rep,opts)
	-- the library goes in the list of the library the open schematic is in: its parts are found there
	local sch = R.schematic()
	local into = sch and sch.library or nil
	local o = {}
	for k,v in pairs(opts or {}) do o[k] = v end
	o.into = o.into or into
	local ok,msg = P.addToProject(lname,o)
	if not ok then
		return nil,msg
	end
	return require("rigeda.editor").place(lname,cname,rep)
end

-- A new schematic in the project's own library (a component with a schematic). The component, or nil and why
function P.newSchematic(sname)
	local prj = R.library()
	if not prj then
		return nil,"No project is open"
	end
	local c,msg = prj:newSchematic(sname)
	if c then
		if c.manifest.prefix == nil then c:setFields({prefix = "U"}) end	-- placed as a block it is U?
		R.events.emit("libraryChanged",prj)
	end
	return c,msg
end

-- A new component in a library of the project (Library:newComponent, spec as it takes). The component, or nil and
-- why
function P.newComponent(lname,cname,spec)
	local prj = R.library()
	if not prj then
		return nil,"No project is open"
	end
	local lib,msg = prj:library(lname)
	if not lib then
		return nil,msg
	end
	-- its reference prefix, written in its component.lua: U unless spec gives one (prefix = false: none)
	spec = require("tableUtils").copyTable(spec or {},{},true)
	if spec.prefix == nil then spec.prefix = "U" elseif spec.prefix == false then spec.prefix = nil end
	local c
	c,msg = lib:newComponent(cname,spec)
	if c then
		R.events.emit("libraryChanged",lib)
	end
	return c,msg
end

-- Natural order of references: U2 before U10
local function refLess(a,b)
	local ra,rb = tostring(a.ref or a.id),tostring(b.ref or b.id)
	local pa,na = ra:match("^(.-)(%d+)$")
	local pb,nb = rb:match("^(.-)(%d+)$")
	if pa and pb and pa == pb then return tonumber(na) < tonumber(nb) end
	return ra < rb
end

function P.children(rep)
	local sch,msg = R.readSchematic(rep)
	if not sch then return nil,msg end
	local out = {}
	for _,inst in ipairs(sch:instances()) do
		if not tostring(inst.ref or ""):match("^#") then
			local sub = inst:descend()
			out[#out + 1] = {id = inst.id,ref = inst.ref,comp = inst.comp,lib = inst.lib,
				sub = sub and sub:kind() == "schematic" and sub or nil}
		end
	end
	table.sort(out,refLess)
	return out
end

function P.hierarchy(rep,depth)
	depth = depth or 20
	local top = rep.file
	local function walk(r,ids,refs,seen,level)
		local list = P.children(r) or {}
		for _,e in ipairs(list) do
			local pids,prefs = {table.unpack(ids)},{table.unpack(refs)}
			pids[#pids + 1],prefs[#prefs + 1] = e.id,e.ref or e.id
			e.path = {top = top,ids = pids,refs = prefs}
			if e.sub then
				local key = R.files.norm(e.sub.file):lower()
				if seen[key] or level >= depth then
					e.recursive = true
				else
					seen[key] = true
					e.children = walk(e.sub,pids,prefs,seen,level + 1)
					seen[key] = nil
				end
			end
		end
		return list
	end
	return walk(rep,{},{},{[R.files.norm(top):lower()] = true},1)
end

-- The schematic and the instance selected in it (one instance), or nil
local function selectedInstance()
	local sch = R.schematic()
	if not sch or sch.kind == "drawing" then return nil end
	local sel = require("rigeda.editor").selection or {}
	local inst
	for _,it in ipairs(sel) do
		if it.kind == "instance" and it.inst then
			if inst and inst ~= it.inst then return nil end
			inst = it.inst
		end
	end
	return inst
end

local function selectInstance(sch,inst)
	if inst then
		require("rigeda.editor").select({{kind = "instance",inst = inst}})
		if sch.cnvobj then sch.cnvobj:refresh() end
	end
end

-- Close the project: the open schematic with changes asks first (rigeda.leaveAsker: save, drop or stay)
function P.closeProject()
	if not R.library() then
		local msg = "No project is open"
		R.gui.message(msg)
		return nil,msg
	end
	local sch = R.schematic()
	if sch and sch.dirty and R.leaveAsker and not R.leaveAsker(sch) then
		return nil,"Cancelled"
	end
	R.closeLibrary()
	return true
end

function P.goUp()
	local sch = R.schematic()
	if not (sch and sch.path and sch.path.ids and #sch.path.ids > 0) then
		local msg = "At the top: this schematic was not reached by descending into a block"
		R.gui.message(msg)
		return nil,msg
	end
	local s,inst = R.ascend()
	if not s then
		if inst ~= "Cancelled" then R.report("error",tostring(inst)) end
		return nil,inst
	end
	selectInstance(s,inst)
	return s,inst
end

function P.goDown(inst)
	inst = inst or selectedInstance()
	if not inst then
		local msg = "Select a block to go down into"
		R.gui.message(msg)
		return nil,msg
	end
	local s,msg = R.descend(inst)
	if not s then
		if msg ~= "Cancelled" then R.gui.message(tostring(msg)) end
		return nil,msg
	end
	return s
end

function P.openInstance(e)
	if not e or not e.path then return nil,"Not an instance of the hierarchy" end
	if e.sub then
		local sch,msg = R.openSchematic(e.sub,{path = e.path})
		return sch,msg
	end
	local prep,ppath,id = R.parentOf(e.path)
	if not prep then return nil,ppath end
	local sch,msg = R.openSchematic(prep,ppath and {path = ppath} or nil)
	if not sch then return nil,msg end
	return sch,sch:instance(id)
end

-- An item of a wx tree as the labels from the top down to it, one per line (the hidden root left out)
local function labelPath(tr,item)
	local parts = {}
	local root = tr:GetRootItem()
	while item:IsOk() and root:IsOk() and item:GetValue() ~= root:GetValue() do
		table.insert(parts,1,tr:GetItemText(item))
		item = tr:GetItemParent(item)
	end
	return table.concat(parts,"\n")
end

-- What a wx tree shows: {open = {[label path] = true}, closed = {...} (items with children, by whether they are
-- open), selected = <label path>, first = <label path of the first item in view>}. The window keeps it over a
-- rebuild of its trees (after a save, a library change ...) with restoreTree
function P.treeState(tr)
	local st = {open = {},closed = {}}
	local root = tr:GetRootItem()
	if not root:IsOk() then return st end
	local function walk(item)
		local c,cookie = tr:GetFirstChild(item)
		while c:IsOk() do
			if tr:ItemHasChildren(c) then
				local k = labelPath(tr,c)
				if tr:IsExpanded(c) then
					st.open[k] = true
					walk(c)
				else
					st.closed[k] = true
				end
			end
			c,cookie = tr:GetNextChild(item,cookie)
		end
	end
	walk(root)
	local sel = tr:GetSelection()
	if sel:IsOk() then st.selected = labelPath(tr,sel) end
	local first = tr:GetFirstVisibleItem()
	if first:IsOk() then st.first = labelPath(tr,first) end
	return st
end

-- Open again the items of a rebuilt wx tree that were open in st (P.treeState); opts = {close = true: also close
-- those that were closed, select = true: select the item selected before}. Then it shows the part of the tree that
-- was in view. Items not there any more are left out; new ones keep how they were made
function P.restoreTree(tr,st,opts)
	opts = opts or {}
	local root = tr:GetRootItem()
	if not (st and root:IsOk()) then return end
	local found = {}
	local function walk(item)
		local c,cookie = tr:GetFirstChild(item)
		while c:IsOk() do
			local k = labelPath(tr,c)
			found[k] = c
			if tr:ItemHasChildren(c) then
				if st.open[k] and not tr:IsExpanded(c) then
					tr:Expand(c)		-- a hierarchy item reads its parts here (the expanding event)
				elseif opts.close and st.closed[k] and tr:IsExpanded(c) then
					tr:Collapse(c)
				end
				if tr:IsExpanded(c) then walk(c) end
			end
			c,cookie = tr:GetNextChild(item,cookie)
		end
	end
	walk(root)
	if opts.select and st.selected and found[st.selected] then
		tr:SelectItem(found[st.selected])
	end
	if st.first and found[st.first] then
		tr:ScrollTo(found[st.first])
	end
end

-- The lua-gl drawing (save string) of a block symbol: a box with a pin for every port, {name=, x=} (x: where the port
-- is in the schematic: ports left of the middle go on the left side, the others on the right), the pin names inside,
-- $(ref) above and title below. Lines and ports are on the 10 grid
function P.symbolDrawing(ports,title)
	local left,right = {},{}
	local xmin,xmax
	for _,p in ipairs(ports) do
		xmin,xmax = math.min(xmin or p.x,p.x),math.max(xmax or p.x,p.x)
	end
	for i,p in ipairs(ports) do
		local onLeft
		if xmin == xmax then
			onLeft = i <= math.ceil(#ports/2)
		else
			onLeft = p.x < (xmin+xmax)/2
		end
		table.insert(onLeft and left or right,p.name)
	end
	local longest = 0
	for _,p in ipairs(ports) do
		longest = math.max(longest,#p.name)
	end
	local n = math.max(#left,#right,1)
	local w = math.max(80,math.ceil((longest*2*7+20)/20)*20)
	local h = (n+1)*20
	local drawn = {obj = {ids = 0},port = {ids = 0},conn = {ids = 0},group = {},order = {}}
	local function obj(shape,xs,ys,data)
		drawn.obj.ids = drawn.obj.ids + 1
		local o = {id = "O"..drawn.obj.ids,shape = shape,x = xs,y = ys,port = {},data = data}
		drawn.obj[#drawn.obj + 1] = o
		drawn.order[#drawn.order + 1] = {type = "object",item = o}
		o.order = #drawn.order
		return o
	end
	obj("RECT",{-w/2,w/2},{-h/2,h/2})
	local function pins(list,side)
		for i,pname in ipairs(list) do
			local y = h/2-20*i
			local x1 = side*w/2
			local x2 = x1+side*20
			local line = obj("LINE",{x1,x2},{y,y},{pinGraphic = true})
			drawn.port.ids = drawn.port.ids + 1
			local port = {id = "P"..drawn.port.ids,x = x2,y = y,conn = {},obj = line,name = pname}
			line.port[1] = port
			drawn.port[#drawn.port + 1] = port
			local tx = side < 0 and (x1+4) or (x1-4-#pname*7)
			obj("TEXT",{tx},{y-4},{text = pname,portName = true})
		end
	end
	pins(left,-1)
	pins(right,1)
	obj("TEXT",{-w/2},{h/2+6},{text = "$(ref)",format = "$(ref)"})
	obj("TEXT",{-w/2},{-h/2-16},{text = title or ""})
	return require("tableUtils").t2sr(drawn)
end

-- A symbol for a schematic of the project: a drawing beside the schematic, made the default representation.
-- It is made from the schematic's ports (P.symbolDrawing) when it has some. Returns the representation (open it to
-- change the symbol)
function P.addSymbol(cname)
	local prj = R.library()
	if not prj then
		return nil,"No project is open"
	end
	local comp,msg = prj:component(cname)
	if not comp then
		return nil,msg
	end
	local sch = comp:representation("schematic")
	if not sch then
		return nil,cname.." has no schematic"
	end
	local rep
	rep,msg = comp:addRepresentation{name = "symbol",file = "symbol.dia"}
	if not rep then
		return nil,msg
	end
	comp.manifest.default = "symbol"
	if comp.manifest.prefix == nil then comp.manifest.prefix = "U" end		-- placed, it is U?
	local ok,err = R.data.save(comp:path("component.lua"),comp.manifest,"rigeda component")
	if not ok then
		return nil,err
	end
	local ports = sch:ports()
	if #ports > 0 then
		ok,err = R.files.writeFile(rep.file,P.symbolDrawing(ports,cname))
		if not ok then
			return nil,err
		end
	end
	prj:refresh()
	R.events.emit("libraryChanged",prj)
	return prj:component(cname):representation("symbol")
end

------------------------------------------------------------------------------------------------------------------------
-- Window (wx)

local frame

------------------------------------------------------------------------------------------------------------------------
-- Component settings: the fields of a component's component.lua (how a component describes itself)

local function copyList(list)
	local out = {}
	for i,t in ipairs(type(list) == "table" and list or {}) do
		local c = {}
		for k,v in pairs(t) do c[k] = v end
		out[i] = c
	end
	return out
end

function P.componentFields(comp)
	local m = comp.manifest or {}
	return {
		description = m.description or "",
		prefix = m.prefix or "",
		default = m.default or (comp:defaultRepresentation() or {}).name,
		properties = copyList(m.properties),
		pins = type(m.pins) == "table" and copyList(m.pins) or false,
	}
end

function P.setComponentFields(comp,fields)
	local f = {}
	f.description = fields.description ~= "" and fields.description or false
	f.prefix = fields.prefix ~= "" and fields.prefix or false
	f.default = fields.default or false
	local names = {}
	for _,p in ipairs(fields.properties or {}) do
		if type(p.name) ~= "string" or not p.name:match("^[%w_]+$") then
			return nil,"A property name has letters, digits and _: "..tostring(p.name)
		end
		if names[p.name] then return nil,"The property "..p.name.." is there twice" end
		names[p.name] = true
	end
	f.properties = #(fields.properties or {}) > 0 and fields.properties or false
	f.pins = fields.pins or false
	local ok,msg = comp:setFields(f)
	if not ok then return nil,msg end
	if comp.library then R.events.emit("libraryChanged",comp.library) end
	return true
end

function P.settingsDialog(comp,parent)
	local fields = P.componentFields(comp)
	local dlg = wx.wxDialog(parent or wx.NULL,wx.wxID_ANY,"Component settings: "..comp.name,wx.wxDefaultPosition,
		wx.wxSize(560,640),wx.wxDEFAULT_DIALOG_STYLE + wx.wxRESIZE_BORDER)
	local okG,G = pcall(require,"rigeda.wxgui")
	if okG and G.setAppIcon then G.setAppIcon(dlg) end
	local top = wx.wxBoxSizer(wx.wxVERTICAL)
	local function label(t) return wx.wxStaticText(dlg,wx.wxID_ANY,t) end
	-- description, prefix, the representation placed
	local grid = wx.wxFlexGridSizer(0,2,4,8)
	grid:AddGrowableCol(1)
	local descT = wx.wxTextCtrl(dlg,wx.wxID_ANY,fields.description)
	local prefT = wx.wxTextCtrl(dlg,wx.wxID_ANY,fields.prefix)
	local reps = {}
	for _,r in ipairs(comp:representations()) do reps[#reps + 1] = r.name end
	local repC = wx.wxChoice(dlg,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,reps)
	for i,n in ipairs(reps) do if n == fields.default then repC:SetSelection(i - 1) end end
	grid:Add(label("Description"),0,wx.wxALIGN_CENTER_VERTICAL)
	grid:Add(descT,1,wx.wxEXPAND)
	grid:Add(label("Reference prefix"),0,wx.wxALIGN_CENTER_VERTICAL)
	grid:Add(prefT,1,wx.wxEXPAND)
	grid:Add(label("Placed as"),0,wx.wxALIGN_CENTER_VERTICAL)
	grid:Add(repC,1,wx.wxEXPAND)
	top:Add(grid,0,wx.wxEXPAND + wx.wxALL,8)
	-- properties
	local props = fields.properties
	top:Add(label("Properties (the values a placed part starts with):"),0,wx.wxLEFT + wx.wxRIGHT,8)
	local propL = wx.wxListBox(dlg,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxSize(-1,110))
	top:Add(propL,1,wx.wxEXPAND + wx.wxLEFT + wx.wxRIGHT,8)
	local pg = wx.wxFlexGridSizer(0,4,4,8)
	pg:AddGrowableCol(1)
	pg:AddGrowableCol(3)
	local pName = wx.wxTextCtrl(dlg,wx.wxID_ANY,"")
	local pDef = wx.wxTextCtrl(dlg,wx.wxID_ANY,"")
	local pDesc = wx.wxTextCtrl(dlg,wx.wxID_ANY,"")
	local pShow = wx.wxCheckBox(dlg,wx.wxID_ANY,"Shown on the schematic")
	pg:Add(label("Name"),0,wx.wxALIGN_CENTER_VERTICAL) pg:Add(pName,1,wx.wxEXPAND)
	pg:Add(label("Default"),0,wx.wxALIGN_CENTER_VERTICAL) pg:Add(pDef,1,wx.wxEXPAND)
	pg:Add(label("Description"),0,wx.wxALIGN_CENTER_VERTICAL) pg:Add(pDesc,1,wx.wxEXPAND)
	pg:Add(pShow,0,wx.wxALIGN_CENTER_VERTICAL) pg:Add(label(""),0)
	top:Add(pg,0,wx.wxEXPAND + wx.wxALL,8)
	local pb = wx.wxBoxSizer(wx.wxHORIZONTAL)
	local function propText(p)
		return tostring(p.name).." = "..tostring(p.default or "")..(p.visible and "   (shown)" or "")..
			((p.description and p.description ~= "") and ("   - "..p.description) or "")
	end
	local function fillProps(sel)
		propL:Clear()
		for _,p in ipairs(props) do propL:Append(propText(p)) end
		if sel and sel >= 1 and sel <= #props then propL:SetSelection(sel - 1) end
	end
	local function selected() local i = propL:GetSelection() return i >= 0 and i + 1 or nil end
	local function fromFields(p)
		p = p or {}
		p.name = pName:GetValue():match("^%s*(.-)%s*$")
		p.default = pDef:GetValue()
		p.description = pDesc:GetValue() ~= "" and pDesc:GetValue() or nil
		p.visible = pShow:GetValue() or nil
		return p
	end
	propL:Connect(wx.wxEVT_COMMAND_LISTBOX_SELECTED,function()
		local p = props[selected() or 0]
		if not p then return end
		pName:SetValue(tostring(p.name or "")) pDef:SetValue(tostring(p.default or ""))
		pDesc:SetValue(tostring(p.description or "")) pShow:SetValue(p.visible and true or false)
	end)
	local buttons = {}
	local function pbutton(text,f)
		local b = wx.wxButton(dlg,wx.wxID_ANY,text)
		b:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,f)
		pb:Add(b,0,wx.wxRIGHT,4)
		buttons[text] = b
		return b
	end
	local function message(t) wx.wxMessageBox(t,"Component settings",wx.wxOK,dlg) end
	pbutton("Add",function()
		local p = fromFields()
		if p.name == "" then return message("Type the property's name") end
		props[#props + 1] = p
		fillProps(#props)
	end)
	pbutton("Update",function()
		local i = selected()
		if not i then return message("Click a property first") end
		fromFields(props[i])		-- its other fields (format ...) stay
		fillProps(i)
	end)
	pbutton("Remove",function()
		local i = selected()
		if i then table.remove(props,i) fillProps(math.min(i,#props)) end
	end)
	pbutton("Up",function()
		local i = selected()
		if i and i > 1 then props[i],props[i-1] = props[i-1],props[i] fillProps(i - 1) end
	end)
	pbutton("Down",function()
		local i = selected()
		if i and i < #props then props[i],props[i+1] = props[i+1],props[i] fillProps(i + 1) end
	end)
	top:Add(pb,0,wx.wxLEFT + wx.wxRIGHT + wx.wxBOTTOM,8)
	-- pins
	local follow = wx.wxCheckBox(dlg,wx.wxID_ANY,"The pins are the symbol's pins, numbered in the order they were put")
	follow:SetValue(fields.pins == false)
	top:Add(follow,0,wx.wxLEFT + wx.wxRIGHT + wx.wxTOP,8)
	local pinL = wx.wxListBox(dlg,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxSize(-1,90))
	top:Add(pinL,1,wx.wxEXPAND + wx.wxALL,8)
	local types = comp.library and comp.library:pinTypes() or {}
	local nb = wx.wxBoxSizer(wx.wxHORIZONTAL)
	local nNum = wx.wxTextCtrl(dlg,wx.wxID_ANY,"")
	local nType = wx.wxComboBox(dlg,wx.wxID_ANY,"",wx.wxDefaultPosition,wx.wxSize(140,-1),types)
	local nUpd = wx.wxButton(dlg,wx.wxID_ANY,"Update pin")
	buttons["Update pin"] = nUpd
	nb:Add(label("Number"),0,wx.wxALIGN_CENTER_VERTICAL + wx.wxRIGHT,4) nb:Add(nNum,0,wx.wxRIGHT,8)
	nb:Add(label("Type"),0,wx.wxALIGN_CENTER_VERTICAL + wx.wxRIGHT,4) nb:Add(nType,0,wx.wxRIGHT,8)
	nb:Add(nUpd,0)
	top:Add(nb,0,wx.wxLEFT + wx.wxRIGHT,8)
	local pins
	local function currentPins()
		local out = {}
		for _,p in ipairs(comp:pins()) do
			out[#out + 1] = {number = tostring(p.number),name = p.name,type = p.type,port = p.port or p.name}
		end
		return out
	end
	local function fillPins()
		local list = follow:GetValue() and currentPins() or pins
		pinL:Clear()
		for _,p in ipairs(list) do
			pinL:Append(tostring(p.number).."   "..tostring(p.name)..(p.type and ("   ("..p.type..")") or ""))
		end
		local on = not follow:GetValue()
		nNum:Enable(on) nType:Enable(on) nUpd:Enable(on)
	end
	pins = fields.pins or currentPins()
	follow:Connect(wx.wxEVT_COMMAND_CHECKBOX_CLICKED,function()
		if not follow:GetValue() then pins = pins or currentPins() end
		fillPins()
	end)
	pinL:Connect(wx.wxEVT_COMMAND_LISTBOX_SELECTED,function()
		local p = not follow:GetValue() and pins[pinL:GetSelection() + 1]
		if p then nNum:SetValue(tostring(p.number or "")) nType:SetValue(tostring(p.type or "")) end
	end)
	nUpd:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		local i = pinL:GetSelection() + 1
		local p = pins[i]
		if not p then return message("Click a pin first") end
		p.number = nNum:GetValue() ~= "" and nNum:GetValue() or p.number
		p.type = nType:GetValue() ~= "" and nType:GetValue() or nil
		fillPins()
		pinL:SetSelection(i - 1)
	end)
	local note = label("Pin names come from the symbol (Edit > Pin: rename). Placed parts take the changes with right "..
		"click > Update from library. They are written to the component's component.lua.")
	note:Wrap(520)
	top:Add(note,0,wx.wxALL,8)
	local okSizer = dlg:CreateButtonSizer(wx.wxOK + wx.wxCANCEL)
	top:Add(okSizer,0,wx.wxEXPAND + wx.wxALL,8)
	dlg:SetSizer(top)
	fillProps()
	fillPins()
	local d = {dlg = dlg,controls = {description = descT,prefix = prefT,representation = repC,propName = pName,
		propDefault = pDef,propDescription = pDesc,propShown = pShow,properties = propL,follow = follow,pins = pinL,
		pinNumber = nNum,pinType = nType},buttons = buttons}
	function d.ok()
		local rsel = repC:GetSelection()
		return P.setComponentFields(comp,{description = descT:GetValue(),prefix = prefT:GetValue(),
			default = rsel >= 0 and reps[rsel + 1] or nil,properties = props,
			pins = not follow:GetValue() and pins or false})
	end
	dlg:Connect(wx.wxID_OK,wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		local ok,msg = d.ok()
		if not ok then return message(tostring(msg)) end
		dlg:EndModal(wx.wxID_OK)
	end)
	return d
end

local function buildWindow()
	local wxgui = require("rigeda.wxgui")
	local image = wxgui.image
	frame = wx.wxFrame(wxgui.frame or wx.NULL,wx.wxID_ANY,"Project manager",wx.wxDefaultPosition,wx.wxSize(420,720))
	wxgui.setAppIcon(frame)
	local panel = wx.wxPanel(frame,wx.wxID_ANY)
	local sizer = wx.wxBoxSizer(wx.wxVERTICAL)

	-- Toolbar (16 pixel flat buttons, as the main window)
	local bar = wx.wxBoxSizer(wx.wxHORIZONTAL)
	local function tool(art,tip,action)
		local b = wx.wxBitmapButton(panel,wx.wxID_ANY,image(art),wx.wxDefaultPosition,wx.wxDefaultSize,wx.wxBU_EXACTFIT)
		b:SetToolTip(wx.wxToolTip(tip))
		b:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
			local ok,err = xpcall(action,debug.traceback)
			if not ok then R.report("error",err) end
		end)
		bar:Add(b,0,wx.wxALIGN_CENTER_VERTICAL)
		return b
	end

	local search = wx.wxTextCtrl(panel,wx.wxID_ANY,"")
	search:SetHint("Search components")
	local split = wx.wxSplitterWindow(panel,wx.wxID_ANY)
	local book = wx.wxNotebook(split,wx.wxID_ANY)
	local TREESTYLE = wx.wxTR_HAS_BUTTONS + wx.wxTR_LINES_AT_ROOT + wx.wxTR_HIDE_ROOT
	-- Project and libraries tab: one tree, Project <name> (its components) and Libraries (the project's linked ones,
	-- then the configuration's others)
	local tree = wx.wxTreeCtrl(book,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,TREESTYLE)
	-- Hierarchy tab: each schematic of the project, its parts below it, a block's parts below the block (read when
	-- the block is opened in the tree)
	local htree = wx.wxTreeCtrl(book,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,TREESTYLE)
	htree:SetToolTip("The design's hierarchy: open a block to see its parts. Double click a block to open its inside "..
		"(as that copy), a part to open its schematic with it selected")
	book:AddPage(tree,"Project and libraries")
	book:AddPage(htree,"Hierarchy")
	local lower = wx.wxPanel(split,wx.wxID_ANY)
	-- The preview of the selection, in a titled border (the box is made first: the controls drawn over it)
	local previewBox = wx.wxStaticBox(lower,wx.wxID_ANY,"Preview")
	local lsizer = wx.wxStaticBoxSizer(previewBox,wx.wxVERTICAL)
	local LGL = require("lua-gl")
	local para = R.canvasParameters()
	para.parent = lower
	para.width,para.height = 300,200
	para.gridVisibility = false
	para.logger = nil
	local preview = assert(LGL.new(para))
	R.applyColors(preview)
	local info = wx.wxTextCtrl(lower,wx.wxID_ANY,"",wx.wxDefaultPosition,wx.wxSize(-1,90),
		wx.wxTE_MULTILINE + wx.wxTE_READONLY)
	local actions = wx.wxBoxSizer(wx.wxHORIZONTAL)
	local placeB = wx.wxButton(lower,wx.wxID_ANY,"Place")
	local openB = wx.wxButton(lower,wx.wxID_ANY,"Open")
	placeB:SetToolTip("Place the component in the open schematic (double click does the same)")
	openB:SetToolTip("Open the schematic, or the drawing to edit it")
	actions:Add(placeB,1,wx.wxEXPAND)
	actions:Add(openB,1,wx.wxEXPAND)
	lsizer:Add(preview.cnv,1,wx.wxEXPAND)
	lsizer:Add(info,0,wx.wxEXPAND)
	lsizer:Add(actions,0,wx.wxEXPAND)
	local lowerSizer = wx.wxBoxSizer(wx.wxVERTICAL)
	lowerSizer:Add(lsizer,1,wx.wxEXPAND + wx.wxALL,4)
	lower:SetSizer(lowerSizer)
	split:SplitHorizontally(book,lower,-320)
	split:SetMinimumPaneSize(80)

	local itemData
	local selected

	local function result(ok,msg)
		if not ok then
			R.report("error",msg)
			wx.wxMessageBox(tostring(msg),"Project manager",wx.wxOK + wx.wxICON_ERROR,frame)
		end
		return ok
	end

	-- itemData[tree][item value]: what a tree item is ({kind = "library"|"component"|"representation", lib=, comp=,
	-- rep=})
	itemData = {[tree] = {},[htree] = {}}
	local fill,show
	-- A library and its components (those the search finds) under root of tr
	local function libraryItems(tr,root,l,label,filter)
		local data = itemData[tr]
		local li = tr:AppendItem(root,label)
		data[li:GetValue()] = {kind = "library",lib = l}
		if l.library then l.library:refresh() end
		local any
		for _,c in ipairs(P.components(l.name)) do
			local desc = c:description() or ""
			local text = c.name.."  "..desc
			if filter == "" or text:lower():find(filter,1,true) then
				local ci = tr:AppendItem(li,c.name..(desc ~= "" and ("  - "..desc) or "")..(c.error and " (error)" or ""))
				data[ci:GetValue()] = {kind = "component",lib = l,comp = c}
				-- every file of its folder; the drawings and schematics are its representations
				local reps = {}
				for _,rep in ipairs(c:representations()) do reps[rep:fileName():lower()] = rep end
				local defRep = c:defaultRepresentation()
				for _,f in ipairs(c:files()) do
					local rep = reps[f:lower()]
					local ri = tr:AppendItem(ci,f..(rep and rep == defRep and "   (placed)" or ""))
					if rep then
						data[ri:GetValue()] = {kind = "representation",lib = l,comp = c,rep = rep,path = c:path(f)}
					else
						data[ri:GetValue()] = {kind = "file",lib = l,comp = c,file = f,path = c:path(f)}
					end
				end
				any = true
			end
		end
		return li,any
	end
	-- the items under a hierarchy item: what children() gives, a block with a placeholder until it is opened
	local function libEntry(lname)
		for _,l in ipairs(P.libraries()) do
			if l.name == lname then return l end
		end
	end
	local function hierItems(item,rep,path,ancestors)
		local data = itemData[htree]
		local list,msg = P.children(rep)
		if not list then
			htree:AppendItem(item,"(cannot read it: "..tostring(msg)..")")
			return
		end
		if #list == 0 then htree:AppendItem(item,"(no parts)") end
		for _,e in ipairs(list) do
			local ids,refs = {table.unpack(path and path.ids or {})},{table.unpack(path and path.refs or {})}
			ids[#ids + 1],refs[#refs + 1] = e.id,e.ref or e.id
			e.path = {top = path and path.top or rep.file,ids = ids,refs = refs}
			local l = libEntry(e.lib)
			local comp = l and l.library and l.library:component(e.comp)
			local own = l and l.library and (l.library == R.library())
			local label = (e.ref or e.id).."   "..tostring(e.comp)..(own and "" or ("  ("..tostring(e.lib)..")"))
			local key = e.sub and R.files.norm(e.sub.file):lower()
			if key and ancestors[key] then label = label.."   (inside itself)" end
			local it = htree:AppendItem(item,label)
			data[it:GetValue()] = {kind = "component",lib = l or {name = tostring(e.lib)},comp = comp,hier = e,
				ancestors = ancestors}
			if e.sub and not ancestors[key] then
				htree:AppendItem(it,"...")		-- read when opened
			end
		end
	end
	local function hierFill(prj)
		htree:DeleteAllItems()
		local hroot = htree:AddRoot("root")
		if not prj then return end
		local own = prj
		local l = libEntry(own.name)
		for _,c in ipairs(own:components()) do
			local r = c:representation("schematic")
			if r then
				local it = htree:AppendItem(hroot,c.name)
				itemData[htree][it:GetValue()] = {kind = "representation",lib = l or {name = own.name},comp = c,rep = r,
					hierTop = true,ancestors = {[R.files.norm(r.file):lower()] = true}}
				htree:AppendItem(it,"...")
			end
		end
	end
	-- Where the open schematic is: its top opened out down the path, the item of the schematic selected and bold
	local current
	local function markCurrent()
		if current and current:IsOk() then pcall(htree.SetItemBold,htree,current,false) end
		current = nil
		local sch = R.schematic()
		if not sch or sch.kind == "drawing" then return end
		local top = sch.path and sch.path.top or sch.representation.file
		local key = R.files.norm(top):lower()
		local data = itemData[htree]
		local function childWhere(item,test)
			local c,cookie = htree:GetFirstChild(item)
			while c:IsOk() do
				if test(data[c:GetValue()]) then return c end
				c,cookie = htree:GetNextChild(item,cookie)
			end
		end
		local item = childWhere(htree:GetRootItem(),function(d)
			return d and d.hierTop and R.files.norm(d.rep.file):lower() == key
		end)
		if not item then return end
		for _,id in ipairs(sch.path and sch.path.ids or {}) do
			htree:Expand(item)		-- reads its parts (the expanding event)
			local nxt = childWhere(item,function(d) return d and d.hier and d.hier.id == id end)
			if not nxt then break end
			item = nxt
		end
		current = item
		htree:SetItemBold(item,true)
		htree:EnsureVisible(item)
		htree:SelectItem(item)
	end
	R.events.subscribe("schematicOpened",function()
		if frame then
			local ok,err = pcall(markCurrent)
			if not ok then R.report("error",err) end
		end
	end,name)
	htree:Connect(wx.wxEVT_COMMAND_TREE_ITEM_EXPANDING,function(event)
		local item = event:GetItem()
		local d = itemData[htree][item:GetValue()]
		if not d or d.loaded then return end
		d.loaded = true
		local ok,err = pcall(function()
			htree:DeleteChildren(item)
			if d.hierTop then
				hierItems(item,d.rep,nil,d.ancestors)
			elseif d.hier and d.hier.sub then
				local anc = {}
				for k,v in pairs(d.ancestors) do anc[k] = v end
				anc[R.files.norm(d.hier.sub.file):lower()] = true
				hierItems(item,d.hier.sub,d.hier.path,anc)
			end
		end)
		if not ok then R.report("error",err) end
	end)

	-- the search of the last fill: a rebuild with the same search keeps what was open, closed and selected; a new
	-- search opens what it finds
	local lastFilter
	fill = function()
		local filter = search:GetValue():lower()
		local same = filter == lastFilter
		lastFilter = filter
		local keep = same and P.treeState(tree) or nil
		local hkeep = P.treeState(htree)
		tree:Freeze()
		htree:Freeze()
		local ok,err = pcall(function()
			tree:DeleteAllItems()
			itemData = {[tree] = {},[htree] = {}}
			local prj = R.library()
			local root = tree:AddRoot("root")
			-- the project, open
			if not prj then
				tree:AppendItem(root,"No project: open or make one (Project menu, or the buttons above)")
			end
			for _,l in ipairs(P.libraries()) do
				if l.library and (l.library == R.library()) then
					local li = libraryItems(tree,root,l,"Project "..l.name,filter)
					tree:Expand(li)
				end
			end
			-- the libraries, closed (a search opens what it finds): the project's linked ones, then the others offered
			local libs = tree:AppendItem(root,"Libraries")
			local found = false
			for _,l in ipairs(P.libraries()) do
				if not (l.library and (l.library == R.library())) then
					local label
					if l.library then
						label = l.name.."  ("..l.library.componentMode..", "..l.library.pathMode..")"
					else
						label = l.name.."  (not in the project: placing from it adds it)"
					end
					local li,any = libraryItems(tree,libs,l,label,filter)
					if any and filter ~= "" then
						tree:Expand(li)
						found = true
					end
				end
			end
			if found then tree:Expand(libs) end
			hierFill(prj)
			pcall(markCurrent)
			-- what was open stays open (a save or a library change rebuilds the trees)
			P.restoreTree(tree,keep,{close = true,select = true})
			P.restoreTree(htree,hkeep)
		end)
		tree:Thaw()
		htree:Thaw()
		if not ok then error(err,0) end
	end

	show = function(d)
		selected = d
		local title = "Preview"
		if d and d.comp then
			title = title..": "..d.lib.name.." / "..d.comp.name..(d.rep and (" / "..d.rep.name) or "")
		elseif d then
			title = "Library: "..d.lib.name
		end
		previewBox:SetLabel(title)
		preview:erase()
		R.applyColors(preview)
		placeB:Enable(false)
		openB:Enable(false)
		if not d or d.kind == "library" then
			local lines = {}
			if d then
				local l = d.lib
				lines[#lines + 1] = l.name..": "..l.path
				local inf = (l.library or P.offeredLibrary(l)):info()
				-- (a description function answers for a component; the library's own is a text)
				if type(inf.description) == "string" then lines[#lines + 1] = inf.description end
				if l.library and not (l.library == R.library()) then
					lines[#lines + 1] = "In the project: components "..l.library.componentMode..", path "..l.library.pathMode
				end
				if not l.inProject then lines[#lines + 1] = "Placing from it adds it to the project" end
			end
			info:SetValue(table.concat(lines,"\n"))
			preview:refresh()
			return
		end
		local c = d.comp
		local rep = d.rep or c:defaultRepresentation()
		local s = rep and rep:kind() ~= "file" and rep:drawing()
		if s and s ~= "" then
			local t = require("tableUtils").s2tr(s)
			if t and (#(t.obj or {}) > 0 or #(t.conn or {}) > 0) then
				preview:load(s,0,0,0,0)
				local fake = {ref = (c:prefix() or "").."?",properties = {}}
				for _,pd in ipairs(c:propertyDefs()) do
					fake.properties[pd.name] = pd.default
				end
				local expand = require("rigeda.schematic").expand
				for _,o in ipairs(preview.drawn.obj) do
					if o.shape == "TEXT" and type(o.data) == "table" and o.data.format then
						o.data.text = expand(o.data.format,fake)
					end
				end
			end
		end
		wxgui.fitView(preview)
		local desc = c:description() or ""
		local lines = {c.name..(desc ~= "" and (": "..desc) or "")}
		local pins = {}
		for _,p in ipairs(c:pins()) do
			pins[#pins + 1] = p.number.."="..p.name..(p.type and (" ("..p.type..")") or "")
		end
		if #pins > 0 then lines[#lines + 1] = "Pins: "..table.concat(pins,", ") end
		local props = {}
		for _,pd in ipairs(c:propertyDefs()) do
			props[#props + 1] = pd.name..(pd.default ~= nil and pd.default ~= "" and ("="..pd.default) or "")
		end
		if #props > 0 then lines[#lines + 1] = "Properties: "..table.concat(props,", ") end
		info:SetValue(table.concat(lines,"\n"))
		local defRep = c:defaultRepresentation()
		local placing = d.rep or defRep
		placeB:Enable(placing ~= nil and placing:kind() ~= "file")
		openB:Enable(rep ~= nil and (d.lib.inProject or false))
		if d.hier or d.hierTop then openB:Enable(true) end
	end

	local function placeSelected()
		local d = selected
		if not d or d.kind == "library" then return end
		if not R.schematic() or R.schematic().kind ~= "schematic" then
			return result(nil,"Open a schematic to place "..d.comp.name.." in")
		end
		local inst,msg = P.place(d.lib.name,d.comp.name,d.rep and d.rep.name)
		if result(inst,msg) then
			wxgui.frame:Raise()
			wxgui.canvasFocus()
		end
	end

	-- Open what a hierarchy item is: a schematic, a block's inside (as that copy), a part's schematic (it selected)
	local function openHier(d)
		if not wxgui.askSave() then return end
		if d.hierTop then
			if result(R.openSchematic(d.rep)) then wxgui.frame:Raise() end
			return
		end
		local sch,inst = P.openInstance(d.hier)
		if result(sch,inst) then
			if inst and type(inst) == "table" then
				require("rigeda.editor").select({{kind = "instance",inst = inst}})
				sch.cnvobj:refresh()
			end
			wxgui.frame:Raise()
		end
	end

	local function openSelected()
		local d = selected
		if d and (d.hier or d.hierTop) then return openHier(d) end
		if not d or d.kind == "library" then return end
		local rep = d.rep or d.comp:representation("schematic") or d.comp:defaultRepresentation()
		if not rep then return end
		if not wxgui.askSave() then return end
		if result(R.openSchematic(rep)) then
			wxgui.frame:Raise()
		end
	end

	-- Project actions
	local function chooseFolder(title)
		local dlg = wx.wxDirDialog(frame,title,"",wx.wxDD_DEFAULT_STYLE)
		local path
		if dlg:ShowModal() == wx.wxID_OK then
			path = dlg:GetPath()
		end
		dlg:Destroy()
		return path
	end
	local function newProject()
		if not wxgui.askSave() then return end
		local f = chooseFolder("Folder of the new project")
		if not f then return end
		local n = wx.wxGetTextFromUser("Project name","New project",R.files.name(f),frame)
		if n ~= "" then result(R.newLibrary(f,n)) end
	end
	local function openProject()
		if not wxgui.askSave() then return end
		local f = chooseFolder("Project folder (or a library folder, to edit the library)")
		if f then result(R.openLibrary(f)) end
	end
	-- Open a library (of the project or offered) as the project, to edit its components and drawings
	local function editLibrary(l)
		if not wxgui.askSave() then return end
		local q = "Open the library "..l.name.." as the project, to edit it?\n"..l.path..
			"\n(The current project closes; open it again afterwards.)"
		if wx.wxMessageBox(q,"Project manager",wx.wxYES_NO,frame) == wx.wxYES then
			result(R.openLibrary(l.path))
		end
	end
	-- Add a library: to the project, or to the application's libraries (offered in every project, and without one)
	local function addLibrary()
		local prj = R.library()
		local f = chooseFolder("Library folder")
		if not f then return end
		local n = wx.wxGetTextFromUser("Library name","Add library",R.files.name(f),frame)
		if n == "" then return end
		local toApp = not prj
		if prj then
			local w = wx.wxGetSingleChoice("Add the library "..n.." to","Add library",
				{"this project","the application's libraries (offered in every project)"},frame)
			if w == "" then return end
			toApp = w ~= "this project"
		end
		if toApp then
			if result(P.addAppLibrary(n,f)) then
				R.report("info","The library "..n.." is one of the application's libraries now")
				fill()
			end
			return
		end
		local pm = wx.wxGetSingleChoice("Store the library path","Add library",{"relative","absolute"},frame)
		if pm == "" then return end
		local cm = wx.wxGetSingleChoice("Components of this library are","Add library",{"linked","embedded"},frame)
		if cm == "" then return end
		local lib,msg = prj:addLibrary{name = n,path = f,pathMode = pm,componentMode = cm}
		if result(lib,msg) then
			if msg then R.report("warning",msg) end
			result(prj:save())
			fill()
		end
	end
	local function newSchematic()
		local n = wx.wxGetTextFromUser("Schematic name","New schematic","",frame)
		if n == "" then return end
		local c,msg = P.newSchematic(n)
		if result(c,msg) and wxgui.askSave() then
			result(R.openSchematic(c))
		end
	end
	local function newComponent(lname)
		local prj = R.library()
		if not prj then return result(nil,"Open a project first") end
		lname = lname or prj.name
		local n = wx.wxGetTextFromUser("Component name (in "..lname..")","New component","",frame)
		if n == "" then return end
		local desc = wx.wxGetTextFromUser("Description","New component","",frame)
		local c,msg = P.newComponent(lname,n,{description = desc ~= "" and desc or nil})
		if result(c,msg) and wxgui.askSave() then
			result(R.openSchematic(c:defaultRepresentation()))
		end
	end

	-- A file or folder in the program the system opens it with
	local function openInSystem(path)
		if not wx.wxLaunchDefaultApplication(path) then
			result(nil,"No program of the system opens "..path)
		end
	end

	-- Right click menus of the trees and the linked libraries list (win: where it pops up)
	local function popup(d,win)
		local menu = wx.wxMenu()
		local acts = {}
		local function item(label,f)
			local id = wx.wxNewId()
			menu:Append(id,label)
			acts[id] = f
		end
		local prj = R.library()
		if d.kind == "library" then
			local lib = d.lib.library
			if not (lib and (lib == R.library())) then
				item("Edit the library as a project",function() editLibrary(d.lib) end)
				menu:AppendSeparator()
			end
			if lib and (lib == R.library()) then
				item("New schematic...",newSchematic)
				item("New component...",function() newComponent(lib.name) end)
			elseif lib then
				item("New component...",function() newComponent(lib.name) end)
				item(lib.componentMode == "linked" and "Embed its components (new placements)" or "Link its components (new placements)",function()
					result(prj:setLibrary(lib.name,{componentMode = lib.componentMode == "linked" and "embedded" or "linked"}))
					result(prj:save())
					fill()
				end)
				item(lib.pathMode == "relative" and "Store its path absolute" or "Store its path relative",function()
					local _,w = prj:setLibrary(lib.name,{pathMode = lib.pathMode == "relative" and "absolute" or "relative"})
					if w then R.report("warning",w) end
					result(prj:save())
					fill()
				end)
				item("Remove from the project",function()
					local q = "Remove the library "..lib.name.." from the project? (Its folder stays)"
					if wx.wxMessageBox(q,"Project manager",wx.wxYES_NO,frame) == wx.wxYES then
						result(prj:removeLibrary(lib.name))
						result(prj:save())
						fill()
					end
				end)
			elseif prj then
				item("Add to the project",function() result(P.addToProject(d.lib.name)) fill() end)
			end
			if P.appLibrary(d.lib.name) then
				item("Remove from the application's libraries",function()
					local q = "Remove the library "..d.lib.name.." from the application's libraries? (Its folder stays; "..
						"projects that have it keep it)"
					if wx.wxMessageBox(q,"Project manager",wx.wxYES_NO,frame) == wx.wxYES then
						result(P.removeAppLibrary(d.lib.name))
						fill()
					end
				end)
			end
		else
			if d.path then
				item("Open in the system's program",function() openInSystem(d.path) end)
				if d.rep then item("Place this one",placeSelected) end
				menu:AppendSeparator()
			end
			local defRep = d.comp:defaultRepresentation()
			if d.kind == "component" and defRep and defRep:kind() ~= "file" then
				item("Place",placeSelected)
			end
			if d.kind == "component" then
				item("Open the component's folder",function() openInSystem(d.comp.folder) end)
				if not d.comp.embedded then
					item("Add a file...",function()
						local fd = wx.wxFileDialog(frame,"Files to add to "..d.comp.name,"","","*.*",
							wx.wxFD_OPEN + wx.wxFD_MULTIPLE + wx.wxFD_FILE_MUST_EXIST)
						if fd:ShowModal() == wx.wxID_OK then
							local paths = fd:GetPaths()
							for _,p in ipairs(type(paths) == "table" and paths or {fd:GetPath()}) do
								local dst = d.comp:path(R.files.name(p))
								if not R.files.exists(dst) or wx.wxMessageBox(R.files.name(p).." is there already. Replace it?",
										"Add a file",wx.wxYES_NO,frame) == wx.wxYES then
									result(R.files.copyFile(p,dst))
								end
							end
							d.comp._reps = nil
							fill()
						end
						fd:Destroy()
					end)
				end
			end
			if d.kind ~= "file" and not d.comp.embedded then
				item("Component settings...",function()
					local sd = P.settingsDialog(d.comp,frame)
					if sd.dlg:ShowModal() == wx.wxID_OK then
						if d.lib.library then d.lib.library:refresh() end
						fill()
					end
					sd.dlg:Destroy()
				end)
			end
			if d.kind ~= "file" and d.lib.inProject then
				item(d.rep and ("Open "..d.rep.name) or "Open",openSelected)
				item("Add a representation...",function()
					local rn = wx.wxGetTextFromUser("Representation name (its file is <name>.dia)","Add representation","",frame)
					if rn == "" then return end
					result(d.comp:addRepresentation{name = rn,file = rn..".dia"})
					d.lib.library:refresh()
					fill()
				end)
				if (d.lib.library == R.library()) and d.comp:representation("schematic") and not d.comp:representation("symbol") then
					item("Make a symbol for the schematic",function()
						local rep,msg = P.addSymbol(d.comp.name)
						if result(rep,msg) and wxgui.askSave() then
							result(R.openSchematic(rep))
							local n = #d.comp:representation("schematic"):ports()
							R.report("info",n > 0 and ("The symbol has a pin for each of the "..n.." ports of the schematic: change it as you like")
								or "The schematic has no ports yet: draw the symbol with pins named after the ports it will have")
						end
						fill()
					end)
				end
			end
		end
		menu:Connect(wx.wxEVT_COMMAND_MENU_SELECTED,function(event)
			local a = acts[event:GetId()]
			if a then
				local ok,err = xpcall(a,debug.traceback)
				if not ok then R.report("error",err) end
			end
		end)
		win:PopupMenu(menu)
		menu:delete()
	end

	local function closeProject()
		local ok,msg = P.closeProject()
		if not ok and msg ~= "Cancelled" then R.gui.message(msg) end
	end
	-- The commands of the window: each a menu item, the ones with art a toolbar button too. {menu, label, shortcut,
	-- art, tip, action}; "-" a separator in the menu (and on the bar when it divides buttons)
	local commands = {
		{"&Project","&New project...","Ctrl+N","wxART_NEW","New project",newProject},
		{"&Project","&Open a project or a library...","Ctrl+O","wxART_FILE_OPEN",
			"Open a project, or a library folder to edit the library",openProject},
		{"&Project","&Close the project","Ctrl+W","wxART_CLOSE","Close the project",closeProject},
		{"&Project","-"},
		{"&Project","&Add a library...",nil,"wxART_ADD_BOOKMARK",
			"Add a library (to the project, or to the application's libraries)",addLibrary},
		{"&Project","&Read the libraries again","F5","wxART_REDO","Read the libraries again",
			function() fill() show(nil) end, bar = "after"},
		{"&Project","-"},
		{"&Project","Close the &window",nil,nil,nil,function() frame:Close() end},
		{"&New","New &schematic...",nil,"wxART_NEW_DIR","New schematic in the project",newSchematic},
		{"&New","New &component...",nil,"addcomponent","New component in the project (draw its symbol)",
			function() newComponent() end},
		{"&Selected","&Place it in the schematic",nil,nil,nil,function() placeSelected() end},
		{"&Selected","&Open it",nil,nil,nil,function() openSelected() end},
		{"&Hierarchy","Go &up a level (out of the block)","Alt+Up","wxART_GO_UP",
			"Go up a level, out of the block descended into (Alt+Up)",function() P.goUp() end},
		{"&Hierarchy","Go &down into the selected block","Alt+Down","wxART_GO_DOWN",
			"Go down into the selected block (Alt+Down)",function() P.goDown() end},
		{"&References","&Number the references",nil,nil,nil,function() numberCommand(false) end},
		{"&References","Number &all the references again",nil,nil,nil,function() numberCommand(true) end},
		{"&References","&Check the references",nil,nil,nil,checkCommand},
	}
	local menubar = wx.wxMenuBar()
	local menus = {}
	local function barLine()
		bar:Add(wx.wxStaticLine(panel,wx.wxID_ANY,wx.wxDefaultPosition,wx.wxDefaultSize,wx.wxLI_VERTICAL),0,
			wx.wxEXPAND + wx.wxLEFT + wx.wxRIGHT,3)
	end
	local reordered = {}		-- the toolbar's order: a command with bar = "after" goes last before the next menu
	for _,c in ipairs(commands) do
		local mname,label,shortcut,_,_,action = table.unpack(c)
		local m = menus[mname]
		if not m then
			m = wx.wxMenu()
			menus[mname] = m
			menubar:Append(m,mname)
		end
		if label == "-" then
			m:AppendSeparator()
		else
			local id = wx.wxNewId()
			m:Append(id,label..(shortcut and ("\t"..shortcut) or ""))
			frame:Connect(id,wx.wxEVT_COMMAND_MENU_SELECTED,function()
				local ok,err = xpcall(action,debug.traceback)
				if not ok then R.report("error",err) end
			end)
		end
		if c[4] then reordered[#reordered + 1] = c end
	end
	frame:SetMenuBar(menubar)
	-- the bar: the buttons by menu, a line between the menus, Read the libraries again on its own
	for i,c in ipairs(reordered) do
		local prev = reordered[i - 1]
		if prev and (prev[1] ~= c[1] or prev.bar == "after" or c.bar == "after") then barLine() end
		tool(c[4],c[5]..(c[3] and not c[5]:find(c[3],1,true) and (" ("..c[3]..")") or ""),c[6])
	end
	local searchIcon = wx.wxStaticBitmap(panel,wx.wxID_ANY,image("filter"))
	sizer:Add(bar,0,wx.wxALL,2)
	local srow = wx.wxBoxSizer(wx.wxHORIZONTAL)
	srow:Add(searchIcon,0,wx.wxALIGN_CENTER_VERTICAL + wx.wxALL,3)
	srow:Add(search,1,wx.wxEXPAND)
	sizer:Add(srow,0,wx.wxEXPAND)
	sizer:Add(split,1,wx.wxEXPAND)
	panel:SetSizer(sizer)
	panel:Layout()		-- the menu bar sized the panel before it had its sizer: lay it out now (else blank until a resize)

	local function guarded(f,...)
		local ok,err = xpcall(f,debug.traceback,...)
		if not ok then R.report("error",err) end
	end
	htree:Connect(wx.wxEVT_COMMAND_TREE_SEL_CHANGED,function(event)
		local d = itemData[htree][event:GetItem():GetValue()]
		if d and d.comp then guarded(show,d) end
	end)
	htree:Connect(wx.wxEVT_COMMAND_TREE_ITEM_ACTIVATED,function(event)
		local d = itemData[htree][event:GetItem():GetValue()]
		if d then
			selected = d
			guarded(openHier,d)
		end
	end)
	for _,tr in ipairs{tree} do
		tr:Connect(wx.wxEVT_COMMAND_TREE_SEL_CHANGED,function(event)
			guarded(show,itemData[tr][event:GetItem():GetValue()])
		end)
		tr:Connect(wx.wxEVT_COMMAND_TREE_ITEM_ACTIVATED,function(event)
			local d = itemData[tr][event:GetItem():GetValue()]
			if not d or d.kind == "library" then return end
			if d.kind == "file" then
				openInSystem(d.path)		-- a datasheet, a model ...: the system's program
				return
			end
			guarded(function()
				show(d)
				local defRep = d.comp:defaultRepresentation()
				-- A representation, or a component with a schematic only: open it; a component with a drawing: place it
				if d.rep or not (defRep and defRep:kind() == "drawing") then
					openSelected()
				else
					placeSelected()
				end
			end)
		end)
		tr:Connect(wx.wxEVT_COMMAND_TREE_ITEM_RIGHT_CLICK,function(event)
			local d = itemData[tr][event:GetItem():GetValue()]
			if d then
				tr:SelectItem(event:GetItem())
				guarded(popup,d,tr)
			end
		end)
	end
	placeB:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function() placeSelected() end)
	openB:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function() openSelected() end)
	search:Connect(wx.wxEVT_COMMAND_TEXT_UPDATED,function() fill() end)
	for _,ev in ipairs{"libraryOpened","libraryClosed","libraryAdded","libraryChanged","saved"} do
		R.events.subscribe(ev,function()
			fill()
			-- the preview: the item still selected, else nothing
			local sel = tree:GetSelection()
			show(sel:IsOk() and itemData[tree][sel:GetValue()] or nil)
		end,name)
	end
	frame:Connect(wx.wxEVT_CLOSE_WINDOW,function(event)
		if event:CanVeto() then
			frame:Show(false)
			event:Veto()
		else
			event:Skip()
		end
	end)
	R.events.subscribe("appClosing",function() frame:Destroy() frame = nil end,name)
	fill()
	show(nil)
	-- For scripts: the widgets and the functions of the window
	P.window = {frame = frame,tree = tree,projectTree = tree,hierarchyTree = htree,book = book,
		search = search,preview = preview,info = info,fill = fill,
		show = function(lname,cname,rname)
			local c = P.component(lname,cname)
			show(c and {kind = "component",lib = offered(lname),comp = c,rep = rname and c:representation(rname) or nil})
		end,
		place = placeSelected,open = openSelected,
		openHierarchy = function(item)		-- what a double click on an item of the Hierarchy tab does
			local d = itemData[htree][item:GetValue()]
			if d then openHier(d) end
		end}
end

function P.show()
	if not wx then
		return nil,"No window: the project manager functions work without one"
	end
	if not frame then
		buildWindow()
		-- Beside the main window
		local main = require("rigeda.wxgui").frame
		if main then
			local p = main:GetPosition()
			frame:Move(wx.wxPoint(math.max(0,p:GetX()-430),p:GetY()))
		end
	end
	frame:Show(true)
	frame:Raise()
	return frame
end

------------------------------------------------------------------------------------------------------------------------

-- Unloaded or reloaded: its window closes
function P.unload()
	if frame then
		local f = frame
		frame = nil
		f:Destroy()
	end
end

-- The plugin's start: rigeda calls it when the plugin loads, with its settings. Adds the window, its menu
-- items and tools, the numbering checks, and opens at start if settings.openAtStart
function P.init(rigeda,s)
	R = rigeda
	settings = s or {}
	R.events.subscribe("propertyChanged",function(inst,pname)
		if pname == "ref" then
			checkReference(inst)
		end
	end,name)
	R.events.subscribe("placed",function(_,inst,info)
		if info and info.pasted then
			checkReference(inst)
		end
	end,name)
	if wx then
		-- Placing from an offered library adds it to the project: how it is kept is asked
		P.modeAsker = function(lname,pm,cm)
			local parent = frame or require("rigeda.wxgui").frame or wx.NULL
			pm = pm or wx.wxGetSingleChoice("Placing adds the library "..lname.." to the project.\nStore its path",
				"Add library",{"relative","absolute"},parent)
			if pm == "" then return end
			cm = cm or wx.wxGetSingleChoice("Components of "..lname.." are","Add library",{"linked","embedded"},parent)
			if cm == "" then return end
			return pm,cm
		end
		R.gui.addMenu(nil,"&Open the project manager",function() P.show() end,"Ctrl+M")
		R.gui.addMenu(nil,"C&lose the project",function() P.closeProject() end)
		R.gui.addTool("Project manager","addcomponent","Project manager (Ctrl+M): projects, libraries, components",function() P.show() end)
	end
	R.gui.addMenu(nil,"&Number the references",function() numberCommand(false) end)
	R.gui.addMenu(nil,"Number &all the references again",function() numberCommand(true) end)
	R.gui.addMenu(nil,"&Check the references",checkCommand)
	-- up and down the hierarchy
	R.gui.addMenu(nil,"Go &up a level (out of the block)",function() P.goUp() end,"Alt+Up")
	R.gui.addMenu(nil,"Go &down into the selected block",function() P.goDown() end,"Alt+Down")
	if wx then
		R.gui.addTool("Go up","wxART_GO_UP","Go up a level, out of the block descended into (Alt+Up)",function() P.goUp() end)
		R.gui.addTool("Go down","wxART_GO_DOWN","Go down into the selected block (Alt+Down)",function() P.goDown() end)
		if settings.openAtStart ~= false then
			local okG,G = pcall(require,"rigeda.wxgui")
			if okG and G.frame and G.frame:IsShown() then
				P.show()		-- loaded or reloaded while rigeda runs
			else
				R.events.subscribe("appShown",function() P.show() end,name)
			end
		end
	end
end

return P
