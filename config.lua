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
			},
		}},
		{name = "properties", path = "plugins/properties", settings = {}},
		{name = "example", path = "plugins/example", settings = {}},
	},
	colors = {
		background = {255, 255, 255},
		grid = {200, 200, 200},
		wire = {0, 120, 0},
		component = {160, 0, 0},
		componentFill = {255, 255, 200},
		port = {0, 0, 160},
		text = {0, 0, 0},
		selection = {255, 0, 255},
	},
	grid = {x = 10, y = 10, snap = true, visible = true},
	text = {typeface = "Helvetica", size = 10},				-- the default text style of drawings
	junction = {shape = "ELLIPSE", size = 3},				-- wire junctions: ELLIPSE (dots) or RECT (squares), size 0: none
	canvas = {width = 900, height = 600},
	defaults = {pathMode = "relative", componentMode = "linked"},	-- for libraries added to a project
	-- trustedLibraries = {"C:/libs/mylib"},	-- folders whose library.lua (the library's code) runs without asking;
	--											the libraries under the rigeda folder always run. The GUI asks and adds
	--											to this list in the user file
}
