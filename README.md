# rigeda

A schematic editor in Lua on [lua-gl](../lua-gl) and wxLua: a small core with everything else in plugins. The design is
in [doc/Plan.md](doc/Plan.md).

## Running

Lua 5.3 with wxLua, LuaTerminal, LuaLogging, lfs, tableUtils, submodsearcher and lua-gl on the package path (sibling
folders of this one).

```
cd src
lua main.lua [project folder]
```

The configuration is `config.lua` (plugins, colors, grid, text style, defaults for new libraries). A user file
`<home>/.rigeda/config.lua` overrides any of its keys.

## Editing

Double click a component in the project tree: it follows the mouse until you click. On the canvas:

| Mouse / key | |
|---|---|
| click, Ctrl+click | select, add to or remove from the selection |
| press and move | drag the selection (wires follow); a property text or label alone moves by itself |
| right click | the menu of a component (Descend into a block, Delete, Update from library, plugin items) |
| R, Shift+R, H, V | rotate, rotate back, flip (in place, or while placing or dragging) |
| Del | delete the selection |
| W | wire mode: click to start, click to bend, click on a port or wire (or right click) to end |
| L, P | put a net label or a schematic port at the next click |
| Esc | abort the operation, leave the mode, clear the selection |
| Ctrl+Z, Ctrl+Y | undo, redo |
| ], [, F | zoom in, out, to fit |

## Tests

```
cd test
lua run.lua                      # headless tests of the core
lua checkglobals.lua <luac>      # globals that would be nil inside the modules
lua makelib.lua                  # remake the test library test/libs/basic
```

## Layout

```
config.lua               application configuration
src/main.lua             the application
src/rigeda.lua           core API (require("rigeda"))
src/rigeda/              core modules; wxgui.lua is the main window
plugins/<name>/init.lua  plugins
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
sch:save()
rigeda.Instance.hello = function(inst) return "I am "..inst.ref end   -- plugins extend the classes directly
```
