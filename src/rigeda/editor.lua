-- Editing the open schematic with the mouse and keys. It works through lua-gl's canvas events and hooks, so it is the
-- same with the wx GUI and headless (tests send mouse events to the headless canvas).
--
--   editor.attach()                 start (once): canvas hooks and event listeners
--   editor.key(name)                a command: "delete", "rotate", "rotateBack", "flipH", "flipV", "escape", "undo",
--                                   "redo", "wire" (wire mode), "select" (select mode), "copy", "cut", "paste",
--                                   "panLeft", "panRight", "panUp", "panDown" (an eighth of the view; with "Big": half).
--                                   Returns true if it was used
--   editor.pan(fx, fy), panBy(dx, dy)  move the view by parts of its size (screen directions) or database units. The
--                                   middle mouse button drags the view, in any mode
--   editor.clipboard                the last copied clip (Schematic:copy); it stays when another schematic is opened
--   editor.place(lib, comp, rep)    place interactively: the instance follows the mouse until a click
--   editor.startLabel(name)         the next click puts a net label (kind "port" starts the port tool: startPin)
--   editor.startDraw(shape[, opts]) draw mode: each press starts a lua-gl shape (LINE, RECT, FILLEDRECT, BLOCKINGRECT,
--                                   ELLIPSE, FILLEDELLIPSE, ARC, FILLEDARC, IMAGE), drawn with the next clicks.
--                                   opts.data: the data of each object drawn (a table copied for each, or a function
--                                   giving it); opts.onDrawn(obj): called for each when it is drawn (in its undo step)
--   editor.startText(text)          the next click puts a text (in a drawing, a text with $(...) is a property text)
--   editor.startSlot([attach])      the next click puts an annotation slot, attached to what it is put on (a pin, the
--                                   net of a wire, a part, else the drawing) or to attach (doc/Plan.md 23; a string:
--                                   the pin named so); the next free number there (rigeda.annotators fills them)
--   editor.startPin(name)           pin mode (drawings only): each click puts a port named name with the pin graphic
--                                   of the settings (config.pin: a pin line, a square, ... or none: on the shape
--                                   clicked); a name ending in a number counts up. R turns the pin line
--   editor.pinSettings()            the pin graphic settings, with their defaults; editor.turnPin() turns the line
--   editor.router                   the wire router: "manual" (default), "orthogonal", "guided" or "auto"
--   editor.selection                the selected items: {kind="instance", inst=} | {kind="text", obj=, inst=} (a
--                                   property text) | {kind="part", obj=, inst=} (another shape of an instance) |
--                                   {kind="group", node=, inst=} (a node of a group tree: a sub group of an instance,
--                                   or a group of shapes of no instance) | {kind="label", obj=} |
--                                   {kind="wire", conn=, seg=<index>} |
--                                   {kind="object", obj=} (a shape of no instance: drawings, notes on a schematic)
--   editor.startMove(kind)          the move ("move": wires stay, connections break) or drag ("drag": wires follow)
--                                   tool: the selection, or each item clicked, follows the mouse until a click
--   editor.mode                     "select", "wire", "label", "draw", "text", "pin", "move", "drag"
--   editor.busy()                   true while an operation or a mode other than select is on
--   editor.showContextMenu          set by the GUI: function(inst, items) to show the right click menu of an instance
--
-- Texts that keep a point of their own (net labels, net slots, a probe: data.anchor) move alone and the point stays:
-- a leader line joins them (Schematic:leaders). Moved with a wire or a port the point is on, the point goes with it.
--
-- Mouse in select mode: a click selects what is under the mouse (hits: the closest first): the whole of its group (an
-- instance is a group); clicking again on the selection selects the next part down the group tree toward the shape
-- clicked (a sub group, then the shape), after the deepest part the next thing under the mouse (another part, a wire
-- ...), and after the last the first again. Ctrl adds or removes. Pressing on the
-- selection and moving drags exactly what is selected (wires stay connected); releasing drops it.
-- A single selected shape of no instance (a rectangle, an ellipse, an arc, a line, a plot) shows its resize handles:
-- pressing on one and moving resizes the shape (snapped to the grid); releasing ends it, as one undo step.
-- During a drag or a placement, rotate and flip turn the items around the mouse.

local ipairs = ipairs
local type = type
local table = table
local math = math
local tostring = tostring
local tonumber = tonumber
local require = require
local pcall = pcall
local next = next
local tu = require("tableUtils")

local M = {}
package.loaded[...] = M
_ENV = M

local R = require("rigeda")

selection = {}
clipboard = nil
mode = "select"
router = "manual"
drawShape = nil		-- the shape of draw mode
local drawOpts			-- its options (startDraw)
showContextMenu = nil	-- set by the GUI
local op		-- the operation in progress: {depth=, undoCount=, endOnRelease=, items=, onEnd=, rotatable=}
local press	-- {x=, y=} where button 1 went down (select mode, no operation)
local labelSpec	-- {name=, kind=} in label mode
local skipRightRelease

local function sch()
	return R.schematic()
end

local function cnv()
	local s = sch()
	return s and s.cnvobj
end

------------------------------------------------------------------------------------------------------------------------
-- Selection

local function same(a,b)
	if a.kind ~= b.kind then
		return false
	end
	if a.kind == "instance" then
		return a.inst == b.inst
	elseif a.kind == "wire" then
		return a.conn == b.conn and a.seg == b.seg
	elseif a.kind == "group" then
		return a.node == b.node
	end
	return a.obj == b.obj
end

-- The lua-gl objects of a selection item (none for a wire)
local function itemObjects(it)
	if it.kind == "instance" then
		return it.inst:shapes()
	elseif it.kind == "group" then
		return cnv():getNodeObjects(it.node)
	elseif it.obj then
		return {it.obj}
	end
	return {}
end

-- The node of a group tree that a selection item is (an instance: the top of its group)
local function itemNode(it)
	if it.kind == "group" then
		return it.node
	elseif it.kind == "instance" then
		local first = it.inst:shapes()[1]
		return first and cnv():getGroupPath(first)[1]
	end
	return it.obj
end

local function isLabel(o)
	return o.shape == "TEXT" and type(o.data) == "table" and (o.data.label or o.data.hierPort) and true
end

-- The selection item of a node of a group tree (or of an object of no group)
local function itemOf(node)
	local s,c = sch(),cnv()
	local leaf = node.id and node or c:getNodeObjects(node)[1]
	if not leaf then return end
	local inst = s:instanceOfObject(leaf)
	if inst then
		if node == c:getGroupPath(leaf)[1] then
			return {kind = "instance",inst = inst}
		elseif not node.id then
			return {kind = "group",node = node,inst = inst}
		elseif node.shape == "TEXT" and type(node.data) == "table" and node.data.format then
			return {kind = "text",obj = node,inst = inst}
		end
		return {kind = "part",obj = node,inst = inst}
	end
	if not node.id then
		return {kind = "group",node = node}
	elseif isLabel(node) then
		return {kind = "label",obj = node}
	end
	return {kind = "object",obj = node}
end

local function indexOf(item)
	for i,s in ipairs(selection) do
		if same(s,item) then
			return i
		end
	end
end

-- The shape whose resize handles show: the only selected item, a shape of no instance that has handles
local function resizable()
	local c = cnv()
	local s = #selection == 1 and selection[1]
	if c and s and s.kind == "object" and c:checkObj(s.obj) and #(c:getHandles(s.obj) or {}) > 0 then
		return s.obj
	end
end

-- Show the selection with the selection color
function highlight()
	local c = cnv()
	if not c then return end
	c:clearHighlights()
	local color = R.config.colors.selection
	local ro = resizable()
	c.handles = ro and {ro} or nil
	local hm = c.viewOptions.handleMarker
	if ro and hm and type(color) == "table" and (hm.color[1] ~= color[1] or hm.color[2] ~= color[2] or hm.color[3] ~= color[3]) then
		-- a new table: lua-gl keeps the drawing attributes per table
		c.viewOptions.handleMarker = {color = {color[1],color[2],color[3]},size = hm.size}
	end
	for _,s in ipairs(selection) do
		if s.kind == "wire" then
			local seg = s.conn.segments[s.seg]
			if seg then
				c:highlight(seg,color)
			end
		else
			for _,o in ipairs(itemObjects(s)) do
				c:highlight(o,color)
			end
		end
	end
	c:refresh()
end

local function changed()
	highlight()
	R.events.emit("selectionChanged",sch(),selection)
end

-- Select these items (as editor.selection lists them; nil: none): highlights them and sends selectionChanged
function select(items)
	selection = items or {}
	changed()
end

-- Select nothing
function clearSelection()
	if #selection > 0 then
		select({})
	end
end

-- Drop selected items that no longer exist (after undo, redo, deletion)
local function validate()
	local c = cnv()
	local keep = {}
	for _,s in ipairs(selection) do
		local ok
		if s.kind == "instance" then
			ok = s.inst:alive() and s.inst.schematic == sch()
		elseif s.kind == "wire" then
			ok = c and c:checkConn(s.conn) and s.conn.segments[s.seg] ~= nil
		elseif s.kind == "group" then
			-- the node must still be in its group tree
			local leaf = c and c:getNodeObjects(s.node)[1]
			ok = leaf and c:checkObj(leaf) and tu.inArray(c:getGroupPath(leaf),s.node) and true
		else
			ok = c and c:checkObj(s.obj)
		end
		if ok then
			keep[#keep + 1] = s
		end
	end
	selection = keep
	changed()
end

local function segDist(x1,y1,x2,y2,px,py)
	local dx,dy = x2-x1,y2-y1
	local l2 = dx*dx + dy*dy
	local t = l2 > 0 and math.max(0,math.min(1,((px-x1)*dx + (py-y1)*dy)/l2)) or 0
	return math.sqrt((px-(x1+t*dx))^2 + (py-(y1+t*dy))^2)
end
-- What is under the mouse at x,y (the candidates of a click): what lua-gl finds there (getObjFromXY: on a line or an
-- edge, inside a text, a filled shape, a picture or a blocking rectangle) and the wire segments near it
-- (getConnFromXY), each as the top of its group tree: an instance, a group, a label, a shape, or a wire segment (each
-- top once). The closest first (the distance to a line or an edge; inside an area 0); of equal ones texts, then
-- shapes, blocking rectangles, wires. Each item has leaf = the shape there (clicks walk down the group tree to it).
-- {} if nothing
function hits(x,y)
	local c = cnv()
	if not sch() or not c then return {} end
	local list = {}
	for _,o in ipairs(c:getObjFromXY(x,y) or {}) do
		local d = 0
		if o.shape == "LINE" then
			d = segDist(o.x[1],o.y[1],o.x[2],o.y[2],x,y)
		elseif o.shape == "RECT" then
			local x1,y1,x2,y2 = o.x[1],o.y[1],o.x[2],o.y[2]
			d = math.min(segDist(x1,y1,x2,y1,x,y),segDist(x2,y1,x2,y2,x,y),segDist(x2,y2,x1,y2,x,y),
				segDist(x1,y2,x1,y1,x,y))
		end
		list[#list + 1] = {obj = o,d = d,rank = o.shape == "TEXT" and 1 or o.shape == "BLOCKINGRECT" and 3 or 2}
	end
	local conns,info = c:getConnFromXY(x,y)
	for i,cn in ipairs(conns or {}) do
		for _,k in ipairs(info and info[i] and info[i].seg or {}) do
			local sg = cn.segments[k]
			if sg then
				list[#list + 1] = {conn = cn,seg = k,d = segDist(sg.start_x,sg.start_y,sg.end_x,sg.end_y,x,y),rank = 4}
			end
		end
	end
	table.sort(list,function(a,b)
		if a.d ~= b.d then return a.d < b.d end
		return a.rank < b.rank
	end)
	local out,seen = {},{}
	for _,e in ipairs(list) do
		if e.conn then
			out[#out + 1] = {kind = "wire",conn = e.conn,seg = e.seg}
		else
			local top = c:getGroupPath(e.obj)[1]
			if top and not seen[top] then
				seen[top] = true
				local it = itemOf(top)
				if it then
					it.leaf = e.obj
					out[#out + 1] = it
				end
			end
		end
	end
	return out
end

-- What a first click at x,y selects: the first of what is under the mouse (hits), or nil
function hit(x,y)
	return hits(x,y)[1]
end

-- The next item a click on the selection selects (the selection is sel, one of the candidates under the mouse,
-- hits): down the group tree of its candidate toward the shape there, after the deepest the next candidate (its top),
-- after the last the first. nil when sel is none of them
local function nextHit(list,sel)
	local c = cnv()
	local selNode = sel.kind ~= "wire" and itemNode(sel)
	for k,h in ipairs(list) do
		if h.kind == "wire" then
			if same(h,sel) then
				return list[k % #list + 1]
			end
		elseif selNode then
			local path = c:getGroupPath(h.leaf)
			for d,node in ipairs(path) do
				if node == selNode then
					if path[d + 1] then
						local it = itemOf(path[d + 1])
						if it then it.leaf = h.leaf return it end
					end
					return list[k % #list + 1]
				end
			end
		end
	end
end

-- The items fully inside the rectangle x1,y1,x2,y2: instances (all their shapes but texts inside), labels, shapes of
-- no instance and wire segments
function itemsInRect(x1,y1,x2,y2)
	local s,c = sch(),cnv()
	local out = {}
	if not s then return out end
	x1,x2 = math.min(x1,x2),math.max(x1,x2)
	y1,y2 = math.min(y1,y2),math.max(y1,y2)
	for _,inst in ipairs(s:instances()) do
		local any,all = false,true
		for _,o in ipairs(inst:shapes()) do
			if o.shape ~= "TEXT" then
				any = true
				for k = 1,#o.x do
					if o.x[k] < x1 or o.x[k] > x2 or o.y[k] < y1 or o.y[k] > y2 then
						all = false
					end
				end
			end
		end
		if any and all then
			out[#out + 1] = {kind = "instance",inst = inst}
		end
	end
	local found = c:getObjinRect(x1,y1,x2,y2,true) or {}
	local inRect,seen = {},{}
	for _,o in ipairs(found) do
		inRect[o] = true
	end
	for _,o in ipairs(found) do
		if not s:instanceOfObject(o) then
			-- the whole group when all of it is inside, else the shape
			local node = c:getGroupPath(o)[1]
			for _,m in ipairs(c:getNodeObjects(node)) do
				if not inRect[m] then
					node = o
					break
				end
			end
			if not seen[node] then
				seen[node] = true
				out[#out + 1] = itemOf(node)
			end
		end
	end
	local _,info = c:getConninRect(x1,y1,x2,y2,true)
	for _,ci in ipairs(info or {}) do
		local conn = c.drawn.conn[ci.conn]
		for _,k in ipairs(ci.seg) do
			out[#out + 1] = {kind = "wire",conn = conn,seg = k}
		end
	end
	return out
end

------------------------------------------------------------------------------------------------------------------------
-- Operations

-- The lua-gl items of the selection: objects (instance shapes, texts) and segments {conn=, seg=}
-- (exactly the objects of the selected items: they move without the rest of their groups). onlyTexts: true when all
-- are texts without ports (nothing to keep connected)
local function selectionItems()
	local objs,segs = {},{}
	local onlyTexts = true
	local seen = {}
	for _,s in ipairs(selection) do
		if s.kind == "wire" then
			onlyTexts = false
			segs[#segs + 1] = {conn = s.conn,seg = s.seg}
		else
			for _,o in ipairs(itemObjects(s)) do
				if not seen[o] then
					seen[o] = true
					objs[#objs + 1] = o
					if o.shape ~= "TEXT" or #(o.port or {}) > 0 then
						onlyTexts = false
					end
				end
			end
		end
	end
	return objs,segs,onlyTexts and #objs > 0
end

-- Drag the items (only them: not the rest of their groups)
local function dragItems(c,items)
	return c:drag(items,nil,nil,nil,nil,nil,nil,true)
end

-- The selected item that holds what the hit h is on (its shape, else the same item)
local function containing(h)
	for _,it in ipairs(selection) do
		if same(it,h) then
			return it
		end
		if h.leaf and it.kind ~= "wire" then
			for _,o in ipairs(itemObjects(it)) do
				if o == h.leaf then
					return it
				end
			end
		end
	end
end

local function luaglOp()
	local c = cnv()
	return c and c.op[#c.op]
end

-- Start tracking an operation that lua-gl runs (started by start()). The undo group stays open until it ends
local function track(start,o)
	local s = sch()
	local c = s.cnvobj
	o = o or {}
	o.undoCount = #s.undo.undoStack
	s.undo:begin()
	local before = #c.op
	local ok,res,msg = pcall(start)
	if not ok or res == nil and msg then
		s.undo:finish()
		R.report("error",tostring(ok and msg or res))
		return nil
	end
	if #c.op > before then
		o.depth = before + 1
		op = o
	else
		-- It ended at once
		if o.beforeEnd then o.beforeEnd() end
		s.undo:finish()
		s:fixJunctions()
		if o.onEnd then o.onEnd() end
	end
	return res
end

-- Close the operation if lua-gl ended it
local function checkEnd()
	local c = cnv()
	if op and (not c or #c.op < op.depth) then
		local o = op
		op = nil
		local s = sch()
		-- beforeEnd runs inside the operation's undo group (labels that follow a drag)
		if o.beforeEnd then
			local ok,err = pcall(o.beforeEnd)
			if not ok then R.report("error",err) end
		end
		if s then
			s.undo:finish()
			s:fixJunctions()	-- whatever the operation left, the junctions are where 3 or more wire ends meet
		end
		if o.onEnd then o.onEnd() end
		validate()
		return true
	end
end

-- End the running lua-gl operation as it is
local function finishOp()
	local lop = luaglOp()
	if lop and lop.finish then
		lop.finish()
	end
	checkEnd()
end

-- Abort the running operation: end it and undo what it did
local function abortOp()
	if not op then return end
	local count = op.undoCount
	op.onEnd = nil
	op.beforeEnd = nil
	finishOp()
	local s = sch()
	if s and #s.undo.undoStack > count then
		s.undo:drop()
	end
	validate()
end

-- The box of a list of objects: xmin,ymin,xmax,ymax (texts by their text box)
local function boxOf(c,objs)
	local x1,y1,x2,y2
	local function add(a,b)
		x1,x2 = math.min(x1 or a,a),math.max(x2 or a,a)
		y1,y2 = math.min(y1 or b,b),math.max(y2 or b,b)
	end
	for _,o in ipairs(objs) do
		if o.shape == "TEXT" then
			local a1,b1,a2,b2 = c:textBounds(o)
			if a1 then
				add(a1,b1)
				add(a2,b2)
			end
		else
			for k = 1,#o.x do
				add(o.x[k],o.y[k])
			end
		end
	end
	return x1,y1,x2,y2
end

-- The property texts of each instance turning with items, as one block: its texts, their places, its box, the
-- instance's other shapes and the gap between the block and them (when the block is beside them)
local function textBlocks(c,items)
	local s = sch()
	local inItems = {}
	for _,it in ipairs(items) do
		inItems[it] = true
	end
	local blocks = {}
	for _,inst in ipairs(s and s:instances() or {}) do
		local texts,body = {},{}
		for _,o in ipairs(inst:shapes()) do
			if inItems[o] then
				if o.shape == "TEXT" then
					if type(o.data) == "table" and o.data.format then
						texts[#texts + 1] = o
					end
				else
					body[#body + 1] = o
				end
			end
		end
		if #texts > 0 and #body > 0 then
			local b = {texts = texts,body = body,pos = {}}
			for i,o in ipairs(texts) do
				b.pos[i] = {o.x[1],o.y[1]}
			end
			b.box = {boxOf(c,texts)}
			local px1,py1,px2,py2 = boxOf(c,body)
			if b.box[1] and px1 then
				local dx = (b.box[1]+b.box[3])/2-(px1+px2)/2
				local dy = (b.box[2]+b.box[4])/2-(py1+py2)/2
				local gap
				if math.abs(dx) >= math.abs(dy) then
					gap = dx > 0 and b.box[1]-px2 or px1-b.box[3]
				else
					gap = dy > 0 and b.box[2]-py2 or py1-b.box[4]
				end
				b.gap = gap >= 0 and gap or nil
				blocks[#blocks + 1] = b
			end
		end
	end
	return blocks
end

-- After the turn: each block keeps its layout (the texts stay where they were to each other) and goes where its box
-- turned to, at its gap from the instance's turned shapes on the side it is now on. Returns how far each text moved
local function placeTextBlocks(c,blocks,para,x,y)
	local moved = {}
	for _,b in ipairs(blocks) do
		local bx1,by1,bx2,by2 = b.box[1],b.box[2],b.box[3],b.box[4]
		local xs,ys = {},{}
		for _,p in ipairs{{bx1,by1},{bx2,by1},{bx2,by2},{bx1,by2}} do
			xs[#xs + 1],ys[#ys + 1] = c:rotateFlip(p[1],p[2],x,y,para)
		end
		local w,h = bx2-bx1,by2-by1
		local ncx = (math.min(table.unpack(xs))+math.max(table.unpack(xs)))/2
		local ncy = (math.min(table.unpack(ys))+math.max(table.unpack(ys)))/2
		local nx1,ny1 = ncx-w/2,ncy-h/2
		local px1,py1,px2,py2 = boxOf(c,b.body)
		if b.gap and px1 then
			local dx,dy = ncx-(px1+px2)/2,ncy-(py1+py2)/2
			if math.abs(dx) >= math.abs(dy) then
				nx1 = dx > 0 and px2+b.gap or px1-b.gap-w
			else
				ny1 = dy > 0 and py2+b.gap or py1-b.gap-h
			end
		end
		local ox,oy = math.floor(nx1-bx1+0.5),math.floor(ny1-by1+0.5)
		for i,o in ipairs(b.texts) do
			local nx,ny = b.pos[i][1]+ox,b.pos[i][2]+oy
			moved[o] = {nx-o.x[1],ny-o.y[1]}
			o.x[1],o.y[1] = nx,ny
		end
	end
	return moved
end

-- Rotate or flip the items of the running drag, move or placement around x,y. The property texts of an instance
-- turn as one block: their places to each other stay (a stack stays a stack), the block goes to the turned side
local function turnOp(para,x,y)
	local c = cnv()
	local lop = luaglOp()
	if not (lop and lop.coor1 and lop.ref and lop.motion and op and op.items) then
		return false
	end
	x,y = c:snap(x,y)
	local blocks = textBlocks(c,op.items)
	c:rotateFlipItems(op.items,x,y,para)
	local moved = placeTextBlocks(c,blocks,para,x,y)
	-- lua-gl puts the first object's first point at coor1 + (mouse - ref): turn coor1 around the same point less the
	-- current offset so that the turned items stay where they are
	local mx,my = c:sCoor2dCoor(c:getMouseOnCanvas())
	local dx,dy = c:snap(mx-lop.ref.x,my-lop.ref.y)
	lop.coor1.x,lop.coor1.y = c:rotateFlip(lop.coor1.x,lop.coor1.y,x-dx,y-dy,para)
	-- the first item moved with its block: so does the point lua-gl places it by
	local d = moved[(lop.objList or lop.grp or op.items)[1]]
	if d then
		lop.coor1.x,lop.coor1.y = lop.coor1.x+d[1],lop.coor1.y+d[2]
	end
	return true
end

local function mouseXY()
	local c = cnv()
	return c:snap(c:sCoor2dCoor(c:getMouseOnCanvas()))
end

-- Where x,y is on the segment: the fraction from its start, or nil when it is not on it
local function onSegment(seg,x,y)
	local dx,dy = seg.end_x-seg.start_x,seg.end_y-seg.start_y
	local px,py = x-seg.start_x,y-seg.start_y
	if dx*py-dy*px ~= 0 then return end
	local len2 = dx*dx+dy*dy
	if len2 == 0 then
		return (px == 0 and py == 0) and 0 or nil
	end
	local t = (px*dx+py*dy)/len2
	if t >= 0 and t <= 1 then
		return t
	end
end

-- What carries the point x,y in a move: a port of the moving objects there ({port =}), or a moving segment through
-- it ({seg =, conn =, t = <where on it>}); nil if nothing
local function carrier(objs,segs,x,y)
	for _,o in ipairs(objs) do
		for _,p in ipairs(o.port or {}) do
			if p.x == x and p.y == y then
				return {port = p}
			end
		end
	end
	for _,sg in ipairs(segs) do
		local seg = sg.conn.segments[sg.seg]
		local t = seg and onSegment(seg,x,y)
		if t then
			return {seg = seg,conn = sg.conn,t = t}
		end
	end
end

-- The objects that keep a point of their own (labels, net slots, objects with data.anchor such as a probe), whose
-- point sits on a port of the moving objects or on a moving segment: they follow the move, their point goes with it.
-- So do the schematic's slots attached to a moving part (its first shape: ref, at rx, ry). {obj=, x=, y=, port=} or
-- {obj=, x=, y=, seg=, conn=, t=} or {obj=, ref=, rx=, ry=}
local function followers(objs,segs)
	local s = sch()
	local SCH = require("rigeda.schematic")
	local moving = {}
	for _,o in ipairs(objs) do
		moving[o] = true
	end
	local out = {}
	for _,o in ipairs(s.cnvobj.drawn.obj) do
		if not moving[o] and SCH.isAnchored(o) then
			local x,y = SCH.anchorOf(o)
			local f = carrier(objs,segs,x,y)
			if f then
				f.obj,f.x,f.y = o,x,y
				out[#out + 1] = f
			end
		end
	end
	-- the parts moving whole (their first shape moves), and the slots attached to them
	local refs = {}
	for _,o in ipairs(objs) do
		local inst = s:instanceOfObject(o)
		if inst and not refs[inst.id] then
			for _,sh in ipairs(inst:shapes()) do
				if sh.shape ~= "TEXT" then
					if moving[sh] then refs[inst.id] = sh end
					break
				end
			end
		end
	end
	if next(refs) then
		for _,e in ipairs(s:slots()) do
			local id = e.attach.id or e.attach.inst
			local ref = id and refs[id]
			if ref and not moving[e.obj] and e.attach.kind ~= "net" then
				out[#out + 1] = {obj = e.obj,ref = ref,rx = ref.x[1],ry = ref.y[1]}
			end
		end
	end
	return out
end

-- The moving objects that keep a point of their own: the point stays where it is (a text moved away from the wire it
-- names), unless a port or a segment that moves carries it: then it goes as far as the object (carried = true).
-- {obj=, x=, y=, ox=, oy= <the object's first point before>, carried=}. pinAnchors fixes their points while they
-- move, keepAnchors sets them after the move (both in the operation's undo group)
local function movingAnchors(objs,segs)
	local SCH = require("rigeda.schematic")
	local out = {}
	for _,o in ipairs(objs) do
		if SCH.isAnchored(o) then
			local x,y = SCH.anchorOf(o)
			out[#out + 1] = {obj = o,x = x,y = y,ox = o.x[1],oy = o.y[1],carried = carrier(objs,segs,x,y) ~= nil}
		end
	end
	return out
end

local function pinAnchors(list)
	local s = sch()
	for _,f in ipairs(list) do
		s:setAnchor(f.obj,f.x,f.y,true)
	end
end

-- Where a follower's port or segment went: x,y, or nil
local function carriedTo(c,f)
	local nx,ny
	if f.port and c:checkPort(f.port) then
		nx,ny = f.port.x,f.port.y
	elseif f.seg then
		local seg = f.seg
		if not tu.inArray(f.conn.segments,seg) then
			-- The segment was replaced: the nearest end of a segment of the same connector
			seg = nil
			local best
			for _,sg in ipairs(c:checkConn(f.conn) and f.conn.segments or {}) do
				for _,p in ipairs{{sg.start_x,sg.start_y},{sg.end_x,sg.end_y}} do
					local d = math.abs(p[1]-f.x)+math.abs(p[2]-f.y)
					if not best or d < best then
						best,nx,ny = d,p[1],p[2]
					end
				end
			end
		end
		if seg then
			nx = math.floor(seg.start_x+f.t*(seg.end_x-seg.start_x)+0.5)
			ny = math.floor(seg.start_y+f.t*(seg.end_y-seg.start_y)+0.5)
		end
	end
	return nx,ny
end

local function keepAnchors(list)
	local s,c = sch(),cnv()
	for _,f in ipairs(list) do
		if c:checkObj(f.obj) then
			if f.carried then
				s:setAnchor(f.obj,f.x + f.obj.x[1] - f.ox,f.y + f.obj.y[1] - f.oy)
			else
				s:setAnchor(f.obj,f.x,f.y)
			end
		end
	end
end

-- Move the followers to where their port or segment went (the slots of a part: as far as it went)
local function moveFollowers(list)
	local c = cnv()
	local s = sch()
	for _,f in ipairs(list) do
		if f.ref then
			if c:checkObj(f.obj) and c:checkObj(f.ref) then
				local dx,dy = f.ref.x[1]-f.rx,f.ref.y[1]-f.ry
				if dx ~= 0 or dy ~= 0 then c:move({f.obj},dx,dy,true) end
			end
		else
			local nx,ny = carriedTo(c,f)
			if nx and (nx ~= f.x or ny ~= f.y) and c:checkObj(f.obj) then
				c:move({f.obj},nx-f.x,ny-f.y,true)
				if type(f.obj.data.anchor) == "table" then
					s:setAnchor(f.obj,nx,ny)
				end
			end
		end
	end
end

-- Start dragging the selection. from: where the button went down
local function startDrag(from)
	local c = cnv()
	local objs,segs,onlyTexts = selectionItems()
	if #objs == 0 and #segs == 0 then return end
	local items = {}
	for _,o in ipairs(objs) do items[#items + 1] = o end
	for _,sg in ipairs(segs) do items[#items + 1] = sg end
	local follow = onlyTexts and {} or followers(objs,segs)
	local anchors = movingAnchors(objs,segs)
	track(function()
		pinAnchors(anchors)
		if onlyTexts then
			return c:move(objs,nil,nil,true)
		elseif #objs == 0 then
			return c:dragSegment(segs)
		end
		return dragItems(c,items)
	end,{endOnRelease = true,items = items,beforeEnd = function()
		moveFollowers(follow)
		keepAnchors(anchors)
	end})
	-- lua-gl moves from where the mouse is now: count the movement from where the button went down
	local lop = op and luaglOp()
	if lop and lop.coor1 and lop.ref and lop.motion then
		local dx,dy = c:snap(lop.ref.x-from.x,lop.ref.y-from.y)
		lop.coor1.x,lop.coor1.y = lop.coor1.x+dx,lop.coor1.y+dy
		lop.motion(c:sCoor2dCoor(c:getMouseOnCanvas()))
	end
end

-- The move and drag tools (as in the lua-gl Demo): the selection follows the mouse until a click puts it down. "move"
-- leaves the wires where they are (their connections to the moved items break), "drag" keeps them connected (they are
-- routed again). Texts alone (property texts, labels) move by themselves either way
local function startMoveOp(kind)
	local c = cnv()
	local objs,segs,onlyTexts = selectionItems()
	if #objs == 0 and #segs == 0 then
		return nil,"Nothing selected"
	end
	local items = {}
	for _,o in ipairs(objs) do items[#items + 1] = o end
	for _,sg in ipairs(segs) do items[#items + 1] = sg end
	local follow = {}
	if not onlyTexts then
		follow = followers(objs,segs)
		if kind == "move" then
			-- the wires stay: only the slots attached to the moving parts follow
			local keep = {}
			for _,f in ipairs(follow) do if f.ref then keep[#keep + 1] = f end end
			follow = keep
		end
	end
	local anchors = movingAnchors(objs,segs)
	track(function()
		pinAnchors(anchors)
		if onlyTexts then
			return c:move(objs,nil,nil,true)
		elseif kind == "move" then
			return c:move(items,nil,nil,true)
		elseif #objs == 0 then
			return c:dragSegment(segs)
		end
		return dragItems(c,items)
	end,{items = items,beforeEnd = function()
		moveFollowers(follow)
		keepAnchors(anchors)
	end})
	return op ~= nil
end

-- Turn the selection in place: drag it with a rotation and drop it at once, so that the wires follow the ports
local function turnSelection(para)
	local c = cnv()
	local objs = selectionItems()
	if #objs == 0 then return false end
	-- Turn around the middle of the shapes (texts left out), on the grid
	local x1,y1,x2,y2
	for _,o in ipairs(objs) do
		if o.shape ~= "TEXT" then
			for k = 1,#o.x do
				x1,x2 = math.min(x1 or o.x[k],o.x[k]),math.max(x2 or o.x[k],o.x[k])
				y1,y2 = math.min(y1 or o.y[k],o.y[k]),math.max(y2 or o.y[k],o.y[k])
			end
		end
	end
	if not x1 then
		x1,y1,x2,y2 = objs[1].x[1],objs[1].y[1],objs[1].x[1],objs[1].y[1]
	end
	local cx,cy = c:snap(math.floor((x1+x2)/2),math.floor((y1+y2)/2))
	local items = {}
	for _,o in ipairs(objs) do items[#items + 1] = o end
	local follow = followers(objs,{})
	local anchors = movingAnchors(objs,{})
	track(function()
		pinAnchors(anchors)
		return dragItems(c,items)
	end,{items = items,beforeEnd = function()
		moveFollowers(follow)
		keepAnchors(anchors)
	end})
	if not op then return false end
	local lop = luaglOp()
	turnOp(para,cx,cy)
	lop.motion(lop.ref.x,lop.ref.y)
	finishOp()
	return true
end

local TURN = {rotate = 90,rotateBack = 270,flipH = "h",flipV = "v"}

------------------------------------------------------------------------------------------------------------------------
-- Texts and labels being put

-- A plain text (text mode) at x,y: in a drawing a text with $( is a property text
local function makeText(s,x,y)
	local text = labelSpec.name
	local d = {text = text}
	if labelSpec.slot then
		-- an annotation slot: its marker (what it is attached to is set where it is put down)
		d = {text = text,format = "",slot = {n = labelSpec.slot.n,attach = labelSpec.slot.attach}}
	elseif s.kind == "drawing" and text:find("%$%(") then
		d.format = text
	end
	local o = s.cnvobj:drawObj("TEXT",{{x = x,y = y}},d)
	s.dirty = true
	return o
end

-- The label or text of label or text mode follows the mouse, as it will look, until a click puts it down (escape
-- takes it away). Then the mode is select and it is selected
local function followMouse()
	local s = sch()
	if not s then return end
	local c = s.cnvobj
	local putsLabel = mode == "label"
	local spec = labelSpec
	local obj
	track(function()
		local x,y = mouseXY()
		local o,msg
		if putsLabel then
			o,msg = s:label(labelSpec.name,x,y,labelSpec.kind)
		else
			o,msg = makeText(s,x,y)
		end
		if not o then
			return nil,msg
		end
		obj = o
		return c:move({o},nil,nil,true)
	end,{beforeEnd = function()
		-- a slot: attached to what it is put on (or to what it was started with), the next free number there
		if obj and c:checkObj(obj) and spec and spec.slot then
			local SCH = require("rigeda.schematic")
			local a = spec.slot.attach or s:attachAt(obj.x[1],obj.y[1],obj)
			obj.data.slot.attach = a
			obj.data.slot.n = s:nextSlotNumber(a,obj)
			obj.data.text = SCH.slotMarker(obj.data.slot,s)
			s:updateSlots()
		end
	end,onEnd = function()
		setMode("select")
		if obj and c:checkObj(obj) then
			select({{kind = putsLabel and "label" or "object",obj = obj}})
		end
	end})
end

------------------------------------------------------------------------------------------------------------------------
-- Commands

function busy()
	return op ~= nil or mode ~= "select"
end

-- Change the editor's mode ("select", "wire" ...: see editor.mode), ending the operation in progress.
-- Sends editorMode
function setMode(m)
	if op then abortOp() end
	mode = m
	labelSpec = nil
	drawShape = nil
	drawOpts = nil
	R.events.emit("editorMode",m)
end

local SHAPES = {LINE = true,RECT = true,FILLEDRECT = true,BLOCKINGRECT = true,ELLIPSE = true,FILLEDELLIPSE = true,
	ARC = true,FILLEDARC = true,IMAGE = true}

-- Draw mode for a lua-gl shape
function startDraw(shape,opts)
	if not SHAPES[shape] then
		return nil,"Not a shape: "..tostring(shape)
	end
	setMode("draw")
	drawShape = shape
	drawOpts = opts
	R.events.emit("editorMode","draw",shape)
	return true
end

-- The kind of label of label mode ("label" or "port"), or nil
function labelKind()
	return mode == "label" and labelSpec and labelSpec.kind or nil
end

-- The next click puts a text
function startText(text)
	if type(text) ~= "string" or text == "" then
		return nil,"No text"
	end
	setMode("text")
	labelSpec = {name = text}
	followMouse()
	return true
end

-- An annotation slot (any document): attached to what the click puts it on (a pin, a wire's net, a part, else the
-- drawing: Schematic:attachAt), or to attach (an attach table, or a pin name); its number the next free one there
function startSlot(attach)
	local s = sch()
	if not s then
		return nil,"Open a drawing or a schematic first"
	end
	if attach == "" then attach = nil end
	if type(attach) == "string" then attach = {kind = "pin",pin = attach} end
	local slot = {n = attach and s:nextSlotNumber(attach) or 1,attach = attach}
	setMode("text")
	labelSpec = {name = require("rigeda.schematic").slotMarker(slot,s),slot = slot}
	followMouse()
	return true
end

-- Pin mode (drawings): each click puts a port named name
function startPin(name)
	local s = sch()
	if not s then
		return nil,"Open a drawing or a schematic first"
	end
	if type(name) ~= "string" or name == "" then
		return nil,"No pin name"
	end
	setMode("pin")
	labelSpec = {name = name}
	return true
end

-- The name of the next pin (pin mode)
function pinName()
	return labelSpec and labelSpec.name
end

-- The routers of a wire for the router choice (as in the lua-gl Demo)
local ROUTERS = {manual = {0,2},orthogonal = {1,0},guided = {2,0},auto = {9,1}}
local function drawWire(c)
	local r = ROUTERS[router] or ROUTERS.manual
	local rt = c.options.router[r[1]]
	return c:drawConnector(nil,rt,r[2],rt,r[2])
end

-- The pin graphic settings and turning the pin line: rigeda.schematic (pinSettings, turnPin)
function pinSettings()
	return require("rigeda.schematic").pinSettings()
end

function turnPin()
	return require("rigeda.schematic").turnPin()
end

-- Put a port (pin) at x,y: with the pin graphic of the settings, or on the shape clicked (pin.onShape, or the
-- graphic "none")
local function putPin(s,x,y)
	local c = s.cnvobj
	local name = labelSpec.name
	local p = pinSettings()
	local on
	if p.onShape or p.graphic == "none" then
		for _,o in ipairs(c:getObjFromXY(x,y) or {}) do
			if o.shape ~= "TEXT" then
				on = o
				break
			end
		end
	end
	local port,msg = s:addPort(name,x,y,{on = on})
	if not port then
		R.report("warning",msg)
		return
	end
	-- The next name: count up a trailing number
	local stem,num = name:match("^(.-)(%d+)$")
	if num then
		labelSpec.name = stem..(tonumber(num)+1)
	end
	R.events.emit("editorMode","pin",labelSpec.name)
end

-- The move or drag tool (kind "move" or "drag"): with a selection it follows the mouse at once; then each click picks
-- an item to move. Esc stops. Returns true or nil,msg
function startMove(kind)
	local s = sch()
	if not s then
		return nil,"Open a document first"
	end
	kind = kind == "drag" and "drag" or "move"
	local had = #selection > 0
	setMode(kind)
	if had then
		return startMoveOp(kind)
	end
	return true
end

-- The ports (pins) of the selection: those its shapes carry and those whose name texts are selected (not the pins of
-- instances: they belong to their symbols)
function selectedPorts()
	local s = sch()
	local out = {}
	if not s then return out end
	for _,it in ipairs(selection) do
		if not it.inst and it.kind ~= "wire" then
			for _,o in ipairs(itemObjects(it)) do
				for _,p in ipairs(s:portsOf(o)) do
					if not tu.inArray(out,p) then
						out[#out + 1] = p
					end
				end
			end
		end
	end
	return out
end

-- Show or hide the names of the selected ports (on = nil: hide them if the first shows its name). Returns the
-- number changed or nil,msg
function showPinNames(on)
	local s,ports = sch(),selectedPorts()
	if #ports == 0 then
		return nil,"Select a pin (its graphic or its name) first"
	end
	if on == nil then
		on = s:portText(ports[1]) == nil
	end
	local n = 0
	for _,p in ipairs(ports) do
		local ok,msg = s:showPortName(p,on)
		if not ok then
			R.report("warning",msg)
		else
			n = n + 1
		end
	end
	validate()
	return n
end

-- Give the selected ports the pin graphic of the settings (or of spec, see Schematic:changePortGraphic). Returns the
-- number changed or nil,msg
function changePinGraphic(spec)
	local s,ports = sch(),selectedPorts()
	if #ports == 0 then
		return nil,"Select a pin (its graphic or its name) first"
	end
	local n = 0
	for _,p in ipairs(ports) do
		local np,msg = s:changePortGraphic(p,spec)
		if np then
			n = n + 1
		else
			R.report("warning",msg)
		end
	end
	clearSelection()
	return n
end

-- Rename the selected port (one). Returns true or nil,msg
function renamePin(name)
	local s,ports = sch(),selectedPorts()
	if #ports ~= 1 then
		return nil,"Select one pin (its graphic or its name) first"
	end
	return s:renamePort(ports[1],name)
end

-- The items whose look can be changed (Schematic:setAttributes): selected shapes, texts, labels and wire segments
function attributeItems()
	local out = {}
	for _,s in ipairs(selection) do
		if s.kind == "wire" then
			out[#out + 1] = {conn = s.conn,seg = s.seg}
		elseif s.obj then
			out[#out + 1] = s.obj
		elseif s.kind == "group" then
			for _,o in ipairs(itemObjects(s)) do
				out[#out + 1] = o
			end
		end
	end
	return out
end

-- Place a component interactively. Returns the instance or nil,msg
function place(lib,comp,rep)
	local s = sch()
	if not s then
		return nil,"No schematic is open"
	end
	if op then abortOp() end
	clearSelection()
	local inst,msg
	track(function()
		inst,msg = s:place(lib,comp,rep,nil,nil,true)
		return inst,msg
	end,{rotatable = true,onEnd = function()
		if inst and inst:alive() then
			select({{kind = "instance",inst = inst}})
		end
	end})
	if inst and op then
		op.items = inst:shapes()
	end
	return inst,msg
end

-- The next click puts a label (kind "label") or a port (kind "port") named name
function startLabel(name,kind)
	if kind == "port" then
		return startPin(name)	-- a port of the schematic is a pin, as in a symbol
	end
	setMode("label")
	labelSpec = {name = name,kind = "label"}
	followMouse()
	return true
end

-- The clip of the selection: instances, labels and wire segments (a property text alone is not copied)
local function copySelection()
	local s = sch()
	local sel = {instances = {},objects = {},segments = {}}
	for _,it in ipairs(selection) do
		if it.kind == "instance" then
			sel.instances[#sel.instances + 1] = it.inst
		elseif it.kind == "label" or it.kind == "object" then
			sel.objects[#sel.objects + 1] = it.obj
		elseif it.kind == "group" and not it.inst then
			for _,o in ipairs(itemObjects(it)) do
				sel.objects[#sel.objects + 1] = o
			end
		elseif it.kind == "wire" then
			sel.segments[#sel.segments + 1] = {conn = it.conn,seg = it.seg}
		end
	end
	return s:copy(sel)
end

-- Paste the clipboard interactively: it follows the mouse until a click. Returns the new instances or nil,msg
function paste()
	local s = sch()
	if not s then
		return nil,"No schematic is open"
	end
	if not clipboard then
		return nil,"Nothing to paste"
	end
	if op then abortOp() end
	clearSelection()
	local insts,items,msg
	track(function()
		insts,items = s:paste(clipboard,nil,nil,true)
		if not insts then
			msg = items
			return nil,msg
		end
		return insts
	end,{rotatable = true,onEnd = function()
		local sel = {}
		for _,inst in ipairs(insts or {}) do
			if inst:alive() then
				sel[#sel + 1] = {kind = "instance",inst = inst}
			end
		end
		for _,it in ipairs(items or {}) do
			if it.id and type(it.data) == "table" and (it.data.label or it.data.hierPort) and cnv():checkObj(it) then
				sel[#sel + 1] = {kind = "label",obj = it}
			elseif it.id and cnv():checkObj(it) and not s:instanceOfObject(it) then
				sel[#sel + 1] = {kind = "object",obj = it}
			end
		end
		select(sel)
	end})
	if insts and op then
		op.items = items
	end
	return insts,msg
end

-- The pan keys: a part of the view (the big ones with Shift)
PANS = {panLeft = {-0.125,0},panRight = {0.125,0},panUp = {0,-0.125},panDown = {0,0.125},
	panLeftBig = {-0.5,0},panRightBig = {0.5,0},panUpBig = {0,-0.5},panDownBig = {0,0.5}}

function key(name)
	local s = sch()
	if not s then return false end
	if name == "escape" then
		if op then
			abortOp()
			-- a label or text being put is taken away with its mode
			if mode == "label" or mode == "text" then
				setMode("select")
			end
		elseif mode ~= "select" then
			setMode("select")
		else
			clearSelection()
		end
		return true
	elseif name == "undo" or name == "redo" then
		if op then abortOp() end
		local done
		if name == "undo" then
			done = s:undoLast()
		else
			done = s:redoLast()
		end
		s:fixJunctions()
		validate()
		return done
	elseif TURN[name] then
		if mode == "pin" and name == "rotate" and not op then
			-- R in pin mode turns the pin line
			local d = turnPin()
			R.report("info","Pin line goes "..d.." from the pin end")
			R.events.emit("editorMode","pin",labelSpec and labelSpec.name)
			return true
		end
		if op then
			if not turnOp(TURN[name],mouseXY()) then return false end
			local lop = luaglOp()
			lop.motion(mouseXY())
			cnv():refresh()
			return true
		end
		return turnSelection(TURN[name])
	elseif name == "delete" then
		if op or #selection == 0 then return false end
		local c = s.cnvobj
		local parts
		s.undo:group(function()
			local segs = {}
			for _,it in ipairs(selection) do
				if it.kind == "instance" then
					s:remove(it.inst)
				elseif it.kind == "label" or it.kind == "object" or (it.kind == "group" and not it.inst) then
					for _,o in ipairs(itemObjects(it)) do
						if c:checkObj(o) then
							c:removeObj(o)
						end
					end
				elseif it.kind == "part" or it.kind == "group" then
					parts = true
				elseif it.kind == "text" and not indexOf({kind = "instance",inst = it.inst}) then
					it.inst:removeText(it.obj)
				elseif it.kind == "wire" then
					segs[#segs + 1] = {conn = it.conn,seg = it.seg}
				end
			end
			if #segs > 0 then
				s:removeSegments(segs)
			end
		end)
		if parts then
			R.report("warning","The shapes of a component go with the component: select the whole component to delete it")
		end
		selection = {}
		changed()
		c:refresh()
		return true
	elseif name == "group" then
		-- shapes and groups of no instance: they become the members of a new group (groups nest)
		local items = {}
		for _,it in ipairs(selection) do
			if it.kind == "object" or (it.kind == "group" and not it.inst) then
				items[#items + 1] = it.node or it.obj
			end
		end
		if op or #items < 2 then return false end
		local c = s.cnvobj
		c:groupObjects(items)
		local first = items[1].id and items[1] or c:getNodeObjects(items[1])[1]
		select({itemOf(c:getGroupPath(first)[1])})
		c:refresh()
		return true
	elseif name == "ungroup" then
		-- the selected groups (of no instance) lose their top level
		if op then return false end
		local c = s.cnvobj
		local sel = {}
		for _,it in ipairs(selection) do
			local first = it.kind == "group" and not it.inst and c:getNodeObjects(it.node)[1]
			if first and c:getGroupPath(first)[1] == it.node then
				local members = {}
				for _,m in ipairs(it.node) do
					members[#members + 1] = m
				end
				c:ungroupObjects(first)
				for _,m in ipairs(members) do
					sel[#sel + 1] = itemOf(m)
				end
			end
		end
		if #sel == 0 then return false end
		select(sel)
		c:refresh()
		return true
	elseif name == "copy" or name == "cut" then
		if op or #selection == 0 then return false end
		local clip,msg = copySelection()
		if not clip then
			R.report("warning",msg)
			return false
		end
		clipboard = clip
		if name == "cut" then
			key("delete")
		end
		return true
	elseif name == "paste" then
		local insts,msg = paste()
		if not insts and msg then
			R.report("warning",msg)
		end
		return insts ~= nil
	elseif PANS[name] then
		return pan(PANS[name][1],PANS[name][2])
	elseif name == "wire" then
		setMode("wire")
		return true
	elseif name == "select" then
		setMode("select")
		return true
	end
	return false
end

------------------------------------------------------------------------------------------------------------------------
-- Mouse

------------------------------------------------------------------------------------------------------------------------
-- Panning: the middle button drags the view (in any mode, also during an operation); pan(fx, fy) moves the view by a
-- part of its size (the arrow keys)

local panFrom	-- the database point grabbed by the middle button

-- Move the view by dx,dy database units
function panBy(dx,dy)
	local c = cnv()
	if not c then return false end
	local vp = c.viewPort
	vp.xmin,vp.xmax,vp.ymin = vp.xmin+dx,vp.xmax+dx,vp.ymin+dy
	c:refresh()
	return true
end

-- Move the view by fx of its width and fy of its height in screen directions (fx > 0: right, fy > 0: down)
function pan(fx,fy)
	local c = cnv()
	if not c then return false end
	local x0,y0 = c:sCoor2dCoor(0,0)
	local x1,y1 = c:sCoor2dCoor(math.floor(c.width*fx),math.floor(c.height*fy))
	return panBy(x1-x0,y1-y0)
end

local function onButton(button,pressed,x,y,status)
	local s = sch()
	if not s then return end
	local c = s.cnvobj
	status = status or {}
	if button == c.MOUSE.BUTTON2 then
		panFrom = pressed == 1 and {x = x,y = y} or nil
		return
	end
	if op then
		if checkEnd() then
			if button == c.MOUSE.BUTTON3 then
				skipRightRelease = true
			end
			return
		end
		if op.endOnRelease and button == c.MOUSE.BUTTON1 and pressed == 0 then
			finishOp()
		end
		return
	end
	if button == c.MOUSE.BUTTON3 and pressed == 0 and skipRightRelease then
		skipRightRelease = nil
		return
	end
	if button == c.MOUSE.BUTTON3 then
		if pressed == 0 then
			if mode ~= "select" then
				setMode("select")
				return
			end
			local h = hit(x,y)
			if h and h.inst and showContextMenu then
				local item = {kind = "instance",inst = h.inst}
				if not indexOf(item) then
					select({item})
				end
				showContextMenu(h.inst,s:contextMenu(h.inst))
			elseif h and showContextMenu then
				-- a wire, a label, a shape: the plugins make its menu (Schematic:itemMenu)
				if not indexOf(h) then
					select({h})
				end
				h.x,h.y = x,y
				showContextMenu(h,s:itemMenu(h))
			end
		end
		return
	end
	if button ~= c.MOUSE.BUTTON1 then return end
	if mode == "wire" then
		if pressed == 1 then
			track(function() return drawWire(c) end)
		end
		return
	elseif mode == "draw" then
		if pressed == 1 and drawShape then
			local shape,opts = drawShape,drawOpts or {}
			local before = #c.drawn.obj
			local data = opts.data
			if type(data) == "function" then
				data = data()
			elseif type(data) == "table" then
				data = tu.copyTable(data,{},true)
			end
			track(function() return c:drawObj(shape,nil,data) end,{beforeEnd = function()
				if opts.onDrawn and #c.drawn.obj > before then
					opts.onDrawn(c.drawn.obj[#c.drawn.obj])
				end
			end,onEnd = function()
				-- lua-gl drops a shape with no size (a rectangle needs a width and a height)
				if #c.drawn.obj == before then
					R.report("warning",(shape:find("RECT") and "A rectangle needs a width and a height" or
						"The shape has no size").."; nothing was drawn")
				end
			end})
		end
		return
	elseif mode == "text" then
		if pressed == 1 and labelSpec then
			local o = makeText(s,c:snap(x,y))
			setMode("select")
			if o then
				select({{kind = "object",obj = o}})
			end
		end
		return
	elseif mode == "pin" then
		if pressed == 1 and labelSpec then
			putPin(s,c:snap(x,y))
		end
		return
	elseif mode == "label" then
		if pressed == 1 and labelSpec then
			local sx,sy = c:snap(x,y)
			local o = s:label(labelSpec.name,sx,sy,labelSpec.kind)
			setMode("select")
			if o then
				select({{kind = "label",obj = o}})
			end
		end
		return
	end
	if mode == "move" or mode == "drag" then
		-- the tool picks what is clicked and it follows the mouse
		if pressed == 1 then
			local h = hit(x,y)
			if h then
				if not containing(h) then
					select({h})
				end
				startMoveOp(mode)
			end
		end
		return
	end
	if pressed == 1 and not status.ctrl and c.handles then
		-- on a resize handle of the selected shape: resize it while the button is down
		local ho,hi = c:getHandleFromXY(x,y)
		if ho then
			track(function() return c:resizeObj(ho,hi) end,{endOnRelease = true})
			return
		end
	end
	if pressed == 1 then
		local list = hits(x,y)
		local h = list[1]
		local cycle
		if status.ctrl then
			if h then
				local i = indexOf(h)
				if i then
					table.remove(selection,i)
				else
					selection[#selection + 1] = h
				end
				changed()
			end
		elseif not h then
			clearSelection()
		else
			-- on the selection (one of the candidates there): a drag moves it, a click (released without moving)
			-- selects the next: down its group tree, then the next candidate under the mouse
			if #selection == 1 then
				cycle = nextHit(list,selection[1])
			end
			if not cycle then
				if containing(h) then
					cycle = h		-- (on a selection of several: a drag moves them all, a click selects this one)
				else
					select({h})
				end
			end
		end
		-- On an item a press starts a drag (on moving); on empty space it starts a selection rectangle (Ctrl adds to
		-- the selection)
		press = {x = x,y = y,band = not h,add = status.ctrl and true or false,hit = h,cycle = cycle}
	else
		if press and press.cycle then
			select({press.cycle})
		end
		if press and press.band and c.rubberBand then
			local rb = c.rubberBand
			c.rubberBand = nil
			local items = itemsInRect(rb[1],rb[2],rb[3],rb[4])
			if press.add then
				for _,it in ipairs(items) do
					if not indexOf(it) then
						selection[#selection + 1] = it
					end
				end
				changed()
			else
				select(items)
			end
			c:refresh()
		end
		press = nil
	end
end

local function onMotion(x,y,status)
	if panFrom then
		-- the grabbed point stays under the mouse
		panBy(panFrom.x-x,panFrom.y-y)
		return
	end
	if op or not press or mode ~= "select" then return end
	local c = cnv()
	if press.band then
		-- the selection rectangle follows the mouse
		c.rubberBand = {press.x,press.y,x,y}
		c:refresh()
		return
	end
	local d = math.max(math.abs(x-press.x),math.abs(y-press.y))
	if d >= math.min(c.grid.grid_x,c.grid.grid_y) then
		local from = press
		press = nil
		startDrag(from)
	end
end

local attached
function attach()
	if attached then return end
	attached = true
	R.addCanvasHook("MOUSECLICKPOST",onButton,"rigeda editor buttons")
	R.addCanvasHook("MOUSEMOTION",onMotion,"rigeda editor motion")
	local function reset()
		local c = cnv()
		if c then c.rubberBand,c.handles = nil,nil end
		op,press,labelSpec,skipRightRelease,drawShape,panFrom = nil,nil,nil,nil,nil,nil
		mode = "select"
		selection = {}
		R.events.emit("editorMode","select")
	end
	R.events.subscribe("schematicOpened",reset,"editor")
	R.events.subscribe("schematicClosed",reset,"editor")
end

-- Forget the state (tests)
function detach()
	attached = nil
	op,press,labelSpec,skipRightRelease,drawShape,panFrom = nil,nil,nil,nil,nil,nil
	mode = "select"
	selection = {}
end

return M
