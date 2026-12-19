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

A convenience (you normally give the references yourself), in Tools > Project manager:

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

Every function: [the plugins' API](https://rigeda.org/docs/API_plugins.html). Projects and libraries:
[Components and libraries](https://rigeda.org/docs/Components_and_libraries.html).
