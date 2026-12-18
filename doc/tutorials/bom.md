# Your first plugin: a bill of materials

This tutorial writes a small plugin step by step: **bom** makes a bill of materials of the open schematic. It lists
the parts, one line for each component and value, counts them, and writes the list to a CSV file you can open in a
spreadsheet. It also shows the number of parts in the status bar.

You need rigeda running and a schematic with a few parts (see [Getting started](../../README.md#run-rigeda)). The
plugin is about 110 lines of Lua, and you can copy the whole of it at the end. It is also in rigeda's folder:
`doc/tutorials/bom/init.lua`.

## 1. A plugin is a folder

Make a folder for your plugins, anywhere you like, for example `<home>/rigeda-plugins`. In it make the folder `bom`
and in that the file `init.lua`. rigeda runs `init.lua` when it loads the plugin.

## 2. The plugin's table

`init.lua` returns a table. rigeda reads a few keys of it, and everything else in it is the plugin's own API:

```lua
local name = ...		-- the name the plugin manager gave this plugin

local P = {
	_VERSION = "1.0",
	_DESCRIPTION = "BOM: the parts of the schematic, counted by value",
	requires = {},
}
```

* `...` is what rigeda passes to the file: the plugin's name (and its folder). The name is how other code finds the
  plugin, and it marks what the plugin adds, so rigeda can take it away again when the plugin is reloaded.
* `_VERSION` and `_DESCRIPTION` are shown in the plugin manager.
* `requires` lists the plugins that must load before this one. bom needs none.

Two variables keep what `init` is given (step 6):

```lua
local R			-- rigeda, given to init
local settings	-- this plugin's settings, given to init
```

## 3. Read a part's value

Each part on a schematic is an **instance**. `inst:getProperty(name)` gives a property that was set on the part. If it
was never set, the part has its component's default, which `inst:propertyDefs()` lists:

```lua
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
```

## 4. Make the list

`R.schematic()` is the open schematic and `sch:instances()` its instances. Each instance has its reference
(`inst.ref`, such as R1) and its component's name (`inst.comp`, such as R). Ground symbols and SPICE directives have
references that start with `#`: they are not parts, so the list leaves them out.

The lines are kept in `lines` (for their order) and in `byKey` (to find the line of a component and value):

```lua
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
```

`P.list` is in the plugin's table, so it is part of the plugin's API: the Lua terminal and other plugins can call it
(Try it out, step 5). When something goes wrong it returns `nil` and the reason, as rigeda's own functions do.

## 5. Write the CSV file

A value such as `2k, 1%` has a comma, so in a CSV file it goes in quotes:

```lua
-- A CSV field: in quotes when it has a comma or a quote
local function csv(s)
	s = tostring(s)
	if s:find('[,"]') then
		return '"'..s:gsub('"','""')..'"'
	end
	return s
end
```

The file goes beside the schematic: `sch.component.folder` is the schematic's folder and `sch.component.name` its
name. `R.files` has the file functions (`join`, `writeFile`, `readFile` ...):

```lua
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
```

## 6. init: a menu item

rigeda calls `P.init(rigeda, settings)` when the plugin loads. Here the plugin adds what the user sees.
`R.gui.addMenu(menu, label, action)` adds a menu item. `print` goes to the log panel under the drawing, and
`R.report(level, text)` shows a message there and in the status bar:

```lua
-- The plugin's start: rigeda calls it when the plugin loads, with its settings
function P.init(rigeda,s)
	R = rigeda
	settings = s or {}

	-- Tools > Bill of materials: write the file and list the lines in the log
	R.gui.addMenu("&Tools","Bill of materials",function()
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
```

## 7. init: listen to events

rigeda sends **events** when things happen: a part was placed, a part was deleted, a schematic was opened ...
`R.events.subscribe(event, function, owner)` calls the function each time. The owner is the plugin's name, so that
rigeda can unsubscribe it when the plugin is reloaded. `placed` and `deleted` give the schematic (and the instance),
and `R.gui.message` writes in the status bar:

```lua
	-- The status bar counts the parts when one is placed or deleted (the events give the schematic)
	local function count(sch)
		local n = 0
		for _,l in ipairs(P.list(sch) or {}) do n = n + l.count end
		R.gui.message("Parts: "..n)
	end
	R.events.subscribe("placed",count,name)
	R.events.subscribe("deleted",count,name)
end

return P
```

`help("events")` in the Lua terminal lists every event and what it gives.

## Try it out

1. **Add it.** Plugins > Plugin manager > **Add...**, choose the `bom` folder, and keep the name `bom`. It is listed
   as "not loaded": select it and click **Load now**. (At the next start it loads by itself.)
2. **Use it.** Open a schematic and click Tools > Bill of materials. The lines show in the log panel, such as
   `2 x R 1k: R1 R2`, and the file `<schematic>.bom.csv` is beside the schematic.
3. **See the events.** Place a part, or delete one: the status bar shows `Parts: <n>`.
4. **Change its settings.** In the plugin manager select bom > **Settings...** and type
   `{file = "parts.csv"}`. The plugin reloads with them; Bill of materials now writes `parts.csv`. To count another
   property than VALUE: `{property = "PART"}`.
5. **Call it from the Lua terminal:**
   ```
   bom = rigeda.plugins.get("bom")
   for _, l in ipairs(bom.list()) do print(l.count, l.comp, l.value) end
   help(bom)
   ```
   `help(bom)` lists the plugin's functions with the comments above them.
6. **Change the code.** Edit `init.lua`, for example the `print` line, save it and click **Reload** in the plugin
   manager. The plugin's menu item and events are taken away and added again from the new code; no restart.

If the plugin has an error, the plugin manager shows it in red with the message, and the log panel has the details.

## Next

* [Add a simulator](xyce.md): a larger plugin that runs Xyce and shows its waveforms.
* The plugins that come with rigeda are in its `plugins` folder; `plugins/instances/init.lua` is a small one.
* [The Lua API](../../README.md#use-the-api-lua-terminal-or-plugins), and in the Lua terminal `help()` and
  `find("text")`.

## The whole plugin

```lua
-- bom plugin: a bill of materials of the open schematic, the plugin of the tutorial "Your first plugin"
-- (doc/tutorials/bom.md).
--
-- Settings: property = the property that is the value (default "VALUE"); file = the CSV file's name, in the
-- schematic's folder (default "<schematic>.bom.csv").
--
-- Plugin functions (rigeda.plugins.get("bom")):
--   list([sch])           the lines of the bill: {{comp=, value=, count=, refs = {...}}, ...}, or nil and why
--   write([sch[, file]])  writes the bill as a CSV file: the file, or nil and why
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

-- The plugin's start: rigeda calls it when the plugin loads, with its settings
function P.init(rigeda,s)
	R = rigeda
	settings = s or {}

	-- Tools > Bill of materials: write the file and list the lines in the log
	R.gui.addMenu("&Tools","Bill of materials",function()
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
end

return P
```
