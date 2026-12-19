# waves

The waveform viewer: plots of simulation results with cursors and measurements, plots and probes on the schematic,
and the back annotation of results on the parts. Everything also works from the Lua terminal through
`rigeda.waves`. Comes with rigeda.

## The waveform viewer

1. Tools > Waveforms > Waveform viewer opens it. It opens by itself after the first simulation.
2. Tick the signals to show and choose the plot (transient, AC ...). Clicking a wire in the schematic adds its net.
3. Click to put cursor 1, Shift+click for cursor 2: the readout shows each signal's values and the difference.
4. Drag to zoom into a range; the wheel zooms around the mouse; double click shows all.
5. **Measure...** adds a measurement: max, min, peak-to-peak, average, rms, period, frequency, the value at a time, a
   crossing.

AC results are in dB on a log frequency axis; **AC values** shows their phase, magnitude, real or imaginary part
instead. Tools > Waveforms > Open simulation results... opens an earlier simulation's raw file.

## Plots on the schematic

* **A plot:** Tools > Waveforms > Plot on the schematic, type the signals (`out, in`), then click two corners for its
  box.
* **A probe:** right click a wire > Waveforms > Probe. A small plot of that net goes beside it and follows the wire.
* Right click a plot > Waveforms > Signals, Analysis, Title, or Open in the waveform viewer.

They redraw from the results after every simulation and keep a picture of their last results in the schematic.

## Back annotation

The waves annotator fills the parts' annotation slots with results, by the kind of device (its letter in the SPICE
netlist): M: vth, gm, vdsat; Q: ic, gm; D: id; R, C, L, V: the current. A pin's first slot shows its voltage, the
second the current into it.

In Tools > Waveforms > Back annotation:

* **Annotate** turns it on or off (turning it on clears the slots of any other annotator).
* **At the operating point**, **At...** (an analysis and an x: `tran 1m`), **Follow the cursor** (cursor 1 of the
  viewer is the point), **Reset** (empty the slots until the next simulation).

Only what the simulation saved can show: device values need a `.save`, or the setting `saveAnnotated`. Nothing is
saved in the schematic.

## Settings

| Setting | What it is |
|---|---|
| `autoOpen` | `true`: the first simulation opens the viewer |
| `followSelection` | `true`: selecting a wire or a net label adds its net to the viewer |
| `saveAnnotated` | `false`; `true`: the simulation saves what the slots would show (the open schematic's and those inside its blocks) |
| `annotateKinds` | `{<device letter> = {<keys of the part's slots>}}`, such as `{m = {"vth", "gm", "vdsat"}}` |
| `annotatePins` | the keys of a pin's two slots: default `{"v", "i"}` |

## From Lua

```lua
waves.add("out")
waves.cursor(1, 1e-3)
waves.measure("out", "rms")
waves.zoom(0, 2e-3)
waves.part("phase")                       -- AC: db, phase, mag, real or imag
waves.placePlot{x1 = 0, y1 = 0, x2 = 300, y2 = 200, signals = {"out"}}
waves.annotate(true)
waves.annotateAt{kind = "tran", x = 1e-3}
```

`waves.new()` makes a plot object of one's own (traces, ranges, cursors, measurements, drawn by gnuplot on any
device context). Every function: [the plugins' API](https://rigeda.org/docs/API_plugins.html). More:
[Simulation](https://rigeda.org/docs/Simulation.html).

Needs gnuplot (through luagnuplot), which the installed rigeda includes.
