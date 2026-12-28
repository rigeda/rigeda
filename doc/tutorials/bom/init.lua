-- bom plugin: a bill of materials of the open schematic, the plugin of the tutorial "Your first plugin"
-- (https://rigeda.org/docs/Your_first_plugin.html).
--
-- Settings: property = the property that is the value (default "VALUE"); file = the CSV file's name, in the
-- schematic's folder (default "<schematic>.bom.csv").
--
-- Plugin functions (rigeda.plugins.get("bom")):
--   list([sch])           the lines of the bill: {{comp=, value=, count=, refs = {...}}, ...}, or nil and why
--   write([sch[, file]])  writes the bill as a CSV file: the file, or nil and why
-- It adds a method to every part: inst:value(), the part's value (its own, else its component's default).
local name = ...		-- the name the plugin manager gave this plugin

local P = {
	_VERSION = "1.0",
	_DESCRIPTION = "BOM: the parts of the schematic, counted by value",
	requires = {},
}

local R			-- rigeda, given to init
local settings	-- this plugin's settings, given to init

-- The value of a part: its own, else the default its component gives
local function valueOf(inst,prop)
	local v = inst:getProperty(prop)
	if v == nil then
		for _,def in ipairs(inst:propertyDefs()) do
			if def.name == prop then v = def.default end
		end
	end
	return v and tostring(v) or ""
end

-- The lines of the bill of materials: one for each component and value
function P.list(sch)
	sch = sch or R.schematic()
	if not sch then return nil,"No schematic is open" end
	local lines,byKey = {},{}
	for _,inst in ipairs(sch:instances()) do
		local ref = inst.ref or ""
		if ref ~= "" and ref:sub(1,1) ~= "#" then		-- #GND1 and #SPICE1 are not parts
			local value = valueOf(inst,settings.property or "VALUE")
			local key = inst.comp.."|"..value
			local line = byKey[key]
			if not line then
				line = {comp = inst.comp,value = value,count = 0,refs = {}}
				byKey[key] = line
				lines[#lines + 1] = line
			end
			line.count = line.count + 1
			line.refs[#line.refs + 1] = ref
		end
	end
	table.sort(lines,function(a,b)
		if a.comp ~= b.comp then return a.comp < b.comp end
		return a.value < b.value
	end)
	return lines
end

-- A CSV field: in quotes when it has a comma or a quote
local function csv(s)
	s = tostring(s)
	if s:find('[,"]') then
		return '"'..s:gsub('"','""')..'"'
	end
	return s
end

-- Write the bill of materials as a CSV file
function P.write(sch,file)
	sch = sch or R.schematic()
	local lines,msg = P.list(sch)
	if not lines then return nil,msg end
	file = file or R.files.join(sch.component.folder,settings.file or (sch.component.name..".bom.csv"))
	local out = {"Component,Value,Count,References"}
	for _,l in ipairs(lines) do
		out[#out + 1] = csv(l.comp)..","..csv(l.value)..","..l.count..","..csv(table.concat(l.refs," "))
	end
	local ok,err = R.files.writeFile(file,table.concat(out,"\n").."\n")
	if not ok then return nil,err end
	return file
end

-- inst:value(): the part's value, its own or its component's default (the method bom adds to every part)
local function instValue(inst)
	return valueOf(inst,settings.property or "VALUE")
end

-- The plugin's start: rigeda calls it when the plugin loads, with its settings
function P.init(rigeda,s)
	R = rigeda
	settings = s or {}

	-- Tools > BOM > Bill of materials (the plugin's own submenu): write the file and list the lines in the log
	R.gui.addMenu(nil,"Bill of materials",function()
		local file,msg = P.write()
		if not file then
			R.report("warning",msg)
			return
		end
		for _,l in ipairs(P.list()) do
			print(l.count.." x "..l.comp.." "..l.value..": "..table.concat(l.refs," "))
		end
		R.report("info","Bill of materials written to "..file)
	end)

	-- The status bar counts the parts when one is placed or deleted (the events give the schematic)
	local function count(sch)
		local n = 0
		for _,l in ipairs(P.list(sch) or {}) do n = n + l.count end
		R.gui.message("Parts: "..n)
	end
	R.events.subscribe("placed",count,name)
	R.events.subscribe("deleted",count,name)

	-- Every part gets the method value(). rigeda's classes are plain tables: what a plugin adds to rigeda.Instance,
	-- every instance has, and the other plugins and the Lua terminal can call it. A name another plugin took is left
	if R.Instance.value == nil then
		R.Instance.value = instValue
	elseif R.Instance.value ~= instValue then
		R.report("warning","bom: rigeda.Instance.value is another plugin's; bom does not add it")
	end
end

-- Unloaded or reloaded: rigeda takes the plugin's menu items and listeners away itself, but not what it added to
-- the classes
function P.unload()
	if R and R.Instance.value == instValue then R.Instance.value = nil end
end

return P
