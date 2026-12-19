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
function: the [API](#api) below.

<!-- API -->

## API

Made from the comments in the source (the same text `help("properties")` shows in the Lua terminal) by rigeda's `tools/pluginreadme.lua`.

```lua
local properties = rigeda.plugins.get("properties")
```

* `properties.addProperty(inst, pname, value)`: A new property of an instance (a name of letters, digits and _; value default ""). true, or nil and why
* `properties.item()`: What the panel shows when the selection has no instance and no net: its first item, and how many there are
* `properties.itemRows(sch, item[, count])`: the title and the rows of an editor selection item: {{name=, value=, set = function(v) (editable), shown = <boolean>, setShown = function(on)}, ...}
* `properties.netAt(sch, seg)`: the net or bus a wire segment is on, and true for a bus
* `properties.netRows(sch, seg)`: {{name=, value=, edit=<true for the name>}, ...}, and the net or bus
* `properties.removeProperty(inst, pname)`: Remove a property of an instance and the texts that show it (one undo step)
* `properties.rows(inst)`: {{name=, value=, shown=<boolean>, format=, text=<TEXT object>, def=}, ...}
* `properties.segmentAt(sch, x, y)`: a wire segment through x,y (a label's anchor), or nil
* `properties.selected()`: What the panel shows: the first instance selected whole, else the net of the first selected wire or net label (nil,seg). An item inside an instance (a group, a shape, a pin, a property text: the clicks after the first) shows itself (itemRows)
* `properties.setFormat(inst, name, format)`: changes the text that shows the property (or adds one)
* `properties.setNetName(sch, seg, name)`: renames the labels that carry the net's name (one undo step); a net no label names gets a label on the segment; "" removes the labels. A name that comes from a port of the schematic (rename the port) or from a part (a ground symbol) is not changed here. true or nil,msg
* `properties.setPinField(sch, port, field, value)`: in a symbol: a pin's "number" or "type" (one of the library's pin types, "" for none) in its component's component.lua; pins that followed the symbol are listed from then on. One undo step. true or nil,msg
* `properties.setShown(inst, pname, on, format)`: Show a property on the schematic (on: a text with format, default the component's format or "$(NAME)", if it has none yet) or hide it (its texts removed, one undo step). Returns the text shown
* `properties.setText(sch, obj, text)`: a text's text (a property text in a drawing: its format). One undo step
* `properties.setValue(inst, name, value)`: "" removes the property ("ref": the reference)
