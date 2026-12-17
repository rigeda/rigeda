# rigeda

A schematic editor in Lua on [lua-gl](../lua-gl) and wxLua: a small core with everything else in plugins. The design is
in [doc/Plan.md](doc/Plan.md).

## Running

Lua 5.3 with wxLua, LuaTerminal, LuaLogging, lfs, tableUtils, submodsearcher and lua-gl on the package path (sibling
folders of this one).

```
lua <rigeda folder>/src/main.lua [-c <config file>] [project folder]
```

**The startup file** (`config.lua`: the plugins to load, in order, with their settings, then the colors, grid, text
style and the defaults for new libraries) is the first of:

1. the file given with `-c`;
2. `config.lua` in the folder rigeda is launched from;
3. `config.lua` of this folder (next to `src`), the shipped one.

Paths in it (plugins, libraries) are relative to its folder, else to this folder, so a config.lua of a work folder can
name `plugins/projectmanager`. A user file `<home>/.rigeda/config.lua` overrides any of its keys; the plugin manager
writes its plugin list there, and the libraries you trust are added to its `trustedLibraries`. The log, `rigeda.log`,
is written in the launch folder.

While it starts, rigeda shows a **splash screen** with its version and what it is doing (building the window, loading
each plugin, opening the project); it closes when the main window is up, or on a click. `splash = false` in the
configuration leaves it out. The version is `major.year.month.day.build` (`1.2026.12.16.01`).

## The main window

The main window holds the open document, a schematic or a drawing (a component's symbol), and a side panel with the
plugins' pages (Properties). It has:

* **Tool bars**: on top the file, edit and view tools; on the left the drawing tools; on the right the plugin
  manager and the plugins' tools.
* **Drawing tools (left bar) and Draw menu**: select, move (M: the items follow the mouse, their wires stay and
  disconnect), drag (D: the wires follow), wire (the button under it picks the router: manual, manual orthogonal,
  guided orthogonal, auto), net
  label, port (pin), line, rectangle, filled rectangle, ellipse, filled ellipse, arc, sector, blocking rectangle,
  text. A tool stays on until Esc.
* **Ports and pins are one thing**: a named lua-gl port, put with P in symbols and schematics alike. It comes with the
  pin graphic of Draw > Pin graphic (a pin line by default, the port at its outer end; R turns it) and a text with its
  name, grouped with it. In a schematic, a port of no placed part is a port of the schematic (a pin of the symbols
  that abstract it); it names its net like a label. Edit > Pin: show or hide the name, rename, change the graphic (the
  dialog sets the graphic of the next pins, and the selected pins, if any, get it too; names and wires stay). Old schematics' port labels become ports when opened.
* **View**: zoom in, out, 1:1, to fit, grid on or off, snap on or off, grid size, blocking rectangles shown or hidden,
  junctions as dots, squares or none, the side panel, the Lua terminal.
* **Edit > Attributes** (Ctrl+E): color, line width and style, fill and text size of the selected shapes, texts,
  labels and wires.
* Net labels move with the wire or port they sit on when it is dragged.
* **Buses** are names: a label `D[7:0]` (the signals D7 ... D0; `D[3]` is `D3`) or `{CLK, RST, D[3:0]}` makes its
  wire a bus. A wire drawn to a bus is a tap: a label on it (`D3`) picks the signal; without a label it carries the
  whole bus. Names join wherever they are. A block's port `D[7:0]` is one pin on its symbol and the pins D7 ... D0
  of its subcircuit; outside it takes a bus of the same width (by position) or a wire without names to other such
  pins. **Arrays**: a reference that is a range (`R[1:10]`) is that many parts in the netlist (R1 ... R10); a pin
  gives every copy the same signals, or each copy its own slice when its wire is that many times wider. Annotation
  leaves ranges alone. The netlister reports pins whose width differs from their wire's, nets with several names (written under
  the first) and names of different widths on one wire.
* **Edit > Preferences**:
  * **Colors**: the drawing's colors (background, grid, wires, components, port markers, texts, selection), with
    Light and Dark schemes. They are the application's, saved in the user configuration.
  * **Net styles**: how wires look by the names of their nets: rules of names (globs: `D*`, `CLK?`), buses only or
    plain nets only, and a color, line width and style (each from the first rule that gives it). Click a rule to edit
    it in the fields, then Update; Add adds the fields as a new rule. The project's rules (saved in project.lua)
    come first, then the application's (saved in the user configuration; by default buses are drawn wider and blue):
    what a project's rules do not give comes from the application's. A wire's own attributes (Edit > Attributes)
    come first. Junctions grow with the widest wire at them.
  * **Nets**: the prefix of the names of the nets nothing names (default `_autoN`, as in `_autoN2`). The number can
    change when the schematic changes: a label keeps a name.
* **Rulers** along the top and left of the canvas show the position on paper, in mm or inches (View menu, or click
  the corner), with the mouse marked; the status bar gives it too. One database unit is `print.mmPerUnit` mm on paper
  (0.254 by default: the 10 grid is 0.1 inch, and zoom 1:1 is about real size on a usual screen). The rulers read 0
  at the ruler origin: 0,0, or View > Ruler origin at the selection's top left (for example a sheet frame placed from
  a library of sheet shapes). It is saved with the schematic.
* **File**: save, Print to scale (Ctrl+P: the size the rulers show; with a ruler origin set, the origin goes to the
  paper's top left corner, else the drawing is centered; a warning when it does not fit the paper of `print.paper`),
  Print fit to page, close; the project manager adds its items.
* **Plugins > Plugin manager** (also on the right bar): the plugins of the configuration with their version, state
  (loaded, failed, disabled, not loaded) and description; the details (path, requires, settings, the error). Add a
  plugin folder, remove, move up or down (load order), enable or disable, edit the settings, load now, reload.
  New settings apply at once (the plugin is reloaded), and Reload reads a plugin's file again after you change its
  code; the plugins that require it are reloaded too. From the Lua terminal: `rigeda.plugins.reload(name)`.

## Plugins

The configuration loads these plugins:

* **projectmanager** (`plugins/projectmanager`): the **Project manager** window (Tools > Project manager, Ctrl+M,
  right bar; it opens at start). New and open project. Two tabs: **Project**, the tree of the project's components
  and below it the libraries it links components from (libraries whose components are embedded are not listed), and
  **Libraries**, the libraries of the configuration with their components and how the project keeps them; right click to change a library (linked or embedded, relative or absolute path, remove), make a
  component or schematic, add a representation, make a symbol for a schematic. Search, preview, pins and properties
  of the selected component; double click or Place places it, Open opens a schematic or a drawing for editing. The
  libraries of its settings (the basic library) are offered to every project and added on placing.
  It also has the numbering tools: you normally type the references yourself (a placed component gets `R?`), and
  Tools > Annotate numbers the ones without a number, Annotate all again renumbers all, Check references lists the
  repeated ones. Setting a reference another component already has (or pasting one) gives a warning.
* **properties** (`plugins/properties`): the **Properties** page shows the selected component's properties: edit a
  value, tick Show to put it on the schematic, change the Format of its text (`$(NAME)` is the value). Add and Remove
  change the instance's own properties. A selected wire or net label shows its **net** (or bus): its name, other
  names, signals, the buses it is in and its pins. Editing the name renames the labels that give it (one undo
  step); a net without one gets a label on the wire; an empty name removes them.
* **ngspice** (`plugins/ngspice`): Tools > Simulate (ngspice) (F9) writes the netlist, runs ngspice in batch mode and
  reads the results; the analyses come from SPICE directive parts (`.tran 10u 3m`). The files go to `sim/` in the
  schematic's folder. ngspice's errors and warnings are reported. Its setting `ngspice` names ngspice_con (or its
  folder) when it is not on the PATH. Plugins get the results with the `simulationDone` event.
* **waves** (`plugins/waves`): the waveform viewer (Tools > Waveforms). It opens with the first simulation and shows
  each new one. Tick the signals to show (and choose the plot: transient, AC...); selecting a wire or a net label in
  the schematic adds its net. Click puts cursor 1, Shift+click cursor 2 (the readout gives each signal's value and
  the difference); drag zooms into a range, the wheel zooms around the mouse, double click shows all; Measure adds
  max, min, pp, avg, rms, period, freq, a value at a time or a crossing. AC results are in dB on a log frequency
  axis. Everything is scriptable from the Lua terminal through `rigeda.waves`: `waves.add("out")`,
  `waves.cursor(1, 1e-3)`, `waves.measure("out", "rms")`, `waves.value("in", "freq")`, `waves.zoom(0, 2e-3)`.
  The plot is an object (`plugins/waves/plot.lua`) drawn by gnuplot through luagnuplot, so that other hosts (a plot
  placed on the schematic) can show it too.
* **mcpserver** (`plugins/mcpserver`): an MCP server, so that AI clients such as Claude Code control rigeda: it
  listens on `http://127.0.0.1:8765/mcp` (this computer only) from when the plugin loads. Tools > MCP server shows the
  `claude mcp add` command to connect, a Start/Stop button and the calls. The tools: status, list_components,
  open_schematic, get_schematic (parts, pins with positions, nets, buses, labels), place, turn, move, wire, label,
  set_property, delete, undo, redo, save, netlist, simulate (runs in the background: rigeda stays usable and the call
  is answered when it ends), get_signal (a waveform's values) and screenshot (a PNG of
  the drawing); each change is one undo
  step. Requests need a token; the admin token (the second command) also gives **run_lua**, Lua with the whole API.
* **netlister** (`plugins/netlister`): Tools > Netlist (ngspice) writes `<schematic>.cir` next to the schematic;
  Tools > Show the netlist opens it in a window. Each component's library gives its netlist guidance
  (`netlist.ngspice.lua`: a template such as `$(ref) %(1) %(2) $(VALUE)?( TC1=$(TC1))`, top and bottom lines, or
  Lua). Hierarchical blocks become `.subckt`s. It reports references without a number or repeated, unconnected pins,
  components without guidance and missing values; the netlist is written anyway.
* **instances** (`plugins/instances`): the Instances page lists the instances of the open schematic, one line each
  (reference, component, properties); Tools > List instances prints them and the right click menu has Describe. It
  is also an example of the plugin interface.

## Libraries carry their meaning

A library is a folder of components plus its own code, `library.lua`. The core knows only the questions it may ask a
library (a component's description, reference prefix, pins, property definitions; the pin types) and passes it the
events of its components (placed, right click menu, nets computed, ...). What the answers and the events mean is up to
the library:

```lua
-- libs/basic/library.lua (shortened)
local lib = ...
local kit = require("rigeda.libkit")          -- the standard reading of the component.lua fields
local L = kit.standard(lib, {name = "basic", pinTypes = {"passive", "input", ...}})
function L.events.netsComputed(_, nets)       -- ground: the net of a GND pin is the net 0
	...
end
return L
```

`rigeda.libkit` is a helper a library may use: it reads `description`, `prefix`, `pins` and `properties` from
`component.lua`, sets default values and the reference `<prefix>?` when a component is placed, and adds right click
items from `menu.lua` files. A new project gets a `library.lua` that uses it.

Since `library.lua` is code, rigeda asks before running it the first time (the libraries under the rigeda folder are
trusted); the answer Yes is kept in the user file. A library that is not trusted still places and connects, without
what its code adds. Every other file (`component.lua`, `project.lua`, schematics) is read as data only.

`libs/basic` is the basic library: R, C, L, D, V, I, E, F, G, H, GND (whose net is the ground net `0`), NPN, PNP,
NMOS, PMOS (4 pins), NMOS3, PMOS3 (bulk on the source) and SPICE (a directive line such as `.tran 1u 1m` or
`.include models.lib`, to the top or the bottom of the netlist), all with ngspice netlist guidance. Diodes and
transistors with their default model (D, NPN, PNP, NMOS, PMOS) get a `.model` line; for real models set MODEL and add
an `.include` with a SPICE directive. Its components are made by `tools/makebasic.lua`; its `library.lua` is written
by hand.

`libs/sheets` has drawing sheets with zones and a title block: SheetA (ANSI A, 11 x 8.5 in) and SheetB (ANSI B,
17 x 11 in). Its code fills in the project and schematic names and the dates the schematic was created and last
saved, puts the ruler origin on the paper's corner and sets the paper for Print to scale (letter or tabloid). Title,
author and revision are properties to type in. Made by `tools/makesheets.lua`.

Blocking rectangles: every part of the basic library has one over its body, with the pin ends on its edges, and a
sheet has one on its inner border and one on its title block. The routers (guided, auto) keep wires off them: a wire
may start or end on an edge but never cross one or run along it. View > Show blocking rectangles shows them.

## Making a component

In the project manager: New component (or right click a library), then draw its symbol in the main window with the
drawing tools. Put pins with the port tool (P, Draw > Port): each click puts a pin with the pin graphic of Draw > Pin graphic (a
pin line by default, going from the pin end; R turns it; or a square, a circle, or none: on the shape clicked) and its
name; the name counts up (1, 2, ...). The setting is kept for the next pins of every drawing. View > Show the ports puts a small
square on every port (pins and wire ends), on screen only. A text
with `$(ref)` or `$(NAME)` shows the reference or a property. Save. For a block of the project: put its ports (P) in its schematic, save, then right click the component in
the project manager, Make a symbol for the schematic: a box with a pin for each port, which you can change.

To edit a library itself, right click it in the project manager > Edit the library as a project (or open its folder
with Open project): a library folder opens as a project whose own library is the library. Its project.lua is written
only if you add a library to it. The basic and sheets libraries are made by `tools/makebasic.lua` and
`tools/makesheets.lua`: running those again overwrites hand edits.

## Editing

Double click a component in the project manager: it follows the mouse until you click. On the canvas:

| Mouse / key | |
|---|---|
| click, Ctrl+click | select (the whole group: a component is a group), add to or remove from the selection |
| click again on the selection | the next part down the group tree toward what is clicked: in a library component first its graphics group or the property text, then a shape of the graphics; a click on the deepest part selects the whole again |
| press and move | on an item: drag the selection, exactly what is selected (wires follow) |
| press and move on empty space | selection rectangle: what is fully inside is selected (Ctrl adds to the selection) |
| right click | the menu of a component (Descend into a block, Delete, Update from library, plugin items) |
| R, Shift+R, H, V | rotate, rotate back, flip (in place, or while placing or dragging); a part's property texts move as one block and stay stacked |
| Del | delete the selection (a selected property text alone: stop showing it; other parts of a component go only with it) |
| Ctrl+C, Ctrl+X, Ctrl+V | copy, cut, paste (the paste follows the mouse until a click; also into another schematic) |
| Ctrl+G, Ctrl+Shift+G | group the selected shapes and groups (groups nest), ungroup (one level) |
| Ctrl+E | attributes of the selection |
| W | wire mode: click to start, click to bend, click on a port or wire (or right click) to end |
| M, D | move, drag tool: the selection (or each item clicked) follows the mouse until a click; move leaves the wires, drag takes them along |
| L, P, T | put a net label, a port (pin) or a text at the next click (a label or text follows the mouse until then; in the port tool R turns the pin line) |
| Esc | abort the operation, leave the tool, clear the selection |
| Ctrl+Z, Ctrl+Y | undo, redo |
| ], [, F | zoom in, out, to fit |
| arrow keys, Shift+arrows | pan the view by an eighth of it, by half |
| middle button drag | pan the view (also during an operation) |
| Ctrl+S, Ctrl+P, Ctrl+M, Ctrl+T | save, print, project manager, Lua terminal |

## Tests

```
cd test
lua run.lua                      # headless tests of the core
lua checkglobals.lua [luac]      # globals that would be nil inside the modules (luac: next to lua)
cd ..
luacheck src plugins tools test  # lint with .luacheckrc (B:\Tools\luacheck.exe)
lua makelib.lua                  # remake the test library test/libs/basic
```

## Layout

```
config.lua               application configuration
src/main.lua             the application
src/rigeda.lua           core API (require("rigeda"))
src/rigeda/              core modules; wxgui.lua is the main window
plugins/<name>/init.lua  plugins
libs/basic               the basic library
src/rigeda/images/       toolbar icons (16 px, from the lua-gl Demo and LuaAMS); appicon*.png and .ico, the app icon
tools/                   makebasic.lua (makes libs/basic), symbols.lua (drawings from a short description),
                         appicon.lua (draws the app icon: run with wxLua)
test/                    tests and the test library
doc/Plan.md              the plan
```

## Using the API (Lua terminal or plugins)

```lua
prj = rigeda.openProject("C:/work/amp")
prj:addLibrary{name = "basic", path = "C:/libs/basic", pathMode = "relative", componentMode = "embedded"}
prj:save()
sch = rigeda.openSchematic("top")              -- a schematic component of the project
r = sch:place("basic", "R", nil, 100, 100)     -- library, component, representation, x, y
r:setRef("R1"); r:setProperty("VALUE", "10k")
sch:wire{0, 140, 100, 140}
for _, n in ipairs(sch:nets()) do print(n:name(), #n.ports) end
clip = sch:copy{instances = {r}}; sch:paste(clip, 300, 100)
r:addText("TC=$(TC1)")                         -- show another property
rigeda.plugins.get("projectmanager").annotate(sch)   -- numbering tool: references for R?, ...
for _, p in ipairs(r:pins()) do print(p.number, p.name, p.type) end
sch:save()
rigeda.Instance.hello = function(inst) return "I am "..inst.ref end   -- plugins extend the classes directly
```

## License

MIT (see `LICENSE`). lua-gl, which rigeda is built on, is MIT too.
