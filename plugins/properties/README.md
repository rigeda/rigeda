# properties

The Properties page (on the right): the properties of whatever is selected, editable. Every change is one undo step.
Comes with rigeda.

## What it shows

* **A part**: a row per property: the reference, the properties its component defines (as its library's code says),
  then its other properties. Each row has the value, whether the part shows it on the schematic, and the format of
  the text that shows it (`$(NAME)` is the value). Add and remove properties at the bottom.
* **A wire or a net label**: its net (or bus): its name (editable: renames its labels; a net without a label gets
  one), its other names, its signals, the buses it is a signal of, and its pins.
* **An item inside a part** (click the part again to go into it):
  * a pin: on a placed part its name, number and type, read only, with its net; in a symbol its name, number and
    type are editable (the type one of the library's pin types, written to `component.lua`);
  * a text (editable; a property text: its format), a shape (its kind, points and look), an annotation slot, a
    group, or several items.

## From Lua

```lua
local pp = rigeda.plugins.get("properties")
local inst = rigeda.schematic():instances()[1]
pp.setValue(inst, "VALUE", "10k")
pp.setShown(inst, "VALUE", true, "R=$(VALUE)")
pp.addProperty(inst, "TOL", "1%")
```

The panel's rows are also there without a window: `rows(inst)`, `netRows(sch, seg)`, `itemRows(sch, item)`. Every
function: [the plugins' API](https://rigeda.org/docs/API_plugins.html).
