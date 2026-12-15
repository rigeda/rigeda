-- rigeda library "sheets": drawing frames with a title block. rigeda runs this file with the library and rigeda as
-- its arguments. The sheets are made by tools/makesheets.lua; this file is not.
--
-- What the library does with a sheet placed in a schematic:
--   * fills in PROJECT, SCHEMATIC, CREATED and MODIFIED (the schematic's dates) when it is placed, when the
--     schematic opens and when it is saved (MODIFIED becomes the save date);
--   * puts the ruler origin on the paper's top left corner and sets the paper of Print to scale (component.lua's
--     paper and landscape), so the rulers read the position on the sheet and the print fills the paper. The origin
--     follows the sheet when it is moved.
-- A sheet has no reference and no pins: it is not annotated and not in the netlist.
local lib = ...
local kit = require("rigeda.libkit")
local paper = require("rigeda.paper")

local L = kit.standard(lib, {
	name = "sheets",
	description = "Drawing sheets with a title block: ANSI A and B",
	version = "0.1",
})

function L.prefix()
	return nil		-- no reference
end

local function date(t)
	return os.date("%Y-%m-%d", t or os.time())
end

local function sheets(sch)
	local out = {}
	for _, inst in ipairs(sch:instances()) do
		if inst.lib == lib.name then
			out[#out + 1] = inst
		end
	end
	return out
end

-- Set a property without an undo step and without making the schematic dirty
local function quietly(sch, inst, name, value)
	if inst.properties[name] == value then return end
	local dirty = sch.dirty
	sch.undo:without(function() inst:setProperty(name, value) end)
	sch.dirty = dirty
end

local function fill(sch, inst)
	quietly(sch, inst, "PROJECT", sch.project and sch.project.name or "")
	quietly(sch, inst, "SCHEMATIC", sch.component and sch.component.name or "")
	quietly(sch, inst, "CREATED", date(sch.created))
	quietly(sch, inst, "MODIFIED", date(sch.modified or sch.created))
end

-- The ruler origin on the paper's corner (the frame is margin units inside it) and the paper for printing
local function frame(sch, inst)
	local comp = inst:component()
	if not comp then return end
	local m = comp.manifest
	local xmin, _, _, ymax = paper.bounds({{kind = "instance", inst = inst}})
	if not xmin then return end
	local x, y = xmin - (m.margin or 0), ymax + (m.margin or 0)
	local ox, oy, set = paper.origin(sch)
	local p = sch.data.paper or {}
	if not set or ox ~= x or oy ~= y or p.size ~= m.paper or p.landscape ~= m.landscape then
		local dirty = sch.dirty
		paper.setOrigin(sch, x, y)
		paper.setPaper(sch, m.paper, m.landscape)
		sch.dirty = dirty
	end
end

function L.events.placed(sch, inst, info)
	local c = inst:component()
	if c and not (info and info.pasted) then
		for _, d in ipairs(c:propertyDefs()) do
			if d.default ~= nil and d.default ~= "" and inst.properties[d.name] == nil then
				inst:setProperty(d.name, d.default)
			end
		end
	end
	fill(sch, inst)
	frame(sch, inst)
end

function L.events.schematicOpened(sch)
	for i, inst in ipairs(sheets(sch)) do
		fill(sch, inst)
		if i == 1 then frame(sch, inst) end	-- the first sheet gives the origin and the paper
	end
end

function L.events.saving(sch)
	for _, inst in ipairs(sheets(sch)) do
		fill(sch, inst)
	end
end

function L.events.schematicChanged(sch)
	local s = sheets(sch)[1]
	if s then
		frame(sch, s)
	end
end

return L
