-- Libraries, components and representations.
--
-- On disk:
--   <library>/library.data.lua            (optional) the library's data, a table file (no code; rigeda writes it):
--                                          {name=, description=, version=, pinTypes = {...},
--                                          libraries = {{name=, path=, pathMode=, componentMode=}, ...} (the libraries
--                                          its schematics use), data=, netStyles= (see Schematic:applyNetStyles)}
--   <library>/library.lua                 (optional) the library's code (see below)
--   <library>/<component>/component.lua   {default = <the representation placed>, description=, prefix=, pins=,
--                                          properties=, ...; representations = {{name=, file=}, ...} (optional)}
--   <library>/<component>/*.dia           drawings (lua-gl save strings); *.sch schematics (see schematic.lua);
--                                          any other files (datasheets, models, spreadsheets ...) belong to it too
-- There are only libraries: the one opened (rigeda.openLibrary) is the one being worked on, which the project manager
-- calls the project. A library's schematics place parts from it and from the other libraries it uses: its list of the
-- libraries it uses (in its data file: by name, where each one is and how it is kept: path relative or absolute,
-- parts linked or embedded). A part records its library's name only; the name is looked up in the list of the
-- library its schematic (a component) belongs to. A project.lua of before is read as a library's data and replaced by library.data.lua.
-- A component is its folder: every file in it describes the same component. Its representations are its drawings
-- and schematics (any of them can be placed or opened); default says which one is placed. What a placed part's
-- details are (a schematic, a model) is for the netlisters to find in the folder (their traversal lists).
-- The representations: those a component.lua lists, then every other .dia and .sch file of the folder, named after
-- the file without its extension (with the extension when that name is taken).

-- A component describes itself: its component.lua gives what the core and the plugins ask (Component:description(),
-- prefix(), pins(), propertyDefs()), read by the core:
--   description = "Resistor", prefix = "R",
--   pins = {{number=, name=, type=, port=<the port that draws it>}, ...}  (without pins: one per port of the default
--          representation, numbered in port order)
--   properties = {{name=, default=, visible=, format=, description=}, ...}
-- Other files of its folder are read by whoever needs them (Component:run: netlist.<mode>.lua for the netlister,
-- menu.lua for the right click menu).
-- Library code. library.lua (optional) runs once, when the library is first used, with the library and rigeda as its
-- arguments (...). What it defines is the environment its components' files run in (component.lua can use its
-- functions to work out its fields). Its data (name, description, version, pinTypes ...) is in library.data.lua, not
-- here; it returns its hooks, or nothing when it has none:
--   events = {<event name> = function(...)}   the events of the library's instances and of the schematics that use
--                          the library (rigeda.lua); e.g. placed(sch, inst, info), contextMenu(inst, items),
--                          netsComputed(sch, nets, buses)
--   pinTypes = function(lib) ... end   (optional) pin types worked out, when its data file has none
-- Library code runs without asking, unless the configuration's askLibraryTrust is set (rigeda.trustLibrary).

local setmetatable = setmetatable
local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local table = table
local require = require
local pcall = pcall
local loadfile = loadfile
local _G = _G

local files = require("rigeda.files")
local data = require("rigeda.data")
local tu = require("tableUtils")

local M = {}
package.loaded[...] = M
_ENV = M

local R = require("rigeda")
local Library,Component,Representation = R.Library,R.Component,R.Representation

------------------------------------------------------------------------------------------------------------------------
-- Representation

local function newRepresentation(comp,spec)
	return setmetatable({
		component = comp,
		name = spec.name,
		file = files.join(comp.folder,spec.file),
		spec = spec,
	},R.meta.Representation)
end

-- "schematic" for a .sch file, "drawing" for a .dia file, else "file"
function Representation:kind()
	local e = files.ext(self.file):lower()
	if e == "sch" then return "schematic" end
	if e == "dia" then return "drawing" end
	return "file"
end

-- The file's name in the component's folder
function Representation:fileName()
	return files.name(self.file)
end

-- The text of the file
function Representation:read()
	return files.readFile(self.file)
end

-- The lua-gl drawing of the representation (a lua-gl save string), or nil when it is empty. A schematic's: the
-- annotation slots of its parts say which part (attach.inst, attach.id: doc/Plan.md 23), for the schematic placed as
-- a part
function Representation:drawing()
	if self:kind() == "schematic" then
		local t,msg = data.load(self.file)
		if not t then
			return nil,msg
		end
		if not t.drawing or t.drawing == "" then
			return nil
		end
		if t.drawing:find("slot",1,true) and #(t.instances or {}) > 0 then
			local d = tu.s2tr(t.drawing)
			local owner = {}
			for _,rec in ipairs(t.instances) do
				for _,id in ipairs(rec.objs or {}) do owner[id] = rec.id end
			end
			local changed
			for _,o in ipairs(d and d.obj or {}) do
				local sl = type(o.data) == "table" and o.data.slot
				if type(sl) == "table" and owner[o.id] then
					local a = type(sl.attach) == "table" and sl.attach or (sl.pin and {kind = "pin",pin = sl.pin}) or
						{kind = "drawing"}
					if a.kind == "pin" then
						a = {kind = "pin",pin = a.pin,inst = owner[o.id]}
					else
						a = {kind = "instance",id = owner[o.id]}
					end
					o.data.slot = {n = sl.n,attach = a}
					changed = true
				end
			end
			if changed then return tu.t2sr(d) end
		end
		return t.drawing
	end
	local s,msg = self:read()
	if not s then
		return nil,msg
	end
	return s
end

-- The ports of the representation: {name=, x=, y=} in file order. For a drawing they are its lua-gl ports, named by
-- their name field or else their ID in the file. For a schematic they are its own ports: the named lua-gl ports of no
-- instance (and the port labels of an old file, TEXT objects with data.hierPort), each name once.
function Representation:ports()
	local s = self:drawing()
	local t = s and tu.s2tr(s)
	local out = {}
	if self:kind() == "schematic" then
		local seen,instPorts = {},{}
		local file = data.load(self.file)
		for _,rec in ipairs(file and file.instances or {}) do
			for _,p in ipairs(rec.ports or {}) do
				if p.id then instPorts[p.id] = true end
			end
		end
		for _,p in ipairs(t and t.port or {}) do
			if p.name and not instPorts[p.id] and not seen[p.name] then
				seen[p.name] = true
				out[#out + 1] = {name = p.name,x = p.x,y = p.y}
			end
		end
		for _,o in ipairs(t and t.obj or {}) do
			if o.shape == "TEXT" and type(o.data) == "table" and o.data.hierPort and not seen[o.data.text] then
				seen[o.data.text] = true
				out[#out + 1] = {name = o.data.text,x = o.x[1],y = o.y[1]}
			end
		end
		return out
	end
	for _,p in ipairs(t and t.port or {}) do
		out[#out + 1] = {name = p.name or p.id,x = p.x,y = p.y}
	end
	return out
end


------------------------------------------------------------------------------------------------------------------------
-- Component

-- A component in a folder. lib is its library; embedded is true for the copy in a schematic's embedded folder
function newComponent(lib,folder,name,embedded)
	local comp = setmetatable({
		library = lib,
		folder = files.norm(folder),
		name = name or files.name(folder),
		embedded = embedded or false,
	},R.meta.Component)
	local manifest,msg = data.load(files.join(folder,"component.lua"),lib and lib:env() or nil)
	if not manifest then
		comp.error = msg
		manifest = {}
	end
	comp.manifest = manifest
	return comp
end

-- Its representations: the ones component.lua lists, then the drawings (.dia) and schematics (.sch) of the
-- folder it does not list. Kept until the component changes
function Component:representations()
	if self._reps then
		return self._reps
	end
	local reps = {}
	local specs = {}
	local names,used = {},{}
	for _,spec in ipairs(type(self.manifest.representations) == "table" and self.manifest.representations or {}) do
		specs[#specs + 1] = spec
		names[spec.name] = true
		used[tostring(spec.file):lower()] = true
	end
	local found = files.list(self.folder,"file")
	table.sort(found)
	for _,f in ipairs(found) do
		local e = files.ext(f):lower()
		if (e == "dia" or e == "sch") and not used[f:lower()] then
			local n = f:sub(1,-#e-2)
			if names[n] then n = f end
			names[n] = true
			specs[#specs + 1] = {name = n,file = f}
		end
	end
	for _,spec in ipairs(specs) do
		reps[#reps + 1] = newRepresentation(self,spec)
	end
	self._reps = reps
	return reps
end

-- The component's schematics (its .sch representations), the one named "schematic" first
function Component:schematics()
	local out = {}
	for _,r in ipairs(self:representations()) do
		if r:kind() == "schematic" then
			if r.name == "schematic" then table.insert(out,1,r) else out[#out + 1] = r end
		end
	end
	return out
end

-- The representation with this name (a drawing, schematic or other file of the folder), or nil,msg
function Component:representation(name)
	for _,r in ipairs(self:representations()) do
		if r.name == name then
			return r
		end
	end
	return nil,"Component "..self.name.." has no representation "..tostring(name)
end

-- The representation placed by default: manifest.default, else the first one
function Component:defaultRepresentation()
	if self.manifest.default then
		return self:representation(self.manifest.default)
	end
	return self:representations()[1]
end

-- All the files of the component folder, relative to it
function Component:files()
	return files.tree(self.folder)
end

-- The full path of a file of the component's folder
function Component:path(rel)
	return files.join(self.folder,rel)
end

------------------------------------------------------------------------------------------------------------------------
-- Library

local DATAFILE = "library.data.lua"	-- a library's data: a table file (data.loadTable), written by rigeda
local OLDFILE = "project.lua"		-- what it was called before: read once, then replaced by DATAFILE

-- The library.lua files rigeda wrote for new projects before (only pin types): replaced by the data file's pinTypes
OLDCODE = {
	[[-- The code of the project's library: what its components mean. It reads the component.lua fields in the
-- standard way (rigeda.libkit); change or add to it for the project's own needs.
local lib = ...		-- the library (the second argument is rigeda, the API, for code you add)
local kit = require("rigeda.libkit")
return kit.standard(lib, {
	pinTypes = {"passive", "input", "output", "bidirectional", "power", "unspecified"},
})
]],
	[[-- The project's library: its data, and any code its components' files can use (what this file defines is their
-- environment). Each component describes itself in its component.lua.
return {
	pinTypes = {"passive", "input", "output", "bidirectional", "power", "unspecified"},
}
]],
}

-- The library's data file, read once: {name=, description=, version=, pinTypes=, libraries=, data=, netStyles=, ...}
-- or {}. A project.lua of before is read when there is no data file, and replaced by one
local function loadData(self)
	if self._data then
		return self._data
	end
	local file = files.join(self.folder,DATAFILE)
	local old = files.join(self.folder,OLDFILE)
	local t,msg
	if files.isFile(file) then
		t,msg = data.loadTable(file)
	elseif files.isFile(old) then
		t,msg = data.load(old)
		if t then
			-- a library.lua that rigeda wrote (pin types only) goes: they are in the data file now
			local code = files.join(self.folder,"library.lua")
			local text = files.isFile(code) and files.readFile(code):gsub("\r\n","\n")
			local written
			for _,c in ipairs(OLDCODE) do written = written or text == c end
			if written then
				t.pinTypes = t.pinTypes or tu.copyTable(NEWPINTYPES,{},true)
			end
			if data.saveTable(file,t,"rigeda library data") then
				files.removeTree(old)
				if written then files.removeTree(code) end
			end
		end
	end
	if not t then
		if msg then R.report("error","Library "..tostring(self.name)..": "..tostring(msg)) end
		t = {}
	end
	self._data = t
	self.data = type(t.data) == "table" and t.data or {}
	self.netStyles = t.netStyles
	return t
end

-- A library object: the library in folder, known by name. owner: the library whose list holds it (nil for one opened,
-- offered or embedded with parts); spec: how the owner keeps it {path=, pathMode=, componentMode=}
local function makeLibrary(folder,name,owner,spec)
	spec = spec or {}
	local lib = setmetatable({
		folder = folder,
		name = name,
		owner = owner,
		storedPath = spec.path or folder,
		pathMode = spec.pathMode or "absolute",
		componentMode = spec.componentMode or "linked",
	},R.meta.Library)
	loadData(lib)
	lib.name = lib.name or lib:ownName()
	return lib
end

-- A library by its folder, in no library's list (opened, offered, or the copy embedded with parts): name as it is
-- called (default: its own name)
function at(folder,name)
	return makeLibrary(files.abs(folder),name)
end

-- Its own name: the name in its data file, else its folder's
function Library:ownName()
	return loadData(self).name or files.name(self.folder)
end

-- Its data (the data file's table): name, description, version, pinTypes, libraries, data, netStyles ...
function Library:info()
	return loadData(self)
end

-- The libraries it uses (its list), itself first
function Library:libraries()
	if not self.libs then
		self.libs = {self}
		for _,spec in ipairs(loadData(self).libraries or {}) do
			if type(spec) == "table" and type(spec.name) == "string" and type(spec.path) == "string" then
				self.libs[#self.libs + 1] = makeLibrary(files.abs(spec.path,self.folder),spec.name,self,spec)
			end
		end
	end
	return self.libs
end

-- The library with this name as this library calls it: itself (its own name, or the name it is known by), or one of
-- its list. nil,msg when there is none
function Library:library(name)
	if name == self.name or name == self:ownName() then
		return self
	end
	local libs = self:libraries()
	for i = 2,#libs do
		if libs[i].name == name then
			return libs[i]
		end
	end
	return nil,"Library "..tostring(self.name).." has no library "..tostring(name)
end

-- The components of the library (folders with a component.lua), sorted by name
function Library:components()
	if self._comps then
		return self._comps
	end
	local out = {}
	for _,d in ipairs(files.list(self.folder,"directory")) do
		if files.isFile(files.join(self.folder,d,"component.lua")) then
			out[#out + 1] = newComponent(self,files.join(self.folder,d),d)
		end
	end
	self._comps = out
	return out
end

-- The library's component with this name, or nil,msg
function Library:component(name)
	for _,c in ipairs(self:components()) do
		if c.name == name then
			return c
		end
	end
	return nil,"Library "..self.name.." has no component "..tostring(name)
end

-- Read the folder again (after components or library.lua were changed on disk)
function Library:refresh()
	self._comps = nil
	CODE[self.folder] = nil
end

-- Make a new component in the library: a folder with component.lua and the empty representation files.
-- spec = {representations = {{name=, file=}, ...}, default=, ...any other manifest fields}; without
-- representations it gets one drawing, symbol.dia. Returns the component or nil,msg
function Library:newComponent(name,spec)
	if type(name) ~= "string" or not name:match("^[%w_%-%.]+$") then
		return nil,"A component name can have letters, digits, _ - and ."
	end
	local folder = files.join(self.folder,name)
	if files.exists(folder) then
		return nil,"There is already a "..name.." in "..self.name
	end
	local manifest = tu.copyTable(spec or {},{},true)
	if type(manifest.representations) ~= "table" or #manifest.representations == 0 then
		manifest.representations = {{name = "symbol",file = "symbol.dia"}}
	end
	manifest.default = manifest.default or manifest.representations[1].name
	local ok,msg = files.mkdirs(folder)
	if not ok then
		return nil,msg
	end
	ok,msg = data.save(files.join(folder,"component.lua"),manifest,"rigeda component")
	if not ok then
		return nil,msg
	end
	for _,r in ipairs(manifest.representations) do
		local f = files.join(folder,r.file)
		if not files.isFile(f) then
			if files.ext(r.file):lower() == "sch" then
				ok,msg = data.save(f,require("rigeda.schematic").emptyFile(),"rigeda schematic")
			else
				ok,msg = files.writeFile(f,"")
			end
			if not ok then
				return nil,msg
			end
		end
	end
	self:refresh()
	return self:component(name)
end

-- Add a representation to a component: spec = {name=, file=}. The file is made empty if it is not there.
-- Returns the representation or nil,msg
function Component:addRepresentation(spec)
	if type(spec) ~= "table" or type(spec.name) ~= "string" or type(spec.file) ~= "string" then
		return nil,"addRepresentation needs {name=, file=}"
	end
	if self:representation(spec.name) then
		return nil,self.name.." already has a representation "..spec.name
	end
	local m = self.manifest
	if type(m.representations) ~= "table" then
		m.representations = {}
		for _,r in ipairs(self:representations()) do
			m.representations[#m.representations + 1] = r.spec
		end
	end
	m.representations[#m.representations + 1] = {name = spec.name,file = spec.file}
	local f = files.join(self.folder,spec.file)
	if not files.isFile(f) then
		local ok,msg = files.writeFile(f,"")
		if not ok then
			return nil,msg
		end
	end
	local ok,msg = data.save(files.join(self.folder,"component.lua"),m,"rigeda component")
	if not ok then
		return nil,msg
	end
	self._reps = nil
	return self:representation(spec.name)
end

-- Change fields of the component's component.lua and write it: fields = {description =, prefix =, default =,
-- properties =, pins =, ...}; a field set to false is taken out (pins = false: the pins follow the default
-- representation's ports). representations cannot be changed here (addRepresentation). Sends componentChanged(comp).
-- Returns true or nil,msg
function Component:setFields(fields)
	if type(fields) ~= "table" then
		return nil,"setFields needs a table"
	end
	if fields.representations ~= nil then
		return nil,"The representations are changed with addRepresentation"
	end
	if fields.default and not self:representation(fields.default) then
		return nil,self.name.." has no representation "..tostring(fields.default)
	end
	local m = tu.copyTable(self.manifest,{},true)
	for k,v in pairs(fields) do
		if v == false then
			m[k] = nil
		else
			m[k] = v
		end
	end
	local ok,msg = data.save(files.join(self.folder,"component.lua"),m,"rigeda component")
	if not ok then
		return nil,msg
	end
	self.manifest = m
	self._reps = nil
	R.events.emit("componentChanged",self)
	return true
end

CODE = {}	-- folder -> {code =, env =}: a library's code runs once, however many lists name it

-- Run library.lua once (when the library is first used): the table it returns (its hooks) and the environment it ran
-- in, which its components' files run in. {} without a library.lua, when it fails (reported), and when its code may
-- not run (rigeda.trustLibrary)
local function runLibrary(self)
	if CODE[self.folder] then
		return CODE[self.folder]
	end
	local c = {code = {},env = setmetatable({},{__index = _G})}
	CODE[self.folder] = c
	local file = files.join(self.folder,"library.lua")
	if not files.isFile(file) or not R.trustLibrary(self) then
		return c
	end
	local env = setmetatable({},{__index = _G})
	local chunk,msg = loadfile(file,"t",env)
	local ok,res
	if chunk then
		ok,res = pcall(chunk,self,R)
	else
		res = msg
	end
	if not ok then
		R.report("error","Library "..self.name..": "..tostring(res))
		return c
	end
	c.code = type(res) == "table" and res or {}
	c.env = env
	return c
end

-- The table library.lua returned (its hooks: events), or {}
function Library:code()
	return runLibrary(self).code
end

-- The environment library.lua ran in: its components' files (component.lua, netlist.<mode>.lua, menu.lua) run in it,
-- so they can use what it defines
function Library:env()
	return runLibrary(self).env
end

-- The pin types of the library (its data's pinTypes, else its code's), or {}
function Library:pinTypes()
	local t = loadData(self).pinTypes or self:code().pinTypes
	if type(t) == "function" then
		local ok,res = pcall(t,self)
		t = ok and res
	end
	return type(t) == "table" and t or {}
end

-- Run a Lua file of the component's folder (netlist.ngspice.lua, menu.lua ...) in its library's environment, with the
-- component and rigeda as its arguments: the table it returns. nil without the file; nil,msg when it fails
function Component:run(file)
	local path = files.join(self.folder,file)
	if not files.isFile(path) then
		return nil
	end
	return data.load(path,self.library and self.library:env() or true,self,R)
end

-- Its description (component.lua: description), or nil
function Component:description()
	return self.manifest.description
end

-- Its reference prefix (component.lua: prefix: "R" places R?), or nil: a part without references (a sheet, a ground)
function Component:prefix()
	return self.manifest.prefix
end

-- Its pins (component.lua: pins): {{number=, name=, type=, port=}, ...}. Without pins: one pin per port of the default
-- representation, numbered in port order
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

-- Its properties (component.lua: properties): {{name=, default=, visible=, format=, description=}, ...}
function Component:propertyDefs()
	return type(self.manifest.properties) == "table" and self.manifest.properties or {}
end

-- The definition of a property ({name =, default =, description =, ...}), or nil
function Component:propertyDef(name)
	for _,d in ipairs(self:propertyDefs()) do
		if d.name == name then
			return d
		end
	end
end

------------------------------------------------------------------------------------------------------------------------
-- Opening, making and changing libraries

-- A library folder: it has a data file, a library.lua or a component (a folder with a component.lua)
local function isLibraryFolder(folder)
	if files.isFile(files.join(folder,DATAFILE)) or files.isFile(files.join(folder,OLDFILE))
		or files.isFile(files.join(folder,"library.lua")) then
		return true
	end
	for _,d in ipairs(files.list(folder,"directory")) do
		if files.isFile(files.join(folder,d,"component.lua")) then
			return true
		end
	end
	return false
end

-- Open the library in folder (to work on it). Returns the library or nil,msg
function open(folder)
	folder = files.abs(folder)
	if not files.isDir(folder) then
		return nil,"No folder "..folder
	end
	if not isLibraryFolder(folder) then
		return nil,"Not a library: "..folder
	end
	local lib = at(folder)
	for i,l in ipairs(lib:libraries()) do
		if i > 1 and l.name == lib.name then
			return nil,"A library of its list has its own name: "..l.name
		end
	end
	return lib
end

-- The pin types a new library starts with
NEWPINTYPES = {"passive","input","output","bidirectional","power","unspecified"}

-- Make a new library in folder (made if needed), with its data file. Returns it (opened) or nil,msg
function create(folder,name)
	folder = files.abs(folder)
	if files.isFile(files.join(folder,DATAFILE)) or files.isFile(files.join(folder,OLDFILE)) then
		return nil,"There is already a library in "..folder
	end
	local ok,msg = files.mkdirs(folder)
	if not ok then
		return nil,msg
	end
	ok,msg = data.saveTable(files.join(folder,DATAFILE),{name = name or files.name(folder),libraries = {},
		pinTypes = tu.copyTable(NEWPINTYPES,{},true)},"rigeda library data")
	if not ok then
		return nil,msg
	end
	return open(folder)
end

local function storePath(owner,abs,pathMode)
	if pathMode == "relative" then
		local r = files.rel(abs,owner.folder)
		if not r then
			return abs,"absolute","The library "..abs.." is on another drive: its path is stored absolute"
		end
		return r,"relative"
	end
	return abs,"absolute"
end

-- Add a library to its list: spec = {name=, path=, pathMode=, componentMode=}. path is absolute or relative to the
-- current folder. pathMode ("relative" or "absolute": how the path is kept) and componentMode ("linked" or
-- "embedded": how parts are placed from it, unless the placing says) must be given: the core chooses neither.
-- Returns the library (and a warning) or nil,msg. Saved with Library:save()
function Library:addLibrary(spec)
	if type(spec) ~= "table" or type(spec.name) ~= "string" or type(spec.path) ~= "string" then
		return nil,"addLibrary needs {name=, path=}"
	end
	if self:library(spec.name) then
		return nil,"The library "..self.name.." already has a library "..spec.name
	end
	local abs = files.abs(spec.path)
	if not files.isDir(abs) then
		return nil,"No folder "..abs
	end
	local pathMode,componentMode = spec.pathMode,spec.componentMode
	if pathMode ~= "relative" and pathMode ~= "absolute" then
		return nil,"pathMode must be relative or absolute"
	end
	if componentMode ~= "linked" and componentMode ~= "embedded" then
		return nil,"componentMode must be linked or embedded"
	end
	local stored,mode,warning = storePath(self,abs,pathMode)
	local lib = makeLibrary(abs,spec.name,self,{path = stored,pathMode = mode,componentMode = componentMode})
	local libs = self:libraries()
	libs[#libs + 1] = lib
	return lib,warning
end

-- Change how a library of its list is kept: opts = {pathMode=, componentMode=}. componentMode applies to components
-- placed from now on. Returns the library (and a warning) or nil,msg
function Library:setLibrary(name,opts)
	local lib,msg = self:library(name)
	if not lib then
		return nil,msg
	end
	if lib == self then
		return nil,"A library is not in its own list"
	end
	local warning
	if opts.pathMode then
		if opts.pathMode ~= "relative" and opts.pathMode ~= "absolute" then
			return nil,"pathMode must be relative or absolute"
		end
		lib.storedPath,lib.pathMode,warning = storePath(self,lib.folder,opts.pathMode)
	end
	if opts.componentMode then
		if opts.componentMode ~= "linked" and opts.componentMode ~= "embedded" then
			return nil,"componentMode must be linked or embedded"
		end
		lib.componentMode = opts.componentMode
	end
	return lib,warning
end

-- Take a library out of its list (the folder stays). Returns true or nil,msg
function Library:removeLibrary(name)
	local libs = self:libraries()
	for i = 2,#libs do
		if libs[i].name == name then
			table.remove(libs,i)
			return true
		end
	end
	return nil,"The library "..self.name.." has no library "..tostring(name).." to remove"
end

-- Write its data file: its list, data and netStyles, with the other keys the file has
function Library:save()
	local t = tu.copyTable(loadData(self),{},true)
	local list = {}
	local libs = self:libraries()
	for i = 2,#libs do
		local l = libs[i]
		list[#list + 1] = {name = l.name,path = l.storedPath,pathMode = l.pathMode,componentMode = l.componentMode}
	end
	t.libraries = list
	t.name = self:ownName()
	t.data = self.data
	t.netStyles = self.netStyles
	local ok,msg = data.saveTable(files.join(self.folder,DATAFILE),t,"rigeda library data")
	if ok then
		self._data = t
	end
	return ok,msg
end

-- Make a component in the library for a new schematic: <library>/<name>/component.lua and schematic.sch.
-- Returns the component or nil,msg
function Library:newSchematic(name)
	if type(name) ~= "string" or not name:match("^[%w_%-%.]+$") then
		return nil,"A schematic name can have letters, digits, _ - and ."
	end
	local folder = files.join(self.folder,name)
	if files.exists(folder) then
		return nil,"There is already a "..name.." in the library"
	end
	local ok,msg = data.save(files.join(folder,"component.lua"),{
		representations = {{name = "schematic",file = "schematic.sch"}},
		default = "schematic",
	},"rigeda component")
	if not ok then
		return nil,msg
	end
	ok,msg = data.save(files.join(folder,"schematic.sch"),require("rigeda.schematic").emptyFile(),"rigeda schematic")
	if not ok then
		return nil,msg
	end
	self:refresh()
	return self:component(name)
end

return M
