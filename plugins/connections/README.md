# connections

An annotator: each pin's first annotation slot shows how many pins of other parts its net reaches, and a net's first
slot how many pins of parts it has. It shows that the annotation slots take any information, not only simulation
results. Comes with rigeda.

## Use it

Tools > Connections > Annotate connection counts turns it on or off. Turning it on clears the slots of any other
annotator (such as the waves plugin's) and fills them; the counts follow the wiring as you edit. Nets of the same
name count as one (the ground symbols all make the net `0`).

The parts need annotation slots: the basic library's symbols have them; in your own symbols put them with Draw >
Annotation slot (click on a pin). For a net, put a slot on its wire in the schematic.

## From Lua

```lua
local c = rigeda.plugins.get("connections")
c.annotate(true)
c.count(inst:port("1"))      -- how many pins of other parts the net of a pin reaches
```

An annotator of your own is a few lines like this plugin's (`init.lua`, about 100 lines):
`rigeda.annotators.register(name, {label =, text = function(inst, slot) ... end})`. See
[Back annotation](https://rigeda.org/docs/Simulation.html) and the [API](#api) below.

<!-- API -->

## API

Made from the comments in the source (the same text `help("connections")` shows in the Lua terminal) by rigeda's `tools/pluginreadme.lua`.

```lua
local connections = rigeda.plugins.get("connections")
```

* `connections.annotate(on)`: this annotator on or off
* `connections.annotating()`: whether it is the active annotator
* `connections.count(port)`: how many pins of other parts the net of a port (Instance:port) reaches
* `connections.netPins(net)`: how many pins of parts a net (Schematic:nets) has (nets of the same name as one)
