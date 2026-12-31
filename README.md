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
  * [Make the schematic](#make-the-schematic)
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
  * [The libraries a library uses, and projects](#the-libraries-a-library-uses-and-projects)
  * [Components](#components)
  * [Parts, ports and nets](#parts-ports-and-nets)
  * [Step by step: a resistor, placed and netlisted](#step-by-step-a-resistor-placed-and-netlisted)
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
* [macOS package](#macos-package)
* [Layout](#layout)
* [License](#license)

## Run rigeda

**On Windows**, install it: run `rigeda-<version>-setup.exe` and choose to install it for all users (Program Files,
needs admin rights) or only for you. Start it from the Start menu. Or unzip `rigeda-<version>-win32.zip` anywhere
and run `rigeda.exe` in it. Both come with ngspice and the switchcap plugin. (How they are made: [Windows package](#windows-package).)

**On Linux** (x86_64 or aarch64), download `rigeda-<version>-<arch>.AppImage`, make it executable
(`chmod +x rigeda-*.AppImage`) and run it. Or unpack `rigeda-<version>-linux-<arch>.tar.gz` anywhere and run `rigeda` in
its folder. They come with the switchcap plugin, and need GTK 3 (any desktop has it). For simulation install ngspice (`sudo apt install ngspice`,
`sudo dnf install ngspice` ...). Without FUSE (some containers and WSL), run the AppImage with
`--appimage-extract-and-run`. (How they are made: [Linux package](#linux-package).)

**On macOS** (13.3 or newer, Apple silicon or Intel), open `rigeda-<version>-macos.dmg` and drag rigeda to
Applications, or unzip `rigeda-<version>-macos.zip`. It comes with the switchcap plugin; for simulation install ngspice
(`brew install ngspice`). The app is signed ad hoc, not by an Apple developer, so macOS refuses to open it the first
time: open it once, then System Settings, Privacy & Security, Open Anyway (or `xattr -dr com.apple.quarantine
/Applications/rigeda.app`). **Not yet tried on a Mac:** it is built and its modules load on GitHub's macOS machines, but
nobody has used it on a Mac yet; please report what does not work. (How it is made: [macOS package](#macos-package).)

**From the source:**

1. Install Lua 5.3 and the modules in [Dependencies](#dependencies) on the package path (the module repositories
   in folders beside this one, each with its `src`).
2. Start it:
   ```
   lua <rigeda folder>/src/main.lua [-c <config file>] [project folder]
   ```
3. A splash screen shows the version and what is loading. It closes when the main window is up (or on a click).

The version is `major.year.month.day.build` (`1.2026.12.16.01`). The log, `rigeda.log`, is written in the folder
rigeda is started from; the installed rigeda (`rigeda.exe`) and the macOS app write it in `<home>/.rigeda`, and so does rigeda when it
cannot write in that folder. `rigeda.log.file` is its name, and the log panel under the drawing shows it (see
[The log](#the-log)).

### The configuration

Two files in the rigeda folder make the configuration:

* **`userconfig.lua`** is the file rigeda loads at the start: Lua code that returns the configuration, run with
  `DIR`, its own folder. The one that comes with rigeda has a single statement, `return dofile(DIR.."/config.lua")`.
  It is yours: change the configuration after loading it, load another file, or build it all in code. An update of
  the installed rigeda does not replace it.
* **`config.lua`** is the file rigeda writes: the plugin list (Plugin manager), the colors and net styles
  (Preferences), the application's libraries (Project manager), the log level and, with `askLibraryTrust` set, the
  libraries you trust. rigeda writes it as data, so comments and code in it are not kept: those go in
  `userconfig.lua`. A new rigeda comes with a new `config.lua` (its plugins and libraries).

The configuration lists the plugins to load (in order, with their settings), the colors, the grid, the text style and
the print scale; set `splash = false` to leave out the splash screen. Paths in it are relative to its own folder, else
to the rigeda folder.

In a clone of the repository, `git update-index --skip-worktree userconfig.lua` keeps your own `userconfig.lua` out
of commits; the Windows package takes the committed one (the Linux one is made from `git archive`).

With `-c <file>` rigeda loads that file instead of `userconfig.lua`, and writes `config.lua` beside it. When the rigeda
folder cannot be written (the AppImage, rigeda installed for all users in Program Files) and in the macOS app, both files are in
`<home>/.rigeda/config`: rigeda copies the shipped ones there the first time.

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
* **macOS:** GitHub Actions (`.github/workflows/mac.yml`), or a Mac with Xcode's command line tools and Homebrew's
  `gnu-sed` and `cmake`. The details: [macOS package](#macos-package).

## Make a project

The core has no window for projects: it opens a library (the project) from the command line or from the Lua
terminal, and the project manager (the projectmanager plugin, bundled and loaded) gives it a window. Each section
below starts with what the core alone does, then the way the bundled plugins do it.

**With the core alone** (the Lua terminal: Tools > Lua terminal, Ctrl+T):

```lua
prj = rigeda.newLibrary("C:/work/amp", "amp")     -- a new project (a library) in that folder
prj = rigeda.openLibrary("C:/work/amp")           -- or open one
prj:addLibrary{name = "basic", path = "C:/rigeda/libs/basic", pathMode = "relative", componentMode = "linked"}
prj:save()                                        -- writes its list of libraries
```

Starting rigeda with the folder (`lua main.lua C:/work/amp`, or `rigeda.exe C:/work/amp`) opens it too. Every
library a project uses is in its own list: the core knows no other.

**With the project manager:**

1. Open the project manager: Tools > Project manager > Open the project manager (Ctrl+M). It also opens at start.
2. Click **New project**, choose a folder and give the project a name.
3. To use another library: click **Add a library**, choose its folder, give it a name and choose "this project".
   Then choose whether its path is kept relative or absolute, and whether its components are linked (read from the
   library) or embedded (copied into the project).

The project manager also keeps the **application's libraries** (basic and sheets, and the ones you add to them):
they are listed under Libraries in its tree, with or without a project. Placing a part from one adds the library to
the project: you are asked whether its path is kept relative or absolute and its parts linked or embedded.

**Add a library for every project:**

1. Click **Add a library**, choose its folder and give it a name.
2. With a project open, choose "the application's libraries". (Without a project it goes there anyway.)
3. To take it out again: right click it > Remove from the application's libraries. Its folder stays.

## Draw a schematic

### Make the schematic

A schematic is a component of the project with a `schematic.sch` file: the same whether it is the whole circuit
or a block placed in another schematic ([Make a block](#make-a-block-a-component-with-a-schematic-and-a-symbol)).

**With the core alone:**

```lua
prj = rigeda.library()                -- the open project
prj:newSchematic("top")               -- the folder top/ with component.lua and schematic.sch
rigeda.openSchematic("top")           -- it opens in the main window
```

**With the project manager:**

1. Click **New schematic** (or right click the project > New schematic...) and give it a name.
2. It opens in the main window. Draw the inside: place parts, draw wires and name the nets, as below.

To open it again later: double click it under the project in the tree (or `rigeda.openSchematic("top")`).

### Place a part

**With the core alone:** the library must be in the project's list (see [Make a project](#make-a-project)).

```lua
editor = require("rigeda.editor")
editor.place("basic", "R")                    -- it follows the mouse: R rotates, H and V flip, a click puts it down
rigeda.schematic():place("basic", "R", nil, 100, 100)   -- or put it at x, y
```

**With the project manager:**

1. Find the part: under Libraries (opened in the tree), or Search.
2. Double click it (or select it and click **Place**). It follows the mouse. A library not yet in the project is
   added to it first.
3. Press R to rotate it, H or V to flip it.
4. Click to put it down.

A placed part gets a reference like `R?` (its component's prefix and `?`). Give it its number with
`inst:setRef("R1")` or in the Properties page, or number them all with the project manager's Tools > Project
manager > Number the references.

### Draw a wire

1. Press W (or click the wire tool on the left bar).
2. Click to start, on a pin or anywhere.
3. Click to bend.
4. Click on a pin or a wire to end it (or right click).
5. Press Esc to leave the wire tool.

The button under the wire tool picks the router: manual, manual orthogonal, guided orthogonal or auto. The guided and
auto routers keep wires off the parts' bodies. From the Lua terminal: `rigeda.schematic():wire{x1, y1, x2, y2, ...}`.

### Name a net

1. Press L (Draw > Net label).
2. Type the name.
3. Click on the wire.

Wires with the same name are connected, wherever they are. A net without a label gets a name like `_autoN2`; that
number can change, a label keeps a name.

A label names the net at its point, where you clicked. To make it easier to read near other parts and wires, move
the label's text alone (drag it, or select it and use Move): its point stays on the wire and a dotted line joins
them. Moved together with its wire, the point goes with the wire.

To see the nets' names with the core alone: `for _, n in ipairs(rigeda.schematic():nets()) do print(n:name()) end`.
With the properties plugin, click a wire: the Properties page shows its net, and its name can be changed there.

### Make a bus

1. Put a label with a bus name on a wire: `D[7:0]` (the signals D7 ... D0) or `{CLK, RST, D[3:0]}`.
2. To take one signal out, draw a wire from the bus and label it with the signal's name, such as `D3`.

A wire from the bus without a label carries the whole bus. `D[3]` and `D3` are the same signal. Buses are drawn wider
and blue (Edit > Preferences > Net styles).

### Make an array of parts

1. Give a part a reference that is a range, such as `R[1:10]`.
2. It is ten parts in the netlist, R1 ... R10.

A pin's wire gives every copy the same signal, or each copy its own signal when the wire is a bus that many times
wider. The project manager's numbering leaves ranges alone.

### Change a part's properties

**With the core alone:**

```lua
r = rigeda.schematic():instance("R1") -- by its reference (or its id)
r:setProperty("VALUE", "10k")
r:addText("$(VALUE)")                 -- show it on the schematic ($(NAME) is the value)
```

**With the properties plugin** (the Properties page of the side panel):

1. Click the part.
2. Edit a value.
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

A part is a folder with a `component.lua` (what it is: [Components](#components)) and a drawing, its symbol.

**With the core alone:**

1. Make it and open its symbol:
   ```lua
   lib = rigeda.library()                              -- the project, or a library opened as the project
   c = lib:newComponent("DIODE", {description = "Diode", prefix = "D"})   -- DIODE/component.lua and symbol.dia
   rigeda.openSchematic(c:representation("symbol"))    -- the empty symbol opens in the main window
   ```
2. Draw it and put its pins, texts and slots (steps 3 to 7 below), and save (Ctrl+S).
3. Its pins and properties: edit `component.lua` in a text editor (the fields: [Components](#components)), then
   `lib:refresh()`.

**With the project manager:**

1. Click **New component** (or right click a library > New component).
2. Give it a name and a description. Its empty symbol opens in the main window.
3. Draw the symbol with the shapes of the left bar.
4. Put the pins: press P, type the first pin's name (`1`, or `A1`: a number at the end counts up), then click where
   each pin goes. Press R to turn the pin line before clicking; Edit > Pin > Change the graphic changes the pin's look. Esc ends.
5. To rename a pin later: select it, then Edit > Pin > Rename.
6. Put texts that show the reference and properties: press T and type `$(ref)` or `$(VALUE)`. Put annotation slots
   where annotators may show information (simulation results ...): Draw > Annotation slot, then click on a pin for
   the pin's slots (usually two per pin) or elsewhere for the part's.
7. Save (Ctrl+S).
8. Right click the component > **Component settings...** (it writes the component's `component.lua`):
   1. Type its description and its reference prefix (`R` gives `R?`, then `R1` ...).
   2. Add its properties: type a name (`VALUE`), a default value and a description, tick "Shown on the schematic"
      if it should show, then click **Add**. Click a property to change it (then **Update**), or Remove, Up, Down.
   3. Pins: by default they are the symbol's pins, numbered in the order you put them. To give them other numbers
      or types, untick that box, click a pin, type its number and type, then **Update pin**.
   4. Click **OK**.

Steps 3 to 7 are the core's drawing tools, the same either way. Parts placed before take the changes with right
click > Update from library (a core item of the part's menu). For the netlist, add a `netlist.ngspice.lua` (see the
netlister plugin).

## Make a block (a component with a schematic and a symbol)

A block is a component whose folder has a schematic: placed in another schematic, it is a part with an inside. The
core makes no other difference: placing it, its properties and its reference are as for any part. What its folder
holds decides the rest (the table in [Components](#components)).

**With the core alone:**

1. Make the schematic and draw the inside as in [Make the schematic](#make-the-schematic): `prj:newSchematic("inverter")`,
   `rigeda.openSchematic("inverter")`.
2. Put a port where each signal leaves the block: press P, type the port's name (it is the pin's name outside), then
   click on the wire's end. Save.
3. A symbol (optional: without one the schematic itself is placed, its ports as its pins):
   ```lua
   c = prj:component("inverter")
   c:addRepresentation{name = "symbol", file = "symbol.dia"}
   c:setFields{default = "symbol", prefix = "U"}        -- the symbol is what is placed, as U?
   rigeda.openSchematic(c:representation("symbol"))
   ```
   Draw it with a pin for each port, named as the port, and save.
4. Place it like any part: `require("rigeda.editor").place(prj.name, "inverter")`.
5. To go into it: right click it > **Descend** (or `rigeda.descend(rigeda.schematic():instance("U1"))`). `rigeda.ascend()` comes back up, with the
   block selected. If the schematic has unsaved changes, you are asked first: save them, drop them, or stay.

**With the project manager:**

1. Click **New schematic** and draw the inside.
2. Put a port where each signal leaves the block: press P, type the port's name (it is the pin's name outside), then
   click on the wire's end.
3. Save.
4. Right click the schematic > **Make a symbol for the schematic**. You get a box with a pin for each port, placed by
   default, and the reference prefix U. Change it as you like and save.
5. Place the block like any part. To go into it: select it and click the down arrow on the right bar (Alt+Down), or
   right click it > Descend. The title shows where you are, as `inverter / schematic (in ringosc > U3)`. The up
   arrow (Alt+Up) goes back to the schematic above, with the block selected. Both arrows are also on the project
   manager's bar and in Tools > Project manager.
6. The project manager's Hierarchy tab shows the whole design: each schematic of the project with its parts, and a
   block's parts below it. The schematic open now is selected and bold there (ringosc > U3). Double click a block to
   open its inside as that copy (back annotation shows that copy's values), or a part to open the schematic it is in
   with the part selected.

A port `D[7:0]` is one pin on the symbol and the signals D7 ... D0 inside.

## Keep files with a component

A component's folder can hold any files (a datasheet, a model, a spreadsheet). **With the core alone**, copy them
into the folder with the system's file manager (`c.folder` is where it is). To place a representation other than
the default: `require("rigeda.editor").place(lib, comp, "schematic")`.

**With the project manager:**

1. Open the component in the tree: every file of its folder is listed, the placed one marked "(placed)".
2. To add files: right click the component > **Add a file...** and choose them. They are copied into its folder.
3. Double click a drawing or schematic to open it in rigeda; double click any other file to open it in the system's
   program. Right click a file > **Open in the system's program** works for every file.
4. To place a file other than the default (a second symbol, or the schematic itself): right click it > **Place this
   one**.
5. Right click the component > **Open the component's folder** shows it in the system's file manager.

## Edit a library

A library is edited by opening it as the project. **With the core alone:** `rigeda.openLibrary("C:/rigeda/libs/basic")`,
then open a component's drawing (`rigeda.openSchematic(lib:component("R"):representation("symbol"))`), change it and save.

**With the project manager:**

1. Right click the library > **Edit the library as a project**.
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
   It is saved in `config.lua`.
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

### What a click selects

A click selects what is under the mouse, by the kind of shape:

| Shape | Selected by a click |
|---|---|
| a line, an arc, a wire | near it (within half a grid step) |
| a rectangle or an ellipse (not filled) | near its outline: its inside is not the shape |
| a filled rectangle, ellipse or sector, a picture, a plot | anywhere inside |
| a text | inside its text |
| a blocking rectangle | anywhere inside, shown or not (View > Show > Blocking rectangles) |

Four lines drawn as a box are four lines: a click inside them selects none. A part is selected when the click is on
one of its shapes: the libraries put a blocking rectangle over every part's body, so a click anywhere on the body
selects the part. A sheet (sheets library) has blocking rectangles along its frame and over its title block only:
a click in the zone strip or the title block selects the sheet, and inside the drawing area the wire or part there.

When several things are under the mouse, the closest comes first. Clicking again on the selection goes down the
part's group (its graphics or a text, then the shape), then to the next thing under the mouse, and after the last
back to the first.

| Mouse / key | |
|---|---|
| click, Ctrl+click | select (a part is selected whole), add to or remove from the selection |
| click again on the selection | select the next part down: a part's graphics or a property text, then a shape; after the deepest, the next thing under the mouse (another part, a wire ...); after the last, the first again |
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
| Ctrl+mouse wheel | zoom in, out around the mouse |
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
libraries   folders of components, each describing itself (component.lua);
            a library's code (library.lua) adds what its components share
```

**What the core does:**

* reads and writes projects, libraries, components and schematics (folders and files: see
  [Libraries and components](#libraries-and-components));
* places parts, draws wires, works out the nets and their names, buses and arrays; undo, copy and paste, printing;
* reads what each component says about itself (its `component.lua`), runs each library's code once and tells the
  library what happens to its parts;
* loads the plugins the configuration lists, and gives them its API, its events and places in the window (menus,
  bar buttons, side panels);
* runs long work in the background (`rigeda.jobs`) and keeps the log.

**What it leaves to libraries and plugins:**

| Feature | Who gives it |
|---|---|
| What a component is: its description, reference prefix, pins, properties | the component itself: its `component.lua`, read by the core |
| The Project manager window: projects, libraries, components, placing, numbering the references, the hierarchy | the projectmanager plugin |
| The Properties page | the properties plugin |
| Netlists | the netlister plugin, from the libraries' netlist guidance |
| Simulation | the ngspice plugin (switched capacitor circuits: the switchcap plugin) |
| The waveform viewer, plots on the schematic, simulation values on the parts | the waves plugin |
| Control from an AI (Claude Code) | the mcpserver plugin |

rigeda ships these plugins and its configuration loads them, but the core needs none of them. Without the project
manager, a library is opened with `rigeda.openLibrary` in the Lua terminal (or given on the command line); without the
netlister there are no netlists.

**How the pieces meet:**

* Plugins use only the core API ([Use the API](#use-the-api-lua-terminal-or-plugins), and every function in the
  [API reference](https://rigeda.org/docs/API_reference.html)), the same one the Lua terminal and the tests use.
* They hear about changes through events (`libraryOpened`, `placed`, `simulationDone` ...): the
  [list of events](https://rigeda.org/docs/API_events.html), and how a plugin listens to one in
  [Your first plugin](https://rigeda.org/docs/Your_first_plugin.html#4-init-listen-to-events).
* A plugin can add functions to the core's classes (`rigeda.Instance.value = function(inst) ... end`); the next
  plugin uses them as if they were the core's. How, in
  [Your first plugin](https://rigeda.org/docs/Your_first_plugin.html#8-add-a-function-to-rigedas-classes).
* A component describes itself: a plugin asks the core (`comp:description()`, `inst:pins()`), which answers from
  the component's `component.lua`.

The documentation follows that split. [Run rigeda](#run-rigeda) to [Keys and mouse](#keys-and-mouse) are for
using rigeda: where a step is a plugin's, they first show how the core alone does it (the Lua terminal), then the
way the bundled plugin (the project manager, the Properties page) does it. This section, [Libraries and
components](#libraries-and-components), the [tutorials](https://rigeda.org/docs/Tutorials.html), [Plugins](#plugins) and [Use the
API](#use-the-api-lua-terminal-or-plugins) are for building on it: how the core works, libraries, plugins and the API.
[Simulate](#simulate) and [Control rigeda from Claude Code](#control-rigeda-from-claude-code-mcp) are features of
plugins.

## Libraries and components

The core works with four things, each inside the one before: **libraries**, **components** (folders in a library),
their **representations** (the drawings and schematics in a component's folder), and the **parts** placed from them.
There are no projects in the core: a project is the library you work on. This section goes through them in that
order.

### Libraries

A **library** is a folder of components, with two optional files: its data and its code.

```
mylib/
  library.data.lua     the library's data: a plain table, no code; rigeda reads and writes it
  library.lua          the library's code: runs once, when the library is first used
  R/                   a component: a folder that describes itself (see Components)
  C/
```

`library.data.lua` is a table and nothing else: no `return`, no code. rigeda checks that before reading it (only
braces, keys, strings, numbers, `true`, `false` and `nil` are allowed), so it can rewrite the file safely: adding a
library to the list, net styles.

```lua
-- libs/basic/library.data.lua
{
	name = "basic",
	description = "Basic circuit elements: R, C, L, diode, sources, controlled sources, ground",
	version = "0.3",
	pinTypes = {"passive", "input", "output", "bidirectional", "power", "unspecified"},
	libraries = {},      -- the libraries it uses (see The libraries a library uses, and projects)
}
```

How the core uses a library:

* **It finds the library's components** by name: the component `R` is the folder `R` (with a `component.lua`).
* **It runs `library.lua` once**, with the library and rigeda as its arguments (`...`). The file returns the
  library's event handlers. What it defines is the environment its components' files run in, so a `component.lua` can
  use the library's functions to work out its fields.
* **It gives the library the events of its parts** (`placed`, `contextMenu`, `netsComputed` ...).

```lua
-- libs/basic/library.lua (shortened)
local lib = ...                    -- library.lua gets the library (and rigeda)
return {
	events = {
		netsComputed = function(_, nets) ... end,   -- the net of a GND pin is the net 0
	},
}
```

A library that wants its components to share code defines it in `library.lua`, and the components use it:

```lua
-- mylib/library.lua (mylib's name, description ... are in its library.data.lua)
function twoPins(a, b)           -- in the environment of mylib's components
	return {{number = "1", name = a, port = "1"}, {number = "2", name = b, port = "2"}}
end
-- no events: nothing to return

-- mylib/R/component.lua
return {description = "Resistor", prefix = "R", pins = twoPins("A", "B"), ...}
```

A library does not need code: its components describe themselves. Library code runs without asking: you take a
library from a source you trust. (With the configuration's `askLibraryTrust = true`, rigeda asks before running the
code of a library outside its own folder; a library you do not trust works without its code.)

### The libraries a library uses, and projects

A library's schematics place parts from the library itself and from other libraries. Which other libraries, and where
they are, is the library's **list of the libraries it uses**, in its `library.data.lua` (it is not a list of its
components: those are its folders):

```lua
-- amp/library.data.lua   (a library you work on: your project "amp")
{
	name = "amp",
	libraries = {      -- the libraries amp uses: by the name its schematics call them, where each one is
		{name = "basic", path = "C:/rigeda/libs/basic", pathMode = "absolute", componentMode = "linked"},
	},
}
```

Each library of the list has how it is kept:

* its path **relative** or **absolute**;
* its parts **linked** (read from the library's folder) or **embedded** (copied into the schematic's `embedded`
  folder with the library's own files, so an embedded part needs nothing of the library it came from). The copy is
  made when the first part of the component is placed; the other parts of it use the same copy (Update from library
  copies it again). Saving the schematic removes the copies no part uses, so a component placed again after its
  parts were deleted comes from its library as it is now.

**How a part finds its library.** A part placed in a schematic records two names, not a folder: `lib = "basic"`,
`comp = "R"`. To draw it or netlist it, rigeda turns the name `basic` into a folder by looking it up in a list: the
list of the library the schematic belongs to (a schematic is a component, and a component is in a library).

* The schematic `top` of amp is a component of amp. A part in it says `lib = "basic"`: rigeda looks `basic` up in
  amp's list and finds `C:/rigeda/libs/basic`. A part placed from amp itself (a block of amp) needs no look up.
* You make a library `blocks` with an amplifier whose schematic uses resistors from basic: blocks lists basic too.
  amp lists blocks and places the amplifier in `top`. Go down into the amplifier: its schematic belongs to blocks,
  so its resistors (`lib = "basic"`) are looked up in **blocks'** list. blocks carries its own list, so its
  amplifier works in any library that uses it, whatever that library calls its own libraries.

Adding a library to the list says both (`lib:addLibrary{name =, path =, pathMode =, componentMode =}`, then
`lib:save()`): the core chooses neither. Placing a part may say linked or embedded for that part
(`sch:place(lib, comp, rep, x, y, {embedded = true})`); else the choice in the list applies.

**Projects are libraries.** The library you work on is opened with `rigeda.openLibrary(folder)` (`rigeda.newLibrary
(folder, name)` makes one); `rigeda.library()` is it. The project manager calls it the project: its schematics and
blocks are its components, and the libraries it uses are its libraries. Any library opens the same way, to edit
it. (A `project.lua` of an earlier rigeda is read as the library's data and replaced by `library.data.lua`.)

The application's libraries (the configuration's: basic, sheets and ngspice, and the ones you add) are offered in
every project; placing a part from one adds it to the list, and the project manager asks how it is kept.

### Components

A **component** is a folder in a library; its name is the component's name. Its `component.lua` describes it
completely: the core reads it (as Lua, in its library's environment) and answers everything about it from it.

| Field of component.lua | What it is | Who uses it |
|---|---|---|
| `default` | the representation placed (`"symbol"`) | the core, when placing |
| `representations` | names for its files (optional) | the core |
| `description` | a text | the project manager and the Properties page show it |
| `prefix` | the reference letter: `"R"` | the core places the part as `R?`; the project manager's numbering numbers the parts that have one (R? to R3); the netlister reports those without a number. Without it, a part has no reference (a sheet) |
| `pins` | `{{number =, name =, type =, port =}, ...}`: each pin's number, name and type, and the port that draws it. Without it, one pin per port of the placed drawing, numbered in order | the netlister (`%(1)` in a netlist line is pin 1's net), the Properties page and the project manager's Component settings |
| `properties` | `{{name =, default =, visible =, format =, description =}, ...}` | the core gives a placed part the defaults; the Properties page lists them |

Everyone asks the component through the core (`comp:pins()`, `inst:prefix()`, `comp:propertyDefs()` ...), whatever
its library.

```lua
-- libs/basic/R/component.lua (shortened)
return {
	default = "symbol",
	description = "Resistor",
	prefix = "R",
	pins = {{number = "1", name = "1", type = "passive", port = "1"},
		{number = "2", name = "2", type = "passive", port = "2"}},
	properties = {{name = "VALUE", default = "1k", visible = true, description = "Resistance"}},
}
```

A **port** and a **pin** are not the same: a port is a connection point drawn in one drawing (a name and a place,
where wires end); a pin belongs to the component (a number, a name and a type) and names the port that draws it. A
component with several drawings has one list of pins. The netlist refers to pins by number, so the order SPICE wants
(D G S B for a MOSFET) does not depend on how a drawing names its ports. In the basic library each pin has its port's
name.

The other files of the folder:

* **drawings** (`.dia`), such as its symbol: shapes, texts and ports;
* **schematics** (`.sch`): parts placed from components, wires and net names;
* files read by whoever needs them, run in the library's environment (`comp:run(file)`): `netlist.<mode>.lua` by the
  netlister, `menu.lua` (in the component's folder, or the library's) by the core for the right click menu;
* any other files: a datasheet PDF, a SPICE model, a spreadsheet ...

The drawings and schematics are its **representations**: any of them can be placed or opened, and `default` is the one
placed. A placed file's ports are what connects: a symbol's pins, or a schematic's own ports. A port `D[7:0]` is one
pin outside and the signals D7 ... D0 inside.

What the folder holds decides what a placed component is:

| The folder has | It is | Example |
|---|---|---|
| a symbol (and netlist guidance) | a **part**: its netlist line comes from its netlist guidance | a resistor, a transistor |
| a schematic (placed as itself, or through a symbol) | a **block** (hierarchy): right click it > Descend opens the schematic; the netlist makes it a `.subckt` | an amplifier stage used twice |
| a schematic you open, not place | a **top level schematic** | the whole circuit |

A schematic is always a representation of a component, so each schematic of a project has its own component folder
in the project.

### Parts, ports and nets

Placing a representation makes a **part** (an instance): its reference, its property values, its position and
rotation, and a port for each port of the drawing. Its pins come from its component (`inst:pins()`: number, name,
type and the port). Wires join ports; the core works out the **nets** (the ports that wires and junctions join) and
their names, from net labels or else automatic ones. What a pin or a net means electrically (whether a connection makes
sense) is for plugins: the core does not check it.

### Step by step: a resistor, placed and netlisted

Without the project manager, from the Lua terminal or a plugin. The basic library is the folder `libs/basic` in
rigeda's folder; its resistor is the folder `libs/basic/R`.

```lua
amp = rigeda.openLibrary("C:/work/amp")       -- the library worked on (the project)
amp:addLibrary{name = "basic", path = "C:/rigeda/libs/basic", pathMode = "absolute", componentMode = "linked"}
amp:save()
sch = rigeda.openSchematic("top")
r = sch:place("basic", "R", nil, 100, 100)   -- library, component, representation (nil: the default), x, y
r:setRef("R1")
```

1. **The library.** Parts name their library by name, `"basic"`, never by folder. `addLibrary` adds the name and its
   folder to amp's list (its `library.data.lua`); `sch:place("basic", ...)` looks the name up in the list of the
   library the schematic is in, amp. A part can only come from a library that list names.
2. **The component.** A component is a folder of its library with a `component.lua`: `"R"` is `libs/basic/R`. The
   core runs the basic library's `library.lua` (the first time the library is used), then reads `R/component.lua` in
   its environment.
3. **What is placed.** `R/component.lua` says `default = "symbol"`: the core draws `symbol.dia` with its ports `1`
   and `2`.
4. **The part.** The schematic file records `lib = "basic"`, `comp = "R"`, its reference and properties, not the
   folder: opened on another computer, the part is found again through amp's list of the libraries it uses.
5. **Placed.** From `R/component.lua` the core gives the part the default VALUE `1k` (`properties`) and the reference
   `R?` (`prefix`), then sends the `placed` event (to the basic library too, which has nothing to do for it).
6. **The netlist.** The netlister runs the component's `netlist.ngspice.lua` (`comp:run("netlist.ngspice.lua")`):
   `$(ref) %(1) %(2) $(VALUE)`. For `%(1)` it asks the part for its pins (`inst:pins()`): `R/component.lua` says pin 1
   is drawn by port `1`. That port's wire is the net `in`. The line: `R1 in out 1k`.

So everything the core and the plugins learn about R comes from the files of `libs/basic/R`, above all its
`component.lua`; the library's code only adds what is shared (here, the ground net of GND).

### The libraries rigeda ships

* **libs/basic**: R, C, L, D, V, I, E, F, G, H, GND (its net is the ground net `0`), NPN, PNP, NMOS, PMOS (4 pins),
  NMOS3, PMOS3 (bulk on the source) and SPICE (a directive line such as `.tran 1u 1m` or `.include models.lib`), all
  with ngspice netlist lines. D, NPN, PNP, NMOS and PMOS come with a default model; for real models set MODEL and add
  an `.include` with a SPICE part. Made by `tools/makebasic.lua`.
* **libs/sheets**: drawing sheets with zones and a title block, SheetA (ANSI A, 11 x 8.5 in) and SheetB (ANSI B,
  17 x 11 in). Its code fills in the names and dates, puts the ruler origin on the paper's corner and sets the paper
  for printing. Made by `tools/makesheets.lua`.
* **plugins/ngspice/library**: the library **ngspice**, with the ngspice plugin: ngspice parts the basic library does
  not have, such as SWCLK (a switch closed by its own clock), and a part for each SPICE analysis and directive (TRAN,
  AC, DC, OP, NOISE, IC, PARAM, INCLUDE ...) that writes its line from its properties. See the
  [ngspice plugin](plugins/ngspice/README.md).

Every part has a blocking rectangle over its body (View > Show > Blocking rectangles): the guided and auto routers keep
wires off it, and a click anywhere on it selects the part. The sheets have them along the frame and on the title
block, none over the drawing area. In a part of your own, draw one over its body (the blocking rectangle tool) so that
a click on the body selects it.

Making parts and blocks and editing a library with the project manager's window is in
[Make a part](#make-a-part-a-component-with-a-symbol), [Make a block](#make-a-block-a-component-with-a-schematic-and-a-symbol),
[Keep files with a component](#keep-files-with-a-component) and [Edit a library](#edit-a-library). Everything they do is also in the
API: the `Library` and `Component` classes.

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
a page for each, listed by what they are for ([Bundled plugins](https://rigeda.org/docs/Documentation.html#bundled-plugins):
the project manager, the editor plugins, simulation, the MCP server), with the plugins we recommend beside rigeda's. To
suggest a plugin, add it to the website's
[plugin catalog](https://github.com/rigeda/webforRigeda/blob/master/plugins/catalog.lua) with a pull request; it should
have a README (what it does, how to use it, its settings and functions), a license and tests.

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

Plugins in their own repositories:

| Plugin | What it does |
|---|---|
| [switchcap](https://github.com/rigeda/switchcap) | Switched capacitor circuits analysed from their charges, AC and transient, with its own library. The Windows and Linux packages come with it, loaded, and its library offered to every project; from the source, add `switchcap/rigeda/plugin` in the Plugin manager and the library `switchcap/rigeda/library`. |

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
prj = rigeda.openLibrary("C:/work/amp")        -- the library worked on (the project)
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
rigeda.canvas:setStyle(r:shapes()[1], {color = {255, 0, 0}})   -- show its body red: display only, not saved
rigeda.canvas:refresh()                        -- (setStyle(obj, nil) takes it off; a color you set stays first)
sch:save()
rigeda.Instance.hello = function(inst) return "I am "..inst.ref end   -- plugins extend the classes directly
```

## Simulate

Simulation is not part of the core: plugins do it. rigeda ships them and its configuration loads them:

* **netlister**: the netlist, from the libraries' netlist guidance (`netlist.ngspice.lua` in a component's folder);
* **ngspice**: runs ngspice in the background (F9);
* **waves**: the waveform viewer, plots on the schematic and back annotation (results shown on the parts).

Switched capacitor circuits have their own plugin and library, switchcap. Each plugin's README has its menus, settings
and functions: [netlister](plugins/netlister/README.md), [ngspice](plugins/ngspice/README.md),
[waves](plugins/waves/README.md), [switchcap](https://github.com/rigeda/switchcap/blob/master/rigeda/README.md).

**How the netlister finds a part's netlist** (its setting `traversal`, per netlist mode, default `(placed)`,
`schematic.sch`, `*.sch`): it goes through those files of the component's folder in order. The first one the
component's netlist guidance covers gives the part's line; else the first schematic makes it a block. If nothing
resolves, it reports it.

### ngspice

1. The installed rigeda comes with ngspice. From the source: install ngspice; if `ngspice_con` is not on the PATH,
   Tools > Plugin manager > ngspice > Settings, and set `ngspice` to the program (or its folder). A relative path is
   relative to the configuration's folder, else to rigeda's folder.
2. Place an analysis from the ngspice library, **TRAN**, **AC**, **DC**, **OP** ..., and fill in its properties
   (TSTEP, TSTOP ...). Parts such as **IC**, **NODESET** and **NOISE** go on a net with their pin; **PARAM**,
   **INCLUDE**, **LIB**, **OPTIONS** and **TEMP** set up the deck. For any other line, a **SPICE** part (basic
   library) takes it as it is, such as `.tran 10u 3m`.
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

* **Slots:** annotation slots are empty places where information can show. A slot can be put in any drawing or
  schematic (Draw > Annotation slot, then click where it goes) and is attached to what it is put on: a pin, the net of
  a wire, a part, or else the drawing itself. Right click a slot to attach it again to what it is on, or to the
  drawing. A symbol's slots become the placed part's: slots of the part, and of its pins (the basic library's
  symbols have them, two for every pin). The document shows its own slots as markers (`<1>`, `<D.1>`, `<R1.D.1>`,
  `<R1:1>`, `<net.1>`) while no annotator fills them. A net slot, like a net label, keeps its point when its text is
  moved away. Which slots an annotator fills, and with what, is the annotator's: the slots only say where.
* **Annotators** fill the slots. One is on at a time: turning one on clears every slot and it fills them, so their
  information never mixes. The waves plugin's is Tools > Waveforms > Back annotation > Annotate; the connections
  plugin's (Tools > Connections > Annotate connection counts) shows how many pins of other parts each pin's net
  reaches.
* **What the waves annotator shows**, by the kind of device (its letter in the SPICE netlist): M: vth, gm, vdsat;
  Q: ic, gm; D: id; R, C, L, V: the current. A pin's first slot shows its voltage, the second the current into it.
  A net's first slot (or a port's of the schematic) shows its voltage; a slot of the schematic itself shows the
  annotation point (`op`, `tran 1m`). Values beyond the slots there are left out. The waves plugin's settings
  `annotateKinds` and `annotatePins` change what goes where.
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
An annotator of your own: `rigeda.annotators.register(name, {label =, text = function(target, slot) ... end})` and
`rigeda.annotators.activate(name)`. target says what the slot is attached to: `{kind = "instance" | "pin" | "net" |
"port" | "schematic", inst =, pin =, net =, name =, path =, sch =}` (`Schematic:slotTarget`); slot = `{n =, attach =,
pin =}`. Return the text, or nil for an empty slot.

### Switched capacitor circuits

The switchcap plugin and library ([rigeda/switchcap](https://github.com/rigeda/switchcap)) analyse switched
capacitor circuits from their charges, AC and transient. See its `rigeda/README.md`. The packages come with it: the
plugin is loaded and the project manager offers its library.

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
  copy and paste, instance texts, components describing themselves, library code and its environment, embedded
  parts, the paper and printing to scale.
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
the package alone (a Lua run with only the package's DLLs), and that every plugin and library the shipped
`config.lua` names is in it. The version is rigeda's `_VERSION`.

**What it needs.** Where each is (the defaults are this computer's) can be set with the environment variable named.

| Needed | What for | Variable |
|---|---|---|
| Lua 5.3, 32 bit, with the modules below (`lua53.dll`, its headers in `inc/`) | rigeda runs on it | `RIGEDA_LUA` (default `../__Lua/Lua53`) |
| MinGW 32 bit (`gcc`, `windres`) | builds `rigeda.exe` | `RIGEDA_MINGW` |
| Inno Setup 7 (`ISCC.exe`) | builds the installer | `RIGEDA_ISCC` |
| 7-Zip (`7z.exe`) | the zip | `RIGEDA_7ZIP` |
| ngspice for Windows (`bin/ngspice_con.exe`) | goes in the package (`ngspice/`) | `RIGEDA_NGSPICE` |
| The module repositories beside rigeda: lua-gl, LuaTerminal, logging (LuaLogging), tableUtils, subModSearcher, bit, dkjson | their `src` folders go in the package | `RIGEDA_REPOS` (default `..`) |
| The switchcap repository beside rigeda | its `src`, `rigeda/plugin`, `rigeda/library`, READMEs and LICENSE go in `switchcap/` | `RIGEDA_REPOS` |

From the Lua folder it takes (the lists are at the top of `package.lua`):

* C modules: `wx.dll` (wxLua, the GUI), `lfs.dll` (LuaFileSystem), `lanes_core.dll` and `lanes.lua` (Lanes, background
  Lua jobs), `gnuplot.dll` and `libgnuplot.dll` (luagnuplot: the waveform plots), `socket/core.dll`, `mime/core.dll`
  and `socket.lua`, `socket/*.lua`, `mime.lua`, `ltn12.lua` (LuaSocket: the MCP server);
* the DLLs those load (found with `objdump -p`, recursively): the MinGW runtime (`libgcc_s_dw2-1`, `libstdc++-6`,
  `libwinpthread-1`) and gnuplot's: libgd, fontconfig, freetype, harfbuzz, graphite2, glib, libintl, libiconv, pcre2,
  expat, brotli, bzip2, zlib, libpng, libjpeg, libtiff, libwebp, sharpyuv, Lerc, libdeflate, jbig, liblzma, zstd,
  readline, termcap. A new DLL in a module means a new line in `DLLS`; the check finds a missing one.

**The package** (`build/windows/rigeda`): `rigeda.exe`, the DLLs, `lua/` (the modules: a repository's `src` as
`lua/<repository>/src`, the layout subModSearcher expects), `src/`, `plugins/`, `libs/`, `doc/tutorials/`, `userconfig.lua`,
`config.lua` (the shipped one, made by `tools/shipconfig.lua`: with the switchcap plugin and its library, and
`ngspice = "ngspice"`), `switchcap/` (its plugin finds switchcap at `../../src`), `ngspice/`, `LICENSE`, `README.md` and
`THIRD-PARTY.txt` (the licenses of what comes with it).

**rigeda.exe** (`tools/rigeda.c`, its icon and version in `rigeda.rc`) runs `src/main.lua` with Lua and the
modules of its own folder only: it sets `package.path` and `package.cpath` to the package, `arg` as `lua.exe` would,
and `RIGEDA_EXE`. It has no console: an error that stops rigeda shows in a message box. The Lua code stays as files,
so help() has its comments, plugins and background jobs load modules as they do from the source, and the installed
rigeda can be changed like the source.

**The installer** (`tools/windows/rigeda.iss`) asks whether to install for all users or only for the user, adds a
Start menu entry (and a desktop one if chosen) and an uninstaller. An update replaces `src/` and `lua/` as a whole,
and `config.lua`; it keeps `userconfig.lua`. The log is in `<home>/.rigeda` and stays.

## Linux package

`tools/linux/package.sh` makes the AppImage and the tar.gz, with Docker. From rigeda's folder (on Linux, or in Git
Bash on Windows with Docker Desktop):
```
bash tools/linux/package.sh [x86_64|aarch64]
```
It builds the image of `tools/linux/Dockerfile` (AlmaLinux 8: glibc 2.28, so the package runs on Red Hat 8 and its rebuilds, Ubuntu 20.04, Debian 10 and newer) and runs
`tools/linux/build.sh` in it, which writes to `build/linux/<arch>/`: the folder `rigeda/`,
`rigeda-<version>-<arch>.AppImage` and `rigeda-<version>-linux-<arch>.tar.gz`. The default architecture is x86_64;
Docker emulates an architecture that is not the computer's (slower: the first x86_64 build on an ARM computer takes
hours, wxWidgets most of it). What is downloaded and built is kept in the Docker volume `rigeda-linux-cache-alma8-<arch>`,
so the next builds take minutes (`docker volume rm rigeda-linux-cache-alma8-<arch>` builds it all again). Like the Windows
package, it checks that every module loads from the package alone, and lists what the package needs from the system.
It also checks that the package needs no glibc newer than 2.28 and no C++ library newer than Red Hat 8's.

**What it needs:** Docker, the module repositories beside rigeda (lua-gl, LuaTerminal, logging, tableUtils,
subModSearcher, bit, dkjson, and switchcap: `RIGEDA_REPOS`, default `..`) and luagnuplot's source (`RIGEDA_LUAGNUPLOT`, default
`../../C_C++/luagnuplot`). The rest it downloads, the versions of the Windows package:

**Without Docker**, on a Linux with what `tools/linux/Dockerfile` installs (on Red Hat: `gcc-c++`, `gtk3-devel`,
`gcc-toolset-13-gcc-c++`, `patchelf` from EPEL, ... ; not `readline-devel`), run `tools/linux/build.sh` with its folders
set: `RIGEDA_SRC` (the folder of the Lua repositories, default `/src/Lua`), `RIGEDA_LUAGNUPLOT` (default
`/src/luagnuplot`), `RIGEDA_OUT` (where the packages go, default `/out`) and `RIGEDA_CACHE` (default
`$RIGEDA_OUT/cache`). The package then needs that system's glibc or newer: on a system newer than Red Hat 8 set
`RIGEDA_GLIBC_MAX` to its glibc version, or `none` (no check). `RIGEDA_CXX20` is the C++20 compiler for Lanes (default
`g++-13`, else gcc-toolset-13's g++):

```
RIGEDA_SRC=~/src/Lua RIGEDA_LUAGNUPLOT=~/src/luagnuplot RIGEDA_OUT=~/rigeda-build bash ~/src/Lua/rigeda/tools/linux/build.sh
```

| What | Version | Built as |
|---|---|---|
| Lua | 5.3.6 | `liblua53.so`: `rigeda` and every C module link to it (as `lua53.dll`) |
| wxWidgets | 3.2.2.1 | static, GTK 3, without webview, media, secret store, richtext, OpenGL |
| wxLua | pkulchenko/wxlua (the build log has the commit) | `wx.so` (stc, html, aui, adv, core, net, base): wxWidgets is in it |
| LuaFileSystem | 1.8.0 | `lfs.so` |
| Lanes | 4.0.0 | `lanes_core.so` and `lanes.lua`; g++ 13 (C++20, gcc-toolset-13), its C++ library static |
| LuaSocket | 3.1.0 | `socket/core.so`, `mime/core.so` and its Lua files |
| luagnuplot | the source given (it fetches gnuplot) | `libgnuplot.so` and `gnuplot.so` |
| appimagetool | continuous | makes the AppImage |

**The package** (`build/linux/<arch>/rigeda`, also the AppImage's contents): `rigeda` (`tools/rigeda.c`, the same
program as `rigeda.exe`: it runs `src/main.lua` with the package's modules only), the `.so` files (each finds
`liblua53.so` beside it: their RPATH is `$ORIGIN`), `lua/` (the module repositories as `lua/<repository>/src`;
subModSearcher as `lua/submodsearcher/src/submodsearcher.lua`, the name `require` uses), `src/`, `plugins/`, `libs/`,
`doc/tutorials/`, `userconfig.lua`, `config.lua`, `LICENSE`, `README.md` and `THIRD-PARTY.txt`. The AppImage adds `AppRun`, the desktop
entry and the icon. **From the system** it needs GTK 3 and the libraries GTK uses, readline 8 and the C and C++
libraries: what every desktop Linux has.

## macOS package

`tools/mac/build.sh` makes `rigeda.app` for Apple silicon and Intel (each program and module has both, built with
`-arch arm64 -arch x86_64`), in `rigeda-<version>-macos.dmg` and `rigeda-<version>-macos.zip`. It runs on GitHub's
macOS machines: the workflow `.github/workflows/mac.yml` (macOS package) runs when a release is published and adds the
dmg, the zip and their lines in `SHA256SUMS.txt` to it. Run it by hand (Actions, macOS package, Run workflow) for the
package as the run's artifact, and with a release's tag to add it to that release. The workflow takes this
repository's commit and the latest of the module repositories and luagnuplot. What is built once (Lua, wxWidgets,
wxLua ...) is kept in the Actions cache, keyed by `tools/mac/versions.sh`: the first build takes much longer
(wxWidgets most of it), the next ones a few minutes.

On a Mac (Xcode's command line tools, `brew install gnu-sed cmake`), with the folders as on Linux:
```
RIGEDA_SRC=~/src/Lua RIGEDA_LUAGNUPLOT=~/src/luagnuplot RIGEDA_OUT=~/rigeda-build bash ~/src/Lua/rigeda/tools/mac/build.sh
```

The versions are in `tools/mac/versions.sh`: those of the Linux package, except wxWidgets 3.2.10 (Cocoa; Xcode needs
its newer libpng) and macOS 13.3 as the oldest (Lanes 4 needs its C++ library). Lua is built without readline, and
luagnuplot's libraries look up gnuplot's missing symbols when they are called (as on Linux).

**The app:** `Contents/MacOS/rigeda` is `tools/rigeda.c`; it runs `src/main.lua` from `Contents/Resources`, which holds
what the Linux package's folder holds. Every library finds `liblua53.dylib` through `@rpath`. The configuration is in
`~/.rigeda/config`, as for the AppImage, and rigeda adds Homebrew's folders to `PATH`, so it finds ngspice when started
from the Finder. Like the other packages, the build checks that every module loads from the app alone (on each
architecture the machine can run), lists what it needs from the system (only macOS's own libraries), and starts the
app. The app is signed ad hoc (`codesign --sign -`): it is not notarized, which needs an Apple developer account.

## Layout

```
userconfig.lua           the startup file: loads config.lua; the user's own changes
config.lua               the application's configuration, written by rigeda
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
tools/shipconfig.lua     the packages' config.lua, made from config.lua (adds switchcap)
tools/windows/           the Windows package: package.lua, rigeda.rc, rigeda.iss
tools/linux/             the Linux package: package.sh, Dockerfile, build.sh, THIRD-PARTY.txt
tools/mac/               the macOS package: build.sh, versions.sh (run by .github/workflows/mac.yml)
build/                   what the packages are made in (not in git)
```

## License

MIT (see `LICENSE`). lua-gl, which rigeda is built on, is MIT too.
