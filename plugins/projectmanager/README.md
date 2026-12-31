# projectmanager

The Project manager window (Ctrl+M): projects, their libraries and components, a preview and placing, the
hierarchy, and numbering the references. Comes with rigeda.

## The window

Tools > Project manager > Open the project manager, Ctrl+M, or its button on the plugin bar. Two tabs:

* **Project and libraries**, one tree:
  * **Project**: the project's components (its schematics and blocks) and their representations. Double click a
    schematic to open it, a drawing (a symbol) to edit it. Every file of a component's folder is listed under it;
    right click opens any file in the system's program, and **Add a file** copies files in (datasheets, models).
  * **Libraries** (closed at first): the libraries the project links (how: linked or embedded, relative or absolute
    path), then the ones of the configuration it does not have yet. Placing from one of those adds it to the project.
* **Hierarchy**: each schematic of the project with its parts, a block's parts below it. The schematic you are in is
  shown in bold. Double click a block to open its inside as that copy, a part to open its schematic with it selected.

Search finds components; the preview shows the selected one with its pins and properties; **Place** places it.
Right click a component > **Component settings** edits its description, reference prefix, placed representation,
properties and pins. Right click a library > **Edit the library as a project**.

## Go up and down the hierarchy

* Tools > Project manager > Go down into the selected block (Alt+Down), or the down arrow on the plugin bar or in
  the window.
* Go up a level (Alt+Up), or the up arrow. Unsaved changes are asked about first.

## Numbering

A convenience (you normally give the references yourself), on the open schematic, in Tools > Project manager and in
the project manager window's References menu:

* **Number the references**: the parts without a number get one (`R?` becomes `R3`).
* **Number all the references again**.
* **Check the references**: lists the repeated ones. A reference typed or pasted that another part already has is
  reported (setting `checkReferences`).

## Settings

| Setting | What it is |
|---|---|
| `libraries` | `{{name =, path =}, ...}`: the application's libraries, offered in every project (paths relative to the configuration file) |
| `openAtStart` | `true`: the window opens when rigeda starts |
| `checkReferences` | `true`: report a reference another part already has |

## From Lua

```lua
local pm = rigeda.plugins.get("projectmanager")
pm.libraries()                       -- the project's libraries, then the offered ones
pm.components("basic")
pm.addAppLibrary("mylib", "B:/libs/mylib")
pm.goDown()  pm.goUp()
```

Every function: the [API](#api) below. Projects and libraries:
[Components and libraries](https://rigeda.org/docs/Components_and_libraries.html).

<!-- API -->

## API

Made from the comments in the source (the same text `help("projectmanager")` shows in the Lua terminal) by rigeda's `tools/pluginreadme.lua`.

```lua
local projectmanager = rigeda.plugins.get("projectmanager")
```

* `projectmanager.addAppLibrary(libName, path)`: add a library to the application's libraries (the settings; saved in the user configuration): offered in every project, and without one
* `projectmanager.addSymbol(cname)`: A symbol for a schematic of the project: a drawing beside the schematic, made the default representation. It is made from the schematic's ports (P.symbolDrawing) when it has some. Returns the representation (open it to change the symbol)
* `projectmanager.addToProject(lname, opts)`: How a library is kept is the user's choice, never assumed: opts = {pathMode=, componentMode=}; without them the window asks (P.modeAsker), and without a window it is an error. opts.into: the library whose list it goes in (default: the project, the library worked on)
* `projectmanager.annotate(sch[, opts])`: references for the instances without a number; opts.all renumbers all, opts.only = {inst, ...} numbers only those. One undo step. Returns the number set
* `projectmanager.appLibrary(lname)`: The application's libraries: the settings' list (the plugin's entry in the configuration, saved in config.lua)
* `projectmanager.children(rep)`: the parts of a schematic (representation), by reference: {{id=, ref=, comp=, lib=, sub = <the schematic of a block> or nil}, ...} (not the ones whose reference starts with #: directives, grounds)
* `projectmanager.closeProject()`: Close the project: the open schematic with changes asks first (rigeda.leaveAsker: save, drop or stay)
* `projectmanager.component(lname, cname)`: A component of a library (as components gives them), or nil and why
* `projectmanager.componentFields(comp)`: the settings of a component as the dialog shows them: {description=, prefix=, default=, properties = {...}, pins = {...} or false (they follow the ports)}
* `projectmanager.components(lname)`: The components of a library (the project's or an offered one), {} when there is none of that name
* `projectmanager.goDown([inst])`: down into a block (default: the one selected): its inside as that copy (rigeda.descend). Both ask first when the schematic has changes (save, drop, stay). On the plugin bar (up and down arrows), in Tools > Project manager (Alt+Up, Alt+Down) and on the project manager's own bar
* `projectmanager.goUp()`: up a level, out of the block descended into: the schematic above, the block selected (rigeda.ascend). Returns the schematic and the block, or nil,msg
* `projectmanager.hierarchy(rep[, depth])`: the tree of a schematic: children(rep), each with path = <its instance path {top=, ids=, refs=}> and a block's children = {...} (recursive = true for a block inside itself, or past depth, default 20)
* `projectmanager.libraries()`: {{name=, path=, inProject=, library=}, ...}: the project's, then the offered ones
* `projectmanager.newComponent(lname, cname, spec)`: A new component in a library of the project (Library:newComponent, spec as it takes). The component, or nil and why
* `projectmanager.newSchematic(sname)`: A new schematic in the project's own library (a component with a schematic). The component, or nil and why
* `projectmanager.offeredLibrary(l)`: The library of an entry of the application's libraries ({name =, path =}), read once and kept: it is not in the project
* `projectmanager.openInstance(entry)`: opens a block of the tree inside (as that copy: its path), or for a part the schematic it is in with the part selected; returns the schematic, the instance
* `projectmanager.place(libName, compName[, rep[, opts]])`: place interactively (adds an offered library first: opts as addToProject)
* `projectmanager.removeAppLibrary(lname)`: Take a library out of the application's libraries (the settings, saved); its folder stays. true, or nil and why
* `projectmanager.repeatedReferences(sch)`: {[ref] = {inst, ...}} of the references more than one instance has
* `projectmanager.restoreTree(tr, st, opts)`: Open again the items of a rebuilt wx tree that were open in st (P.treeState); opts = {close = true: also close those that were closed, select = true: select the item selected before}. Then it shows the part of the tree that was in view. Items not there any more are left out; new ones keep how they were made
* `projectmanager.sameReference(inst)`: the other instances of the schematic with inst's reference
* `projectmanager.setComponentFields(comp, fields)`: write them to its component.lua (Component:setFields)
* `projectmanager.settingsDialog(comp[, parent])`: the Component settings dialog (wx, not shown): {dlg=, controls=, buttons=, ok = function() -> true or nil,msg (checks and writes)}; right click a component > Component settings
* `projectmanager.show()`: the window (wx)
* `projectmanager.symbolDrawing(ports, title)`: The lua-gl drawing (save string) of a block symbol: a box with a pin for every port, {name=, x=} (x: where the port is in the schematic: ports left of the middle go on the left side, the others on the right), the pin names inside, $(ref) above and title below. Lines and ports are on the 10 grid
* `projectmanager.treeState(tr)`: What a wx tree shows: {open = {[label path] = true}, closed = {...} (items with children, by whether they are open), selected = <label path>, first = <label path of the first item in view>}. The window keeps it over a rebuild of its trees (after a save, a library change ...) with restoreTree
* `projectmanager.usedLibraries()`: The libraries the project links its components from: those of the project (not the project itself) that are linked. A library whose components are embedded is not listed: its components are copied into the project
