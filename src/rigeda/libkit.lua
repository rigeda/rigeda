-- Helpers for library code: the standard library.lua, so that a library does not have to write its own.
--
-- Why: rigeda's core does not read a component's description, prefix, pins or properties itself. It asks the
-- library's code (library.lua, see project.lua: Library code), which may keep them anywhere and mean anything by
-- them. A library without code has none: its parts are placed and connected, but get no reference prefix, no
-- property values, no pins for the netlist. Most libraries simply keep these in each component's component.lua;
-- kit.standard is the code that reads them from there. A new project's library.lua is made with it, and so is the
-- basic library's.
--
--   kit.standard(lib, spec) -> the table library.lua returns. library.lua is then just:
--
--       local lib = ...
--       local kit = require("rigeda.libkit")
--       return kit.standard(lib, {name = "mylib", version = "1.0",
--           pinTypes = {"passive", "input", "output", "power"}})
--
--     spec: the library's own data (name, description, version, pinTypes, ...), copied into the table.
--     What the table then answers for each component, from its component.lua:
--       description = "Resistor"         its description           (shown in the project manager)
--       prefix = "R"                     its reference prefix      (placed as R?; "U" when not given)
--       pins = {{number = "1", name = "A", type = "passive", port = "P1"}, ...}
--                                        its pins: number and name, type, and the port of the drawing each is
--                                        (without pins: one pin per port of the placed drawing, numbered in order)
--       properties = {{name = "VALUE", default = "1k", visible = true, format = "$(VALUE)", description = "..."}, ...}
--                                        its properties and their default values
--     and from the component's folder:
--       netlist.<mode>.lua               how a netlister writes it (netlist.ngspice.lua; see plugins/netlister)
--     It also does, for the library's instances:
--       placed                           a part placed (not pasted) gets the default property values and the
--                                        reference <prefix>?
--       contextMenu                      menu.lua of the library folder, then of the component's folder (both
--                                        optional) change the part's right click menu (kit.menuFunction)
--     A library changes or adds to the table before returning it: its own answers (L.prefix = function(comp) ...
--     end), more events (L.events.netsComputed = ..., as the basic library does).
--
--   kit.menuFunction(file) -> the function a menu.lua file returns, or nil
--
-- The core does not use this module: a library chooses to.

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local loadfile = loadfile
local setmetatable = setmetatable
local pcall = pcall
local require = require
local _G = _G

local M = {}
package.loaded[...] = M
_ENV = M

-- The function a menu.lua file returns: function(inst, items, rigeda) that changes the right click menu of an
-- instance. nil when there is no such file, or it does not load (reported) or returns no function
function menuFunction(file)
	local R = require("rigeda")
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

-- The standard library code: the table library.lua returns, its answers read from each component.lua (see
-- above). spec: the library's own data (name, description, version, pinTypes, ...), copied in
function standard(lib,spec)
	local R = require("rigeda")
	local L = {}
	for k,v in pairs(spec or {}) do
		L[k] = v
	end

	function L.description(comp)
		return comp.manifest.description or ""
	end

	function L.prefix(comp)
		return comp.manifest.prefix or "U"
	end

	function L.pins(comp)
		local out = {}
		if type(comp.manifest.pins) == "table" then
			for _,p in ipairs(comp.manifest.pins) do
				out[#out + 1] = {number = tostring(p.number),name = p.name or tostring(p.number),type = p.type,
					port = p.port or p.name}
			end
			return out
		end
		local rep = comp:defaultRepresentation()
		for k,p in ipairs(rep and rep:ports() or {}) do
			out[#out + 1] = {number = tostring(k),name = p.name,port = p.name}
		end
		return out
	end

	function L.propertyDefs(comp)
		return type(comp.manifest.properties) == "table" and comp.manifest.properties or {}
	end

	function L.netlist(comp,mode)
		local file = R.files.join(comp.folder,"netlist."..tostring(mode)..".lua")
		if not R.files.isFile(file) then return nil end
		local t,msg = R.data.load(file,true,comp,R)
		if not t then
			R.report("error",msg)
			return nil
		end
		return t
	end

	L.events = {}

	function L.events.placed(_,inst,info)
		if info and info.pasted then return end
		local c = inst:component()
		if not c then return end
		for _,d in ipairs(c:propertyDefs()) do
			if d.default ~= nil and d.default ~= "" and inst.properties[d.name] == nil then
				inst:setProperty(d.name,d.default)
			end
		end
		if not inst.ref then
			inst:setRef((c:prefix() or "U").."?")
		end
	end

	function L.events.contextMenu(inst,items)
		local c = inst:component()
		if not c then return end
		for _,file in ipairs{R.files.join(lib.folder,"menu.lua"),R.files.join(c.folder,"menu.lua")} do
			local f = menuFunction(file)
			if f then
				local ok,msg = pcall(f,inst,items,R)
				if not ok then
					R.report("error",file..": "..tostring(msg))
				end
			end
		end
	end

	return L
end

return M
