-- Helpers for library code (a library's library.lua, see project.lua). The core does not use this module: a library
-- chooses to, and can change or add to what it gives.
--
--   kit.standard(lib, spec) -> a table for library.lua to return: the fields of spec (name, description, version,
--   pinTypes, ...) and answers that read these component.lua fields:
--     description = "Resistor",
--     prefix = "R",
--     pins = {{number = "1", name = "A", type = "passive", port = "P1"}, ...}  (without pins: one pin per port of the
--            default representation, numbered in port order)
--     properties = {{name = "VALUE", default = "1k", visible = true, format = "$(VALUE)", description = "..."}, ...}
--   and the events:
--     placed: a placed instance (not a pasted one) gets the default property values and the reference <prefix>?
--     contextMenu: menu.lua of the library folder, then of the component folder (optional), returns
--                  function(inst, items, rigeda) that changes the right click menu items of the instance
--     netlist(comp, mode): the component's netlist.<mode>.lua (a table, see plugins/netlister), or nil
--   kit.menuFunction(file) -> the function of a menu.lua file, or nil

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

-- A table for library.lua to return (return kit.standard(lib, {name =, description =, version =, pinTypes =, ...})):
-- the fields of spec, and answers that read the component.lua fields description, prefix ("U" without),
-- pins and properties (see above): description(comp), prefix(comp), pins(comp), propertyDefs(comp),
-- netlist(comp, mode) (the component's netlist.<mode>.lua), and the events placed (the default property values,
-- the reference <prefix>?, not for a pasted instance) and contextMenu (menu.lua of the library folder, then of the
-- component folder). A library can change or add to what it gives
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
