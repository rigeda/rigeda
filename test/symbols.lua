-- Make component drawings (lua-gl .dia files) from a short description, with the headless lua-gl backend.
-- Used by makelib.lua (the test library) and by the tests (project symbols).
--
-- spec = {
--   rects = {{x1,y1,x2,y2}, ...},  ellipses = {{x1,y1,x2,y2}, ...},  lines = {{x1,y1,x2,y2}, ...},
--   pins = {{name=, x1,y1,x2,y2}, ...},      a line from x1,y1 to x2,y2 with the port named name at x2,y2
--   texts = {{x,y,format}, ...},             property texts (data.format)
-- }

local M = {}

local function canvas()
	if not package.loaded["lua-gl.guifw"] then
		package.loaded["lua-gl.guifw"] = require("lua-gl.guifw_headless")
	end
	local LGL = require("lua-gl")
	return assert(LGL.new{width = 400,height = 400,grid_x = 10,grid_y = 10,snapGrid = true})
end

-- The lua-gl save string of the drawing
function M.drawing(spec)
	local c = canvas()
	local objs = {}
	local function add(o)
		objs[#objs + 1] = assert(o)
		return o
	end
	for _,r in ipairs(spec.rects or {}) do
		add(c:drawObj("RECT",{{x = r[1],y = r[2]},{x = r[3],y = r[4]}}))
	end
	for _,r in ipairs(spec.ellipses or {}) do
		add(c:drawObj("ELLIPSE",{{x = r[1],y = r[2]},{x = r[3],y = r[4]}}))
	end
	for _,l in ipairs(spec.lines or {}) do
		add(c:drawObj("LINE",{{x = l[1],y = l[2]},{x = l[3],y = l[4]}}))
	end
	for _,p in ipairs(spec.pins or {}) do
		local o = add(c:drawObj("LINE",{{x = p[1],y = p[2]},{x = p[3],y = p[4]}}))
		local port = assert(c:addPort(p[3],p[4],o.id))
		port.name = p.name
	end
	for _,t in ipairs(spec.texts or {}) do
		local o = add(c:drawObj("TEXT",{{x = t[1],y = t[2]}},{text = t[3],format = t[3]}))
		assert(o.data.format == t[3],"lua-gl dropped the format field of the text data")
	end
	return c:save()
end

function M.write(file,spec)
	local f = assert(io.open(file,"wb"))
	f:write(M.drawing(spec))
	f:close()
end

return M
