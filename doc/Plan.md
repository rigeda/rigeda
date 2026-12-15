# rigeda: plan

A schematic editor built on [lua-gl](../../lua-gl) and wxLua. The editor itself is small and general: it knows
drawings, components made from library drawings, the connections between them and the plugins. Everything specific to
electronics or to a tool (libraries, netlists, simulators, waveform viewers, checks, reports) is a plugin.

## 1. Principles

* **Small core, everything else in plugins.** The core has no knowledge of SPICE, ERC, BOM or any simulator. A
  plugin gets the full data and derives what it needs.
* **The full data is open.** The core API describes the whole hierarchy: the schematic, its component instances, the
  component definitions they come from, their drawings and pins, down to the basic shapes, and the wires and the nets
  they make. Any plugin can read all of it.
* **Libraries and netlisters are data and Lua.** A library is a folder of components; a component is a folder of
  files. A process specific library with its netlist guidance files works like a PDK.
* **Configured at startup.** A configuration file lists the plugins to load, their settings, the colors and the
  application settings.
* **Everything is scriptable.** The GUI, the Lua terminal and the plugins use the same API, so whatever can be done
  with the mouse can be done in a script, and tested without a window (the headless backend of lua-gl).

## 2. Architecture

```
plugins         library manager, netlister (ngspice mode, ...), simulator launchers, waveform viewer, ...
--------------------------------------------------------------------------------------------------------
core API        schematic data and hierarchy, component instances, connectivity, files, undo, selection,
                configuration, plugin loading, GUI extension points (menus, toolbars, panels, property editors),
                events
--------------------------------------------------------------------------------------------------------
core GUI        main window, canvas, toolbars, status bar, Lua terminal (wxLua, LuaAMS style)
--------------------------------------------------------------------------------------------------------
lua-gl          drawing engine: shapes, ports, connectors, routing, undo, zoom, print (wx / headless backends)
```

### 2.1 Core data model

| Level | What it is | Comes from |
|---|---|---|
| Schematic | a file: sheets, instances, wires, labels, free drawing | the user |
| Component instance | a placed component: reference (R1), properties, position, rotation, its pins | a library component |
| Component definition | manifest, drawing, pins, guidance files | a library component folder (linked) or a copy in the schematic (embedded) |
| Drawing | the lua-gl objects of the component (shapes, text) and its ports (pins) | `symbol.dia` of the component |
| Shapes | lines, rectangles, ellipses, arcs, text with their attributes | lua-gl |
| Wires | lua-gl connectors and segments, junctions | the user |
| Nets | sets of pins connected by wires, junctions and same named labels | derived by the core |

Placing a component uses the file linked insertion that the lua-gl Demo has (`Demo/component.lua`): the component
drawing is loaded into the canvas with `cnvobj:load`, and the instance keeps the map from the drawing's IDs to the
objects and ports on the canvas (the `IDMAP` that `load` returns). That is what lets the core answer "which shapes and
pins belong to R1" and "which library file is R1 from".

### 2.2 Core API (first sketch)

```lua
sch = rigeda.schematic()             -- the open schematic
sch:instances()                      -- array of instances
inst.ref, inst.properties            -- "R1", {VALUE = "10k", ...}
inst:definition()                    -- the component definition: manifest, files, source (path, linked/embedded)
inst:pins()                          -- {number=, name=, type=, port=<lua-gl port>, net=<net>}
inst:shapes()                        -- the lua-gl objects of the instance
sch:wires()                          -- lua-gl connectors and their segments
sch:nets()                           -- {name=, pins={...}, wires={...}}, derived from the connectivity
sch:place(componentFolder, x, y)     -- interactive when x,y are not given
sch:connect(...), sch:label(...), sch:setProperty(inst, name, value), sch:annotate()
rigeda.config                        -- the configuration (read only for plugins, except their own settings)
rigeda.gui                           -- extension points: addMenu, addTool, addPanel, propertyEditor
rigeda.events                        -- subscribe: placed, deleted, connected, propertyChanged, saved, loaded, ...
```

The exact API is designed in phase 1 together with the first plugins that use it.

## 3. Configuration

A Lua file loaded at startup, `config.lua` next to the application, with an optional user file that overrides it:

```lua
return {
	plugins = {                                   -- loaded in this order
		{name = "library", path = "plugins/library", settings = {libraries = {"libs/basic"}}},
		{name = "netlister", path = "plugins/netlister", settings = {modes = {"ngspice"}}},
	},
	colors = {
		background = {255, 255, 255},
		grid = {200, 200, 200},
		wire = {0, 120, 0},
		junction = {0, 120, 0},
		component = {160, 0, 0},
		pin = {0, 0, 160},
		text = {0, 0, 0},
		selection = {255, 0, 255},
	},
	library = {
		pathMode = "relative",                    -- library path stored in the schematic: "relative" (to the
		                                          -- schematic file) or "absolute"
		componentMode = "linked",                 -- "linked": use the library's current version when opening;
		                                          -- "embedded": the schematic keeps its own copy
	},
	grid = {x = 10, y = 10, snap = true, visible = true},
}
```

The colors map onto the lua-gl visual attributes (`cnvobj.viewOptions`), so changing them needs no code.

## 4. Plugins

A plugin is a Lua module in its own folder (as in LuaAMS `plugins.lua`). It returns a table:

```lua
return {
	_VERSION = "1.0",
	_DESCRIPTION = "Library browser",
	requires = {},                         -- names of plugins it needs; a missing one is a clear startup error
	init = function(rigeda, settings) end, -- called after loading: add menus, tools, panels, subscribe to events
}
```

* Plugins are loaded in the order of the configuration file, after their `requires`.
* A plugin's functions are also available in the Lua terminal, so they can be scripted.
* A plugin that fails to load is reported and the others still load.

## 5. Libraries

### 5.1 Folders and files

```
<library>/                  a library is a folder
  library.lua               (optional) name, description, version
  <component>/              a component is a folder; its name is the component name
    component.lua           manifest (5.2)
    symbol.dia              the drawing, saved by lua-gl; its ports are the pins
    netlist.<mode>.lua      netlist guidance for a netlister mode: netlist.ngspice.lua, netlist.qspice.lua, ...
    preview.svg             (optional) picture for the library browser (can be made with the headless backend)
    doc.md, *.pdf           (optional) documentation
    *.lib, *.mod, ...       (optional) model files the guidance refers to with $(COMPDIR)
```

### 5.2 Component manifest (`component.lua`)

```lua
return {
	description = "Resistor",
	prefix = "R",                         -- reference prefix: R1, R2, ...
	pins = {                              -- port = the ID of the port in symbol.dia
		{number = "1", name = "A", type = "passive", port = "P1"},
		{number = "2", name = "B", type = "passive", port = "P2"},
	},
	properties = {                        -- shown in the property editor; type for the editor and checks
		{name = "VALUE", default = "1k", type = "text", visible = true},
		{name = "TC1", default = "", type = "text"},
		{name = "TC2", default = "", type = "text"},
	},
}
```

### 5.3 Linked or embedded, relative or absolute

* Each instance stores where its component came from: library and component folder, with the path relative to the
  schematic file or absolute (setting `library.pathMode`).
* `componentMode = "linked"`: opening the schematic loads the component from the library, so library updates show up.
  The schematic also keeps a copy so it still opens if the library is missing (with a warning).
* `componentMode = "embedded"`: the schematic keeps the component's text files (manifest, drawing, guidance files) and
  uses them; the library is not read. A command updates the embedded copy from the library on request.

## 6. Netlist guidance files

`netlist.<mode>.lua` is a Lua file that returns a table:

```lua
return {
	template = "R$(refnum) %(1) %(2)?( R=$(VALUE))?( TC1=$(TC1))?( TC2=$(TC2))",
	top = {                               -- lines for the top of the netlist file
		{priority = 10, text = ".include $(COMPDIR)/models.lib"},
	},
	bottom = {                            -- lines for the bottom of the netlist file
		{priority = 50, text = ".option temp=27"},
	},
	-- optional Lua for anything the template cannot express. Returns the lines of the instance, or nil to use the
	-- template. It can also add top and bottom lines with out:top(priority, text) and out:bottom(priority, text).
	lua = function(inst, nets, out)
	end,
}
```

### 6.1 Template language

Three constructs:

| Write | Meaning |
|---|---|
| `$(NAME)` | the value of the property NAME. Built in: `$(refnum)` (number of the reference), `$(ref)` (the reference), `$(COMPDIR)` (the component folder) |
| `%(n)` | the name of the net at pin number n |
| `?( ... )` | an optional part: written only if every `$()` and `%()` directly in it has a value. Optional parts can be nested |

Everything else is copied as it is, so SPICE syntax like `{Rval*2}` passes through. Conditions with alternatives
(else parts, defined/not defined) go in the `lua` section.

Examples (checked with a prototype of the expansion, a gsub with `%b()`):

| Template | Properties | Line |
|---|---|---|
| `R$(refnum) %(1) %(2)?( R=$(VALUE))?( TC1=$(TC1))?( TC2=$(TC2))` | VALUE=1k, TC2=0.001 | `R2 in 0 R=1k TC2=0.001` |
| `V$(refnum) %(1) %(2)?( DC $(DC_VALUE))?( AC $(ACMAG)?( $(ACPHASE)))` | DC_VALUE=5, ACMAG=1 | `V1 in 0 DC 5 AC 1` |
| same | ACMAG=1, ACPHASE=90 | `V2 in 0 AC 1 90` |
| `E$(refnum) %(1) %(2) %(3) %(4)?( $(GAIN))` | GAIN=10 | `E1 in 0 c1 0 10` |

A template can have several lines (for example a current controlled source and its sense source).

### 6.2 Top and bottom sections

* The top lines of all instances are collected and written in priority order (lower number first), then the instance
  lines, then the bottom lines in priority order.
* Identical lines are written once, so 50 resistors sharing one `.include` give one line.
* The netlister mode can add its own top and bottom lines (title, `.end`).

## 7. Netlister plugin

* A general engine: walks the instances, picks each one's `netlist.<mode>.lua`, expands it, collects the top and
  bottom sections, writes the file.
* A **mode** gives the file name pattern, the header and footer, the net naming rules (ngspice: the ground net is `0`)
  and how to report an instance without a guidance file for that mode.
* First mode: **ngspice**.
* Other plugins use it: a simulation launcher asks it for the netlist and runs the simulator.

Later plugins (each separate): ngspice launcher, QSpice launcher, waveform viewer, ERC, BOM, library editor.

## 8. lua-gl work needed

* **Mouse wheel** in the backend interface, for zooming at the mouse.
* **Instance data on objects**: a documented place on lua-gl objects and ports for the application's data (instance
  and pin identity), saved with the drawing.
* **Rotating and flipping a group** with its ports and its text kept readable.
* **Component linking in the engine**: move the file linked insertion of `Demo/component.lua` into a reusable form
  (load with an ID map, update from the file, embedded copy).
* **Connectivity query**: which ports are connected through connectors and junctions (the router already tracks it).
* **Speed** on large schematics: rendering everything on each refresh, the BFS router.
* **Cursor** shapes through the backend.

## 9. Phases

1. **Core foundation**: application shell (wx, LuaAMS style: GUI structures, glue, terminal), configuration file,
   plugin loader, schematic data model and file, the core API to read the hierarchy, headless test suite.
2. **Components**: library folder format, placing components (linked and embedded, relative and absolute paths),
   properties and the property editor, references and annotation, rotate/flip, wires, junctions, labels.
3. **Library plugin**: library browser (folders as libraries, components with previews), placing from it, a basic
   library of components (R, C, L, diode, sources, controlled sources, ground).
4. **Netlister plugin**: guidance file loading, template expansion, top/bottom sections, Lua sections, ngspice mode,
   golden netlist tests (schematic + library → expected netlist, headless).
5. **Next plugins**: ngspice launcher, waveform viewer, ERC, BOM, QSpice, library editor.

## 10. Testing

* Every phase adds headless tests: the core API on sample schematics, placing and connecting components, netlists
  compared with expected files.
* The GUI is checked as with the lua-gl Demo: driven by scripts on the wx backend plus hands on testing.

## 11. Open questions

* Embedded components: which files of the component folder go into the schematic (only the text files: manifest,
  drawing, guidance; model files too?).
* Net names: from labels only, or also a property on a wire; automatic names for the others (N1, N2, ...).
* Several sheets and hierarchical blocks: when, and how the core describes them.
* Pin types (input, output, passive, power, ...): a fixed list in the core or defined by the libraries.
