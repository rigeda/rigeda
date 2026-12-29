# rigeda

A cross-platform, fully customizable schematic editor in Lua, on [lua-gl](https://github.com/rigeda/lua-gl) and
wxLua: a small core with everything else in plugins ([How rigeda is built](#how-rigeda-is-built)). The design is
in [doc/Plan.md](doc/Plan.md). The website, with the documentation and the downloads: [rigeda.org](https://rigeda.org).

## Contents

Using rigeda:

* [Run rigeda](#run-rigeda)
  * [The configuration](#the-configuration)
* [Dependencies](#dependencies)
* [Make a project](#make-a-project)
* [Draw a schematic](#draw-a-schematic)
  * [Place a part](#place-a-part)
  * [Draw a wire](#draw-a-wire)
  * [Name a net](#name-a-net)
  * [Make a bus](#make-a-bus)
  * [Make an array of parts](#make-an-array-of-parts)
  * [Change a part's properties](#change-a-parts-properties)
  * [Other drawing](#other-drawing)
  * [Save and print](#save-and-print)
* [Make a part (a component with a symbol)](#make-a-part-a-component-with-a-symbol)
* [Make a block (a component with a schematic and a symbol)](#make-a-block-a-component-with-a-schematic-and-a-symbol)
* [Keep files with a component](#keep-files-with-a-component)
* [Edit a library](#edit-a-library)
* [The log](#the-log)
* [Preferences](#preferences)
* [Keys and mouse](#keys-and-mouse)

Building on rigeda (how the core works, libraries, plugins, the API):

* [How rigeda is built](#how-rigeda-is-built)
* [Libraries and components](#libraries-and-components)
  * [Libraries](#libraries)
  * [The standard library code: rigeda.libkit](#the-standard-library-code-rigedalibkit)
  * [Projects](#projects)
  * [Components](#components)
  * [Parts, ports and nets](#parts-ports-and-nets)
  * [The libraries rigeda ships](#the-libraries-rigeda-ships)
* [Tutorials](#tutorials)
* [Plugins](#plugins)
  * [Add, change or reload a plugin](#add-change-or-reload-a-plugin)
  * [The plugins](#the-plugins)
  * [Their menus](#their-menus)
  * [Long work in a plugin](#long-work-in-a-plugin)
* [Use the API (Lua terminal or plugins)](#use-the-api-lua-terminal-or-plugins)

Features of the plugins rigeda ships:

* [Simulate](#simulate)
  * [ngspice](#ngspice)
  * [Look at the waveforms](#look-at-the-waveforms)
  * [Plots on the schematic](#plots-on-the-schematic)
  * [Back annotation](#back-annotation)
  * [Switched capacitor circuits](#switched-capacitor-circuits)
* [Control rigeda from Claude Code (MCP)](#control-rigeda-from-claude-code-mcp)

Tests, packages and the source:

* [Tests](#tests)
  * [Where they are](#where-they-are)
  * [Run them](#run-them)
  * [What they cover](#what-they-cover)
  * [Add a test](#add-a-test)
* [Windows package](#windows-package)
* [Linux package](#linux-package)
* [Layout](#layout)
* [License](#license)

## Run rigeda

**On Windows**, install it: run `rigeda-<version>-setup.exe` and choose to install it for all users (Program Files,
needs admin rights) or only for you. Start it from the Start menu. Or unzip `rigeda-<version>-win32.zip` anywhere
and run `rigeda.exe` in it. Both come with ngspice. (How they are made: [Windows package](#windows-package).)

**On Linux** (x86_64 or aarch64), download `rigeda-<version>-<arch>.AppImage`, make it executable
(`chmod +x rigeda-*.AppImage`) and run it. Or unpack `rigeda-<version>-linux-<arch>.tar.gz` anywhere and run `rigeda` in
its folder. They need GTK 3 (any desktop has it). For simulation install ngspice (`sudo apt install ngspice`,
`sudo dnf install ngspice` ...). Without FUSE (some containers and WSL), run the AppImage with
`--appimage-extract-and-run`. (How they are made: [Linux package](#linux-package).)

**From the source:**

1. Install Lua 5.3 and the modules in [Dependencies](#dependencies) on the package path (the module repositories
   in folders beside this one, each with its `src`).
2. Start it:
   ```
   lua <rigeda folder>/src/main.lua [-c <config file>] [project folder]
   ```
3. A splash screen shows the version and what is loading. It closes when the main window is up (or on a click).

The version is `major.year.month.day.build` (`1.2026.12.16.01`). The log, `rigeda.log`, is written in the folder
rigeda is started from; the installed rigeda (`rigeda.exe`) writes it in `<home>/.rigeda`, and so does rigeda when it
cannot write in that folder. `rigeda.log.file` is its name, and the log panel under the drawing shows it (see
[The log](#the-log)).

### The configuration

rigeda reads the first of these files:

1. the file given with `-c`;
2. `config.lua` in the folder rigeda is started from;
3. `config.lua` in the rigeda folder (the shipped one).

It lists the plugins to load (in order, with their settings), the colors, the grid, the text style and the print
scale. Paths in it are relative to its own folder, else to the rigeda folder.

Your own changes go to the user file `<home>/.rigeda/config.lua`, which overrides the keys it has. rigeda writes it
for you: the plugin list (Plugin manager), the colors and net styles (Preferences), the application's libraries
(Project manager) and the libraries you trust. Set `splash = false` there to leave out the splash screen.

## Dependencies

**To run rigeda from the source.** The Windows and Linux packages have all of these in them, except ngspice on Linux
(the system's).

| Module | What rigeda uses it for | Where |
|---|---|---|
| Lua 5.3 | everything | [lua.org](https://www.lua.org) |
| wxLua 3.2 (wxWidgets 3.2) | the GUI | [pkulchenko/wxlua](https://github.com/pkulchenko/wxlua) |
| lua-gl | the drawing canvas | [rigeda/lua-gl](https://github.com/rigeda/lua-gl) |
| LuaFileSystem (lfs) | files and folders | [lunarmodules/luafilesystem](https://github.com/lunarmodules/luafilesystem) |
| LuaTerminal | the Lua terminal | [aryajur/LuaTerminal](https://github.com/aryajur/LuaTerminal) |
| LuaLogging | the log | [aryajur/lualogging](https://github.com/aryajur/lualogging) |
| tableUtils | table helpers | [aryajur/tableUtils](https://github.com/aryajur/tableUtils) |
| subModSearcher | finds submodules next to their module (lua-gl's, bit's) | [aryajur/subModSearcher](https://github.com/aryajur/subModSearcher) |
| bit | bit operations (lua-gl) | [aryajur/bit](https://github.com/aryajur/bit) |
| Lanes 4 | background Lua jobs (without it a job runs at once) | [LuaLanes/lanes](https://github.com/LuaLanes/lanes) |
| LuaSocket and dkjson | the MCP server | [lunarmodules/luasocket](https://github.com/lunarmodules/luasocket), [aryajur/dkjson](https://github.com/aryajur/dkjson) |
| luagnuplot | the waveform viewer's plots (gnuplot as a library) | [aryajur/luagnuplot](https://github.com/aryajur/luagnuplot) |
| ngspice | simulation (a program) | [ngspice.sourceforge.io](https://ngspice.sourceforge.io) |
| Xyce (optional) | the Xyce plugin of the tutorial [Add a simulator](https://rigeda.org/docs/Add_a_simulator.html) | [xyce.sandia.gov](https://xyce.sandia.gov) |

The tests also use `tools/symbols.lua` (in this repository).

**To build the packages:**

* **Windows:** Lua 5.3 (32 bit) with the modules above built, MinGW 32 bit (`gcc`, `windres`), Inno Setup 7,
  7-Zip and ngspice for Windows. The details, and every DLL that goes in: [Windows package](#windows-package).
* **Linux:** Docker. It downloads and builds Lua, wxWidgets, wxLua, lfs, Lanes and LuaSocket; the module
  repositories and luagnuplot come from the folders beside rigeda. The versions: [Linux package](#linux-package).

## Make a project

Projects are made and opened in the project manager's window (the projectmanager plugin), or from the Lua terminal
(`rigeda.newProject(folder, name)`, `rigeda.openProject(folder)`).

1. Open the project manager: Tools > Project manager > Open the project manager (Ctrl+M). It also opens at start.
2. Click **New project**, choose a folder and give the project a name.
3. Click **New schematic** and give it a name. It opens in the main window.
4. To use another library: click **Add a library**, choose its folder, give it a name and choose "this project".
   Then choose whether its path is kept relative or absolute, and whether its components are linked (read from the
   library) or embedded (copied into the project).

The application's libraries (basic and sheets, and the ones you add to them) are listed under Libraries in the project
manager's tree, with or without a project. Placing a part from one adds the library to the project.

**Add a library for every project:**

1. Click **Add a library**, choose its folder and give it a name.
2. With a project open, choose "the application's libraries". (Without a project it goes there anyway.)
3. To take it out again: right click it > Remove from the application's libraries. Its folder stays.

## Draw a schematic

### Place a part

1. In the project manager, find the part: under Libraries (opened in the tree), or Search.
2. Double click it (or select it and click **Place**). It follows the mouse.
3. Press R to rotate it, H or V to flip it.
4. Click to put it down.

A placed part gets a reference like `R?`. Type the reference in the Properties page, or number them all with
Tools > Project manager > Number the references.

### Draw a wire

1. Press W (or click the wire tool on the left bar).
2. Click to start, on a pin or anywhere.
3. Click to bend.
4. Click on a pin or a wire to end it (or right click).
5. Press Esc to leave the wire tool.

The button under the wire tool picks the router: manual, manual orthogonal, guided orthogonal or auto. The guided and
auto routers keep wires off the parts' bodies.

### Name a net

1. Press L (Draw > Net label).
2. Type the name.
3. Click on the wire.

Wires with the same name are connected, wherever they are. A net without a label gets a name like `_autoN2`; that
number can change, a label keeps a name. To see or change a net's name, click its wire: the Properties page shows the
net.

### Make a bus

1. Put a label with a bus name on a wire: `D[7:0]` (the signals D7 ... D0) or `{CLK, RST, D[3:0]}`.
2. To take one signal out, draw a wire from the bus and label it with the signal's name, such as `D3`.

A wire from the bus without a label carries the whole bus. `D[3]` and `D3` are the same signal. Buses are drawn wider
and blue (Edit > Preferences > Net styles).

### Make an array of parts

1. Give a part a reference that is a range, such as `R[1:10]`.
2. It is ten parts in the netlist, R1 ... R10.

A pin's wire gives every copy the same signal, or each copy its own signal when the wire is a bus that many times
wider. Annotate leaves ranges alone.

### Change a part's properties

1. Click the part.
2. In the **Properties** page (side panel), edit a value.
3. Tick **Show** to put the property's text on the schematic. Change **Format** to change that text (`$(NAME)` is
   the value).
4. **Add** and **Remove** change this part's own properties.

### Other drawing

* Shapes and text: the tools on the left bar (line, rectangle, ellipse, arc, sector, text, blocking rectangle). A
  tool stays on until Esc.
* Their look: select them, then Edit > Attributes (Ctrl+E): color, line width and style, fill, text size.
* Move the selection: press M (wires stay and disconnect) or D (wires follow), then click to drop it.
* A drawing sheet with a title block: place SheetA or SheetB from the sheets library. It fills in the project and
  schematic names and the dates; type the title, author and revision in its properties.

### Save and print

1. Save: Ctrl+S.
2. Print to scale: Ctrl+P. The paper and scale come from the configuration's `print` settings (a sheet sets its own
   paper).
3. Print fit to page: File > Print > Fit to page.

Printing uses the Light colors (white paper). Set `print.colors = "screen"` in the configuration to print the
screen's colors.

## Make a part (a component with a symbol)

1. In the project manager, click **New component** (or right click a library > New component).
2. Give it a name and a description. Its empty symbol opens in the main window.
3. Draw the symbol with the shapes of the left bar.
4. Put the pins: press P, type the first pin's name (`1`, or `A1`: a number at the end counts up), then click where
   each pin goes. Press R to turn the pin line before clicking; Edit > Pin > Change the graphic changes the pin's look. Esc ends.
5. To rename a pin later: select it, then Edit > Pin > Rename.
6. Put texts that show the reference and properties: press T and type `$(ref)` or `$(VALUE)`. Put annotation slots
   where annotators may show information (simulation results ...): Draw > Annotation slot..., for the part or for a
   pin (two per pin).
7. Save (Ctrl+S).
8. In the project manager, right click the component > **Component settings...**:
   1. Type its description and its reference prefix (`R` gives `R?`, then `R1` ...).
   2. Add its properties: type a name (`VALUE`), a default value and a description, tick "Shown on the schematic"
      if it should show, then click **Add**. Click a property to change it (then **Update**), or Remove, Up, Down.
   3. Pins: by default they are the symbol's pins, numbered in the order you put them. To give them other numbers
      or types, untick that box, click a pin, type its number and type, then **Update pin**.
   4. Click **OK**. It is written to the component's `component.lua`.
9. Parts placed before take the changes with right click > Update from library.

For the netlist, add a `netlist.ngspice.lua` (see the netlister plugin).

## Make a block (a component with a schematic and a symbol)

1. Click **New schematic** and draw the inside.
2. Put a port where each signal leaves the block: press P, type the port's name (it is the pin's name outside), then
   click on the wire's end.
3. Save.
4. In the project manager, right click the schematic > **Make a symbol for the schematic**. You get a box with a pin
   for each port. Change it as you like and save.
5. Place the block like any part. To go into it: select it and click the down arrow on the right bar (Alt+Down), or
   right click it > Descend. The title shows where you are, as `inverter / schematic (in ringosc > U3)`. The up
   arrow (Alt+Up) goes back to the schematic above, with the block selected. Both arrows are also on the project
   manager's bar and in Tools > Project manager. If the schematic has unsaved changes, you are asked first: save
   them, drop them, or stay.
6. The project manager's Hierarchy tab shows the whole design: each schematic of the project with its parts, and a
   block's parts below it. The schematic open now is selected and bold there (ringosc > U3). Double click a block to
   open its inside as that copy (back annotation shows that copy's values), or a part to open the schematic it is in
   with the part selected.

A port `D[7:0]` is one pin on the symbol and the signals D7 ... D0 inside.

## Keep files with a component

1. In the project manager, open the component in the tree: every file of its folder is listed, the placed one
   marked "(placed)".
2. To add files (a datasheet, a model, a spreadsheet): right click the component > **Add a file...** and choose them.
   They are copied into its folder.
3. Double click a drawing or schematic to open it in rigeda; double click any other file to open it in the system's
   program. Right click a file > **Open in the system's program** works for every file.
4. To place a file other than the default (a second symbol, or the schematic itself): right click it > **Place this
   one**.
5. Right click the component > **Open the component's folder** shows it in the system's file manager.

## Edit a library

1. In the project manager, right click the library > **Edit the library as a project**.
2. Its components open as the project's: open a symbol, change it, save.
3. Open your project again when done.

The basic and sheets libraries are made by `tools/makebasic.lua` and `tools/makesheets.lua`: running those again
overwrites your changes.

## The log

The log panel under the drawing shows what rigeda reports, what is printed (`print` in plugins and the Lua terminal)
and the simulators' output as they run (ngspice's lines, switchcap's start and end), each line with its time, level
and source. Errors are red, warnings orange, debug lines grey.

1. Show or hide it: View > Panels > Log panel, or the button on the right bar.
2. Show only some levels: tick or untick **Errors**, **Warnings**, **Info**, **Debug**.
3. Find lines: type in **Find** (any case; the source counts, so `ngspice` shows ngspice's lines).
4. **Record** sets the lowest level kept, in the panel and in `rigeda.log` (DEBUG shows the simulators' progress too).
   It is saved in your user file.
5. **Clear** empties the panel (`rigeda.log` keeps its lines), **Copy** copies the selected text or every line shown,
   **Save...** writes the lines shown to a text file.

`rigeda.log` gets rigeda's own lines only. The configuration's `log` sets the level, how many lines the panel keeps
(`lines`, 5000) and whether it is shown (`panel`) and its height. From Lua: `rigeda.log.add("WARN", "text", "myplugin")`
adds a line, `rigeda.log.entries{levels = {ERROR = true}}` gives the lines kept, `rigeda.log.setLevel("DEBUG")`.

## Preferences

Edit > Preferences:

* **Colors**: the drawing's colors, with Dark (the default) and Light schemes.
* **Net styles**: how wires look by their net's name.
  1. Under **Rules of**, choose the project or the application. For the project, tick "The project has rules of its
     own" (its rules come before the application's).
  2. Fill in a rule: names (globs such as `D*` or `CLK?`), buses only or plain nets only, and a color, width and
     style.
  3. Click **Add** for a new rule, or click a rule, change it and click **Update**.
* **Nets**: the prefix of the automatic net names (`_autoN`).

## Keys and mouse

| Mouse / key | |
|---|---|
| click, Ctrl+click | select (a part is selected whole), add to or remove from the selection |
| click again on the selection | select the next part down: a part's graphics or a property text, then a shape; the deepest wraps to the whole |
| press and move on an item | drag the selection (wires follow) |
| press and move on a handle | resize the selected shape (a rectangle, an ellipse, an arc, a line, a plot): a single selected shape of no part shows its handles |
| press and move on empty space | selection rectangle (Ctrl adds to the selection) |
| right click | the part's menu (Descend into a block, Delete, Update from library, plugin items) |
| R, Shift+R, H, V | rotate, rotate back, flip (also while placing or dragging) |
| Del | delete the selection (a property text alone: hide it) |
| Ctrl+C, Ctrl+X, Ctrl+V | copy, cut, paste (the paste follows the mouse until a click; also into another schematic) |
| Ctrl+G, Ctrl+Shift+G | group, ungroup |
| Ctrl+E | attributes of the selection |
| W | wire |
| M, D | move (wires stay), drag (wires follow) |
| L, P, T | net label, port (pin), text |
| Esc | stop the operation, leave the tool, clear the selection |
| Ctrl+Z, Ctrl+Y | undo, redo |
| ], [, F | zoom in, out, to fit |
| arrow keys, Shift+arrows | pan by an eighth of the view, by half |
| middle button drag | pan |
| Ctrl+S, Ctrl+P, Ctrl+M, Ctrl+T | save, print, project manager, Lua terminal |
| F9 | simulate (ngspice) |

The View menu has zoom, the grid, snap, the rulers (mm or inch; click their corner), the ruler origin, blocking
rectangles, junctions (dots, squares or none), the side panel and the Lua terminal.

## How rigeda is built

rigeda is a small core that can be extended using plugins. The core is the editor: it knows projects, libraries,
components, the parts placed from them, wires and nets, and it draws and edits them. It does not know what a resistor
is, how to write a netlist or run a simulator, and it has no window for projects or libraries: plugins add all of
that.

```
core API    projects, libraries, components, representations, parts (instances),
            ports, wires, nets, undo, selection, files, configuration, plugin
            loading, events, background jobs, the window's extension points
core GUI    the main window: canvas, menus, bars, status bar, log panel, Lua terminal
lua-gl      the drawing engine: shapes, ports, connectors, routing, zoom, print
            (wx or headless)
--------------------------------------------------------------------------------
plugins     the project manager, the Properties page, the netlister, ngspice,
            the waveform viewer, the MCP server, switchcap ...
            (each in its own folder; the configuration says which ones load)
libraries   folders of components; each library's code (library.lua) says
            what its components mean
```

**What the core does:**

* reads and writes projects, libraries, components and schematics (folders and files: see
  [Libraries and components](#libraries-and-components));
* places parts, draws wires, works out the nets and their names, buses and arrays; undo, copy and paste, printing;
* asks a component's library what the component means, and tells the library what happens to its parts;
* loads the plugins the configuration lists, and gives them its API, its events and places in the window (menus,
  bar buttons, side panels);
* runs long work in the background (`rigeda.jobs`) and keeps the log.

**What it leaves to libraries and plugins:**

| Feature | Who gives it |
|---|---|
| What a component is: its description, reference prefix, pins, properties | its library's code (`library.lua`; most libraries use the standard one, `rigeda.libkit`) |
| The Project manager window: projects, libraries, components, placing, numbering the references, the hierarchy | the projectmanager plugin |
| The Properties page | the properties plugin |
| Netlists | the netlister plugin, from the libraries' netlist guidance |
| Simulation | the ngspice plugin (switched capacitor circuits: the switchcap plugin) |
| The waveform viewer, plots on the schematic, simulation values on the parts | the waves plugin |
| Control from an AI (Claude Code) | the mcpserver plugin |

rigeda ships these plugins and its configuration loads them, but the core needs none of them. Without the project
manager, a project is opened with `rigeda.openProject` in the Lua terminal (or given on the command line); without the
netlister there are no netlists.

**How the pieces meet:**

* Plugins use only the core API ([Use the API](#use-the-api-lua-terminal-or-plugins), and every function in the
  [API reference](https://rigeda.org/docs/API_reference.html)), the same one the Lua terminal and the tests use.
* They hear about changes through events (`projectOpened`, `placed`, `simulationDone` ...): the
  [list of events](https://rigeda.org/docs/API_events.html), and how a plugin listens to one in
  [Your first plugin](https://rigeda.org/docs/Your_first_plugin.html#4-init-listen-to-events).
* A plugin can add functions to the core's classes (`rigeda.Instance.value = function(inst) ... end`); the next
  plugin uses them as if they were the core's. How, in
  [Your first plugin](https://rigeda.org/docs/Your_first_plugin.html#8-add-a-function-to-rigedas-classes).
* What a component means stays in its library: a plugin finds out by asking the core (`comp:description()`,
  `inst:pins()`), and the core asks the library.

The documentation follows that split. [Run rigeda](#run-rigeda) to [Keys and mouse](#keys-and-mouse) are for
using rigeda (where a step needs the project manager, it says so). This section, [Libraries and
components](#libraries-and-components), the [tutorials](https://rigeda.org/docs/Tutorials.html), [Plugins](#plugins) and [Use the
API](#use-the-api-lua-terminal-or-plugins) are for building on it: how the core works, libraries, plugins and the API.
[Simulate](#simulate) and [Control rigeda from Claude Code](#control-rigeda-from-claude-code-mcp) are features of
plugins.

## Libraries and components

The core works with five things, each inside the one before: **libraries**, **projects** (a project is a library),
**components** (folders in a library), their **representations** (the drawings and schematics in a component's
folder), and the **parts** placed from them. This section goes through them in that order.

### Libraries

A **library** is a folder of components, with its code, `library.lua` (optional):

```
mylib/
  library.lua          the library's code: what its components mean
  R/                   a component: a folder (see Components)
  C/
```

**A library speaks for its components.** The core keeps a component's files: it loads its `component.lua` (as data:
it cannot hold code), reads from it which file is placed (`default`), places and opens the component's drawings and
schematics, and connects their ports. What a component says about itself (its description, reference prefix, pins and
properties) is in its files too, with the standard library code in its `component.lua`, but the core does not read
it there. Whoever wants it asks the component (`comp:pins()`, `inst:prefix()` ...); the component passes the question
to its library's code, with itself as the argument; the library's code reads the component's files and answers. The
library is the single point of contact for its components because:

* **code runs only from `library.lua`.** `component.lua` is data. Anything worked out rather than written down (pins
  from a model file, or from a bus width) can only be in the library's code;
* **the library decides the format.** The standard code reads the fields of `component.lua` (`rigeda.libkit`, below);
  another library may keep them elsewhere, and neither the core nor the plugins change.

`library.lua` returns a table; the questions are functions in it, each given the component (all optional):

| The library's function | Its answer | Who asks, and what for |
|---|---|---|
| `description(comp)` | a text | the project manager and the Properties page show it |
| `prefix(comp)` | the reference letter: `"R"` | the standard code makes a placed part `R?`; the project manager's numbering numbers the parts that have one (R? to R3); the netlister reports those without a number |
| `pins(comp)` | `{{number =, name =, type =, port =}, ...}`: each pin's number, name and type, and the port that draws it | the netlister (`%(1)` in a netlist line is pin 1's net), the Properties page and the project manager's Component settings |
| `propertyDefs(comp)` | `{{name =, default =, visible =, format =, description =}, ...}` | the standard code gives a placed part the defaults; the Properties page lists them |
| `pinTypes` | the pin types the library uses | the choices for a pin's type (Properties page, Component settings) |
| `netlist(comp, mode)` | the netlist guidance for a netlister mode (`"ngspice"`) | the netlister |

A **port** and a **pin** are not the same: a port is a connection point drawn in one drawing (a name and a place,
where wires end); a pin belongs to the component (a number, a name and a type) and names the port that draws it. A
component with several drawings has one list of pins. The netlist refers to pins by number, so the order SPICE wants
(D G S B for a MOSFET) does not depend on how a drawing names its ports. In the basic library each pin has its port's
name.

The core also gives the library the events of its parts, in `events = {placed = ..., contextMenu = ...,
netsComputed = ...}`: the basic library names the net of a GND pin `0` when the nets are worked out.

The core uses none of these answers itself: it passes the questions on. They are for the plugins (and the standard
code), which ask every component the same way, whatever its library, and never read a component's files.

A library without code still works: its parts are placed and connected, but they get no reference prefix, no default
property values and no pins.

`library.lua` is code, so rigeda asks before running it the first time (libraries in the rigeda folder are trusted).
Your answer is kept in the user file; a library you do not trust works as one without code. All other files
(`component.lua`, `project.lua`, schematics) are read as data only.

### The standard library code: rigeda.libkit

Most libraries keep their answers in each component's `component.lua`. `rigeda.libkit` is the code that reads them
from there, so a library's `library.lua` is a few lines:

```lua
-- libs/basic/library.lua (shortened)
local lib = ...                    -- library.lua gets the library (and rigeda)
local kit = require("rigeda.libkit")
local L = kit.standard(lib, {name = "basic", version = "0.2",
	pinTypes = {"passive", "input", ...}})
-- the library's own addition: the net of a GND pin is the net 0
function L.events.netsComputed(_, nets)
	...
end
return L
```

`kit.standard` answers `description`, `prefix`, `pins` and `propertyDefs` from `component.lua` (see
[Components](#components)) and `netlist` from the component's `netlist.<mode>.lua`. It gives a placed part its default
property values and the reference `<prefix>?`, and the right click items of `menu.lua` files (in the library's folder,
then in the component's). A library changes or adds to the table before returning it. A new project's `library.lua`
uses it, and so do the basic and sheets libraries. The project manager's Component settings edits the fields it reads.

### Projects

A **project** is a folder with a `project.lua`. The folder is itself a library, named after the project, with its own
`library.lua`: its components are the project's schematics and blocks. `project.lua` lists the other libraries the
project uses, each with how it is kept:

* **linked** (its components are read from the library's folder) or **embedded** (copied into the project);
* its path **relative** or **absolute**.

The application's libraries (the configuration's: basic and sheets, and the ones you add) are offered in every
project; placing a part from one adds it to the project. A library folder without a `project.lua` opens as a project
too, to edit the library.

### Components

A **component** is a folder in a library; its name is the component's name. Everything in it describes the same
component:

* `component.lua`: data. The core reads only `default` (the file placed) and `representations` (optional: names for
  the files); the rest is for the library's code (with `rigeda.libkit`: description, prefix, pins, properties);
* **drawings** (`.dia`), such as its symbol: shapes, texts and ports;
* **schematics** (`.sch`): parts placed from components, wires and net names;
* any other files: a datasheet PDF, a SPICE model, netlist guidance (`netlist.ngspice.lua`), a spreadsheet ...

```lua
-- R/component.lua: default for the core; the standard fields for rigeda.libkit
return {
	default = "symbol",
	description = "Resistor",
	prefix = "R",
	pins = {{number = "1", name = "A", type = "passive", port = "P1"},
		{number = "2", name = "B", type = "passive", port = "P2"}},
	properties = {{name = "VALUE", default = "1k", visible = true, description = "Resistance"}},
}
```

The drawings and schematics are its **representations**: any of them can be placed or opened, and `default` is the one
placed. A placed file's ports are what connects: a symbol's pins, or a schematic's own ports. A port `D[7:0]` is one
pin outside and the signals D7 ... D0 inside.

What the folder holds decides what a placed component is:

| The folder has | It is | Example |
|---|---|---|
| a symbol (and netlist guidance) | a **part**: its library gives its netlist line and model | a resistor, a transistor |
| a schematic (placed as itself, or through a symbol) | a **block** (hierarchy): right click it > Descend opens the schematic; the netlist makes it a `.subckt` | an amplifier stage used twice |
| a schematic you open, not place | a **top level schematic** | the whole circuit |

A schematic is always a representation of a component, so each schematic of a project has its own component folder
in the project.

### Parts, ports and nets

Placing a representation makes a **part** (an instance): its reference, its property values, its position and
rotation, and a port for each port of the drawing. Its pins come from the library (`inst:pins()`: number, name, type
and the port). Wires join ports; the core works out the **nets** (the ports that wires and junctions join) and their
names, from net labels or else automatic ones. What a pin or a net means electrically (whether a connection makes
sense) is for plugins: the core does not check it.

### Step by step: a resistor, placed and netlisted

Without the project manager, from the Lua terminal or a plugin. The basic library is the folder `libs/basic` in
rigeda's folder; its resistor is the folder `libs/basic/R`.

```lua
prj = rigeda.openProject("C:/work/amp")
prj:addLibrary{name = "basic", path = "C:/rigeda/libs/basic"}
prj:save()
sch = rigeda.openSchematic("top")
r = sch:place("basic", "R", nil, 100, 100)   -- library, component, representation (nil: the default), x, y
r:setRef("R1")
```

1. **The library.** Parts name their library by name, `"basic"`, never by folder. `addLibrary` adds the name and its
   folder to the project's list (`project.lua`); `sch:place("basic", ...)` looks the name up in the list of the
   schematic's project. A part can only come from a library its project lists.
2. **The component.** A component is a folder of its library with a `component.lua`: `"R"` is `libs/basic/R`. The
   core loads `R/component.lua` as data.
3. **What is placed.** The core reads `default = "symbol"` from it, the representation placed, `symbol.dia`, and draws
   it with its ports `1` and `2`. Which files a component has and which is placed are the core's business.
4. **The part.** The schematic file records `lib = "basic"`, `comp = "R"`, its reference and properties, not the
   folder: opened on another computer, the part is found again through that project's list.
5. **Placed.** The core sends the `placed` event to the basic library's code; the standard code gives the part the
   default VALUE `1k` (asking `propertyDefs`) and the reference `R?` (asking `prefix`).
6. **The netlist.** The netlister asks the part's component for its netlist guidance for ngspice
   (`comp:ask("netlist", "ngspice")`); the core passes it to the basic library's code, which reads `R/netlist.ngspice.lua`:
   `$(ref) %(1) %(2) $(VALUE)`. For `%(1)` the netlister asks for the pins (`inst:pins()`, the same way):
   `R/component.lua` says pin 1 is drawn by port `1`. That port's wire is the net `in`. The line: `R1 in out 1k`.

So everything the core and the plugins learn about R comes from the files of `libs/basic/R`: the core reads which
file to place; the rest is read for them by the basic library's code.

### The libraries rigeda ships

* **libs/basic**: R, C, L, D, V, I, E, F, G, H, GND (its net is the ground net `0`), NPN, PNP, NMOS, PMOS (4 pins),
  NMOS3, PMOS3 (bulk on the source) and SPICE (a directive line such as `.tran 1u 1m` or `.include models.lib`), all
  with ngspice netlist lines. D, NPN, PNP, NMOS and PMOS come with a default model; for real models set MODEL and add
  an `.include` with a SPICE part. Made by `tools/makebasic.lua`.
* **libs/sheets**: drawing sheets with zones and a title block, SheetA (ANSI A, 11 x 8.5 in) and SheetB (ANSI B,
  17 x 11 in). Its code fills in the names and dates, puts the ruler origin on the paper's corner and sets the paper
  for printing. Made by `tools/makesheets.lua`.
* **plugins/ngspice/library**: the library **ngspice**, with the ngspice plugin: ngspice parts the basic library does
  not have, such as SWCLK (a switch closed by its own clock). See the
  [ngspice plugin](plugins/ngspice/README.md).

Every part has a blocking rectangle over its body (View > Show > Blocking rectangles): the guided and auto routers keep
wires off it.

Making parts and blocks and editing a library with the project manager's window is in
[Make a part](#make-a-part-a-component-with-a-symbol), [Make a block](#make-a-block-a-component-with-a-schematic-and-a-symbol),
[Keep files with a component](#keep-files-with-a-component) and [Edit a library](#edit-a-library). Everything they do is also in the
API: the `Project`, `Library` and `Component` classes.

## Tutorials

The [tutorials](https://rigeda.org/docs/Tutorials.html) on the website write a plugin step by step, explain its code
as they go, then show how to try it: [Your first plugin](https://rigeda.org/docs/Your_first_plugin.html) (a bill of
materials) and [Add a simulator](https://rigeda.org/docs/Add_a_simulator.html) (Xyce). Their plugins are in
`doc/tutorials/bom` and `doc/tutorials/xyce`, and the tests run them (with `XYCE=<Xyce program>` the real Xyce).

## Plugins

To write one, start with the [tutorials](#tutorials).

### Add, change or reload a plugin

1. Open Tools > Plugin manager (also on the right bar).
2. **Add** a plugin folder (it asks for the plugin's name; the folder's name is offered), or select a plugin to see
   its details.
3. **Enable/Disable**, **Up/Down** (the load order), **Remove**, **Rename** (the name `rigeda.plugins.get(name)`
   finds it by; a loaded plugin loads again under it).
4. **Settings**: edit them and apply; the plugin reloads with them.
5. **Reload** reads a plugin's code again after you change it (the plugins that need it reload too). From the Lua
   terminal: `rigeda.plugins.reload(name)`.

### The plugins

Each plugin's folder has a README: what it does, its menus and settings, and its API (that section is made from the
comments in the source by `tools/pluginreadme.lua`, run from `src`; the tests check it is up to date). The website has
them all, with the plugins we recommend beside rigeda's: [All plugins](https://rigeda.org/docs/All_plugins.html).

| Plugin | What it does |
|---|---|
| [projectmanager](plugins/projectmanager/README.md) | The Project manager window (Ctrl+M): projects, libraries, components, search, preview, placing; the hierarchy and going up and down it; numbering the references. |
| [properties](plugins/properties/README.md) | The Properties page: the properties of whatever is selected (a part, a net, a pin, a text, a shape ...), editable. |
| [netlister](plugins/netlister/README.md) | Netlists (ngspice) from the libraries' netlist guidance; blocks become `.subckt`s; reports what is wrong. |
| [ngspice](plugins/ngspice/README.md) | Tools > ngspice > Simulate (F9), in the background. Other plugins get the results with the `simulationDone` event. |
| [waves](plugins/waves/README.md) | The waveform viewer and `rigeda.waves`; plots on the schematic; the back annotation annotator (fills the parts' annotation slots with results). |
| [mcpserver](plugins/mcpserver/README.md) | The MCP server for Claude Code and other AI clients. |
| [connections](plugins/connections/README.md) | An annotator: a pin's annotation slot shows how many pins of other parts its net reaches. |
| [instances](plugins/instances/README.md) | The Instances page: one line per part (reference, component, properties). Also an example of a plugin. |

Recommended plugins live in their own repositories:

| Plugin | What it does |
|---|---|
| [switchcap](https://github.com/rigeda/switchcap) | Switched capacitor circuits analysed from their charges, AC and transient, with its own library. Add `switchcap/rigeda/plugin` in the Plugin manager. |

### Their menus

The core's menus are File, Edit, Draw, View, Tools and Help. Tools has the Plugin manager and the Lua terminal,
then a submenu for each plugin with what it adds (Tools > ngspice > Simulate, Tools > Waveforms > Back annotation >
Reset), then Stop background jobs. A plugin's items on the right click menu of a part, a wire or a plot are in its
submenu there too (Waveforms > Annotate...); a menu with only one plugin's items, as a plot's, shows them without the
submenu. So a new plugin adds one submenu, and you find what it brought in under its name.

A plugin adds an item with `rigeda.gui.addMenu(path, label, action[, opts])`:

```lua
R.gui.addMenu(nil, "Simulate", run, "F9")                   -- Tools > <the plugin's title> > Simulate
R.gui.addMenu("Tools/Back annotation", "Reset", reset)        -- a submenu of its own submenu
R.gui.addMenu(nil, "Follow the cursor", toggle, {checked = function() return on end})   -- a check mark
R.gui.addMenu("View/Junctions", "Hexagons", hex, {radio = true, checked = isHex})   -- elsewhere: the path is kept
```

The plugin's title is its `menuTitle`, else its `_DESCRIPTION` before a colon (`"Waveforms: plots of ..."`), else
its name. A right click item (`contextMenu` and `itemMenu` events) takes `path = "Sub/Sub"` for submenus of its own,
`path = ""` for the top of the menu, and `checked` and `radio` as well. Unloading the plugin takes its items away,
and an empty submenu goes with them.

### Long work in a plugin

A plugin runs long work in the background with `rigeda.jobs`, so the window stays usable:

```lua
local job = rigeda.jobs.start{
	name = "my analysis",                -- shown in the status bar
	body = [[                            -- Lua source, run in a thread with (progress, args...)
		local progress, n = ...
		local sum = 0
		for i = 1, n do
			if i % 1000 == 0 then progress(i .. " of " .. n) end
			sum = sum + i
		end
		return sum
	]],
	args = {1e6},                        -- plain data only: it is copied into the thread
	onDone = function(job, ok, result) print(ok, result) end,
}
```

`rigeda.jobs.process{name =, command =, onDone =}` runs a program the same way. Tools > Stop background jobs stops
them. Give it `output = <a file the program writes>` and its lines go to the log panel as they are written (and to
`onOutput = function(job, line)`). A job's start, end and progress are in the log too.

## Use the API (Lua terminal or plugins)

**Find a function:** in the Lua terminal (Ctrl+T), `help()` lists the modules, classes, plugins and the canvas;
`help("Schematic:place")` (or `help("place")`, or `help(rigeda.Schematic.place)`) shows a function's parameters, what
it does and its file and line; `help("jobs")` or `help(rigeda.jobs)` a module and its functions; `help("events")` the
events; `find("net")` every function whose name or description has "net". The text is the comment above each
function in the source (`rigeda.help`), so it is the running code's own, plugins included. The same text is on the
website as the [API reference](https://rigeda.org/docs/API_reference.html) (made by `tools/apidoc.lua`). A function you
add is in help when it has a comment above it; the tests check that every function has one. A plugin's functions
are also in the API section of its README (`tools/pluginreadme.lua` writes it; run it after changing their comments).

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

## Simulate

Simulation is not part of the core: plugins do it. rigeda ships them and its configuration loads them:

* **netlister**: the netlist, from the libraries' netlist guidance (`netlist.ngspice.lua` in a component's folder);
* **ngspice**: runs ngspice in the background (F9);
* **waves**: the waveform viewer, plots on the schematic and back annotation (results shown on the parts).

Switched capacitor circuits have their own plugin and library, switchcap. Each plugin's page has its menus, settings
and functions ([All plugins](https://rigeda.org/docs/All_plugins.html)).

**How the netlister finds a part's netlist** (its setting `traversal`, per netlist mode, default `(placed)`,
`schematic.sch`, `*.sch`): it goes through those files of the component's folder in order. The first one the
component's netlist guidance covers gives the part's line; else the first schematic makes it a block. If nothing
resolves, it reports it.

### ngspice

1. The installed rigeda comes with ngspice. From the source: install ngspice; if `ngspice_con` is not on the PATH,
   Tools > Plugin manager > ngspice > Settings, and set `ngspice` to the program (or its folder). A relative path is
   relative to the configuration's folder, else to rigeda's folder.
2. Place a **SPICE** part (basic library) and set its TEXT to an analysis, such as `.tran 10u 3m` or
   `.ac dec 20 1 1meg`.
3. Press F9 (Tools > ngspice > Simulate). The simulation runs in the background: the status bar shows it, and
   Tools > Stop background jobs ends it.
4. The waveform viewer opens with the results.

The netlist, results and log go to `sim/` in the schematic's folder. ngspice's errors and warnings are reported.

### Look at the waveforms

1. Tools > Waveforms > Waveform viewer opens the viewer (it opens by itself after a simulation).
2. Tick the signals to show and choose the plot (transient, AC ...). Clicking a wire in the schematic adds its net.
3. Click to put cursor 1, Shift+click for cursor 2: the readout shows each signal's values and the difference.
4. Drag to zoom into a range. The wheel zooms x around the mouse, Ctrl+wheel zooms y, and a double click shows
   everything.
5. **Measure...** (Ctrl+M) adds a measurement: max, min, peak-to-peak, average, rms, period, frequency, the value at a
   time, a crossing.

The side panel on the left hides with Ctrl+L. Strips > Add a strip puts more plots one above the other; strips of
the same kind of plot share the x axis. File > Open results adds earlier simulations beside the last one, to compare
them. View > Axes sets the ranges and log scales. Select a signal and the panel shows the Lua that reads it in the
terminal. The [waves plugin's README](plugins/waves/README.md) describes the window.

AC results are in dB on a log frequency axis; **AC values** (left) shows their phase, magnitude, real or imaginary part
instead. Everything also works from the Lua terminal (Ctrl+T) through
`rigeda.waves`:

```lua
waves.add("out")
waves.cursor(1, 1e-3)
waves.measure("out", "rms")
waves.value("in", "freq")
waves.zoom(0, 2e-3)
waves.part("phase")          -- AC: db, phase, mag, real or imag
```

Curves of your own go in the viewer too: fixed values (`waves.add("ref", {data = {x = {...}, y = {...}}})`) or worked
out from the results after every simulation (`waves.add("gain", {plot = "ac", compute = function(get) ... end})`).
`style = "points"` draws a dot on each point and no line, for samples; `"linespoints"` draws both.
The [waves plugin's README](plugins/waves/README.md) has examples.

### Plots on the schematic

* **A plot:** Tools > Waveforms > Plot on the schematic, type the signals (`out, in`), then click two corners for its box.
* **A probe:** right click a wire > Probe. A small plot of that net goes beside it. It keeps its point on the wire, so
  it follows the wire when the wire is dragged and shows the net there after every simulation (even when an
  automatic net name changes).
* Right click a plot > Signals, Analysis (tran, ac ...; empty: the last one), Title, or Open in the waveform viewer.

They redraw from the results after every simulation, sharp at any zoom and in print. Each keeps a picture of its last
results in the schematic file, shown when the schematic is opened again. They are moved, turned, copied, deleted,
resized (drag a handle of the selected plot) and undone like any shape. From Lua: `waves.placePlot{x1 =, y1 =, x2 =, y2 =, signals = {"out"}}`, `waves.probe(x, y)`,
`waves.setPlot(plot, {signals =, kind =, title =})`, `waves.plots()`. A plot is a lua-gl IMAGE object (a rectangle
with a picture) with `data.plot`.

### Back annotation

Simulation results shown on the parts: a MOS's vth, gm and vdsat, the voltage at each pin, the current into it.

* **Slots:** a symbol has annotation slots, empty places where information can show: slots of the part, and two
  slots for every pin (by its end). The basic library's symbols have them. In your own symbols, put them with
  Draw > Annotation slot... (the drawing shows them as `<1>`, `<D.1>`). The part itself knows nothing about what
  goes in them.
* **Annotators** fill the slots. One is on at a time: turning one on clears every slot and it fills them, so their
  information never mixes. The waves plugin's is Tools > Waveforms > Back annotation > Annotate; the connections
  plugin's (Tools > Connections > Annotate connection counts) shows how many pins of other parts each pin's net
  reaches.
* **What the waves annotator shows**, by the kind of device (its letter in the SPICE netlist): M: vth, gm, vdsat;
  Q: ic, gm; D: id; R, C, L, V: the current. A pin's first slot shows its voltage, the second the current into it.
  Values beyond the slots a symbol has are left out. The waves plugin's settings `annotateKinds` and
  `annotatePins` change what goes where.
* **Where in the results:** by default the operating point (else the end of the last analysis). In Tools > Waveforms >
  Back annotation: At the operating point; At... takes an analysis and an x (`tran 1m`, `dc 0.9`); Follow the cursor
  (a check mark) makes cursor 1 of the waveform viewer the point, so dragging it through a transient updates every
  value; Reset empties the slots until the next simulation.
* **What shows:** only what the simulation saved. ngspice saves the node voltages; device values (gm ...) and most
  currents need a `.save` (`.save all @m1[gm]`). With the waves plugin's setting `saveAnnotated` (off by default)
  the simulation saves what the slots would show: the open schematic's and those inside its blocks, for every copy
  of a block. A slot whose value is missing stays empty.
* **Blocks:** a block descended into shows the values of the copy it was reached through (U1 or U2); going up and
  down keeps the point.
* **Nothing is saved** in the schematic: the results are the source. Tools > Waveforms > Open simulation results...
  opens an earlier simulation's raw file (the design should be as it was simulated); turn Annotate on to see its
  values again.

From Lua: `waves.annotate(true)`, `waves.annotateAt{kind = "tran", x = 1e-3}`, `waves.followCursor(true)`,
`waves.resetAnnotation()`, `waves.openResults(file)`; results from ngspice give `results:annotation(path, key, at)`.
An annotator of your own: `rigeda.annotators.register(name, {label =, text = function(inst, slot) ... end})` and
`rigeda.annotators.activate(name)` (slot = `{n =, pin =}`; return the text, or nil for an empty slot).

### Switched capacitor circuits

The switchcap plugin and library ([rigeda/switchcap](https://github.com/rigeda/switchcap)) analyse switched
capacitor circuits from their charges, AC and transient. See its `rigeda/README.md`.

## Control rigeda from Claude Code (MCP)

This is the mcpserver plugin (rigeda ships it and its configuration loads it). It gives an AI client the core API
through MCP tools, and the other plugins' work (simulation, waveforms) through theirs.

1. The mcpserver plugin starts a server on `http://127.0.0.1:8765/mcp` (this computer only) when rigeda starts.
2. Open Tools > MCP server > Start, stop, connect and copy the `claude mcp add ...` command.
3. Run the command in a terminal. Claude Code can now open schematics, place parts, wire, label, simulate (ngspice,
   or switchcap for switched capacitor circuits), read waveforms and take screenshots. Each change is one undo step.
4. The second command (the admin token) also gives `run_lua`: Lua with the whole API, files included. Use it only
   when you want that.

That window also has a Start/Stop button and the list of calls. A simulation asked over MCP runs in the
background; the call is answered when it ends.

## Tests

### Where they are

| File | What it is |
|---|---|
| `test/run.lua` | all the automatic tests: 64 groups, about 1230 checks, headless (no window) |
| `test/checkglobals.lua` | finds globals in the modules that would be nil when they run |
| `test/libs/basic` | the small library the tests use (made by `test/makelib.lua`) |
| `test/projects/analog` | a project to open by hand: a series RLC circuit with a step input, a CMOS inverter (a block with its symbol) and a ring oscillator of five of them |
| `test/out` | where the tests write their projects; deleted at the start of every run |

The switchcap plugin has its own tests in its repository (`switchcap/rigeda/test.lua`).

### Run them

1. Open a terminal in the `test` folder.
2. Run `lua run.lua`. It takes about 10 seconds. Each group prints its name (`== netlister: hierarchy`); a check
   that fails prints `FAIL [group] what was checked (got ..., expected ...)` and the line in `run.lua`. The last
   line is the count: `1488 passed, 0 failed`.
3. Run `lua checkglobals.lua`: it should print `0 problem(s)`. (It uses the `luac` next to `lua`; give another as
   its argument.)
4. Go back to the rigeda folder and run `luacheck src plugins tools test`: it should print `0 warnings / 0 errors`.

What they need:

* the same modules as rigeda (no wx: the tests use lua-gl's headless backend);
* **Lanes**, for the background jobs group;
* **ngspice**, for the real simulation in the ngspice group: set the environment variable `NGSPICE` to
  `ngspice_con` (else that part is skipped with a message).

### What they cover

* **Core:** net names, files, data, the configuration, plugins and their reload, background jobs, the log, API help, events,
  projects, schematics, hierarchy, undo, placement, library updates, labels and ports, buses, net styles,
  copy and paste, instance texts, library code, the paper and printing to scale.
* **Editing with the mouse:** the editor, dragging wires, moving, the selection rectangle, clicks down the group
  tree, panning, pin graphics, the wire routers and blocking rectangles.
* **Libraries:** the basic and sheets libraries, a library opened as a project, symbols made from a schematic's
  ports.
* **Plugins:** the project manager (its functions, the application's libraries, component settings), properties,
  the netlister (templates, ngspice, buses, transistors, hierarchy, bus ports, arrays), ngspice, the waveforms
  plot, the MCP server.

### Add a test

1. Open `test/run.lua` and add a group before the last lines (the count):
   ```lua
   test("my feature", function()
       stdProject()                                         -- the test project, with the shipped basic library as std
       local sch = freshSchematic("myfeature")              -- a new, empty schematic in it
       local r = assert(sch:place("std", "R", nil, 0, 0))
       eq(r.ref, "R?", "a placed part gets the reference R?")   -- got, expected, what is checked
       check(#sch:instances() == 1, "the part is in the schematic") -- true, what is checked
       sch.dirty = false                                    -- not saved: no question at the end
   end)
   ```
2. `check(condition, text)` and `eq(got, expected, text)` count a check; the text says what is checked. An error in
   the group is reported as `ERROR` and the next group runs.
3. Helpers in the file (they are local: use them in groups after the line that defines them):
   `stdProject()` (the test project with the shipped basic library as `std`), `freshSchematic(name)` (a new
   schematic in it), `loadPhase3Plugins()` (the properties, project manager and netlister plugins),
   `builder(sch, lib)` (place, label and ground parts in a few calls). Look at a group near yours.
4. Groups run in order and some use what an earlier group made (the project in `test/out`): add yours after them.
   (The test library `basic` is bare: its parts get no `R?` reference; `std` is the real basic library.)
5. Run `lua run.lua`, then `luacheck` as above.

## Windows package

`tools/windows/package.lua` makes the installer and the portable zip. From rigeda's folder, with the Lua 5.3 that
runs rigeda:
```
lua tools/windows/package.lua
```
It writes to `build/windows/` (git ignores it): the folder `rigeda/` (the package as it is installed),
`rigeda-<version>-win32.zip` and `rigeda-<version>-setup.exe`. It checks that every module rigeda needs loads from
the package alone (a Lua run with only the package's DLLs). The version is rigeda's `_VERSION`.

**What it needs.** Where each is (the defaults are this computer's) can be set with the environment variable named.

| Needed | What for | Variable |
|---|---|---|
| Lua 5.3, 32 bit, with the modules below (`lua53.dll`, its headers in `inc/`) | rigeda runs on it | `RIGEDA_LUA` (default `../__Lua/Lua53`) |
| MinGW 32 bit (`gcc`, `windres`) | builds `rigeda.exe` | `RIGEDA_MINGW` |
| Inno Setup 7 (`ISCC.exe`) | builds the installer | `RIGEDA_ISCC` |
| 7-Zip (`7z.exe`) | the zip | `RIGEDA_7ZIP` |
| ngspice for Windows (`bin/ngspice_con.exe`) | goes in the package (`ngspice/`) | `RIGEDA_NGSPICE` |
| The module repositories beside rigeda: lua-gl, LuaTerminal, logging (LuaLogging), tableUtils, subModSearcher, bit, dkjson | their `src` folders go in the package | `RIGEDA_REPOS` (default `..`) |

From the Lua folder it takes (the lists are at the top of `package.lua`):

* C modules: `wx.dll` (wxLua, the GUI), `lfs.dll` (LuaFileSystem), `lanes_core.dll` and `lanes.lua` (Lanes, background
  Lua jobs), `gnuplot.dll` and `libgnuplot.dll` (luagnuplot: the waveform plots), `socket/core.dll`, `mime/core.dll`
  and `socket.lua`, `socket/*.lua`, `mime.lua`, `ltn12.lua` (LuaSocket: the MCP server);
* the DLLs those load (found with `objdump -p`, recursively): the MinGW runtime (`libgcc_s_dw2-1`, `libstdc++-6`,
  `libwinpthread-1`) and gnuplot's: libgd, fontconfig, freetype, harfbuzz, graphite2, glib, libintl, libiconv, pcre2,
  expat, brotli, bzip2, zlib, libpng, libjpeg, libtiff, libwebp, sharpyuv, Lerc, libdeflate, jbig, liblzma, zstd,
  readline, termcap. A new DLL in a module means a new line in `DLLS`; the check finds a missing one.

**The package** (`build/windows/rigeda`): `rigeda.exe`, the DLLs, `lua/` (the modules: a repository's `src` as
`lua/<repository>/src`, the layout subModSearcher expects), `src/`, `plugins/`, `libs/`, `doc/tutorials/`,
`config.lua` (the shipped one, with `ngspice = "ngspice"`), `ngspice/`, `LICENSE`, `README.md` and
`THIRD-PARTY.txt` (the licenses of what comes with it).

**rigeda.exe** (`tools/rigeda.c`, its icon and version in `rigeda.rc`) runs `src/main.lua` with Lua and the
modules of its own folder only: it sets `package.path` and `package.cpath` to the package, `arg` as `lua.exe` would,
and `RIGEDA_EXE`. It has no console: an error that stops rigeda shows in a message box. The Lua code stays as files,
so help() has its comments, plugins and background jobs load modules as they do from the source, and the installed
rigeda can be changed like the source.

**The installer** (`tools/windows/rigeda.iss`) asks whether to install for all users or only for the user, adds a
Start menu entry (and a desktop one if chosen) and an uninstaller. An update replaces `src/` and `lua/` as a whole.
The user's files are in `<home>/.rigeda` (the configuration, the log) and stay.

## Linux package

`tools/linux/package.sh` makes the AppImage and the tar.gz, with Docker. From rigeda's folder (on Linux, or in Git
Bash on Windows with Docker Desktop):
```
bash tools/linux/package.sh [x86_64|aarch64]
```
It builds the image of `tools/linux/Dockerfile` (Ubuntu 22.04, so the package runs on its glibc and newer) and runs
`tools/linux/build.sh` in it, which writes to `build/linux/<arch>/`: the folder `rigeda/`,
`rigeda-<version>-<arch>.AppImage` and `rigeda-<version>-linux-<arch>.tar.gz`. The default architecture is x86_64;
Docker emulates an architecture that is not the computer's (slower: the first x86_64 build on an ARM computer takes
hours, wxWidgets most of it). What is downloaded and built is kept in the Docker volume `rigeda-linux-cache-<arch>`,
so the next builds take minutes (`docker volume rm rigeda-linux-cache-<arch>` builds it all again). Like the Windows
package, it checks that every module loads from the package alone, and lists what the package needs from the system.

**What it needs:** Docker, the module repositories beside rigeda (lua-gl, LuaTerminal, logging, tableUtils,
subModSearcher, bit, dkjson: `RIGEDA_REPOS`, default `..`) and luagnuplot's source (`RIGEDA_LUAGNUPLOT`, default
`../../C_C++/luagnuplot`). The rest it downloads, the versions of the Windows package:

| What | Version | Built as |
|---|---|---|
| Lua | 5.3.6 | `liblua53.so`: `rigeda` and every C module link to it (as `lua53.dll`) |
| wxWidgets | 3.2.2.1 | static, GTK 3, without webview, media, secret store, richtext, OpenGL |
| wxLua | pkulchenko/wxlua (the build log has the commit) | `wx.so` (stc, html, aui, adv, core, net, base): wxWidgets is in it |
| LuaFileSystem | 1.8.0 | `lfs.so` |
| Lanes | 4.0.0 | `lanes_core.so` and `lanes.lua`; g++ 13 (C++20), its C++ library static |
| LuaSocket | 3.1.0 | `socket/core.so`, `mime/core.so` and its Lua files |
| luagnuplot | the source given (it fetches gnuplot) | `libgnuplot.so` and `gnuplot.so` |
| appimagetool | continuous | makes the AppImage |

**The package** (`build/linux/<arch>/rigeda`, also the AppImage's contents): `rigeda` (`tools/rigeda.c`, the same
program as `rigeda.exe`: it runs `src/main.lua` with the package's modules only), the `.so` files (each finds
`liblua53.so` beside it: their RPATH is `$ORIGIN`), `lua/` (the module repositories as `lua/<repository>/src`;
subModSearcher as `lua/submodsearcher/src/submodsearcher.lua`, the name `require` uses), `src/`, `plugins/`, `libs/`,
`doc/tutorials/`, `config.lua`, `LICENSE`, `README.md` and `THIRD-PARTY.txt`. The AppImage adds `AppRun`, the desktop
entry and the icon. **From the system** it needs GTK 3 and the libraries GTK uses, readline 8 and the C and C++
libraries: what every desktop Linux has.

## Layout

```
config.lua               the application's configuration
src/main.lua             the application
src/rigeda.lua           the core API (require("rigeda"))
src/rigeda/              core modules; wxgui.lua is the main window, jobs.lua the background jobs, log.lua the log
plugins/<name>/init.lua  plugins
libs/basic, libs/sheets  the libraries
src/rigeda/images/       toolbar icons; appicon*.png and .ico, the app icon
tools/                   makebasic.lua, makesheets.lua, symbols.lua (drawings from a short description), appicon.lua,
                         apidoc.lua (the website's API reference pages), pluginreadme.lua (the API section of
                         each plugin's README)
test/                    tests, the test library, test projects (test/projects/analog)
doc/Plan.md              the plan
doc/Tasks.md             the task stack (what is next)
doc/tutorials/           the tutorials' plugins (bom, xyce; the tutorials are on the website)
tools/rigeda.c           the program of the packages (rigeda.exe, rigeda)
tools/windows/           the Windows package: package.lua, rigeda.rc, rigeda.iss
tools/linux/             the Linux package: package.sh, Dockerfile, build.sh, THIRD-PARTY.txt
build/                   what the packages are made in (not in git)
```

## License

MIT (see `LICENSE`). lua-gl, which rigeda is built on, is MIT too.
