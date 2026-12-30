# ngspice

Simulates the open schematic with [ngspice](https://ngspice.sourceforge.io) and reads its results. Comes with rigeda.
Needs the [netlister plugin](../netlister/README.md): it makes the netlist that ngspice simulates.

## Use it

1. The installed rigeda comes with ngspice. From the source: install ngspice; if `ngspice_con` is not on the PATH,
   set the plugin's `ngspice` setting (Tools > Plugin manager > ngspice > Settings) to the program or its folder.
2. Place an analysis from the ngspice library (**TRAN**, **AC**, **DC**, **OP**, **NOISE**, **TF**) and fill in
   its properties, or a **SPICE** part (basic library) with any line, such as `.tran 10u 3m`. Several give several
   analyses.
3. Press F9 (Tools > ngspice > Simulate). The simulation runs in the background: the status bar shows it, the log
   shows ngspice's lines, and Tools > Stop background jobs ends it.
4. The waveform viewer (the waves plugin) opens with the results.

The netlist, the results and ngspice's log go to `sim/` in the schematic's folder: `<name>.cir`, `.raw` and `.log`.
ngspice ends without an error code even when the deck has errors, so its errors and warnings are read from its log
and reported.

## The ngspice library

`library/` (beside this README) is the library **ngspice**: parts for ngspice that the basic library does not have.
rigeda's configuration offers it in every project, as basic and sheets; placing a part from it adds it to the project.
Parts are added to it as they are needed.

| Part | What it is | Properties |
|---|---|---|
| **SWCLK** | a switch closed by its own clock: closed for DUTY of each period 1/FS, starting at DELAY (an ngspice voltage controlled switch, its clock source and its `.model` line) | FS (1meg), DUTY (0.05), DELAY (0), RON (100 ohm) |

**SPICE directives**: a part for each analysis and directive writes its line from its properties, and its symbol
shows the line. An empty optional property is left out of the line. The parts about a net have a pin: put it on the
net (as a ground symbol), and the line names that net. For any other line use the basic library's SPICE part.

| Part | Line | Properties (defaults) |
|---|---|---|
| **OP** | `.op` | EXTRA |
| **TRAN** | `.tran TSTEP TSTOP [TSTART [TMAX]] [uic]` | TSTEP (1u), TSTOP (1m), TSTART (0), TMAX, UIC (`uic`), EXTRA |
| **AC** | `.ac SWEEP POINTS FSTART FSTOP` | SWEEP (dec), POINTS (10), FSTART (1), FSTOP (1g), EXTRA |
| **DC** | `.dc SOURCE START STOP STEP [SOURCE2 START2 STOP2 STEP2]` | SOURCE (V1), START (0), STOP (1), STEP (0.01), the second sweep |
| **NOISE** (pin) | `.noise v(<net>) SOURCE SWEEP POINTS FSTART FSTOP [PTSPERSUM]` | SOURCE (V1), SWEEP, POINTS, FSTART, FSTOP, PTSPERSUM |
| **TF** (pin) | `.tf v(<net>) SOURCE` | SOURCE (V1) |
| **IC** (pin) | `.ic v(<net>)=VALUE` | VALUE (0) |
| **NODESET** (pin) | `.nodeset v(<net>)=VALUE` | VALUE (0) |
| **SAVE** (pin) | `.save v(<net>)`: a deck with a `.save` keeps only what is saved | EXTRA (more vectors) |
| **OPTIONS** | `.options TEXT` | TEXT (method=gear) |
| **TEMP** | `.temp TEMP` | TEMP (27) |
| **PARAM** | `.param NAME=VALUE` (values use it as `{NAME}`) | NAME (p1), VALUE (1) |
| **INCLUDE** | `.include FILE` (absolute, or relative to the deck in `sim/`) | FILE |
| **LIB** | `.lib FILE [SECTION]` | FILE, SECTION (tt) |

`.options`, `.temp`, `.param`, `.include` and `.lib` go to the top of the netlist, the others to the bottom. There
is no `.meas` part: ngspice runs no `.meas` in batch mode with a raw file, as this plugin runs it. The directive
parts are made by `tools/makengspice.lua`.

Its parts are made like any library's (see Components and libraries in rigeda's documentation): a folder with a
`component.lua`, a symbol and a `netlist.ngspice.lua`.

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

Every function: the [API](#api) below. How simulation fits together:
[Simulation](https://rigeda.org/docs/Simulation.html).

<!-- API -->

## API

Made from the comments in the source (the same text `help("ngspice")` shows in the Lua terminal) by rigeda's `tools/pluginreadme.lua`.

```lua
local ngspice = rigeda.plugins.get("ngspice")
```

* `ngspice.commonValues(letter)`: the values a device of a kind usually has (by the first letter of its name: m, q, d, r ...)
* `ngspice.load(raw)`: The results in a raw file, only read (no net names of a design, no simulationDone): results, or nil and why
* `ngspice.open(raw[, sch])`: the results of an earlier simulation: its raw file, with the names of the design's netlist made again (the design should be as it was simulated); sends simulationDone like a simulation. sch: the open schematic by default (a block descended into: its top's design)
* `ngspice.program()`: the ngspice program used, or nil
* `ngspice.readRaw(text)`: the plots of a raw file's text (ASCII or binary)
* `ngspice.simulate([sch])`: runs a simulation and waits for it: the results, or nil and the problems
* `ngspice.start([sch][, onDone])`: runs a simulation in the background (a rigeda.jobs program job: the window stays live, Tools > Stop background jobs kills ngspice): the job, or nil and the problems. onDone(results) or onDone(nil, problems) when it ends. Tools > ngspice > Simulate (F9) uses it
