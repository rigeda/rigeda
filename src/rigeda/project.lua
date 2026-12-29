-- Projects, libraries, components and representations.
--
-- On disk:
--   <project>/project.lua                 {name=, libraries = {{name=, path=, pathMode=, componentMode=}, ...}, data=,
--                                          netStyles= (see Schematic:applyNetStyles)}
--   <library>/library.lua                 (optional) the library's code: what the library means (see below)
--   <library>/<component>/component.lua   {default = <the representation placed>, description=, prefix=, pins=,
--                                          properties=, ...; representations = {{name=, file=}, ...} (optional)}
--   <library>/<component>/*.dia           drawings (lua-gl save strings); *.sch schematics (see schematic.lua);
--                                          any other files (datasheets, models, spreadsheets ...) belong to it too
-- A component is its folder: every file in it describes the same component. Its representations are its drawings
-- and schematics (any of them can be placed or opened); default says which one is placed. What a placed part's
-- details are (a schematic, a model) is for the netlisters to find in the folder (their traversal lists).
-- The project folder is itself a library (named after the project), always linked. A library folder without a
-- project.lua opens as a project as well, to edit the library (openProject).
-- The representations: those a component.lua lists, then every other .dia and .sch file of the folder, named after
-- the file without its extension (with the extension when that name is taken).
-- component.lua, project.lua and schematics are data: they run without globals.
--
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
-- functions to work out its fields); it returns the library's data and hooks:
--   name=, description=, version=, pinTypes = {...} (or a function returning one),
--   events = {<event name> = function(...)}   the events of the library's instances and of the schematics that use
--                          the library (rigeda.lua); e.g. placed(sch, inst, info), contextMenu(inst, items),
--                          netsComputed(sch, nets, buses)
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
local Project,Library,Component,Representation = R.Project,R.Library,R.Component,R.Representation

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

-- The lua-gl drawing of the representation (a lua-gl save string), or nil when it is empty
function Representation:drawing()
	if self:kind() == "schematic" then
		local t,msg = data.load(self.file)
		if not t then
			return nil,msg
		end
		if not t.drawing or t.drawing == "" then
			return nil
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

local function newLibrary(project,spec,isProject)
	local lib = setmetatable({
		project = project,
		name = spec.name,
		storedPath = spec.path,
		pathMode = spec.pathMode or (files.isAbs(spec.path) and "absolute" or "relative"),
		componentMode = isProject and "linked" or (spec.componentMode or "linked"),
		isProject = isProject or false,
	},R.meta.Library)
	lib.folder = files.abs(spec.path,project.folder)
	return lib
end

-- A library that is not in a project (a library offered to add): its folder and name. Its code runs as in a project
function library(folder,name)
	folder = files.abs(folder)
	return setmetatable({
		name = name or files.name(folder),
		folder = folder,
		storedPath = folder,
		pathMode = "absolute",
		componentMode = "linked",
		isProject = false,
	},R.meta.Library)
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
	self._code = nil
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

-- Run library.lua once (when the library is first used): the table it returns (its data and hooks) and the environment
-- it ran in, which its components' files run in. {} without a library.lua, when it fails (reported), and when its code
-- may not run (rigeda.trustLibrary)
local function runLibrary(self)
	if self._code then
		return
	end
	self._code,self._env = {},setmetatable({},{__index = _G})
	local file = files.join(self.folder,"library.lua")
	if not files.isFile(file) or not R.trustLibrary(self) then
		return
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
		return
	end
	self._code = type(res) == "table" and res or {}
	self._env = env
end

-- The table library.lua returned: the library's data (name, description, version, pinTypes) and its events, or {}
function Library:code()
	runLibrary(self)
	return self._code
end

-- The environment library.lua ran in: its components' files (component.lua, netlist.<mode>.lua, menu.lua) run in it,
-- so they can use what it defines
function Library:env()
	runLibrary(self)
	return self._env
end

-- The data of library.lua (its table), or {}
function Library:info()
	return self:code()
end

-- The pin types of the library (its pinTypes), or {}
function Library:pinTypes()
	local t = self:code().pinTypes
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
-- Project

local PROJECTFILE = "project.lua"

-- library.lua of a new project: the data of the project's library (its components describe themselves)
LIBRARYCODE = [==[-- The project's library: its data, and any code its components' files can use (what this file defines is their
-- environment). Each component describes itself in its component.lua.
return {
	pinTypes = {"passive", "input", "output", "bidirectional", "power", "unspecified"},
}
]==]

-- Make a new project in folder (made if needed). Returns the project or nil,msg
function newProject(folder,name)
	folder = files.abs(folder)
	if files.isFile(files.join(folder,PROJECTFILE)) then
		return nil,"There is already a project in "..folder
	end
	local ok,msg = files.mkdirs(folder)
	if not ok then
		return nil,msg
	end
	ok,msg = data.save(files.join(folder,PROJECTFILE),{name = name or files.name(folder),libraries = {}},"rigeda project")
	if not ok then
		return nil,msg
	end
	local lf = files.join(folder,"library.lua")
	if not files.isFile(lf) then
		ok,msg = files.writeFile(lf,LIBRARYCODE)
		if not ok then
			return nil,msg
		end
	end
	return openProject(folder)
end

-- A library folder: it has a library.lua or a component (a folder with a component.lua)
local function isLibraryFolder(folder)
	if files.isFile(files.join(folder,"library.lua")) then
		return true
	end
	for _,d in ipairs(files.list(folder,"directory")) do
		if files.isFile(files.join(folder,d,"component.lua")) then
			return true
		end
	end
	return false
end

-- Open the project in folder. Returns the project or nil,msg.
-- A library folder without a project.lua opens as a project too (to edit the library): its name is the folder's, it
-- has no other libraries, and project.lua is written only when the project is saved (a library is added to it)
function openProject(folder)
	folder = files.abs(folder)
	local t,msg
	if not files.isFile(files.join(folder,PROJECTFILE)) and files.isDir(folder) and isLibraryFolder(folder) then
		t = {name = files.name(folder),libraries = {}}
	else
		t,msg = data.load(files.join(folder,PROJECTFILE))
	end
	if not t then
		return nil,"Not a project: "..msg
	end
	local prj = setmetatable({
		folder = folder,
		name = t.name or files.name(folder),
		data = t.data or {},
		netStyles = t.netStyles,
		libs = {},
	},R.meta.Project)
	prj.libs[1] = newLibrary(prj,{name = prj.name,path = "."},true)
	for _,spec in ipairs(t.libraries or {}) do
		if spec.name == prj.name then
			return nil,"A library has the name of the project: "..spec.name
		end
		prj.libs[#prj.libs + 1] = newLibrary(prj,spec)
	end
	return prj
end

-- The libraries of the project, the project's own library first
function Project:libraries()
	return self.libs
end

-- The project's library with this name (its own library is the first), or nil,msg
function Project:library(name)
	for _,l in ipairs(self.libs) do
		if l.name == name then
			return l
		end
	end
	return nil,"The project has no library "..tostring(name)
end

-- The project's own library
function Project:ownLibrary()
	return self.libs[1]
end

local function storePath(prj,abs,pathMode)
	if pathMode == "relative" then
		local r = files.rel(abs,prj.folder)
		if not r then
			return abs,"absolute","The library "..abs.." is on another drive: its path is stored absolute"
		end
		return r,"relative"
	end
	return abs,"absolute"
end

-- Add a library: spec = {name=, path=, pathMode=, componentMode=}. path is absolute or relative to the current folder.
-- pathMode ("relative" or "absolute": how the path is kept) and componentMode ("linked" or "embedded": how parts are
-- placed from it, unless the placing says) must be given: the core chooses neither. Returns the library (and a
-- warning) or nil,msg.
function Project:addLibrary(spec)
	if type(spec) ~= "table" or type(spec.name) ~= "string" or type(spec.path) ~= "string" then
		return nil,"addLibrary needs {name=, path=}"
	end
	if self:library(spec.name) then
		return nil,"The project already has a library "..spec.name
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
	local lib = newLibrary(self,{name = spec.name,path = stored,pathMode = mode,componentMode = componentMode})
	self.libs[#self.libs + 1] = lib
	return lib,warning
end

-- Change how a library is kept: opts = {pathMode=, componentMode=}. componentMode applies to components placed from
-- now on. Returns the library (and a warning) or nil,msg
function Project:setLibrary(name,opts)
	local lib,msg = self:library(name)
	if not lib then
		return nil,msg
	end
	if lib.isProject then
		return nil,"The project's own library is always linked with a relative path"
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

-- Take a library out of the project (not its own; the folder stays). Returns true or nil,msg
function Project:removeLibrary(name)
	for i = 2,#self.libs do
		if self.libs[i].name == name then
			table.remove(self.libs,i)
			return true
		end
	end
	return nil,"The project has no library "..tostring(name).." to remove"
end

-- Write project.lua
function Project:save()
	local libs = {}
	for i = 2,#self.libs do
		local l = self.libs[i]
		libs[#libs + 1] = {name = l.name,path = l.storedPath,pathMode = l.pathMode,componentMode = l.componentMode}
	end
	return data.save(files.join(self.folder,PROJECTFILE),{name = self.name,libraries = libs,data = self.data,netStyles = self.netStyles},
		"rigeda project")
end

-- Make a component in the project library for a new schematic: <project>/<name>/component.lua and schematic.sch.
-- Returns the component or nil,msg
function Project:newSchematic(name)
	if type(name) ~= "string" or not name:match("^[%w_%-%.]+$") then
		return nil,"A schematic name can have letters, digits, _ - and ."
	end
	local folder = files.join(self.folder,name)
	if files.exists(folder) then
		return nil,"There is already a "..name.." in the project"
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
	local lib = self:ownLibrary()
	lib:refresh()
	return lib:component(name)
end

return M
