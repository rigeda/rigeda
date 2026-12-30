# rigeda tasks

A stack: the top task is the next one. Add new tasks where they belong in the order; when a task is done, move it
to **Done** with the date. The design behind the tasks is in [Plan.md](Plan.md).

## Stack

1. **Simulation setup plugin**: the results folder, the analyses, measurements.
2. **Corner simulations**, scripted in Lua.
3. **Calculator plugin**: post-processing of waveforms on the plot object (`plugins/waves/plot.lua`).
4. **Hierarchy editor plugin**: per simulation setup and per instance (by the path of instance ids), which file of
   a component details it; overrides the netlisters' traversal lists (Plan 21).
5. **Back annotation, stale values dimmed** after the schematic changes (low priority: the values are the last
   ones, and Reset clears them; lua-gl's display styles cover connectors only, objects need them too).

## For the user to try

* The dialogs: Add a library (with and without a project), Component settings, Open in the system's program, Add a
  file.

## Not doing

* File > Save as symbol (not needed now).
* A text editor in rigeda (better text editors exist; text files open in the system's program).
* Matching `filter.lua`'s formula: its C2 differs from the circuit's K6*C2, known and accepted. switchcap is right
  for the circuit given.

## Done

* 2026-12-30: saving a schematic removes the embedded copies no part uses (`Schematic:cleanEmbedded`): a component
  placed again after its parts were deleted comes from its library as it is now. A part brought back by undo after
  that gets its copy again from the library (`Schematic:resolve`).
* 2026-12-30: clicks (a wire inside a sheet could not be selected): the editor takes what lua-gl finds under the mouse
  and the wires near it, the closest first; repeated clicks walk down a part's group, then go to the next thing there
  and wrap (`editor.hits`). The part's bounding box no longer counts: lua-gl hits a blocking rectangle anywhere inside
  it, and the parts have one over their bodies. The sheets: blocking rectangles along the frame and on the title block,
  none over the drawing area. The rules in the README (What a click selects) and lua-gl's README (What a point hits).
* 2026-12-30: SPICE directive parts in the ngspice library (made by `tools/makengspice.lua`): OP, TRAN, AC, DC, NOISE,
  TF, IC, NODESET, SAVE (the net ones with a pin), OPTIONS, TEMP, PARAM, INCLUDE, LIB, each writing its line from its
  properties; no .meas (ngspice runs none in batch mode with a raw file). Property texts take `?( ... )` as the
  netlister's templates do.
* 2026-12-29: annotation slots are just slots (Plan 23): in any document, attached to the drawing, a part, a pin or a
  net (`data.slot.attach`, set by where the slot is put; right click: attach again), `Schematic:slots`,
  `slotTarget`, `attachAt`, `setSlotAttach`; annotators get `text(target, slot)`. Net labels and net slots keep
  their point when their text is moved (`data.anchor` with `from`, the editor's moves, paste), a dotted leader line
  to it (lua-gl `cnvobj.leaders`). The waves annotator: a net's voltage, the schematic's annotation point; the
  connections annotator: a net's pin count. The project manager window has the numbering commands (References).
* 2026-12-19: annotation slots and annotators (Plan 23, README: Back annotation). Core: slots (texts of a symbol
  marked `data.slot`, empty until an annotator fills them, markers in the symbol's drawing, written empty),
  `rigeda.annotators` (one active; switching clears), `Instance:slots`, Draw > Annotation slot..., Update from
  library takes the symbol's slots. The waves annotator (by the device letter; a pin's voltage and current; nothing
  saved), ngspice `open` and Tools > Waveforms > Open simulation results...; the connections plugin (connection
  counts). The basic library: part slots and two per pin. Gone: the `@` texts and Annotate adding texts. The
  Properties panel shows whatever is selected (pins, texts, shapes, slots, groups).
* 2026-12-18: the hierarchy. `rigeda.descend(inst)`, `rigeda.ascend()` (asking `rigeda.leaveAsker` when the
  schematic has changes: the right click Descend dropped them before), `rigeda.parentOf(path)`,
  `rigeda.representationOf(file)`; instance paths carry the references (the title shows `(in ringosc > U3)`). The
  project manager: up and down arrows on the plugin bar and its own bar, Tools > Project manager > Go up a level
  (Alt+Up), Go down into the selected block (Alt+Down) (`goUp`, `goDown`); the Hierarchy tab, which marks the open
  schematic (`children(rep)`, `hierarchy(rep)`, `openInstance(entry)` without a window). The test project RLC is now analog,
  with a CMOS inverter block and a five stage ring oscillator.
* 2026-12-18: the menus organized (README: Their menus). `rigeda.gui.addMenu(path, label, action[, opts])`: paths
  with submenus (`"View/Grid"`), check marks and radio items (`checked`, `radio`); a plugin's items go in its own
  submenu, Tools > <its title> (`menuTitle`, else `_DESCRIPTION` before the colon), `placeOf` says where. Right
  click menus: a plugin's items in its submenu (`rigeda.gui.collectItems` marks them, `events.emitEach`), `path`,
  `checked`, `radio`. Core: File > Print submenu; Edit: Flip and Pin submenus, Select; Draw: Shapes submenu (Pin
  graphic only in Edit > Pin); View: Zoom, Grid, Show, Junctions, Rulers, Panels submenus with check marks; Tools:
  Plugin manager, Lua terminal, the plugins' submenus, Stop background jobs (the Plugins menu is gone); Help >
  About rigeda. The plugins' labels shortened (Tools > ngspice > Simulate); the project manager's Annotate is now
  Number the references.
* 2026-12-18: back annotation (Plan 22, README: Back annotation). Core: format namespaces (`rigeda.formats`,
  `$(@gm)`; a missing value hides the text), `Schematic:updateTexts`, `Schematic:instancePath`, the path recorded
  when descending; new texts go under the instance's texts, in their column. Netlister: the names each instance was
  written as. ngspice (`devices.lua`): `results:annotation(path, key, at)`, device values, pin voltages and
  currents through the hierarchy, `simulationPrepare` saves. waves (`annotate.lua`): the @ namespace, the
  annotation point (auto, at, following cursor 1), Reset, Annotate..., saveAnnotated (the open schematic and the texts inside
  its blocks, for every copy), the values kept in the file.
* 2026-12-18: resizing shapes by their handles. lua-gl: `getHandles`, `resizeObj` (to a point, or following the
  mouse; one undo step; a shape of no size is refused), `cnvobj.handles` shows them (`viewOptions.handleMarker`),
  `getHandleFromXY` (test/testResize.lua). rigeda: a single selected shape of no instance shows its handles in the
  selection color; pressing on one and moving resizes it, releasing ends it. Plots redraw at their new size.
* 2026-12-18: plots on the schematic (`plugins/waves/sheet.lua`, README: Plots on the schematic): Tools > Plot on the
  schematic, right click a wire > Probe (it keeps its point on the wire: follows it, shows the net there), right
  click a plot > Signals, Analysis, Title, viewer; redrawn from every simulation at the size drawn, a picture of the
  last results kept in the file; undo, save, copy as any shape. lua-gl got the IMAGE shape (a rectangle with a
  picture; base64 data or the application's imageSource); the core got Schematic:netAt, the itemMenu event (right
  click menus of wires and shapes), editor.startDraw options, and objects anchored on wires (data.anchor).
* 2026-12-17: the GTK warning "pixman_region32_init_rect: Invalid rectangle passed": the status bar's jobs field
  got its text after its width was set to 0 (a negative area on GTK) when the last background job ended; the text
  is cleared first now (found with gdb in the Linux package).
* 2026-12-17: the Linux package (`tools/linux`, README: Linux package): AppImage and tar.gz for x86_64 and
  aarch64, built in Docker (Ubuntu 22.04; Lua 5.3.6, wxWidgets 3.2.2.1 static in wx.so, Lanes 4, LuaSocket, lfs,
  luagnuplot); tested: the tests on Linux (1216, with ngspice) on both, the GUI in WSL (aarch64) and under Xvfb
  (x86_64). Found with it: luagnuplot's set_datablock crashed with gnuplot 6 (fixed in luagnuplot), the MCP server
  needs SO_REUSEADDR on Linux, the image handlers were added twice.
* 2026-12-17: the Windows package (`tools/windows`, README: Windows package): rigeda.exe (a launcher with the
  icon) runs the Lua code as files, so help(), plugins and background jobs work as from the source (not many2one:
  it takes away the comments help() reads, and Lanes threads load modules from files); Inno Setup installer (all
  users or only the user) and a portable zip, with ngspice; every module checked to load from the package alone.
  The installed rigeda writes rigeda.log in `<home>/.rigeda`. Found with it: the MCP server served a request again
  while a dialog it opened was up (fixed, tested).
* 2026-12-17: two tutorials on the website (Tutorials, written in its wiki): Your first plugin (bom, a bill of
  materials) and Add a simulator (xyce); their plugins (`doc/tutorials`) are tested, with Xyce 7.10 (XYCE=<program>)
  or a stand-in. The ngspice plugin's raw reader takes Xyce's text raw files. The plugin manager names a plugin when adding and renames one.
* 2026-12-17: API help from the source (`src/rigeda/help.lua`): help() and find() in the Lua terminal, a
  description for every public function (rigeda, its plugins, switchcap, lua-gl's canvas) and every event in the
  events list (tested); the API reference on the website (`tools/apidoc.lua`, https://rigeda.org/docs/API_reference.html).
* 2026-12-17: the log panel under the drawing (rigeda.log: `src/rigeda/log.lua`): rigeda's log, print and the
  simulators' output (program jobs follow an output file: ngspice's log streams in), level filter, find, the level
  recorded (saved), clear, copy, save; rigeda.log is written at once (it was buffered on Windows).
* 2026-12-17: the site on rigeda.org (DNS: A records for @ to GitHub Pages, www a CNAME to rigeda.github.io; the
  custom domain set in rigeda/webforRigeda's Pages settings; the docs' links on https://rigeda.org/docs).
* 2026-12-17: the documentation on the site, https://rigeda.github.io/webforRigeda/docs/Documentation.html: eight
  pages made from the README (`tools/readme2tw.lua`) into `wiki/rigeda.html`, published by LuaTiddly
  (`tools/luatiddly/`) into `docs/`; the home page's Documentation cards link them.
* 2026-12-17: the website on GitHub Pages, https://rigeda.github.io/webforRigeda/ (rigeda/webforRigeda: the new home
  page from the mockup, with the hero image; published by its workflow on every push).
* 2026-12-17: the hero image, `images/hero.png` in rigeda/webforRigeda: rigeda's schematic editor (the biquad_tran
  schematic, the user's colors) and the waveform viewer (a 40 kHz sine and the output, stepping with the 1 MHz
  clock) on a mirror surface (`tools/mirror.lua`; sources in `images/hero-src`).
* 2026-12-17: switchcap moved to https://github.com/rigeda/switchcap (public, MIT); the waveform viewer's mouse
  checked by the user.
* 2026-12-17: component settings dialog; a component is its folder (no `abstracts`, any drawing or schematic
  placed, the netlisters' traversal lists); every file of a component in the project manager; README as steps
  with a tests section; MCP simulate_switchcap.
* 2026-12-17: background simulations (`rigeda.jobs`, Lanes); ngspice, switchcap and MCP simulate in the
  background; one switchcap command; application libraries.
* 2026-12-17: switchcap reset switches, transient (SCTRAN, SPICE and Lua input waveforms), derived transfer
  function test, the biquad example project; dark colors by default, printing in light colors.
* 2026-12-16 and before: see Plan.md (lua-gl port, the editor, buses and arrays, preferences, plugins, MCP server,
  ngspice, waveforms, switchcap for rigeda).
