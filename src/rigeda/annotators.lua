-- Annotators: what fills the annotation slots (doc/Plan.md 23). A slot is a text marked data.slot = {n = <1, 2 ...>,
-- attach = <what it is attached to>}: the drawing it is in (a part, once placed), a part, a pin, a net
-- (rigeda.schematic: Annotation slots). The slots of the parts are empty until an annotator fills them; a schematic's
-- own slots show their markers. A plugin registers an annotator; one is active at a time, or none. Turning one on
-- clears every slot and the new one fills them, so their information never mixes. Which slots it fills and with what
-- is the annotator's: the core tells it what each slot is attached to.
--
--   register(name, spec)      spec = {label = <shown in messages>, text = function(target, slot) -> text or nil}.
--                             target (Schematic:slotTarget): {kind = "instance" | "pin" | "net" | "port" |
--                             "schematic", sch =, inst =, pin =, net =, name =, path =, inner =, blockPath =};
--                             slot = {n =, attach =, pin = <a pin's slot: its name>}. What a plugin registers while
--                             its init runs is its own (removeOwner)
--   unregister(name)          (the active one is turned off first)
--   activate(name)            turns it on (the one before off), fills the slots of the open schematic. true or nil,msg
--   deactivate([name])        turns the active one off (or only if it is name): every slot empty
--   active()                  the name of the active annotator, or nil
--   list()                    {{name =, label =}, ...} in the order registered
--   text(target, slot)        the text of a slot: the active annotator's, or "" (an error in it is reported once)
--   refresh([sch])            the slots of a schematic (default the open one) worked out again (after new results,
--                             another point ...)
--   removeOwner(owner)        the annotators a plugin registered (it is unloaded)
-- Sends annotatorChanged(name or nil) when the active one changes.

local table = table
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local require = require
local type = type

local M = {}
package.loaded[...] = M
_ENV = M

local registry = {}		-- {name =, label =, text =, owner =}, in order
local current			-- the active one's record
local failed = {}		-- name -> true: its error was reported

local function find(name)
	for i,a in ipairs(registry) do
		if a.name == name then return a,i end
	end
end

local function R() return require("rigeda") end

function register(name,spec)
	if type(name) ~= "string" or name == "" then return nil,"An annotator needs a name" end
	if type(spec) ~= "table" or type(spec.text) ~= "function" then return nil,"An annotator needs a text function" end
	local a = find(name)
	local rec = {name = name,label = spec.label or name,text = spec.text,owner = require("rigeda.gui").owner}
	if a then
		local _,i = find(name)
		registry[i] = rec
		if current == a then current = rec end
	else
		registry[#registry + 1] = rec
	end
	failed[name] = nil
	return true
end

function unregister(name)
	local a,i = find(name)
	if not a then return end
	if current == a then deactivate() end
	table.remove(registry,i)
end

function active()
	return current and current.name or nil
end

function list()
	local out = {}
	for _,a in ipairs(registry) do out[#out + 1] = {name = a.name,label = a.label} end
	return out
end

function text(target,slot)
	if not current then return "" end
	local ok,t = pcall(current.text,target,slot)
	if not ok then
		if not failed[current.name] then
			failed[current.name] = true
			R().report("error","Annotator "..current.label..": "..tostring(t))
		end
		return ""
	end
	return t ~= nil and tostring(t) or ""
end

function refresh(sch)
	local rigeda = R()
	sch = sch or rigeda.schematic()
	if sch and sch.kind ~= "drawing" then
		sch:updateTexts()
	end
end

function activate(name)
	local a = find(name)
	if not a then return nil,"No annotator named "..tostring(name) end
	current = a
	failed[name] = nil
	refresh()
	R().events.emit("annotatorChanged",name)
	return true
end

function deactivate(name)
	if not current or (name and current.name ~= name) then return end
	current = nil
	refresh()
	R().events.emit("annotatorChanged",nil)
end

function removeOwner(owner)
	for i = #registry,1,-1 do
		if registry[i].owner == owner then
			if current == registry[i] then deactivate() end
			table.remove(registry,i)
		end
	end
end

return M
