# ngspice

Simulates the open schematic with [ngspice](https://ngspice.sourceforge.io) and reads its results. Comes with rigeda.
Needs the netlister plugin.

## Use it

1. The installed rigeda comes with ngspice. From the source: install ngspice; if `ngspice_con` is not on the PATH,
   set the plugin's `ngspice` setting (Tools > Plugin manager > ngspice > Settings) to the program or its folder.
2. Place a **SPICE** part (basic library) and set its TEXT to an analysis, such as `.tran 10u 3m` or
   `.ac dec 20 1 1meg`. Several SPICE parts give several analyses.
3. Press F9 (Tools > ngspice > Simulate). The simulation runs in the background: the status bar shows it, the log
   shows ngspice's lines, and Tools > Stop background jobs ends it.
4. The waveform viewer (the waves plugin) opens with the results.

The netlist, the results and ngspice's log go to `sim/` in the schematic's folder: `<name>.cir`, `.raw` and `.log`.
ngspice ends without an error code even when the deck has errors, so its errors and warnings are read from its log
and reported.

## Settings

| Setting | What it is |
|---|---|
| `ngspice` | the `ngspice_con` program, or its folder (default: found on the PATH). A relative path is relative to the configuration's folder, else to rigeda's folder. The installed rigeda has `ngspice = "ngspice"`: the ngspice that comes with it. |

## The results

Other plugins get the results with the `simulationDone(schematic, results)` event, or from the plugin:

* `results.plots`: one plot per analysis; `results:plot("tran")` the last plot of a kind (tran, ac, dc, op, noise).
* `plot:get("out")`: a signal's values by its name or a net's name (`out` finds `v(out)`; complex values are
  `{re, im}`), and the x axis.
* Back annotation: `results:annotation(path, key, at)` gives a device's value (gm, vth ...) or a pin's (`v.<pin>`,
  `i.<pin>`) at the operating point or at an x of an analysis. Before writing the deck the plugin sends
  `simulationPrepare(schematic, request)`: `request:save(path, key)` adds what a value needs to the deck's `.save`
  lines.

## From Lua

```lua
local ngspice = rigeda.plugins.get("ngspice")
local results = ngspice.simulate()          -- waits for it; or ngspice.start(sch, onDone) in the background
local v, t = results:plot("tran"):get("out")
ngspice.open("sim/top.raw")                 -- the results of an earlier simulation
```

Every function: [the plugins' API](https://rigeda.org/docs/API_plugins.html). How simulation fits together:
[Simulation](https://rigeda.org/docs/Simulation.html).
