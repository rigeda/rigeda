# rigeda: plan

A schematic editor built on [lua-gl](../../lua-gl) and wxLua. The editor itself is small and general: it knows
libraries, components and their drawings, the instances placed from them, the ports, the connections between them and
the plugins. Everything specific to electronics or to a tool (library formats, pin types, netlists, simulators,
waveform viewers, checks, reports) is a plugin.

## 1. Principles

* **Small core, everything else in plugins.** The core has no knowledge of SPICE, ERC, BOM, pin types, templates or
  any simulator. A plugin gets the full data and derives what it needs.
* **The full data is open.** The core API describes the whole hierarchy: projects and libraries, components and their
  representations, the instances placed from them, their ports, down to the basic shapes, and the wires and the nets
  they make. Any plugin can read all of it.
* **The core carries concepts, not meaning.** It knows that an instance has ports and properties and that a net has a
  name. What a port type is, or whether a connection makes sense electrically, is for plugins. The core does no
  checking of that kind.
* **Plugins extend the core API.** The core classes are plain tables in the API; a plugin adds its keys to them (for
  example a library plugin adds `type` to the port class), so the next plugin uses them as if they were core methods.
* **Libraries and netlisters are data and Lua.** A library is a folder of components; a component is a folder of
  files. A process specific library with its netlist guidance files works like a PDK.
* **A library carries its own meaning** (16). Its code, `library.lua`, answers the core's questions about its
  components and handles their events; no plugin knows what a library's components mean.
* **Configured at startup.** A configuration file lists the plugins to load, their settings, the colors and the
  application settings. A project file holds the settings of a project.
* **Everything is scriptable.** The GUI, the Lua terminal and the plugins use the same API, so whatever can be done
  with the mouse can be done in a script, and tested without a window (the headless backend of lua-gl).

## 2. Architecture

```
plugins         library manager (with its library format), netlister (ngspice mode, ...), simulator launchers,
                waveform viewer, ...
--------------------------------------------------------------------------------------------------------
core API        projects and libraries, components and representations, instances, ports, connectivity, nets,
                files, undo, selection, configuration, plugin loading, API extension, GUI extension points
                (menus, toolbars, panels, property editors), events
--------------------------------------------------------------------------------------------------------
core GUI        main window, canvas, toolbars, status bar, Lua terminal (wxLua, LuaAMS style)
--------------------------------------------------------------------------------------------------------
lua-gl          drawing engine: shapes, ports, connectors, routing, undo, zoom, print (wx / headless backends)
```

### 2.1 Core data model

| Level | What it is | Comes from |
|---|---|---|
| Library | a folder of components | a folder on disk |
| Project | a library that is being worked on, plus the project settings (2.3) | a folder with `project.lua` |
| Component | a folder of files: one or more representations plus any other files | a component folder in a library |
| Representation | a drawing (`*.dia`) or schematic (`*.sch`) of the component; any of them can be placed or opened | a file of the component folder |
| Instance | a placed component: the representation used, properties (key/value), position, rotation, its ports | a component of a library (linked or embedded, 2.3) |
| Port | a connection point of an instance: a lua-gl port with a name | a port in the representation's drawing |
| Shapes | lines, rectangles, ellipses, arcs, text with their attributes | lua-gl |
| Wires | lua-gl connectors and segments, junctions | the user |
| Net | a set of ports connected by wires and junctions; has properties, one of them its name | derived by the core |

### 2.2 Components and representations

* A component can have several representations, each a drawing file in the component folder: for example a symbol, an
  IEC symbol and a schematic.
* **A component is its folder** (section 21): every file in it describes the same component. Its drawings and
  schematics are its representations, and any of them can be placed (a schematic placed as it is shows its saved
  drawing, its ports are its pins). The only relation recorded is `default`, the one placed. A component whose
  folder has a schematic is a hierarchical block whichever file is placed: descend opens the schematic, and the
  netlisters find it through their traversal lists. That replaces multiple sheets: a large design is split into
  blocks, not sheets. (The earlier `abstracts` relation is gone.)
* A schematic is always a representation of a component, so each schematic of a project has its own component folder
  in the project.
* The core only records the relation. It does not check that the symbol's ports match the schematic's, or anything
  else; a plugin that cares (the netlister, an ERC) checks it.
* Which representation is placed is in the component's file read by the core (`component.lua`, `default`, 5.1).
  Everything else in that file belongs to the library's code (5.2).

### 2.3 Placing a component

Placing uses the file linked insertion that the lua-gl Demo has (`Demo/component.lua`): the representation's drawing
is loaded into the canvas with `cnvobj:load`, and the instance keeps the map from the drawing's IDs to the objects and
ports on the canvas (the `IDMAP` that `load` returns). That is what lets the core answer "which shapes and ports belong
to R1" and "which component is R1".

An instance refers to its component by library name, component name and representation. The project file maps each
library name to a path, so a moved library is fixed in one place. An instance of an embedded library is read from the
`embedded` folder of its schematic (3.2) instead.

### 2.4 Property texts

* The properties shown on the schematic, and their format, are TEXT items in the component's drawing: when the
  properties of a component are defined (by hand or by a library editor), texts for the ones to show are placed in the
  drawing at their default places.
* A property text has `data.format`, for example `"$(ref)"` or `"DC $(DC)"`: `$(NAME)` is the instance's property
  NAME and `$(ref)` its reference. The core shows the expanded format and updates it when a property changes.
* After placement the texts can be moved on their own (phase 2, with the editing operations); which properties an
  instance shows can be changed per instance by a property plugin.

### 2.5 Nets

* A net's name is one of its properties. A **label** placed on a wire sets the name of that net.
* Nets without a name get a number (N1, N2, ...) in any order; the numbering only has to be unique.
* Two labels with the same name connect their nets.

### 2.6 Core API (first sketch)

```lua
prj = rigeda.project()               -- the open project
prj:libraries()                      -- the libraries the project uses, the project itself first
lib:components(), comp:representations(), rep.abstracts
sch = rigeda.schematic()             -- the open schematic (a representation of a component of the project)
sch:instances()                      -- array of instances
inst.ref, inst.properties            -- "R1", {VALUE = "10k", ...}
inst:component(), inst:representation()
inst:ports()                         -- {name=, port=<lua-gl port>, net=<net>}
inst:shapes()                        -- the lua-gl objects of the instance
inst:descend()                       -- the representation it abstracts, if any (hierarchy)
sch:wires()                          -- lua-gl connectors and their segments
sch:nets()                           -- {properties = {name=...}, ports={...}, wires={...}}, derived
sch:place(library, component, rep, x, y)   -- interactive when x,y are not given
sch:connect(...), sch:label(...), sch:setProperty(inst, name, value)
rigeda.config                        -- the configuration (read only for plugins, except their own settings)
rigeda.Instance, rigeda.Port, ...    -- the core classes: plugins add their own keys to them
rigeda.gui                           -- extension points: addMenu, addTool, addPanel, propertyEditor
rigeda.events                        -- subscribe: placed, deleted, connected, propertyChanged, saved, loaded, ...
```

* Every object of a class finds the class's keys through its metatable, so a key a plugin adds to `rigeda.Instance`
  is there for every instance, including those made before the plugin was loaded.
* Each object also has `obj.data[pluginName]`, a table where a plugin keeps its own data; it is saved with the
  schematic.

The exact API is designed in phase 1 together with the first plugins that use it.

## 3. Configuration

### 3.1 Application configuration

A Lua file loaded at startup, `userconfig.lua` next to the application, which loads `config.lua` (the file rigeda
writes) and can change it:

```lua
return {
	plugins = {                                   -- loaded in this order
		{name = "projectmanager", path = "plugins/projectmanager", settings = {}},
		{name = "netlister", path = "plugins/netlister", settings = {modes = {"ngspice"}}},
	},
	colors = {
		background = {255, 255, 255},
		grid = {200, 200, 200},
		wire = {0, 120, 0},
		junction = {0, 120, 0},
		component = {160, 0, 0},
		port = {0, 0, 160},
		text = {0, 0, 0},
		selection = {255, 0, 255},
	},
	grid = {x = 10, y = 10, snap = true, visible = true},
	defaults = {pathMode = "relative", componentMode = "linked"},   -- for new libraries added to a project
}
```

The colors map onto the lua-gl visual attributes (`cnvobj.viewOptions`), so changing them needs no code.

### 3.2 Project settings

A project is a folder. It is also a library: its components (the blocks being designed, each with its schematic and
symbol) are component folders like in any library. `project.lua` in the folder holds the project settings:

```lua
return {
	name = "amp",
	libraries = {                                 -- the project itself is always the first library
		{name = "basic",  path = "../libs/basic",  pathMode = "relative", componentMode = "embedded"},
		{name = "sky130", path = "C:/pdk/sky130",  pathMode = "absolute", componentMode = "linked"},
	},
}
```

* **`pathMode`**, per library: the library path is stored relative to the project folder or absolute.
* **`componentMode`**, per library: how instances of that library's components are kept.
  * `"linked"`: opening a schematic loads the component from the library, so library updates show up. The project's
    own components are always linked.
  * `"embedded"`: all the files of the component folder, binary ones included, are copied as last saved in the
    library into the schematic's own folder, in `embedded/<library>/<component>/`, and the schematic refers to them
    with that relative path; the library is not read. A command updates the copy from the library on request.

So a project can link its own blocks and a PDK while embedding parts from a general library.

```
<project>/
  project.lua
  amp/                      a schematic is a component of the project library
    component.lua           representations: schematic, symbol (abstracts schematic)
    schematic.sch
    symbol.dia
    embedded/basic/R/       embedded components of this schematic, all their files
  bias/
    ...
```

## 4. Plugins

A plugin is a Lua module in its own folder (as in LuaAMS `plugins.lua`). It returns a table:

```lua
return {
	_VERSION = "1.0",
	_DESCRIPTION = "Library browser",
	requires = {},                         -- names of plugins it needs; a missing one is a clear startup error
	init = function(rigeda, settings) end, -- called after loading: extend the API, add menus, tools, panels,
	                                       -- subscribe to events
}
```

* Plugins are loaded in the order of the configuration file, after their `requires`.
* A plugin's functions are also available in the Lua terminal, so they can be scripted.
* A plugin that fails to load is reported and the others still load.
* **Right click menu**: before the menu of an instance is shown, the core sends a `contextMenu` event with the instance
  and the list of menu items (`{label=, action=function(inst) end}`). The core's own items (rotate, delete, ...) are
  already in the list; every listener can add, change or remove items. The library's code gets the event first, so
  each library controls its components' menus.

## 5. Libraries

### 5.1 What the core reads

```
<library>/                  a library is a folder
  <component>/              a component is a folder; its name is the component name
    component.lua           the component file
    *.dia                   representations (drawings saved by lua-gl); their ports are the component's ports
    ...                     any other files; the core copies them when embedding but does not read them
```

The core reads only the `representations` part of `component.lua`; the rest of the file belongs to the library's
code (5.2):

```lua
return {
	representations = {
		{name = "symbol", file = "symbol.dia", abstracts = "schematic"},
		{name = "schematic", file = "schematic.dia"},
		{name = "iec", file = "symbol_iec.dia"},
	},
	default = "symbol",                    -- the representation placed by default
	-- everything below is for the library's code (5.2)
}
```

### 5.2 The library's code and the standard format

`library.lua` is the library's code. The core runs it (when the library is trusted, 16) with the library and rigeda as
its arguments; it returns the library's data (name, description, version) and its answers:

```lua
	description = function(comp) ... end,  -- the questions the core may ask; each optional
	prefix = function(comp) ... end,       -- "R"
	pins = function(comp) ... end,         -- {{number=, name=, type=, port=}, ...}
	propertyDefs = function(comp) ... end, -- {{name=, default=, visible=, format=, description=}, ...}
	pinTypes = {...},                      -- or a function
	events = {placed = ..., contextMenu = ..., netsComputed = ..., ...},   -- events of its instances and of the
	                                       -- schematics that use it
```

`rigeda.libkit` is a helper library code may use: `kit.standard(lib, data)` answers from the component.lua fields
below (the standard format) and handles `placed` (default values, the reference `<prefix>?`) and `contextMenu` (the
`menu.lua` files). A library with other needs writes its own answers, or changes what the kit gives.

```
<library>/
  library.lua               (optional) the library's code and data
  <component>/
    component.lua           representations (5.1) + the fields below
    netlist.<mode>.lua      netlist guidance for a netlister mode: netlist.ngspice.lua, netlist.qspice.lua, ...
    preview.svg             (optional) picture for the library browser (can be made with the headless backend)
    doc.md, *.pdf           (optional) documentation
    *.lib, *.mod, ...       (optional) model files the guidance refers to with $(COMPDIR)
```

```lua
	description = "Resistor",
	prefix = "R",                         -- reference prefix: R?, numbered R1, R2, ...
	pins = {                              -- port = the name of the port in the representations
		{number = "1", name = "A", type = "passive", port = "P1"},
		{number = "2", name = "B", type = "passive", port = "P2"},
	},
	properties = {                        -- shown in the property editor
		{name = "VALUE", default = "1k", visible = true, description = "Resistance"},
		{name = "TC1", default = "", description = "First order temperature coefficient"},
		{name = "DC", default = "0", visible = true, format = "DC $(DC)"},   -- format: of the text that shows it
	},
```

Ground is not a field: `libs/basic/library.lua` names the net of a GND pin `0` in its `netsComputed` handler.

`visible` properties have a property text in the drawing (2.4); `format` is the format the property editor uses when
it adds one. Placing sets the properties with a non empty default.

A library's right click menus are Lua: `menu.lua` in the library folder and in a component folder return
`function(inst, items, rigeda)` that changes the items (the library's runs first). They are separate files so that
`component.lua` stays data that tools can rewrite.

The core gives the answers to everyone through `Component:description()`, `prefix()`, `pins()`, `propertyDefs()`,
`Library:pinTypes()`, `Instance:pins()`, `pin()`, `prefix()`, `Port:pin()`, `Port:type()`: the project manager, the
property editor and the netlister ask through these, whatever library they look at. The netlist guidance files (6)
are part of the standard format.

## 6. Netlist guidance files

Part of the standard library format: the core knows nothing about them. A library can give its netlister another
template language.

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

* Reads the guidance files of the standard format and asks the libraries through `inst:pins()`.
* A general engine: walks the instances (descending into hierarchical blocks), picks each one's
  `netlist.<mode>.lua`, expands it, collects the top and bottom sections, writes the file.
* A **mode** gives the file name pattern, the header and footer, the net naming rules (ngspice: the ground net is `0`)
  and how to report an instance without a guidance file for that mode.
* The electrical checks belong here (or in an ERC plugin): unconnected pins, a symbol whose ports do not match the
  schematic it abstracts, pin type conflicts.
* First mode: **ngspice**.
* Other plugins use it: a simulation launcher asks it for the netlist and runs the simulator.

Later plugins (each separate): property viewer and editor (a panel in the main window showing the properties of the
selected instance, and choosing which ones the instance displays), ngspice launcher, QSpice launcher, waveform viewer,
ERC, BOM, library editor.

## 8. lua-gl work needed

* **Mouse wheel** in the backend interface, for zooming at the mouse.
* **Instance data on objects**: a documented place on lua-gl objects and ports for the application's data (instance
  and port identity), saved with the drawing.
* **Rotating and flipping a group** with its ports and its text kept readable.
* **Component linking in the engine**: move the file linked insertion of `Demo/component.lua` into a reusable form
  (load with an ID map, reload from the file).
* **Connectivity query**: which ports are connected through connectors and junctions (the router already tracks it).
* **Speed** on large schematics: rendering everything on each refresh, the BFS router.
* **Cursor** shapes through the backend.

## 9. Phases

1. **Core foundation**: application shell (wx, LuaAMS style: GUI structures, glue, terminal), configuration file,
   plugin loader with API extension, project and library model, the core API to read the hierarchy, headless test
   suite.
   *Done (Dec 2026): see section 12.*
2. **Components**: representations, placing instances (linked and embedded per library, relative and absolute paths),
   properties, rotate/flip, wires, junctions, labels and net names, hierarchy through abstractions.
   *Done (Dec 2026): see section 13.*
3. **Library plugin**: the rigeda library format, library browser, placing from it, property editor, annotation, pin
   types, a basic library (R, C, L, diode, sources, controlled sources, ground).
   *Done (Dec 2026), with copy and paste: see section 14.*
4. **Netlister plugin**: guidance file loading, template expansion, top/bottom sections, Lua sections, ngspice mode,
   hierarchical netlists, golden netlist tests (project + library → expected netlist, headless).
   *Done (Dec 2026): see section 18.*
5. **Next plugins**: ngspice launcher, waveform viewer, ERC, BOM, QSpice, library editor.

## 10. Testing

* Every phase adds headless tests: the core API on sample projects, placing and connecting components, linked and
  embedded libraries, netlists compared with expected files.
* The GUI is checked as with the lua-gl Demo: driven by scripts on the wx backend plus hands on testing.

## 11. Decided

* No multiple sheets: hierarchy through blocks is enough.

## 12. Phase 1 status

Done:

* `src/rigeda.lua` and `src/rigeda/`: files, data files (deterministic writer), events, plugin loader (requires,
  cycles, failures reported, settings), configuration (defaults, file, user file), projects and libraries (relative or
  absolute paths, linked or embedded per library), components and representations (abstractions), schematics
  (placing linked and embedded components, ports, property texts, nets, save and open, hierarchy by descending, the
  right click menu event), GUI extension points.
* `src/rigeda/wxgui.lua` and `src/main.lua`: main window, project tree (double click opens a schematic or places a
  drawing at the middle of the view), canvas, zoom, Lua terminal, right click menu, plugin menus, tools and panels.
* `plugins/instances` (was `plugins/example`): extends Instance, adds a menu item, a right click item and a panel.
* `test/run.lua`: headless tests of the core (102 checks); `test/checkglobals.lua` finds globals that are nil in the
  modules; `test/makelib.lua` makes the test library.

## 13. Phase 2 status

Done:

* **Undo** (`src/rigeda/undo.lua`): one stack per schematic. A step is a lua-gl diff (from its UNDOADDED hook) or a
  function for rigeda's own data (instances added or removed, properties, references, label names, library updates);
  steps are grouped so that one user action is one undo. An interactive operation keeps its group open until it ends.
* **Placement data**: each instance keeps the coordinates of its points in the component drawing (`fit`), so its
  placement (move, rotation, flip) is found at any time by comparing them with the canvas (`inst:transform()`), through
  drags, rotations and undo.
* **Library updates**: a linked instance whose library drawing changed (`hash`) is redrawn from the new drawing when
  the schematic opens, with its placement, properties and the wires on unmoved ports kept. "Update from library" in the
  right click menu does it on request (embedded: the copy is refreshed first), and can be undone.
* **Labels and ports**: net labels and schematic ports are TEXT objects with `data.label` / `data.hierPort`; their
  anchor on a wire or port names the net, same names join nets, a net with several names keeps them all in `names`.
  `Representation:ports()` of a schematic gives its ports.
* **Editor** (`src/rigeda/editor.lua`), the same headless and in wx: click to select (Ctrl adds), press and move to
  drag (wires follow; a property text or label alone moves by itself), R / Shift+R / H / V rotate and flip (in place
  or while placing or dragging), Del deletes, W wire mode, L and P put a label or port at the next click, Esc aborts,
  Ctrl+Z / Ctrl+Y. Double click in the project tree places a component that follows the mouse until a click. The
  selection is shown with lua-gl highlights (not saved, not in undo).
* lua-gl additions: `highlight` / `clearHighlights`, the MOUSEMOTION hook; fixes: `removeObj` of the last object of a
  group, `rotateFlipItems` with segment indexes, `move` / `drag` passing `nogroup` on.
* Tests: 198 checks in `test/run.lua`, the editor driven by mouse events on the headless canvas (placing, rotating
  while placing, Esc, selecting, wiring, dragging instances, texts and wire segments, labels, delete, undo, the right
  click menu).

Left: junction display options. (Copy and paste and annotation were done in phase 3.)

## 14. Phase 3 status

Done:

* **Core**: copy and paste (`Schematic:copy(sel)` gives a clip, `Schematic:paste(clip, x, y, interactive)` puts it in
  the same or another schematic as new instances, embedded copies follow, one undo; the pasted instances send `placed`
  with `{pasted = true}`); the editor's Ctrl+C / Ctrl+X / Ctrl+V with a paste that follows the mouse and can be
  rotated. Per instance property texts: `Instance:addText(format, x, y)`, `removeText(obj)`, `setTextFormat(obj,
  format)`, all undoable; Del on a selected property text removes it; an update from the library keeps the instance's
  property texts (moved, added). The `netsComputed(sch, nets)` event lets plugins name nets.
* **Library plugin** (`plugins/library`): the format of 5.2; `Component:description()`, `prefix()`, `pins()`,
  `propertyDefs()`, `netName()`, `Library:pinTypes()`, `Instance:pins()`, `pin()`, `prefix()`, `refnum()`,
  `Port:pin()`, `Port:type()`, `Schematic:annotate{all=}`; default properties and a reference on placing (a pasted
  reference in use is renumbered, the original keeps its own); annotation top to bottom then left to right, one undo;
  ground names its net `0`; `menu.lua` right click menus; the Libraries page (search, preview with default values,
  pins and properties, place); configured libraries the project does not have are offered and added on placing.
* **Properties plugin** (`plugins/properties`): the Properties page (value, show, format per property; add and remove
  properties), and the same as functions for scripts.
* **Basic library** `libs/basic` (made by `tools/makebasic.lua`): R, C, L, D, V, I, E, F, G, H, GND with pin types and
  property definitions.
* lua-gl: flipping an arc keeps its direction; `copy` keeps the port names and returns the map of the copied IDs.
* Tests: 445 checks in `test/run.lua` (copy and paste through the API and the editor, instance texts, the basic library
  checked component by component, the library plugin, the properties plugin).

Left: netlist guidance files of the basic library (phase 4, with the netlister); references are per schematic (the
netlister makes them unique in a hierarchy).

## 15. Main window, project manager, plugin manager (Dec 2026)

Decided with the user after phase 3:

* **The main window is the document and the properties**: the canvas with the open document and a side panel for the
  plugins' pages (the properties plugin). The project tree and the library browser are not in the core.
* **The project manager is a plugin with its own window** (`plugins/projectmanager`): projects, the project's
  components, the libraries and how they are kept, adding libraries, search, preview and placing, new schematics and
  components, representations, a symbol for a schematic. The library format (pins, annotation, menus) stays in the
  library plugin.
* **The core has the drawing functions of the lua-gl Demo**: lines, rectangles, filled rectangles, ellipses, filled
  ellipses, arcs, sectors, blocking rectangles, texts, pins, group, wires with the router choice, snap, grid on or off
  and its size, blocking rectangles shown or hidden, zoom (in, out, 1:1, fit), print. A drawing representation (a
  symbol, `.dia`) opens for editing like a schematic, so components are drawn with the same tools
  (`rigeda.openSchematic(rep)` gives a document of kind `"drawing"`).
* **Plugin manager in the core** (`src/rigeda/pluginmanager.lua`, Plugins > Plugin manager): the configuration's
  plugins with version, state, description, requires, settings and errors; add, remove, order, enable or disable,
  settings, load now. The list is saved to the user configuration file; `config.lua` stays as shipped. Entries have
  `enabled = false` to stay listed without loading.
* **Toolbar icons** are 16 pixels on flat buttons as in LuaAMS (its terminal icon and other common ones), the drawing
  icons from the lua-gl Demo, and wxArtProvider icons at 16 pixels.

Then:

* **Attributes**: `Schematic:setAttributes(items, changes)` (color, line width and style, fill, text size, or back to
  the default look; one undo step, saved with the drawing); Edit > Attributes (Ctrl+E) for the selected shapes, texts,
  labels and wires.
* **Junctions**: `junction = {shape = "ELLIPSE" | "RECT", size = n}` in the configuration (size 0: none), and View >
  Junctions.
* **Labels follow their wire** (rigeda's form of the Demo's "attach object to connector"): a net label or schematic
  port whose anchor is on a dragged wire segment or on a port of a dragged component moves with it, in the same undo
  step, so the net keeps its name.
* **A symbol made from a schematic's ports** (project manager, Make a symbol for the schematic): a box with the ports
  left of the schematic's middle on the left side and the others on the right, the pin names inside, `$(ref)` and the
  block name.
* **Configuration file**: `-c <file>`, else `config.lua` of the launch folder, else the shipped one; paths in it are
  relative to its folder, else to the application's.
* **luacheck** (`.luacheckrc`, `B:\Tools\luacheck.exe`) besides `test/checkglobals.lua`, which checks what luacheck
  cannot see in the `_ENV = M` modules (a standard function used without its local copy).

## 16. Libraries carry their meaning (Dec 2026)

Decided with the user: the library plugin was wrong. It decided what the fields of `component.lua` meant, so the
meaning of a library lived outside the library (how could a plugin know what a ground symbol means?). Now:

* **A library's code is its `library.lua`**, the one file of a library that runs as code. It answers the core's
  questions (description, prefix, pins, property definitions, pin types) and handles the events of its components:
  the core passes an event with an instance to that instance's library, and an event with a schematic to the
  libraries the schematic uses, before the plugins' listeners. The basic library's ground rule is in its own code.
* **Shared help, not shared meaning**: `rigeda.libkit` reads the standard fields; a library chooses to use it. A new
  project's library gets a `library.lua` that does.
* **Trust**: library code runs only for the libraries under the rigeda folder, the ones in `trustedLibraries` of the
  configuration, or when the user says yes (the GUI asks once; yes is saved to the user file). Without trust a
  library's components still place and connect. `component.lua`, `project.lua` and schematics are read as data
  only (no globals).
* **Numbering is a convenience tool of the project manager**: the user gives references (a placed component gets
  `R?`); Tools > Annotate numbers those without a number, Annotate all again renumbers all, Check references lists
  repeats; setting or pasting a reference another component has gives a warning.
* `plugins/library` is gone.

## 17. Paper size: rulers and printing to scale (Dec 2026)

* A fixed scale: one database unit is `config.print.mmPerUnit` mm on paper (0.254: the 10 grid is 0.1 inch).
* Rulers on the top and left of the canvas (mm or inch) read the position on paper from the ruler origin (0,0 or the
  top left corner of a selection; saved in the schematic, `data.paper.origin`); y grows downwards as on paper.
* File > Print to scale prints at that scale (lua-gl `doprint(name, {mmPerUnit=, area=, paper=, landscape=})`): the
  ruler origin at the paper's top left corner, or the drawing centered; Print fit to page stays.
* Decided with the user: **no sheet outline on the canvas**. Sheets (frames, title blocks) will be a library of sheet
  shapes placed like components; setting the ruler origin on a sheet's corner lines the rulers and the print up with
  it.

## 18. Phase 4: netlister, transistors, sheets (Dec 2026)

* **Netlister** (`plugins/netlister`): asks each component's library `ask("netlist", mode)` (the standard format reads
  `netlist.<mode>.lua`), expands the template language of 6.1 (`P.expand`), collects top and bottom lines (sorted
  by priority, each once), runs the `lua` sections. A block (an instance whose representation abstracts a schematic)
  is a `.subckt` named after its component, its pins the schematic's ports in order; it is written once. The checks
  are reported and the netlist written anyway. References starting with `#` (ground, directives) are not checked.
  Mode ngspice: title line, `.end`, `X<ref>` calls.
* **Core**: `rigeda.readSchematic(rep)` opens a schematic that is not the open document on a hidden canvas (for the
  netlister); schematics keep `created` and `modified` (os.time) in their file; the `saving` event comes before the
  file is written.
* **Basic library**: ngspice guidance for every component; NPN, PNP, NMOS, PMOS, NMOS3, PMOS3; SPICE directive.
* **Sheets library** (`libs/sheets`): ANSI A and B frames; its library.lua fills in the title block (project,
  schematic, created, modified) and sets the ruler origin and the paper (`paper.setPaper`).

## 19. Buses and arrays (Dec 2026, decided with the user)

* **Names.** `D[7:0]` is the signals `D7 D6 ... D0` (`D[0:7]` the same in the other order); `{CLK, RST, D[3:0]}`
  lists signals (items may be ranges or lists). A plain name is one signal. **`D7` and `D[7]` are the same signal**:
  members are written base and number, which encourages names that end in their number (a plugin may warn when two
  different buses expand to the same name, e.g. `D1[3:0]` and `D[13:10]`). One module expands names
  (`rigeda.netnames`); everything else uses it.
* **A bus is only a name.** There is no bus tool and no bus kind of wire: a wire is a bus because a bus label names
  it. How wires look is independent: **net styles** (project settings) map name patterns to a line width, color and
  style, applied per wire segment after the nets are found. lua-gl: the junction size follows the widest wire meeting
  at it.
* **Only names connect.** A wire touching a bus is only a visual hint that they share signals. lua-gl still makes
  them one connector, so the core names each **stretch** of wire (the branches between junctions): a label names its
  own stretch and its name spreads along unlabelled wire. A stretch reached by a bus and some of its own members is
  the bus; the member stretches (the taps) stay their own nets. This is the only place where touching wires do not
  join: a bus and one of its signals have different widths and cannot be one net.
* **Taps** are ordinary wires: the label on the tap stretch (between the bus junction and the tap's first junction)
  picks the member. A tap without a label carries the whole bus. No bus entry graphics are needed.
* **Plain names** join as now: two plain labels on one wire make one net with both names (written under the
  alphabetically first); every wire elsewhere with either name joins it. Equal member names join wherever they are
  (`D3` on a tap, `D3` inside `D[7:0]`, a plain `D3` label).
* **The core records, plugins judge.** The core keeps every name that reaches a stretch and never shows errors. A
  bus with a name that is not its member, or buses of different widths on one stretch, a pin whose width does not
  match its wire, are reported by the netlister (where it matters) or by a checker plugin the user installs; error
  display is theirs too. The netlister also warns when a net has several names.
* **Bus ports.** A port named `D[7:0]` is that many ports to the netlister (the `.subckt` gets `D7 ... D0` in order);
  on the symbol it is one pin. A bus meeting it must have the same width; the signals match by position, not by name.
  A wire without names between bus pins of one width is a bus of its own (`N3_1 ... N3_w`). Inside a block a net is
  written under the name of the block's port on it (two ports joined inside are reported). **(Done.)**
* **Arrays of instances.** A reference that is a range (`R[7:0]`, `U[3:0]`) is that many copies (`R7 ... R0`).
  A pin of width w on an array of n copies, on a wire of width W: W = w gives every copy the same signals; W = n*w
  gives each copy its own slice in order (the first copy of the range the first w signals); anything else is a
  mismatch for the plugins. A plain pin is w = 1 (a single net to every copy, or one signal per copy). Annotation
  leaves ranges alone (and does not give their numbers to other parts). **(Done.)**
* **Net styles (done).** Rules `{match = <globs>, bus = true|false, color =, width =, style =}` in project.lua
  `netStyles`, then config `netStyles` (default: buses width 3, blue); each attribute from the first rule that applies.
  Applied after every change (lua-gl `setStyle`: display only, not saved or undone; a wire's own attributes first).
  Edit > Preferences: Colors (config.colors, with Light and Dark schemes) and Net styles (the project's rules or
  the application's, in the user configuration).
* **Order of work.** (1) name expansion and its tests; (2) stretches and bus nets in `Schematic:nets()`; (3) net
  styles and junction sizes; (4) bus ports in blocks and the netlister; (5) arrays of instances.

## 20. Simulation, waveforms and switched capacitors (Dec 2026, decided with the user)

The stack, in order. Each is a plugin; the core gains nothing it does not need.

* **ngspice simulator plugin.** A command line run: the netlister's netlist (the analyses come from SPICE directive
  parts on the schematic), `ngspice_con -b -r <result>.raw <deck>.cir`, the raw file read (binary and ASCII), its
  errors shown in rigeda. The ngspice folder is a setting (here a portable ngspice-46,
  `G:\Milind\Documents\Programs\Spice64`). Result readers are modules, so other simulators (Xyce, CSV) can be added.
* **Waveform viewer plugin** (`plugins/waves`, first version done: the plot object, the viewer window, cursors,
  measurements, `rigeda.waves`), on luagnuplot's `gnuplot` module (gnuplot compiled into a library; its drawing
  commands rendered on any wx DC by plot.lua). Designed in layers so that it can grow:
  * a **plot object** with an API: the data (waveform sets and signals by name), its traces, axes, ranges, cursors and
    measurements, and drawing on any wx DC. It knows nothing of windows;
  * **hosts** for a plot object: its own window, a side page, and later a **plot placed in the schematic**: a drawing
    object placed anywhere on the sheet on its own, or optionally attached to a net (as lua-gl Demo's netobj attaches
    objects to wire segments, and as rigeda's labels follow their wires); set from the Lua terminal to show any
    signal. Attached to a net it is a **probe**: a small plot beside the net that shows that net's waveform and is
    redrawn after every simulation (it follows the net when the net is renamed or the wire is dragged). A plot on the
    schematic is its own kind of object that behaves like a component (selected, moved, turned, deleted, undone, its
    properties in the Properties page, saved with the schematic) and can also be resized. The simulator sends an event
    with each run's results, and the probes redraw from it; a probe keeps its wire, not a net name, and finds the
    wire's net name at each run (automatic names change);
    **Done (Dec 2026, decided with the user):** a plot on the schematic is a lua-gl **IMAGE** object (a new lua-gl
    shape: a rectangle with a picture) with `data.plot`, drawn by the canvas from the last results at the size it is
    drawn: luagnuplot's drawing commands drawn on the canvas, clipped to the view, so zooming in costs no more than
    zooming out (`cnvobj.options.imageDraw`; while its size changes the last commands are drawn stretched until it
    settles), not a wxPanel over the canvas: a child window would not print, would lag
    behind zoom and pan, and would take the mouse from selecting and moving. A picture of the last results is kept in
    the object (base64 PNG) and saved. A probe keeps its point in `data.anchor`; the editor moves anchored objects
    with their wire, as it moves labels. A selected plot is resized by its handles, as any shape (lua-gl resizeObj);
  * everything **scriptable from the Lua terminal** (`rigeda.waves`): open results, add and remove signals, zoom, place
    cursors, add measurements. That API is the base of a later **calculator / post processing plugin** (expressions on
    signals, measurements, results across runs).
  * cross probing: a click on a net in the schematic adds its signal.
* **Switched capacitor plugin** (first version done, in the switchcap repository's `rigeda/` folder: `library/`,
  `plugin/`, `test.lua`) on `switchcap` (Lua, `B:\Milind\My Work\My Programs\Lua\switchcap`; later in the rigeda
  GitHub organization). The plugin and **its own library** both live in the switchcap repository, so that the parts it understands are
  exactly the ones offered: capacitors, switches with a clock phase, ideal op-amps, input sources and ground. The
  plugin turns the schematic into switchcap's states (for each phase: the nodes joined by closed switches merged, the
  capacitors between the merged nodes) and node rules (inputs, ground, op-amp inputs as virtual grounds held by
  their outputs), runs `freqResp` and shows the Bode plot in the waveform viewer. The demo circuit is the biquad of
  the user's `filter.lua` (its circuit only; nothing else from that folder). Also reset switches (an op-amp's output
  joined to its own - input) and a transient (SCTRAN; VIN's TRAN: SPICE forms or a Lua expression of t) with `sim`.
* **Background simulations** (done): `rigeda.jobs` runs long work away from the GUI's thread, so the window stays
  live. `jobs.start` runs Lua source (or a file) in a **Lanes** thread with copies of its arguments (plain data);
  its `progress(text)` reports and ends a stopped job. `jobs.process` runs a program without waiting (wxExecute) and
  kills it on stop. The status bar shows the running jobs and their progress; Tools > Stop background jobs ends them,
  closing the window too. Without Lanes (or wx) the work runs at once. ngspice (F9) runs as a program job;
  switchcap's computing part is `plugin/core.lua` (no rigeda), which the job loads in its thread. The MCP server's
  simulate answers later: the tool returns `P.later(start)`, the client's connection waits and is answered when the
  job ends (requests on other connections are served meanwhile). The synchronous functions stay for scripts and
  tests. To do: Lanes in the Windows and Linux packages.
* **Demo projects for the website**: a circuit the user chooses (candidates: a CMOS ring oscillator from an inverter
  block used as an array, a transistor astable multivibrator, the switched capacitor biquad), shown beside its
  waveforms in the hero picture.

## 21. A component is its folder (Dec 2026, decided with the user)

* A component is a folder: its `component.lua`, its drawings (`.dia`), its schematics (`.sch`) and any other files
  (datasheet PDFs, models, simulation spreadsheets, a Verilog or thermal model ...). No type information is
  registered anywhere: drawings and schematics are known by their extension, everything else is a file.
* The one relation the core records is `default`: the file placed when the component is placed. Any drawing or
  schematic can be placed; a placed schematic shows its saved drawing, and its ports are its pins (connecting to an
  inner pin is allowed: like flattening on the spot; each netlist mode handles it for its program).
* The project manager lists every file of a component (the placed one marked). Drawings and schematics open in
  rigeda; any file opens in the system's program (right click); Add a file copies files in.
* **Netlisters find what an instance is with a traversal list** of file names or globs per mode (a setting:
  `traversal = {ngspice = {...}}`, default `{"(placed)", "schematic.sch", "*.sch"}`). For each file in order: if the
  component's netlist guidance covers it (its `files` list; without one the placed file), the guidance writes the
  instance; else if it is a schematic, the instance is a block (a subcircuit); else the next. Nothing resolving is an
  error. A different tool: another mode's list, or another netlister plugin.
* Later, a **hierarchy editor** plugin: per simulation setup and per instance (by the path of instance ids, not
  references), which file details an instance; it overrides the traversal list. Its setups are saved in the project.
* Matching views (a symbol's pins and the schematic's ports, a model's pin order) are checked by the netlisters or an
  error checking plugin, not by the core.

## 22. Back annotation (Dec 2026, decided with the user)

Results shown as text on the schematic: device values (a MOS's gm, vth, vdsat ...), pin voltages and currents. The
plots on the schematic (20) are the other form of back annotation.

* **Format texts with namespaces** (core): `expand()` asks resolvers registered by plugins for a prefix
  (`R.formats.register("@", function(inst, key, opts) ... end)`); `$(@gm)` is a result, `$(W)` stays a property.
  Values are never written into the properties. Numbers in engineering notation with the unit, or `$(@gm|%.3g)`.
  A text whose result values are missing (not simulated, not saved) is not shown at all; values older than the last
  change of the schematic are drawn dimmed.
* **Device values from the results** (each simulator plugin): `results:device(path, param, at)` with the instance
  path through the hierarchy and `at = {kind = "op"} | {kind = "tran", x = t} | {kind = "dc", x = v}`. ngspice:
  `@m3[gm]`, `@m.x1.m3[gm]` in subcircuits, an alias table for the names models use.
* **What is saved** (an option, off by default): the annotations can ask for what they show before the netlist is
  written (`simulationPrepare(sch, request)`, `request:save{inst =, params =}`; ngspice: `.save` lines). Otherwise
  the user saves what they want, and only what was saved shows: annotate one device, or a pin's voltage and current
  (the current shows only if it was saved), or everything.
* **The annotation point**: one per schematic: the operating point, a transient at a time, a DC sweep at a value
  (all analyses from the first version). It can follow cursor 1 of the waveform viewer; values not saved over the
  analysis (a device's operating point values in a transient) go blank and the voltages and currents remain. A text
  can fix its own point (`$(@gm@op)`). Reset clears the point and the values.
* **The last values are kept in the schematic file**, so it opens annotated (as the plots keep their last picture).
* **The Annotate command** (right click an instance, a pin, a selection) comes with the waves plugin: it adds the
  texts for the values chosen from those the simulator has for the device.
* **Hierarchy**: a block used twice shows the values of the instance it was descended through: the editor gives the
  resolver the instance path.
* Split: core (the resolver registry, simulationPrepare, the descent path, redrawing texts on annotationsChanged);
  the ngspice plugin (results:device, the saves, aliases); the waves plugin (the @ resolver, the annotation point,
  the cursor link, Annotate, Reset, keeping the values).
* Not decided: default annotation sets (texts a device shows without being annotated, from its library symbol or
  from settings per device type); left out until the Annotate command is in use.

## 23. Annotation slots (Dec 2026, decided with the user; replaces the texts of 22)

A symbol says where annotation shows; an annotator (a plugin) says what. The texts of 22 (`gm=$(@gm)` in a symbol or
added to a part by Annotate) named their content, so a different value meant editing the symbol, and nothing but
results could be shown.

* **Slots** (core): texts marked `data.slot = {n =, attach =}`, in any document (a symbol's drawing or a schematic;
  Dec 29 2026, decided with the user: slots are just slots). `attach` says what the slot is attached to: the drawing
  it is in (the default: a part, once the drawing is placed), a part (`{kind = "instance", id =}`), a pin
  (`{kind = "pin", pin =, inst =}`: a part's pin, or without inst a port of the document) or a net
  (`{kind = "net"}`: the net at the slot's anchor, as a net label's). Putting a slot attaches it to what it is put
  on; its right click menu attaches it again. `n` is its number among the slots of the same attachment: the order
  the author gives (1 above, 2 below), the annotator decides what each number shows. Slots of a placed part (from
  its drawing) are empty, so hidden, until an annotator fills them; a document's own slots show a marker (`<1>`,
  `<D.1>`, `<R1.D.1>`, `<R1:1>`, `<net.1>`) while no annotator is on. Update from library takes the symbol's slots.
  Old slots (`{n =, pin =}`) read as a pin's or the drawing's. A schematic placed as a part: the slots of its parts
  name the part inside it (`inst`, `id`), a net slot the net's name when it was saved.
* **Anchors** (core): a net label, a net slot and a probe keep a point of their own (`data.anchor`, with `from`, where
  the object was when it was set, so paste and other moves take it along). The editor moves the text alone and the
  point stays; moved with the wire or port the point is on, it goes with it. A text away from its point shows a
  dotted leader line to it (lua-gl's `cnvobj.leaders`).
* **Annotators** (core registry, `rigeda.annotators`): a plugin registers one with a function giving the text of a
  slot from what it is attached to (`text(target, slot)`, `Schematic:slotTarget`: a part, a pin, a port, a net, the
  schematic, with the instance path), or nil. Which slots to fill, and with what, is the annotator's. One annotator is active at a time, or none: turning one on clears every slot and the
  new one fills them, so information never mixes. Each annotator's plugin puts its on/off item in its own menu.
  Values beyond the slots a symbol has are dropped.
* **Nothing is saved**: no values and no annotation state in the schematic file. The results are the source: the
  waves plugin opens a previous simulation's results (its raw file, with the netlist's names made again from the
  design) and annotation is turned on again.
* **The waves annotator**: settings by the kind of device, the SPICE netlist's device letter (M: vth, gm, vdsat; Q: ic,
  gm; D: id; R, C, L: the current), pins: the voltage in the first slot, the current in the second; a net's or a
  port's first slot its voltage (at a pin of a part on it); the schematic's own first slot the annotation point. The annotation
  point, following cursor 1, At... and Reset stay (22). A Spectre netlist would take the kind from its device type.
* **A connection annotator** (a plugin): a pin's first slot shows how many other pins its net reaches, a net's first
  slot how many pins it has.
* Gone: the `@` namespace texts, Annotate adding texts to a part, the values kept in the file. The core's format
  namespaces (`rigeda.formats`) stay for other uses.

## 24. Components describe themselves (Dec 2026, decided with the user; replaces 5.1, 5.2 and 16)

A component's `component.lua` defines it completely; the core reads it. Asking a library's code about each component
(16) put the meaning of a component in another file, and a library without code gave its components no pins, prefix
or properties.

* **component.lua** (read by the core, as Lua): `default`, `representations`, `description`, `prefix`, `pins` (without
  them, one per port of the default representation), `properties`. `Component:description()`, `prefix()`, `pins()`,
  `propertyDefs()` answer from it. Placing gives the part the properties' defaults and the reference `<prefix>?`.
* **library.lua** runs once, when the library is first used: it returns the library's data (name, description,
  version, pinTypes) and its event handlers; what it defines is the environment its components' files run in
  (component.lua, netlist.<mode>.lua, menu.lua), so components can share code. It cannot change what a component says.
* **Other files** of a component are read by whoever needs them, in the library's environment (`Component:run`): the
  netlister its `netlist.<mode>.lua`, the core the `menu.lua` files for the right click menu.
* **rigeda.libkit is gone**: what it read and did is the core's now.
* **Trust**: library code runs without asking (a library comes from a source its user trusts). The configuration's
  `askLibraryTrust` brings the question back, for a Settings dialog later.
* **Linked or embedded**: placing may say it for the part (`sch:place(..., {embedded = true})`); else the choice made
  when the library was added. `Project:addLibrary` needs `pathMode` and `componentMode`: the core chooses neither; the
  project manager asks, also when placing from an offered library adds it. Embedding copies the library's own files
  (its `library.lua`) with the component, so an embedded part needs nothing of its library.
* **Shipped libraries**: the installation's configuration offers basic, sheets and ngspice with paths relative to it.

## 25. Only libraries: no projects in the core (Dec 2026, decided with the user)

A project was a library with a list of the libraries it uses and some settings, in a file of its own (`project.lua`).
Every library can need that list (a library of blocks uses parts from basic), so the core has only libraries.

* **library.data.lua**: a library's data, written by rigeda: name, description, version, pinTypes, `libraries` (its
  list: name, path, pathMode, componentMode), data, netStyles. A table file: a table constructor and nothing else,
  checked before it is read (`data.checkTable`: braces, keys, literals), so it holds no code and rigeda rewrites it
  safely. `library.lua` stays the library's code (written by people): its events and its components' environment.
* **Resolution**: a part names its library; the name is looked up in the list of the library its schematic is in
  (`sch.library`), so a library's blocks work wherever it is used. A library finds itself under its own name.
* **The library worked on**: `rigeda.openLibrary(folder)`, `rigeda.newLibrary(folder, name)`, `rigeda.library()`,
  `rigeda.closeLibrary()`, the events `libraryOpened` and `libraryClosed`. The project names are gone from the API (not
  kept as aliases). The project manager calls the library worked on the project, in its window only.
* **Before**: a `project.lua` is read as the library's data and replaced by `library.data.lua`.
