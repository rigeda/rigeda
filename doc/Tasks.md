# rigeda tasks

A stack: the top task is the next one. Add new tasks where they belong in the order; when a task is done, move it
to **Done** with the date. The design behind the tasks is in [Plan.md](Plan.md).

## Stack

1. **Docs**: publish `wiki/rigeda.html` (TiddlyWiki Classic) with LuaTiddly, with its own rigeda configuration and
   template, and link it from the site's Documentation section (today it links the README).
2. **DNS**: point rigeda.org at GitHub Pages (the user: A records to GitHub Pages; then the site gets a CNAME file
   with rigeda.org and the custom domain is set in the repository's Pages settings).
3. **Windows package**: many2one bundles the Lua, srlua makes the exe (with the app icon), Inno Setup the
   installer. rigeda needs a rule for its application folder when it runs bundled. Ship Lanes (`lanes.lua`,
   `lanes_core.dll`).
4. **Linux package**.
5. **Plots on the schematic**: a plot placed like a component, resizable, optionally attached to a net (by its wire)
   as a probe and redrawn after every simulation (Plan 20).
6. **Calculator plugin**: post-processing of waveforms on the plot object (`plugins/waves/plot.lua`).
7. **Hierarchy editor plugin**: per simulation setup and per instance (by the path of instance ids), which file of
   a component details it; overrides the netlisters' traversal lists (Plan 21).

## For the user to try

* The dialogs: Add a library (with and without a project), Component settings, Open in the system's program, Add a
  file.

## Not doing

* File > Save as symbol (not needed now).
* A text editor in rigeda (better text editors exist; text files open in the system's program).
* Matching `filter.lua`'s formula: its C2 differs from the circuit's K6*C2, known and accepted. switchcap is right
  for the circuit given.

## Done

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
