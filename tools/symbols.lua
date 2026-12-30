-- Make component drawings (lua-gl .dia files) from a short description, with the headless lua-gl backend.
-- Used by tools/makebasic.lua (the basic library), test/makelib.lua (the test library) and the tests.
-- Coordinates are lua-gl's: y grows downwards. Port ends should be on the grid (10).
--
-- spec = {
--   rects = {{x1,y1,x2,y2}, ...},  ellipses = {{x1,y1,x2,y2}, ...},  lines = {{x1,y1,x2,y2}, ...},
--   filledRects = {...}, filledEllipses = {...},
--   polys = {{x1,y1,x2,y2,x3,y3,...}, ...},  lines through the points
--   arcs = {{x1,y1,x2,y2,sx,sy,ex,ey}, ...},  arc of the ellipse in the rectangle x1,y1,x2,y2 from the angle of sx,sy
--                                             to the angle of ex,ey (as lua-gl draws them)
--   pins = {{name=, x1,y1,x2,y2}, ...},      a line from x1,y1 to x2,y2 with the port named name at x2,y2 (the line
--                                             is the pin graphic; the name is not shown: port.nameHidden)
--   blocking = {{x1,y1,x2,y2}, ...},         blocking rectangles (the routers keep wires out; they may end on an edge)
--   drawingAreas = {{x1,y1,x2,y2}, ...},     rectangles whose inside is the drawing's, not the part's (a sheet's
--                                             inner border: data.drawingArea; a click there does not select the part)
--   texts = {{x,y,format}, ...},             property texts (data.format)
--   labels = {{x,y,text}, ...},              fixed texts
--   slots = {{x,y,n[,pin]}, ...},            annotation slots: of the part, or of the pin named pin (doc/Plan.md 23)
-- }
-- The graphics (all but the property texts) are grouped, and that group with the property texts.

local M = {}

local function canvas()
	if not package.loaded["lua-gl.guifw"] then
		package.loaded["lua-gl.guifw"] = require("lua-gl.guifw_headless")
	end
	local LGL = require("lua-gl")
	return assert(LGL.new{width = 400,height = 400,grid_x = 10,grid_y = 10,snapGrid = false})
end

-- The canvas with the drawing
function M.canvas(spec)
	local c = canvas()
	local function add(o,msg)
		return assert(o,msg)
	end
	local function boxes(list,shape)
		for _,r in ipairs(list or {}) do
			add(c:drawObj(shape,{{x = r[1],y = r[2]},{x = r[3],y = r[4]}}))
		end
	end
	boxes(spec.rects,"RECT")
	for _,r in ipairs(spec.drawingAreas or {}) do
		add(c:drawObj("RECT",{{x = r[1],y = r[2]},{x = r[3],y = r[4]}},{drawingArea = true}))
	end
	boxes(spec.filledRects,"FILLEDRECT")
	boxes(spec.ellipses,"ELLIPSE")
	boxes(spec.filledEllipses,"FILLEDELLIPSE")
	boxes(spec.lines,"LINE")
	boxes(spec.blocking,"BLOCKINGRECT")
	for _,p in ipairs(spec.polys or {}) do
		for i = 1,#p-3,2 do
			add(c:drawObj("LINE",{{x = p[i],y = p[i+1]},{x = p[i+2],y = p[i+3]}}))
		end
	end
	for _,a in ipairs(spec.arcs or {}) do
		add(c:drawObj("ARC",{{x = a[1],y = a[2]},{x = a[3],y = a[4]},{x = a[5],y = a[6]},{x = a[7],y = a[8]}}))
	end
	for _,p in ipairs(spec.pins or {}) do
		local o = add(c:drawObj("LINE",{{x = p[1],y = p[2]},{x = p[3],y = p[4]}},{pinGraphic = true}))
		local port = assert(c:addPort(p[3],p[4],o.id))
		port.name = p.name
		port.nameHidden = true
	end
	for _,t in ipairs(spec.texts or {}) do
		local o = add(c:drawObj("TEXT",{{x = t[1],y = t[2]}},{text = t[3],format = t[3]}))
		assert(o.data.format == t[3],"lua-gl dropped the format field of the text data")
	end
	for _,sl in ipairs(spec.slots or {}) do
		local slot = {n = sl[3],attach = sl[4] and {kind = "pin",pin = sl[4]} or {kind = "drawing"}}
		add(c:drawObj("TEXT",{{x = sl[1],y = sl[2]}},{text = "<"..(sl[4] and (sl[4]..".") or "")..sl[3]..">",format = "",
			slot = slot}))
	end
	for _,t in ipairs(spec.labels or {}) do
		add(c:drawObj("TEXT",{{x = t[1],y = t[2]}},{text = t[3]}))
	end
	-- The groups: the graphics (shapes, pins, blocking rectangles, fixed texts) in a group, which is grouped with the
	-- property texts: a click selects the whole, the next one the graphics or the property text clicked
	local graphics,texts = {},{}
	for _,o in ipairs(c.drawn.obj) do
		if o.shape == "TEXT" and o.data and o.data.format then
			texts[#texts + 1] = o
		else
			graphics[#graphics + 1] = o
		end
	end
	if #graphics > 1 then
		c:groupObjects(graphics)
	end
	if #graphics > 0 and #texts > 0 then
		c:groupObjects({graphics[1],table.unpack(texts)})
	end
	return c
end

-- The lua-gl save string of the drawing
function M.drawing(spec)
	return M.canvas(spec):save()
end

function M.write(file,spec)
	local f = assert(io.open(file,"wb"))
	f:write(M.drawing(spec))
	f:close()
end

return M
