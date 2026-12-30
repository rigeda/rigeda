-- Make the sheets library libs/sheets: drawing frames with zones and a title block, ANSI A (11 x 8.5 in) and
-- ANSI B (17 x 11 in), landscape, at the default scale (config print.mmPerUnit 0.254: 100 units are an inch).
-- Run from tools/: lua makesheets.lua [preview folder]
-- The drawing's (0,0) is the paper's top left corner (lua-gl's y grows upwards, so the paper is below it). The frame
-- is MARGIN units inside the paper's edge; libs/sheets/library.lua (the library's code, written by hand) relies on
-- it to find the paper's corner.
require("submodsearcher")
local files = require("rigeda.files")
local data = require("rigeda.data")
local symbols = require("symbols")

local LIB = "../libs/sheets"
local PREVIEW = arg[1]
local MARGIN,STRIP = 25,25		-- frame inside the paper edge; the zone strip between the frame and the inner border

local SHEETS = {
	SheetA = {description = "ANSI A sheet (11 x 8.5 in, letter landscape) with a title block",size = "A",
		paper = "LETTER",w = 1100,h = 850,cols = 4,rows = 3},
	SheetB = {description = "ANSI B sheet (17 x 11 in, tabloid landscape) with a title block",size = "B",
		paper = "TABLOID",w = 1700,h = 1100,cols = 8,rows = 4},
}

local function sheet(s)
	local W,H = s.w,s.h
	local o,i = MARGIN,MARGIN + STRIP	-- frame and inner border distances from the edge
	-- The frame and the inner border: the zone strip between them as four thin rectangles (their edges draw both
	-- borders). A click inside the strip (or the title block) selects the sheet; the drawing area inside the inner
	-- border is no shape of the sheet's, so a click there selects what is drawn
	local spec = {rects = {
		{o,-o,W-o,-i},{o,-(H-i),W-o,-(H-o)},		-- top and bottom
		{o,-i,i,-(H-i)},{W-i,-i,W-o,-(H-i)},		-- left and right
	},lines = {},texts = {},labels = {}}
	-- Zones: numbers along the top and bottom, letters along the sides
	local cw,rh = (W-2*i)/s.cols,(H-2*i)/s.rows
	for c = 1,s.cols do
		local x = i + c*cw
		if c < s.cols then
			spec.lines[#spec.lines + 1] = {x,-o,x,-i}
			spec.lines[#spec.lines + 1] = {x,-(H-i),x,-(H-o)}
		end
		local cx = i + (c-0.5)*cw - 3
		spec.labels[#spec.labels + 1] = {cx,-(o+18),tostring(c)}
		spec.labels[#spec.labels + 1] = {cx,-(H-o-7),tostring(c)}
	end
	for r = 1,s.rows do
		local y = i + r*rh
		if r < s.rows then
			spec.lines[#spec.lines + 1] = {o,-y,i,-y}
			spec.lines[#spec.lines + 1] = {W-i,-y,W-o,-y}
		end
		local cy = -(i + (r-0.5)*rh) - 4
		local letter = string.char(64 + r)
		spec.labels[#spec.labels + 1] = {o+8,cy,letter}
		spec.labels[#spec.labels + 1] = {W-i+8,cy,letter}
	end
	-- Title block: 450 wide, 5 rows of 25 in the bottom right corner of the inner border
	local bw,rowH,rows = 450,25,5
	local x1,x2 = W-i-bw,W-i
	local yb = -(H-i)				-- bottom
	local yt = yb + rows*rowH		-- top
	local xm = x1 + bw/2
	spec.rects[#spec.rects + 1] = {x1,yt,x2,yb}
	for r = 1,rows-1 do
		spec.lines[#spec.lines + 1] = {x1,yb + r*rowH,x2,yb + r*rowH}
	end
	spec.lines[#spec.lines + 1] = {xm,yb,xm,yb + 2*rowH}
	local function row(n) return yt - n*rowH + 8 end	-- the text baseline of row n (1 at the top)
	spec.texts[#spec.texts + 1] = {x1+6,row(1),"Title: $(TITLE)"}
	spec.texts[#spec.texts + 1] = {x1+6,row(2),"Project: $(PROJECT)"}
	spec.texts[#spec.texts + 1] = {x1+6,row(3),"Schematic: $(SCHEMATIC)"}
	spec.texts[#spec.texts + 1] = {x1+6,row(5),"Author: $(AUTHOR)"}
	spec.labels[#spec.labels + 1] = {xm+6,row(5),"Size "..s.size}
	spec.texts[#spec.texts + 1] = {xm+80,row(5),"Rev: $(REVISION)"}
	spec.texts[#spec.texts + 1] = {x1+6,row(4),"Created: $(CREATED)"}
	spec.texts[#spec.texts + 1] = {xm+6,row(4),"Modified: $(MODIFIED)"}
	-- Blocking rectangles: the inner border keeps the wires inside the drawing area (out of the zone strip), the title
	-- block keeps them off it
	spec.blocking = {{i,-i,W-i,-(H-i)},{x1,yt,x2,yb}}
	return spec
end

local AUTO = "Filled in by the sheets library"
local PROPERTIES = {
	{name = "TITLE",default = "",visible = true,format = "Title: $(TITLE)",description = "Title of the drawing"},
	{name = "AUTHOR",default = "",visible = true,format = "Author: $(AUTHOR)",description = "Who drew it"},
	{name = "REVISION",default = "A",visible = true,format = "Rev: $(REVISION)",description = "Revision"},
	{name = "PROJECT",default = "",visible = true,format = "Project: $(PROJECT)",description = AUTO..": the project"},
	{name = "SCHEMATIC",default = "",visible = true,format = "Schematic: $(SCHEMATIC)",description = AUTO..": the schematic"},
	{name = "CREATED",default = "",visible = true,format = "Created: $(CREATED)",description = AUTO..": the schematic's creation date"},
	{name = "MODIFIED",default = "",visible = true,format = "Modified: $(MODIFIED)",description = AUTO..": the date it was last saved"},
}

assert(files.mkdirs(LIB))
local names = {}
for n in pairs(SHEETS) do names[#names + 1] = n end
table.sort(names)
for _,n in ipairs(names) do
	local s = SHEETS[n]
	local dir = LIB.."/"..n
	files.removeTree(dir)
	assert(files.mkdirs(dir))
	assert(data.save(dir.."/component.lua",{
		description = s.description,
		paper = s.paper,
		landscape = true,
		margin = MARGIN,
		pins = {},
		properties = PROPERTIES,
		representations = {{name = "sheet",file = "sheet.dia"}},
		default = "sheet",
	},"rigeda component (sheets library: read by libs/sheets/library.lua)"))
	local spec = sheet(s)
	symbols.write(dir.."/sheet.dia",spec)
	if PREVIEW then
		files.mkdirs(PREVIEW)
		local cnv = symbols.canvas(spec)
		local attr = cnv.getDefVisualAttr(6)
		attr.align = cnv.GRAPHICS.BASE_LEFT
		cnv.setDefVisualAttr(attr,6)
		cnv.viewPort = {xmin = -20,ymin = -s.h-20,xmax = s.w+20}
		local GUIFW = require("lua-gl.guifw")
		local ctx = GUIFW.newContext(s.w+40,s.h+40)
		require("lua-gl.render").render(cnv,ctx)
		local f = assert(io.open(PREVIEW.."/"..n..".svg","w"))
		f:write(GUIFW.toSVG(ctx))
		f:close()
	end
end
print("Made "..LIB..": "..table.concat(names," "))
