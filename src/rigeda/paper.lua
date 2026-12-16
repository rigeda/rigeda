-- Paper: the scale of a drawing on paper, the rulers and printing to scale.
--
-- One database unit is config.print.mmPerUnit mm on paper (default 0.254: the 10 unit grid is 2.54 mm, 0.1 inch;
-- at zoom 1:1 a 96 dpi screen then shows about the real size). The rulers of the main window and Print to scale use
-- this scale, so what the rulers say is what the paper shows.
--
-- The ruler origin of a document (default 0,0) is where the rulers read 0; x grows to the right and y downwards, as
-- on paper. It is kept in the schematic (sch.data.paper.origin). Print to scale puts the origin at the paper's top
-- left corner when it is set (so a sheet frame from a library, with the origin on its corner, prints on the paper's
-- edges); otherwise the drawing is centered on the page.
--
--   paper.SIZES                       {A4 = {210, 297}, ...} portrait sizes in mm
--   paper.scale()                     mm per database unit
--   paper.origin(sch)                 x, y and whether it was set
--   paper.setOrigin(sch, x, y)        nil x: back to 0,0
--   paper.toPaper(sch, x, y)          database coordinates -> mm from the origin (y downwards)
--   paper.bounds(items)               xmin, ymin, xmax, ymax of editor selection items
--   paper.steps(mmPerPixel, unitMM)   the ruler's minor and labelled steps (in mm) for a zoom
--   paper.size(name, landscape)       width, height in mm
--   paper.setPaper(sch, name, landscape)   the paper of the schematic for Print to scale (a sheet frame's library sets
--                                     it), instead of the configuration's; nil name: the configuration's again
--   paper.printOptions(sch, cnvobj)   the options for cnvobj:doprint at scale, and a warning when the drawing does
--                                     not fit on the paper

local ipairs = ipairs
local math = math
local string = string
local require = require

local M = {}
package.loaded[...] = M
_ENV = M

SIZES = {
	A0 = {841,1189},A1 = {594,841},A2 = {420,594},A3 = {297,420},A4 = {210,297},A5 = {148,210},
	LETTER = {215.9,279.4},LEGAL = {215.9,355.6},TABLOID = {279.4,431.8},
}

local function cfg()
	local c = require("rigeda").config
	return c.print or {}
end

function scale()
	return cfg().mmPerUnit or 0.254
end

function size(name,landscape)
	local s = SIZES[(name or "A4"):upper()] or SIZES.A4
	if landscape then
		return s[2],s[1]
	end
	return s[1],s[2]
end

local function store(sch)
	sch.data = sch.data or {}
	sch.data.paper = sch.data.paper or {}
	return sch.data.paper
end

function origin(sch)
	local o = sch and sch.data and sch.data.paper and sch.data.paper.origin
	if o then
		return o[1],o[2],true
	end
	return 0,0,false
end

function setPaper(sch,name,landscape)
	local p = store(sch)
	p.size = name
	p.landscape = name and landscape or nil
	sch.dirty = true
end

function setOrigin(sch,x,y)
	local p = store(sch)
	if x then
		p.origin = {x,y}
	else
		p.origin = nil
	end
	sch.dirty = true
end

function toPaper(sch,x,y)
	local ox,oy = origin(sch)
	local s = scale()
	return (x-ox)*s,(oy-y)*s
end

-- The bounds of the points of editor selection items (instances, objects, labels, texts, wires)
function bounds(items)
	local xmin,ymin,xmax,ymax = math.huge,math.huge,-math.huge,-math.huge
	local function add(x,y)
		if x < xmin then xmin = x end
		if x > xmax then xmax = x end
		if y < ymin then ymin = y end
		if y > ymax then ymax = y end
	end
	local function obj(o)
		for i = 1,#o.x do
			add(o.x[i],o.y[i])
		end
	end
	for _,it in ipairs(items or {}) do
		if it.kind == "instance" then
			for _,o in ipairs(it.inst:shapes()) do
				if o.shape ~= "TEXT" then obj(o) end
			end
		elseif it.obj then
			obj(it.obj)
		elseif it.node then
			local function walk(n)
				if n.id then
					obj(n)
				else
					for _,m in ipairs(n) do walk(m) end
				end
			end
			walk(it.node)
		elseif it.conn then
			for _,s in ipairs(it.conn.segments) do
				add(s.start_x,s.start_y)
				add(s.end_x,s.end_y)
			end
		end
	end
	if xmin == math.huge then
		return nil
	end
	return xmin,ymin,xmax,ymax
end

-- The ruler steps for mmPerPixel (mm on paper per screen pixel) in a unit of unitMM mm (1: mm, 25.4: inch): the
-- minor tick step at least 5 pixels apart and the labelled step at least 60 pixels apart, both 1, 2 or 5 times a
-- power of ten of the unit, the minor dividing the labelled one. Returned in mm
function steps(mmPerPixel,unitMM)
	unitMM = unitMM or 1
	local function nice(minMM)
		local u = minMM/unitMM
		local p = 10^math.floor(math.log(u,10))
		for _,m in ipairs{1,2,5,10} do
			if m*p >= u - 1e-12 then
				return m*p*unitMM
			end
		end
	end
	local label = nice(60*mmPerPixel)
	local minor = nice(5*mmPerPixel)
	-- the minor step must divide the labelled one
	for _,d in ipairs{10,5,2,1} do
		if label/d >= minor - 1e-9 then
			minor = label/d
			break
		end
	end
	return minor,label
end

-- A number for a ruler label: no trailing zeros
function label(v)
	local s = string.format("%.3f",v):gsub("0+$",""):gsub("%.$","")
	if s == "-0" then s = "0" end
	return s
end

function printOptions(sch,cnvobj)
	local c = cfg()
	local s = scale()
	local p = sch and sch.data and sch.data.paper or {}
	local landscape = c.landscape ~= false
	local name = c.paper or "A4"
	if p.size then
		name,landscape = p.size,p.landscape and true or false
	end
	local pw,ph = size(name,landscape)
	local opts = {mmPerUnit = s,paper = name,landscape = landscape}
	opts.paperW,opts.paperH = size(name,false)
	local ox,oy,set = origin(sch)
	local xmin,ymin,xmax,ymax = cnvobj:drawingExtent()
	local warning
	if set then
		opts.area = {xmin = ox,ymax = oy,xmax = ox + pw/s,ymin = oy - ph/s}
		if xmin and (xmin < ox or ymax > oy or xmax > opts.area.xmax or ymin < opts.area.ymin) then
			warning = "Parts of the drawing are outside the "..name.." paper whose top left corner is the ruler origin"
		end
	elseif xmin then
		local w,h = (xmax-xmin)*s,(ymax-ymin)*s
		if w > pw or h > ph then
			warning = string.format("The drawing is %.0f x %.0f mm: it does not fit on %s %s (%.0f x %.0f mm). "..
				"Choose a larger paper, or Print fit to page",w,h,name,landscape and "landscape" or "portrait",pw,ph)
		end
	end
	return opts,warning
end

return M
