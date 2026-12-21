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

`waves` is `rigeda.waves` (in the Lua terminal, Ctrl+T, and in plugins). `help("waves.add")` in the terminal shows a
function's description.

## Your own curves

`waves.add(name, opts)` also shows a curve of your own, beside the signals of the results. It is a trace like the
others: the cursors read it, Measure... and `waves.measure` measure it, `waves.remove(name)` takes it away. Adding
the same name again replaces it. It shows in the plot and the readout, not in the list of signals.

* **Fixed values:** `data = {x = {...}, y = {...}}`, two arrays of the same length.
* **Worked out from the results:** `compute = function(get, results) return x, y end`. It runs now and again after
  every simulation, so the curve follows the circuit. `get(name)` gives a signal's values and the x axis (time,
  frequency ...) of the plot `opts.plot` names (default the last one); `results` is the whole of them.
* AC values are complex, `{re, im}`; a curve may return complex values too, and they show as the other AC traces do
  (dB, phase ...: **AC values**).

```lua
-- a fixed curve: a 1 kHz sine for 2 ms, to compare with the output
local x, y = {}, {}
for k = 0, 200 do
	x[k + 1] = k*1e-5
	y[k + 1] = math.sin(2*math.pi*1e3*x[k + 1])
end
waves.add("reference", {data = {x = x, y = y}, plot = "tran"})

-- the power in R1, from its two nets and its current, after every simulation
waves.add("p(R1)", {plot = "tran", compute = function(get)
	local va, t = get("a")
	local vb = get("b")
	local i = get("@r1[i]")          -- saved with .save @r1[i]
	local p = {}
	for k = 1, #t do p[k] = (va[k] - vb[k])*i[k] end
	return t, p
end})

-- AC: the gain from in to out (complex: out/in), shown in dB or as the phase
waves.add("gain", {plot = "ac", compute = function(get)
	local vo, f = get("out")
	local vi = get("in")
	local g = {}
	for k = 1, #f do
		local a, b, c, d = vo[k][1], vo[k][2], vi[k][1], vi[k][2]
		local m = c*c + d*d
		g[k] = {(a*c + b*d)/m, (b*c - a*d)/m}
	end
	return f, g
end})

waves.measure("gain", "max")         -- measured like any trace
waves.remove("reference")
```

A plot of your own, not the viewer's: `local plot = waves.new()` has the same methods (`plot:add`, `plot:zoom`,
`plot:measure` ...) and draws on any wx DC with `plot:draw(dc, w, h, theme)`.

Every function: the [API](#api) below. More: [Simulation](https://rigeda.org/docs/Simulation.html).

Needs gnuplot (through luagnuplot), which the installed rigeda includes.

<!-- API -->

## API

Made from the comments in the source (the same text `help("waves")` shows in the Lua terminal) by rigeda's `tools/pluginreadme.lua`.

```lua
local waves = rigeda.plugins.get("waves")
```

* `waves.add(signal, opts)`: Show a trace in the viewer: a signal of the results ("out" is v(out), "i(v1)") or a curve of one's own. opts: plot = "tran", "ac", "dc" ... (default the last plot of the results), part = "db", "phase", "mag", "real" or "imag" (complex values), color = {r, g, b}, label = <the name shown>, style = "lines" (default), "points" (a dot on each point, no line) or "linespoints", data = {x = {...}, y = {...}}: a fixed curve, signal its name, compute = function(get, results) return x, y end: a curve worked out from the results, again after every simulation; get(name) gives a signal's values and the x axis (of opts.plot's plot). y may be complex {re, im}. A curve of one's own replaces the trace of its name. Returns the trace, or nil and why
* `waves.annotate(on)`: Annotate (on) or not: the waves annotator fills the slots, or they empty
* `waves.annotateAt(pt)`: Annotate at this point ({kind = "op"} or {kind =, x =}; nil: auto)
* `waves.annotating()`: Whether the waves annotator is the active one (filling the slots)
* `waves.annotationPoint()`: The annotation point in use ({kind = "op"} or {kind =, x =}), or nil (reset, or nothing to annotate at)
* `waves.annotationText(inst, slot)`: The text of a slot of an instance (the annotator's function), or nil
* `waves.autoscale()`: Show everything in the viewer (the traces' whole range)
* `waves.clear()`: Take every trace and measurement out of the viewer
* `waves.cursor(n, x)`: Put cursor n (1 or 2) at x; returns each trace's value there ({{signal =, value =}, ...}) and x
* `waves.eng(v)`: An engineering number: 1.5m, 500u, 2.2k
* `waves.followCursor(on)`: Follow cursor 1 of the waveform viewer (on: true) or not
* `waves.measure(signal, kind, a, b, level)`: A measurement shown in the viewer's readout, and its value now (or nil and why). kind: max, min, pp, avg, rms (over the x range shown, or a..b), at (the value at x = a), cross (the first x where it crosses a; b = "rise" or "fall"), period, freq (from its crossings of level, default the average of the second half)
* `waves.new(opts)`: A plot object of one's own, with the last results: opts = {title =, xlog =, ylog =}. It has the viewer's methods (plot:add, plot:zoom, plot:measure ...: help("waves.Plot.Object")) and draws on any wx DC: plot:draw(dc, w, h, theme)
* `waves.openResults(file)`: Open the results of an earlier simulation (its raw file; the ngspice plugin's open): they become the last results (simulationDone). The design should be as it was simulated
* `waves.part(part)`: What the AC traces show: "db", "phase", "mag", "real" or "imag". Returns true, or nil and why
* `waves.placePlot(spec)`: Put a plot on the open schematic: spec = {x1 =, y1 =, x2 =, y2 =, signals = {...}, kind =, title =}. Can be undone. Returns the object, or nil and why
* `waves.plotSignals(obj, sch)`: The signals a plot shows: its list, or for a probe the net at its point ({} when there is none)
* `waves.plots(sch)`: The plots of a schematic (default the open one)
* `waves.probe(x, y, w, h)`: A probe on the wire through x,y of the open schematic: a plot of that net beside the point (w x h, default the probe size). Returns the object, or nil and why
* `waves.remove(signal)`: Take a trace (by its signal or name) out of the viewer
* `waves.resetAnnotation()`: Empty the slots until the next simulation (or another point)
* `waves.results()`: The last simulation's results (the ngspice plugin's: results:plot(kind):get(signal)), or nil
* `waves.setPlot(obj, changes)`: Change a plot's spec (signals, kind, title: the keys given; false removes one). Can be undone
* `waves.updatePictures(sch)`: Keep the picture of each plot of a schematic (default the open one) from the last results, in the object (so it is saved with the schematic). Returns how many were updated
* `waves.value(signal, kind, a, b, level)`: A measurement's value (as measure) without adding it to the viewer
* `waves.viewer()`: The waveform viewer, opened when needed: {plot = <its plot object>, frame =, refresh(), reload(), close()}. Without a window (headless) a viewer that is only its plot
* `waves.zoom(...)`: Show x from x1 to x2 (and y from y1 to y2 if given) in the viewer

### waves.Plot

* `waves.Plot.busy()`: true while gnuplot is drawing (a paint that came in the middle of it)
* `waves.Plot.eng(v)`: An engineering number: 1.5m, 500u, 2.2k
* `waves.Plot.new(opts)`: A new plot: opts = {title =, xlog =, ylog =} (all optional)
* `waves.Plot.thin(xs, ys, x1, x2, cols, logx, i1, i2)`: The points of a trace gnuplot needs to draw it cols pixels wide over x1..x2: of each run of points in one pixel column, the first, the lowest, the highest and the last, in their order (the line looks the same, its peaks kept), and the points outside the range (one column each side). Returns the array of indices (all of them when there are not many). NaN values are left out. i1, i2: only the points from i1 to i2 (default all)

### The methods of waves.Plot.Object

The objects it makes (`waves.Plot.new()`) have these methods.

* `plot:add(signal, opts)`: A trace: a signal of the results, or a curve of one's own. opts: plot = "tran", "ac" ... (default the last plot), part = "db", "phase", "mag", "real" or "imag", color = {r, g, b}, label =, style = "lines", "points" or "linespoints"; data = {x = {...}, y = {...}} or compute = function(get, results) return x, y end (get(name): a signal's values and the x axis of opts.plot's plot) for a curve of one's own, signal its name. Returns the trace, or nil and why
* `plot:addMeasure(signal, kind, a, b, level)`: A measurement the hosts show (the viewer's readout), as measure
* `plot:autoscale()`: Show everything: the zoom taken away
* `plot:clear()`: Take out every trace and measurement
* `plot:commands(w, h, theme)`: gnuplot's drawing commands of the plot at w x h, to keep and draw again with drawCommands; nil while gnuplot is busy
* `plot:cursorValues(n)`: The values of the traces at cursor n: {{signal=, value=}, ...}, and its x
* `plot:draw(dc, w, h, theme)`: Draw the plot on a wx DC at w x h: theme = {background =, text =, grid =, cursor =} ({r,g,b} each). false (nothing drawn) while gnuplot is busy. (On a wxGCDC over the DC for smooth lines, when the DC is one wxGCDC takes)
* `plot:drawCommands(dc, commands, w, h, theme, x, y, clip)`: Draw commands (from plot:commands) with the background and the cursors on a wx DC: at x,y (default 0,0), only inside clip = {x, y, w, h} if given
* `plot:fromPixel(px, py, w, h)`: The data point of a pixel in a w x h drawing
* `plot:inArea(px, py, w, h)`: true when px,py is in the plot area of a w x h drawing
* `plot:isXlog()`: A log x axis: as told (xlog), else for an AC plot, from the traces shown now (a transient shown after an AC plot is linear again)
* `plot:measure(signal, kind, a, b, level)`: A trace's measurement, or nil and why. kind: max, min, pp (peak to peak), avg, rms (over the x range shown, or a..b), at (the value at x = a), cross (the first x where it crosses a; b = "rise" or "fall"), period and freq (from its crossings of level, default the average of the second half of the range, where a ringing signal has settled)
* `plot:measurements()`: The measurements with their values: {{signal=, kind=, value=, error=}, ...}
* `plot:partShown()`: The part the traces of complex values show (without any: the default); nil when they show different ones
* `plot:ranges()`: The ranges in use: x1, x2, y1, y2 (the zoom, else the data with a margin above and below)
* `plot:remove(signal)`: Take out the traces of a signal (or a curve's name)
* `plot:script(w, h, theme)`: The gnuplot commands of the plot (a list) and its data blocks ({name = text})
* `plot:setCursor(n, x)`: Put cursor n (1 or 2) at x; nil takes it away
* `plot:setData(results)`: Give the plot results (the ngspice plugin's, or any table with plots and plot(kind):get(name)): every trace finds its signal in them again (a curve of one's own is worked out again)
* `plot:setPart(part)`: What the traces of complex values (AC) show: db, mag, phase, real or imag. All of them, as they share the y axis; also the default of the traces added later. Returns true, or nil and why
* `plot:toPixel(x, y, w, h)`: The pixel of a data point in a w x h drawing
* `plot:traces()`: The traces: {{signal =, plot =, kind =, x =, y =, color =, label =, complex =, error =}, ...}
* `plot:valueAt(signal, x)`: A trace's value at x (linear between its points), or nil
* `plot:zoom(x1, x2, y1, y2)`: Show x from x1 to x2, and y from y1 to y2 if given (else y fits what is shown)
