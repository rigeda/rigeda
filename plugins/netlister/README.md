# netlister

Writes the netlist of a schematic and the blocks below it, from the netlist guidance of each component's library.
The first netlist kind (mode) is ngspice; other plugins add more. Comes with rigeda; the ngspice plugin uses it.

## Use it

* Tools > Netlister > Write the ngspice netlist writes `<schematic>.cir` beside the schematic.
* Tools > Netlister > Show the ngspice netlist shows it.

Blocks become subcircuits (`.subckt`), once each, with the schematic's ports as their pins in order. A port of
several signals (`D[7:0]`) is that many pins. Arrays of parts (`R[1:10]`) are written as that many copies.

It reports (and still writes the netlist): references without a number or repeated, parts without guidance, values
a template needs that are missing, unconnected pins, block ports the symbol lacks, nets with several names, and pins
whose width differs from their wire's.

## Netlist guidance

A library tells the netlister how to write a component, for a mode: `Component:ask("netlist", mode)`. The standard
library format reads `netlist.<mode>.lua` in the component's folder. The guidance is a table:

```lua
return {
	template = "$(ref) %(1) %(2) $(VALUE)?( TC1=$(TC1))",
	top = {{priority = 10, text = ".include $(COMPDIR)/models.lib"}},
	bottom = {{priority = 50, text = ".tran 1u 1m"}},
}
```

* `$(NAME)` is the property NAME (`$(ref)`, `$(refnum)`, `$(COMPDIR)` the component's folder).
* `%(n)` is the net at pin n (its number or name).
* `?( ... )` is written only when everything in it has a value.
* `lua = function(inst, nets, out, ref) ... end` can write the lines itself.

How the libraries' code works: [Components and libraries](https://rigeda.org/docs/Components_and_libraries.html).

## Settings

| Setting | What it is |
|---|---|
| `traversal` | `{<mode> = {...}}`: what files of a component's folder an instance is, in order. Default `{"(placed)", "schematic.sch", "*.sch"}`: the file it was placed with, else its schematic (a block). |

## From Lua

```lua
local nl = rigeda.plugins.get("netlister")
local text, problems, names = nl.netlist()       -- the open schematic, ngspice
nl.write()                                        -- to <name>.cir
```

`names` tells what each instance was written as, so that a simulator plugin can find it in its results. A new mode:
`nl.modes[name] = {ext =, header =, footer =, comment =, netName =, subcktBegin =, subcktEnd =, block =}`. Every
function: [the plugins' API](https://rigeda.org/docs/API_plugins.html). Adding a simulator, step by step:
[Add a simulator](https://rigeda.org/docs/Add_a_simulator.html).
