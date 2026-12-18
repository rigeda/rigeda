-- Plots on the schematic (doc/Plan.md 20), part of the waves plugin. A plot is a lua-gl IMAGE object of the schematic
-- (a rectangle with a picture, lua-gl's rectangle.lua) with
--   data.plot = {signals = {"out", ...}, kind = <"tran", "ac", "dc" ...: the analysis; nil: the last one>,
--                title = <optional>, probe = <true for a probe>}
-- A probe is kept on a wire: data.anchor = {x =, y =} is a point on the wire (it follows the wire when the wire is
-- dragged, editor.lua), and its signal is the net there at each simulation (automatic names change: the probe keeps
-- the point, not the name).
--
-- Each schematic's canvas draws its plots from the last results at the size they are drawn (imageSource: sharp at any
-- zoom, printed at the printer's resolution). After each simulation the picture of each plot is also kept in the
-- object (obj.image, PNG): the schematic shows it when it is opened again, before the next simulation. Moving,
-- turning, copying, deleting and undoing are lua-gl's, as for any shape.
--
-- Made by init.lua with env = {R =, Plot =, results = function() <the last results> end, theme = function() end,
-- show = function(signals, kind) <the viewer with these signals> end}; returns the module (functions below).

return function(env)
local R,Plot = env.R,env.Plot
local S = {}

S.WIDTH,S.HEIGHT = 300,180			-- a probe's size, in drawing units
S.PICTURE_SCALE = 2					-- pixels per drawing unit of the kept picture

local function isPlot(obj)
	return type(obj) == "table" and obj.shape == "IMAGE" and type(obj.data) == "table" and type(obj.data.plot) == "table"
end
S.isPlot = isPlot

-- The plots of a schematic (default the open one)
function S.plots(sch)
	sch = sch or R.schematic()
	local out = {}
	for _,o in ipairs(sch and sch.cnvobj.drawn.obj or {}) do
		if isPlot(o) then out[#out + 1] = o end
	end
	return out
end

-- The signals a plot shows: its list, or for a probe the net at its point ({} when there is none)
function S.signals(obj,sch)
	sch = sch or R.schematic()
	local spec = obj.data.plot
	if spec.probe then
		local a = obj.data.anchor
		local net = sch and a and sch:netAt(a.x,a.y)
		return net and {net:name()} or {}
	end
	local out = {}
	for _,s in ipairs(spec.signals or {}) do out[#out + 1] = tostring(s) end
	return out
end

-- The plot object (plot.lua) of a plot on the schematic with these results
local function plotOf(obj,sch,res)
	local spec = obj.data.plot
	local sigs = S.signals(obj,sch)
	-- a probe's legend names its net: no title (unless one was given)
	local title = spec.title
	if not title then
		if #sigs == 0 then title = "(no net at the probe)"
		elseif not spec.probe then title = table.concat(sigs,", ") end
	end
	local p = Plot.new{title = title}
	p:setData(res)
	for _,s in ipairs(sigs) do p:add(s,{plot = spec.kind}) end
	return p
end

-- A wxBitmap of the plot, w x h pixels, from these results
local function bitmapOf(obj,sch,res,w,h)
	local bmp = wx.wxBitmap(w,h,24)
	local dc = wx.wxMemoryDC()
	dc:SelectObject(bmp)
	local ok,err = pcall(function() plotOf(obj,sch,res):draw(dc,w,h,env.theme()) end)
	dc:SelectObject(wx.wxNullBitmap)
	dc:delete()
	if not ok then
		R.report("warning","A plot on the schematic: "..tostring(err))
		return nil
	end
	return bmp
end

-- What changes a plot's picture: the results, the size, its spec, the schematic (a probe's net)
local cache = setmetatable({},{__mode = "k"})	-- obj -> {key =, bmp =}
local function keyOf(obj,sch,res,w,h)
	local spec = obj.data.plot
	local u = sch.undo
	return table.concat({tostring(res),w,h,table.concat(spec.signals or {},","),tostring(spec.kind),tostring(spec.title),
		tostring(spec.probe),u and (#u.undoStack..":"..#u.redoStack) or ""},"|")
end

-- The picture of a plot at w x h pixels (the canvas's imageSource), or nil before the first results (the canvas then
-- draws the picture kept in the object)
function S.render(obj,sch,w,h)
	local res = env.results()
	if not res or not wx then return nil end
	local key = keyOf(obj,sch,res,w,h)
	local c = cache[obj]
	if c and c.key == key then return c.bmp end
	local bmp = bitmapOf(obj,sch,res,w,h)
	cache[obj] = {key = key,bmp = bmp}
	return bmp
end

-- Give a schematic's canvas the plots' pictures
function S.attach(sch)
	if not sch or not sch.cnvobj then return end
	sch.cnvobj.options = sch.cnvobj.options or {}
	sch.cnvobj.options.imageSource = function(_,obj,w,h)
		if isPlot(obj) then return S.render(obj,sch,w,h) end
	end
end

-- The PNG data of a bitmap (wxLua cannot copy a memory stream out: through a temporary file)
local function pngOf(bmp)
	local dir = os.getenv("TEMP") or os.getenv("TMP") or os.getenv("TMPDIR") or "/tmp"
	local file = R.files.join(dir,"rigeda-plot-"..tostring(os.time())..tostring(math.random(1e6))..".png")
	if not bmp:SaveFile(file,wx.wxBITMAP_TYPE_PNG) then return nil end
	local data = R.files.readFile(file)
	os.remove(file)
	return data
end

-- Keep the picture of each plot of a schematic (default the open one) from the last results, in the object (so it is
-- saved with the schematic). Returns how many were updated
function S.updatePictures(sch)
	sch = sch or R.schematic()
	local res = env.results()
	if not sch or not res or not wx then return 0 end
	local util = require("lua-gl.utility")
	local n = 0
	for _,obj in ipairs(S.plots(sch)) do
		local w = math.floor(math.abs(obj.x[2]-obj.x[1])*S.PICTURE_SCALE + 0.5)
		local h = math.floor(math.abs(obj.y[2]-obj.y[1])*S.PICTURE_SCALE + 0.5)
		local bmp = w > 1 and h > 1 and bitmapOf(obj,sch,res,w,h)
		local data = bmp and pngOf(bmp)
		if data then
			obj.image = util.base64Encode(data)
			n = n + 1
		end
	end
	if n > 0 then
		sch.dirty = true
		sch.cnvobj:refresh()
	end
	return n
end

-- Put a plot on the open schematic: spec = {x1 =, y1 =, x2 =, y2 =, signals = {...}, kind =, title =}. Can be undone.
-- Returns the object, or nil and why
function S.place(spec)
	local sch = R.schematic()
	if not sch or sch.kind == "drawing" then return nil,"No schematic is open" end
	if type(spec) ~= "table" or not (tonumber(spec.x1) and tonumber(spec.y1) and tonumber(spec.x2) and tonumber(spec.y2)) then
		return nil,"A plot needs its corners: x1, y1, x2, y2"
	end
	local data = {plot = {signals = spec.signals or {},kind = spec.kind,title = spec.title,probe = spec.probe}}
	if spec.anchor then data.anchor = {x = spec.anchor.x,y = spec.anchor.y} end
	local obj,err = sch.cnvobj:drawObj("IMAGE",{{x = spec.x1,y = spec.y1},{x = spec.x2,y = spec.y2}},data)
	if not obj then return nil,err end
	sch.dirty = true
	sch.cnvobj:refresh()
	return obj
end

-- A probe on the wire through x,y of the open schematic: a plot of that net beside the point (w x h, default the
-- probe size). Returns the object, or nil and why
function S.probe(x,y,w,h)
	local sch = R.schematic()
	if not sch or sch.kind == "drawing" then return nil,"No schematic is open" end
	if not sch:netAt(x,y) then return nil,"No wire at "..tostring(x)..","..tostring(y) end
	w,h = w or S.WIDTH,h or S.HEIGHT
	local gx = sch.cnvobj.grid and sch.cnvobj.grid.grid_x or 10
	local gy = sch.cnvobj.grid and sch.cnvobj.grid.grid_y or 10
	local x1,y1 = x + 2*gx,y + 2*gy
	return S.place{x1 = x1,y1 = y1,x2 = x1 + w,y2 = y1 + h,probe = true,anchor = {x = x,y = y}}
end

-- Change a plot's spec (signals, kind, title: the keys given; false removes one). Can be undone
function S.set(obj,changes)
	local sch = R.schematic()
	if not isPlot(obj) or not sch then return nil,"Not a plot on the open schematic" end
	local id = obj.id
	local old = {}
	for k in pairs(changes) do old[k] = obj.data.plot[k] end
	local function apply(t)
		local o = sch.cnvobj:getObjFromID(id)
		if not o then return end
		for k,v in pairs(t) do
			if v == false then v = nil end
			o.data.plot[k] = v
		end
		sch.dirty = true
		sch.cnvobj:refresh()
	end
	local oldSet = {}
	for k in pairs(changes) do
		if old[k] == nil then oldSet[k] = false else oldSet[k] = old[k] end
	end
	apply(changes)
	local back
	back = function()
		apply(oldSet)
		return function()
			apply(changes)
			return back
		end
	end
	sch.undo:func(back)
	return true
end

-- A list typed as text: "out, in v(x)" -> {"out", "in", "v(x)"}
function S.splitSignals(text)
	local out = {}
	for s in tostring(text or ""):gmatch("[^,%s]+") do out[#out + 1] = s end
	return out
end

------------------------------------------------------------------------------------------------------------------------
-- The GUI: Tools > Plot on the schematic, and the right click menus of wires and plots

local function ask(prompt,title,default)
	if not wx then return nil end
	local okG,G = pcall(require,"rigeda.wxgui")
	local s = wx.wxGetTextFromUser(prompt,title,default or "",okG and G.frame or wx.NULL)
	return s ~= "" and s or nil
end

-- Tools > Plot on the schematic: the signals to show, then drag its box
function S.startPlace()
	local sch = R.schematic()
	if not sch or sch.kind == "drawing" then return R.report("warning","Open a schematic to put a plot on it") end
	local text = ask("The signals to plot (net names, as out, in or v(out)), separated by commas or spaces:",
		"Plot on the schematic")
	if not text then return end
	local editor = require("rigeda.editor")
	editor.startDraw("IMAGE",{data = {plot = {signals = S.splitSignals(text)}}})
	R.gui.message("Drag the plot's box")
end

-- The menu of a wire (Probe) and of a plot
function S.itemMenu(item,items)
	if item.kind == "wire" and item.x then
		items[#items + 1] = {label = "Probe (a plot of this net)",action = function(it)
			local obj,err = S.probe(it.x,it.y)
			if not obj then R.report("warning",err) end
		end}
	elseif item.obj and isPlot(item.obj) then
		local obj = item.obj
		local spec = obj.data.plot
		if not spec.probe then
			items[#items + 1] = {label = "Signals...",action = function()
				local text = ask("The signals to plot, separated by commas or spaces:","Plot",
					table.concat(spec.signals or {},", "))
				if text then S.set(obj,{signals = S.splitSignals(text)}) end
			end}
		end
		items[#items + 1] = {label = "Analysis...",action = function()
			local text = ask("The analysis to plot: tran, ac, dc, op, noise ... (empty: the last one)","Plot",
				spec.kind or "")
			S.set(obj,{kind = text or false})
		end}
		items[#items + 1] = {label = "Title...",action = function()
			local text = ask("The plot's title (empty: its signals):","Plot",spec.title or "")
			S.set(obj,{title = text or false})
		end}
		items[#items + 1] = {label = "Open in the waveform viewer",action = function()
			env.show(S.signals(obj),spec.kind)
		end}
	end
end

return S
end
