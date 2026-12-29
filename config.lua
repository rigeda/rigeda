-- rigeda application configuration: the startup file. It lists the plugins to load (in this order) with their settings,
-- the colors and the other application settings.
-- Plugin paths are relative to this file. A user file <home>/.rigeda/config.lua overrides any of these keys; the plugin
-- manager (Plugins > Plugin manager) writes its plugin list there, so this file stays as shipped.
return {
	plugins = {											-- loaded in this order (after their requires)
		{name = "projectmanager", path = "plugins/projectmanager", settings = {
			openAtStart = true,							-- its window opens with the application
			checkReferences = true,						-- warn when a reference set is already used
			libraries = {								-- offered to every project; placing from one adds it
				{name = "basic", path = "libs/basic"},
				{name = "sheets", path = "libs/sheets"},
				{name = "ngspice", path = "plugins/ngspice/library"},	-- ngspice parts basic does not have
			},
		}},
		{name = "netlister", path = "plugins/netlister", settings = {}},
		-- ngspice: the ngspice_con program or its folder (default: ngspice_con on the PATH)
		{name = "ngspice", path = "plugins/ngspice", settings = {}},
		-- the waveform viewer: opens with the first simulation, adds the net of a selected wire or label
		{name = "waves", path = "plugins/waves", settings = {autoOpen = true, followSelection = true}},
		{name = "properties", path = "plugins/properties", settings = {}},
		{name = "instances", path = "plugins/instances", settings = {}},
		-- an annotator: a pin's annotation slot shows how many pins of other parts its net reaches
		{name = "connections", path = "plugins/connections", settings = {}},
		-- AI clients (Claude Code) control rigeda over HTTP on this computer; Tools > MCP server shows how to connect
		{name = "mcpserver", path = "plugins/mcpserver", settings = {port = 8765, autoStart = true}},
	},
	colors = {
		background = {30, 30, 36},
		grid = {70, 70, 80},
		wire = {80, 210, 80},
		component = {230, 110, 90},
		componentFill = {70, 60, 40},
		port = {110, 160, 255},
		text = {230, 230, 230},
		selection = {255, 80, 255},
	},
	grid = {x = 10, y = 10, snap = true, visible = true},
	text = {typeface = "Helvetica", size = 10},				-- the default text style of drawings
	junction = {shape = "ELLIPSE", size = 3},				-- wire junctions: ELLIPSE (dots) or RECT (squares), size 0: none
	canvas = {width = 900, height = 600},
	-- Paper: one database unit is mmPerUnit mm on paper (0.254: the 10 grid is 0.1 inch). The rulers and
	-- File > Print to scale use it. paper: A0..A5, LETTER, LEGAL, TABLOID (the print dialog can change it)
	-- colors: "light" prints with the Light scheme (white paper), "screen" with the colors on screen
	print = {mmPerUnit = 0.254, paper = "A4", landscape = true, colors = "light"},
	rulers = {visible = true, unit = "mm"},				-- unit: mm or inch
	-- The log: level = what is recorded in the log panel and rigeda.log (DEBUG, INFO, WARN, ERROR), lines = how many
	-- lines the panel keeps, panel = shown under the drawing (View > Log panel), height = its height in pixels
	log = {level = "INFO", lines = 5000, panel = true, height = 160},
	defaults = {pathMode = "relative", componentMode = "linked"},	-- for libraries added to a project
	-- trustedLibraries = {"C:/libs/mylib"},	-- folders whose library.lua (the library's code) runs without asking;
	--											the libraries under the rigeda folder always run. The GUI asks and adds
	--											to this list in the user file
}
