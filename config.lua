-- rigeda application configuration.
-- Plugin paths are relative to this file. A user file <home>/.rigeda/config.lua overrides any of these keys.
return {
	plugins = {											-- loaded in this order (after their requires)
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
	canvas = {width = 900, height = 600},
	defaults = {pathMode = "relative", componentMode = "linked"},	-- for libraries added to a project
}
