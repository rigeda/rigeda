-- rigeda component (sheets library: read by libs/sheets/library.lua)
return {
	default = "sheet",
	description = "ANSI B sheet (17 x 11 in, tabloid landscape) with a title block",
	landscape = true,
	margin = 25,
	paper = "TABLOID",
	pins = {},
	properties = {
		{
			default = "",
			description = "Title of the drawing",
			format = "Title: $(TITLE)",
			name = "TITLE",
			visible = true,
		},
		{
			default = "",
			description = "Who drew it",
			format = "Author: $(AUTHOR)",
			name = "AUTHOR",
			visible = true,
		},
		{
			default = "A",
			description = "Revision",
			format = "Rev: $(REVISION)",
			name = "REVISION",
			visible = true,
		},
		{
			default = "",
			description = "Filled in by the sheets library: the project",
			format = "Project: $(PROJECT)",
			name = "PROJECT",
			visible = true,
		},
		{
			default = "",
			description = "Filled in by the sheets library: the schematic",
			format = "Schematic: $(SCHEMATIC)",
			name = "SCHEMATIC",
			visible = true,
		},
		{
			default = "",
			description = "Filled in by the sheets library: the schematic's creation date",
			format = "Created: $(CREATED)",
			name = "CREATED",
			visible = true,
		},
		{
			default = "",
			description = "Filled in by the sheets library: the date it was last saved",
			format = "Modified: $(MODIFIED)",
			name = "MODIFIED",
			visible = true,
		},
	},
	representations = {
		{
			file = "sheet.dia",
			name = "sheet",
		},
	},
}
