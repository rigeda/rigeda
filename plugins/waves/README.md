# waves

The waveform viewer: plots of simulation results with cursors and measurements, plots and probes on the schematic,
and the back annotation of results on the parts. Everything also works from the Lua terminal through
`rigeda.waves`. Comes with rigeda.

## The waveform viewer

1. Tools > Waveforms > Waveform viewer opens it. It opens by itself after the first simulation.
2. Tick the signals to show and choose the plot (transient, AC ...). Clicking a wire in the schematic adds its net.
3. Click to put cursor 1, Shift+click for cursor 2: the readout shows each signal's values and the difference.
4. Drag to zoom into a range. The wheel zooms x around the mouse, Ctrl+wheel zooms y, and a double click shows
   everything.
5. **Measure...** (Signals menu, Ctrl+M) adds a measurement: max, min, peak-to-peak, average, rms, period, frequency,
   the value at a time, a crossing.

The window has a menu bar and a tool bar, and the plots take all the room under them. The status bar shows the x and
y under the mouse.

* **Side panel**, on the left (View > Side panel, Ctrl+L, or its tool bar button hides and shows it). From the top:
  * the results open;
  * the plot of those results (transient, AC ...);
  * what AC traces show;
  * the signals;
  * the Lua of the signal selected;
  * the readout of the cursors and the measurements.
* **Strips:** Strips > Add a strip (Ctrl+N) puts another plot under the one in use. Click a strip to use it: the
  signals you tick go there, and a bar on its left marks it. Strips of the same kind of plot (all transient, say)
  share the x axis, so a zoom or a cursor applies to all of them. Each strip has its own y axis. Strips > Remove the
  strip takes the one in use away.
* **Results:** every simulation adds its results to the list, and simulating the same schematic again replaces its
  own. File > Open results... (Ctrl+O) adds the raw files of earlier simulations beside them, without changing the
  last results or the back annotation. Choose results in the list to see their signals, and tick signals from
  several results into the same strip to compare them. The legend then names whose each trace is. File > Close these
  results takes them away, with their traces.
* **Axes:** View > Axes... (Ctrl+E) sets the x and y ranges of the strip in use and turns log axes on or off. Numbers
  can be typed as 1.5m, 2u or 10k; leaving them empty fits everything. View > Log x axis and Log y axis switch the
  scales directly. Zoom in x (Ctrl+]), Zoom out x (Ctrl+[) and Fit (Ctrl+0) are in View and on the tool bar.
* **Lua of a signal:** select a signal in the list and the panel shows the Lua that gives its values, such as
  `rigeda.waves.results():plot("tran"):get("v(out)")`, and the line that shows it, such as
  `rigeda.waves.add("v(out)", {plot = "tran"})`. Right click the list, or use the Signals menu, to copy either line
  for the Lua terminal.
* File > Save the picture... (Ctrl+S) writes the strips as a PNG; Copy the picture puts them on the clipboard.

AC results are in dB on a log frequency axis; **AC values** shows their phase, magnitude, real or imaginary part
instead. Tools > Waveforms > Open simulation results... opens an earlier simulation's raw file as the last results:
the back annotation then shows them (the schematic that was simulated must be open).

## Plots on the schematic

* **A plot:** Tools > Waveforms > Plot on the schematic, type the signals (`out, in`), then click two corners for its
  box.
* **A probe:** right click a wire > Waveforms > Probe. A small plot of that net goes beside it and follows the wire.
* Right click a plot > Waveforms > Signals, Analysis, Title, or Open in the waveform viewer.

They redraw from the results after every simulation and keep a picture of their last results in the schematic.

## Back annotation

The waves annotator fills the annotation slots with results: a part's by the kind of device (its letter in the SPICE
netlist): M: vth, gm, vdsat; Q: ic, gm; D: id; R, C, L, V: the current. A pin's first slot shows its voltage, the
second the current into it. A net's first slot (or a port's of the schematic) shows its voltage, read at a pin of a
part on it; a slot of the schematic itself shows the annotation point (`op`, `tran 1m`).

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
waves.addStrip()                          -- another strip; the traces added go there
waves.scale{ylog = true}                  -- log y in the strip in use
local name = waves.load("sim/old.raw")    -- earlier results beside the last ones
waves.add("out", {plot = "tran", source = name, strip = 2})   -- in strip 2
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

* `waves.add(signal, opts)`: Show a trace in the viewer: a signal of the results ("out" is v(out), "i(v1)") or a curve of one's own (opts.data or opts.compute, signal its name; it replaces the trace of its name). It goes in the strip in use unless opts.strip says another. Returns the trace, or nil and why. opts, each optional:
  * `plot`: the plot of the results, "tran", "ac", "dc" ... (default the last one)
  * `part`: what complex (AC) values show: "db", "phase", "mag", "real" or "imag" (default the viewer's)
  * `color`: {r, g, b} (default the next of the palette)
  * `label`: the name the legend shows (default the signal)
  * `style`: "lines" (the default), "points" (a dot on each point, no line) or "linespoints"
  * `strip`: the strip it goes in, 1 the top one (default the strip in use, which stays in use); the strips down to it are added if there are fewer
  * `source`: the name of results open in the viewer (waves.sources()): the signal of those results (default the last results)
  * `data`: {x = {...}, y = {...}}: a fixed curve of one's own
  * `compute`: function(get, results) return x, y end: a curve of one's own worked out from the results, again after every simulation; get(name) gives a signal's values and the x axis (of opts.plot's plot); y may be complex, {re, im}
* `waves.addStrip()`: A new strip under the one in use, and it is in use (the traces added go there): its plot object
* `waves.annotate(on)`: Annotate (on) or not: the waves annotator fills the slots, or they empty
* `waves.annotateAt(pt)`: Annotate at this point ({kind = "op"} or {kind =, x =}; nil: auto)
* `waves.annotating()`: Whether the waves annotator is the active one (filling the slots)
* `waves.annotationPoint()`: The annotation point in use ({kind = "op"} or {kind =, x =}), or nil (reset, or nothing to annotate at)
* `waves.annotationText(target, slot)`: The text of a slot (the annotator's function: target as Schematic:slotTarget gives it), or nil
* `waves.autoscale()`: Show everything in the viewer (the traces' whole range, every strip)
* `waves.clear(n)`: Take every trace and measurement out of strip n (default the strip in use)
* `waves.closeSource(which)`: Take results out of the viewer (by name or raw file), and the traces of them
* `waves.cursor(n, x)`: Put cursor n (1 or 2) at x (in the strips sharing the x axis of the one in use); returns each trace's value there in the strip in use ({{signal =, value =}, ...}) and x
* `waves.eng(v)`: An engineering number: 1.5m, 500u, 2.2k
* `waves.followCursor(on)`: Follow cursor 1 of the waveform viewer (on: true) or not
* `waves.load(file)`: Open the results in a raw file beside the others (the ngspice plugin's load: not the last results, no back annotation from them; signals by ngspice's names). Returns the name the viewer gives them, or nil and why
* `waves.measure(signal, kind, a, b, level)`: A measurement shown in the viewer's readout, and its value now (or nil and why). kind: max, min, pp, avg, rms (over the x range shown, or a..b), at (the value at x = a), cross (the first x where it crosses a; b = "rise" or "fall"), period, freq (from its crossings of level, default the average of the second half)
* `waves.new(opts)`: A plot object of one's own, with the last results: opts = {title =, xlog =, ylog =}. It has the viewer's methods (plot:add, plot:zoom, plot:measure ...: help("waves.Plot.Object")) and draws on any wx DC: plot:draw(dc, w, h, theme)
* `waves.openResults(file)`: Open the results of an earlier simulation (its raw file; the ngspice plugin's open): they become the last results (simulationDone). The design should be as it was simulated
* `waves.part(part)`: What the AC traces show: "db", "phase", "mag", "real" or "imag". Returns true, or nil and why
* `waves.placePlot(spec)`: Put a plot on the open schematic: spec = {x1 =, y1 =, x2 =, y2 =, signals = {...}, kind =, title =}. Can be undone. Returns the object, or nil and why
* `waves.plotSignals(obj, sch)`: The signals a plot shows: its list, or for a probe the net at its point ({} when there is none)
* `waves.plots(sch)`: The plots of a schematic (default the open one)
* `waves.probe(x, y, w, h)`: A probe on the wire through x,y of the open schematic: a plot of that net beside the point (w x h, default the probe size). Returns the object, or nil and why
* `waves.remove(signal, n)`: Take a trace (by its signal or name) out of strip n (default the strip in use)
* `waves.removeStrip(n)`: Take strip n (default the one in use) away; the last one is only emptied
* `waves.resetAnnotation()`: Empty the slots until the next simulation (or another point)
* `waves.results()`: The last simulation's results (the ngspice plugin's: results:plot(kind):get(signal)), or nil
* `waves.scale(opts)`: Log axes of the strip in use: opts = {xlog = true/false, ylog = true/false} (the keys given; xlog for the strips sharing its x axis too; xauto = true: log x for an AC plot, linear otherwise)
* `waves.setPlot(obj, changes)`: Change a plot's spec (signals, kind, title: the keys given; false removes one). Can be undone
* `waves.source(which)`: Results open in the viewer, by their name (as the viewer lists them) or raw file: results, or nil
* `waves.sources()`: The results open in the viewer: {{name =, raw =, results =}, ...} (each simulation's, a simulation of the same raw file replacing its results, and those opened with waves.load)
* `waves.strip(n)`: Use strip n (the traces added go there; default the one in use): its plot object
* `waves.strips()`: The strips of the viewer: {<plot object>, ...} (top to bottom), and the number of the one in use
* `waves.updatePictures(sch)`: Keep the picture of each plot of a schematic (default the open one) from the last results, in the object (so it is saved with the schematic). Returns how many were updated
* `waves.value(signal, kind, a, b, level)`: A measurement's value (as measure) without adding it to the viewer
* `waves.viewer()`: The waveform viewer, opened when needed: {plot = <the strip in use>, strips = {<plot objects>}, active = <n>, frame =, refresh(), reload(), close(), command(name), picture()}. Without a window (headless) a viewer that is only its strips
* `waves.zoom(x1, x2, y1, y2)`: Show x from x1 to x2 (in the strips sharing the x axis of the one in use) and y from y1 to y2 (the strip in use; not given: y fits what is shown)

### waves.Plot

* `waves.Plot.busy()`: true while gnuplot is drawing (a paint that came in the middle of it)
* `waves.Plot.eng(v)`: An engineering number: 1.5m, 500u, 2.2k
* `waves.Plot.new(opts)`: A new plot: opts = {title =, xlog =, ylog =} (all optional)
* `waves.Plot.thin(xs, ys, x1, x2, cols, logx, i1, i2)`: The points of a trace gnuplot needs to draw it cols pixels wide over x1..x2: of each run of points in one pixel column, the first, the lowest, the highest and the last, in their order (the line looks the same, its peaks kept), and the points outside the range (one column each side). Returns the array of indices (all of them when there are not many). NaN values are left out. i1, i2: only the points from i1 to i2 (default all)

### The methods of waves.Plot.Object

The objects it makes (`waves.Plot.new()`) have these methods.

* `plot:add(signal, opts)`: A trace: a signal of the results, or a curve of one's own (opts.data or opts.compute, signal its name; it replaces the trace of its name). Returns the trace, or nil and why. opts, each optional:
  * `plot`: the plot of the results, "tran", "ac" ... (default the last one)
  * `part`: what complex values show: "db", "phase", "mag", "real" or "imag" (default the plot's, setPart)
  * `color`: {r, g, b} (default the next of the palette)
  * `label`: the name the legend shows (default the signal)
  * `style`: "lines" (the default), "points" or "linespoints"
  * `source`: the key of results given with setSource: the signal of those (default the plot's results, setData)
  * `data`: {x = {...}, y = {...}}: a fixed curve of one's own (the points as they are now: changing the tables afterwards changes nothing)
  * `compute`: function(get, results) return x, y end: a curve of one's own, worked out again from every new results (get(name): a signal's values and the x axis of opts.plot's plot)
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
* `plot:isYlog()`: A log y axis
* `plot:measure(signal, kind, a, b, level)`: A trace's measurement, or nil and why. kind: max, min, pp (peak to peak), avg, rms (over the x range shown, or a..b), at (the value at x = a), cross (the first x where it crosses a; b = "rise" or "fall"), period and freq (from its crossings of level, default the average of the second half of the range, where a ringing signal has settled)
* `plot:measurements()`: The measurements with their values: {{signal=, kind=, value=, error=}, ...}
* `plot:partShown()`: The part the traces of complex values show (without any: the default); nil when they show different ones
* `plot:ranges()`: The ranges in use: x1, x2, y1, y2 (the zoom, else the data with a margin above and below)
* `plot:remove(signal, source)`: Take out the traces of a signal (or a curve's name); source given: only those of that source
* `plot:script(w, h, theme)`: The gnuplot commands of the plot (a list) and its data blocks ({name = text})
* `plot:setCursor(n, x)`: Put cursor n (1 or 2) at x; nil takes it away
* `plot:setData(results)`: the results of a simulation (the ngspice plugin's): the traces find their signals
* `plot:setPart(part)`: What the traces of complex values (AC) show: db, mag, phase, real or imag. All of them, as they share the y axis; also the default of the traces added later. Returns true, or nil and why
* `plot:setScale(opts)`: Log axes: opts = {xlog =, ylog =} (the keys given; xauto = true: log x for an AC plot, linear otherwise). A zoom made on the other scale is taken away
* `plot:setSource(key, results, name)`: Results of their own for the traces added with opts.source = key (name: what the legend calls them); nil results take them away (their traces wait for them)
* `plot:toPixel(x, y, w, h)`: The pixel of a data point in a w x h drawing
* `plot:traces()`: The traces: {{signal =, plot =, kind =, x =, y =, color =, label =, complex =, error =}, ...}
* `plot:valueAt(signal, x)`: A trace's value at x (linear between its points), or nil
* `plot:zoom(x1, x2, y1, y2)`: Show x from x1 to x2, and y from y1 to y2 if given (else y fits what is shown)
* `plot:zoomX(x1, x2)`: Show x from x1 to x2 (nil: all of it), the y range kept
* `plot:zoomY(y1, y2)`: Show y from y1 to y2 (nil: fit what is shown), the x range kept
