-- The plot object of the waveform viewer (doc/Plan.md 20): its data, traces, axes, cursors and measurements, drawn on
-- any wx DC by gnuplot (luagnuplot's gnuplot module: commands in, drawing commands out, rendered here). It knows no
-- window: hosts (the viewer window, later a plot on the schematic) give it a DC and a size.
--
--   local plot = Plot.new{title=, xlog=, ylog=}
--   plot:setData(results)         the results of a simulation (the ngspice plugin's): the traces find their signals
--   plot:setSource(key, results[, name])   results of their own for the traces added with opts.source = key (the
--                                 viewer's open results: each its own); nil results take them away. The legend
--                                 names each trace's results when they are not all the same
--   plot:add(signal[, opts])      a trace: opts.plot (tran, ac, dc ...; default the last plot), opts.part for complex
--                                 values (db, mag, phase, real, imag; default the plot's part), opts.color
--                                 ({r,g,b}), opts.label, opts.style ("lines", the default, "points" or
--                                 "linespoints": a dot on each point). A curve of one's own, signal its name:
--                                 opts.data = {x = {...}, y = {...}} (fixed), or opts.compute = function(get,
--                                 results) return x, y end, made again from every new results (get(name) gives a
--                                 signal's values and the x axis, of opts.plot's plot). y values may be complex
--                                 ({re, im}); adding a name shown already replaces it. opts.source: the
--                                 trace's results are those of setSource(key) (default the plot's, setData)
--   plot:setPart(part)            what every trace of complex values shows, and the default of the ones added later
--                                 (db at the start); plot:partShown()   the part they all show, or nil
--   plot:remove(signal[, source]), plot:clear(), plot:traces()
--   plot:zoom(x1, x2[, y1, y2]), plot:autoscale(), plot:ranges()   (x1, x2, y1, y2 in use)
--   plot:zoomX(x1, x2), plot:zoomY(y1, y2)   one axis (nil: automatic), the other kept
--   plot:setScale{xlog =, ylog =}   log axes (xlog nil: log for an AC plot); plot:isXlog(), plot:isYlog()
--   plot:setCursor(n, x), plot:cursorValues(n)   the cursors (1 and 2) and each trace's value there
--   plot:valueAt(signal, x)       a trace's value at x (linear between points)
--   plot:measure(signal, kind[, a, b])   max, min, pp (peak to peak), avg, rms (over the x range shown, or a..b),
--                                 at (the value at a), cross (the first x where it crosses the value a, rising or
--                                 falling as b says), period and freq (from its crossings of a level: the 5th
--                                 argument, else the average of the second half of the range, where a ringing
--                                 signal has settled)
--   plot:addMeasure(signal, kind[, a, b])   a measurement the hosts show; plot:measurements()
--   plot:toPixel(x, y, w, h), plot:fromPixel(px, py, w, h)   between data and a w x h drawing
--   plot:script(w, h, theme)      the gnuplot commands (and the data blocks) of the plot
--   plot:draw(dc, w, h, theme)    draws it (wx; gnuplot): theme = {background=, text=, grid=, cursor=} {r,g,b} each;
--                                 false (nothing drawn) while gnuplot is busy
--   plot:commands(w, h, theme)    gnuplot's drawing commands of the plot at w x h (to keep and draw again); nil
--                                 while gnuplot is busy (Plot.busy(): a paint that came in the middle of it)
--   plot:drawCommands(dc, commands, w, h, theme[, x, y, clip])   draws them with the background and the cursors: at
--                                 x,y of the dc (default 0,0), only inside clip = {x, y, w, h} (dc pixels) if given.
--                                 The cost is that of the commands, not of the size: a plot far bigger than the dc
--                                 (zoomed in on a schematic) draws only its part on the dc, sharp
local M = {}

local Plot = {}
Plot.__index = Plot

-- The plot area of a w x h drawing, as fractions of it (so that data and pixels map without asking gnuplot)
local MARGIN = {left = 0.09,right = 0.97,bottom = 0.12,top = 0.93}
local PALETTE = {{31,111,178},{214,96,45},{31,138,76},{178,58,46},{122,83,170},{184,140,20},{30,150,160},{90,90,90}}

-- A new plot: opts = {title =, xlog =, ylog =} (all optional)
function M.new(opts)
	opts = opts or {}
	return setmetatable({title = opts.title,xlog = opts.xlog,ylog = opts.ylog,list = {},cursors = {},
		measures = {},data = nil,sources = {}},Plot)
end

------------------------------------------------------------------------------------------------------------------------
-- Data and traces

local PARTS = {db = true,mag = true,phase = true,real = true,imag = true}

local function partOf(v,part)
	if type(v) ~= "table" then return v end
	local re,im = v[1],v[2]
	if part == "real" then return re end
	if part == "imag" then return im end
	if part == "phase" then return math.deg(math.atan(im,re)) end
	local m = math.sqrt(re*re + im*im)
	if part == "mag" then return m end
	return 20*math.log(math.max(m,1e-300),10)		-- db
end

-- Find a trace's values in the data: x and y arrays (numbers), or nil,msg
-- A curve of one's own (opts.data or opts.compute): its x and y, or nil and why
-- The results a trace takes its values from: its source's (setSource), else the plot's
local function resultsOf(self,t)
	if t.source ~= nil then
		local s = self.sources[t.source]
		return s and s.results
	end
	return self.data
end

local function own(self,t)
	local res = resultsOf(self,t)
	local x,y
	if t.data then
		x,y = t.data.x,t.data.y
	else
		if not res then return nil,"No results" end
		-- the plot named (no other), else the last one
		local pl = res.plot and res:plot(t.plot)
		if not pl and not t.plot then pl = res.plots and res.plots[#res.plots] end
		local function get(name)
			if not pl then error("no "..tostring(t.plot or "").." plot in the results",0) end
			local vy,vx = pl:get(name)
			if not vy then error("no signal "..tostring(name).." in the "..tostring(pl.kind).." plot",0) end
			return vy,vx
		end
		local ok,a,b = pcall(t.compute,get,res)
		if not ok then return nil,t.signal..": "..tostring(a) end
		if a == nil then return nil,t.signal..": "..tostring(b or "no values") end
		x,y = a,b
		t.kind = pl and pl.kind
	end
	if type(x) ~= "table" or type(y) ~= "table" or #x == 0 or #x ~= #y then
		return nil,t.signal..": x and y should be arrays of the same length (x has "..
			(type(x) == "table" and #x or "none")..", y "..(type(y) == "table" and #y or "none")..")"
	end
	if type(x[1]) == "table" then
		local xs = {}
		for k = 1,#x do xs[k] = type(x[k]) == "table" and x[k][1] or x[k] end
		x = xs
	end
	t.complex = type(y[1]) == "table"
	if t.complex then
		local ys,part = {},t.part or self.part
		for k = 1,#y do ys[k] = partOf(y[k],part) end
		y = ys
	end
	t.kind = t.kind or t.plot
	return x,y
end

local function resolve(self,t)
	if t.data or t.compute then return own(self,t) end
	local res = resultsOf(self,t)
	if not res then return nil,"No results" end
	local pl = res.plot and res:plot(t.plot) or (res.plots and res.plots[#res.plots])
	if not pl then return nil,"No "..tostring(t.plot or "").." plot in the results" end
	local y,x = pl:get(t.signal)
	if not y then return nil,"No signal "..t.signal.." in the "..tostring(pl.kind).." plot" end
	-- real values are used as they are (no copy: a long transient has hundreds of thousands of points)
	local xs,ys = x,y
	if type(x[1]) == "table" then
		xs = {}
		for k = 1,#x do xs[k] = type(x[k]) == "table" and x[k][1] or x[k] end
	end
	if type(y[1]) == "table" then
		ys = {}
		local part = t.part or self.part
		for k = 1,#y do ys[k] = partOf(y[k],part) end
	end
	t.complex = type(y[1]) == "table"
	t.kind = pl.kind
	return xs,ys
end

-- Give the plot results (the ngspice plugin's, or any table with plots and plot(kind):get(name)): every trace
-- finds its signal in them again (a curve of one's own is worked out again)
local function again(self,t)
	t.x,t.y,t.error = nil,nil,nil
	local x,y = resolve(self,t)
	if x then t.x,t.y = x,y else t.error = y end
end

function Plot:setData(results)
	self.data = results
	for _,t in ipairs(self.list) do
		if t.source == nil then again(self,t) end
	end
	return self
end

-- Results of their own for the traces added with opts.source = key (name: what the legend calls them); nil results
-- take them away (their traces wait for them)
function Plot:setSource(key,results,name)
	if results == nil then
		self.sources[key] = nil
	else
		self.sources[key] = {results = results,name = name or tostring(key)}
	end
	for _,t in ipairs(self.list) do
		if t.source == key then again(self,t) end
	end
	return self
end

-- A trace: a signal of the results, or a curve of one's own (opts.data or opts.compute, signal its name; it
-- replaces the trace of its name). Returns the trace, or nil and why. opts, each optional:
--   * plot: the plot of the results, "tran", "ac" ... (default the last one)
--   * part: what complex values show: "db", "phase", "mag", "real" or "imag" (default the plot's, setPart)
--   * color: {r, g, b} (default the next of the palette)
--   * label: the name the legend shows (default the signal)
--   * style: "lines" (the default), "points" or "linespoints"
--   * source: the key of results given with setSource: the signal of those (default the plot's results, setData)
--   * data: {x = {...}, y = {...}}: a fixed curve of one's own (the points as they are now: changing the
--     tables afterwards changes nothing)
--   * compute: function(get, results) return x, y end: a curve of one's own, worked out again from every new
--     results (get(name): a signal's values and the x axis of opts.plot's plot)
function Plot:add(signal,opts)
	opts = opts or {}
	local mine = opts.data ~= nil or opts.compute ~= nil
	local color = opts.color
	for i,t in ipairs(self.list) do
		if t.signal == signal and (mine or t.data or t.compute) then
			-- a curve of one's own replaces the trace of its name (keeping its color)
			color = color or t.color
			table.remove(self.list,i)
			break
		elseif t.signal == signal and t.plot == opts.plot and t.part == opts.part and t.source == opts.source then
			return t
		end
	end
	local data = opts.data
	if type(data) == "table" and type(data.x) == "table" and type(data.y) == "table" then
		data = {x = table.move(data.x,1,#data.x,1,{}),y = table.move(data.y,1,#data.y,1,{})}
	end
	local t = {signal = signal,plot = opts.plot,part = opts.part,label = opts.label,style = opts.style,
		data = data,compute = opts.compute,source = opts.source,
		color = color or PALETTE[(#self.list % #PALETTE) + 1]}
	local x,y = resolve(self,t)
	if x then
		t.x,t.y = x,y
	elseif resultsOf(self,t) then
		return nil,y		-- not in the results (without results yet it waits for them)
	else
		t.error = y
	end
	self.list[#self.list + 1] = t
	return t
end

-- What the traces of complex values (AC) show: db, mag, phase, real or imag. All of them, as they share the y axis;
-- also the default of the traces added later. Returns true, or nil and why
function Plot:setPart(part)
	if not PARTS[part] then return nil,"Not a part of a complex value (db, mag, phase, real, imag): "..tostring(part) end
	self.part = part
	local list,seen,changed = {},{},false
	for _,t in ipairs(self.list) do
		local keep = true
		if t.complex then
			changed = true
			-- a signal shown twice, by two of its parts, would now be the same trace twice
			local key = tostring(t.plot or t.kind).."|"..t.signal
			keep = not seen[key]
			seen[key] = true
			t.part,t._info,t._yr = nil,nil,nil
			t.x,t.y = resolve(self,t)
		end
		if keep then list[#list + 1] = t end
	end
	self.list = list
	if changed then self.yr = nil end		-- a y zoom in dB means nothing in degrees
	return true
end

-- The part the traces of complex values show (without any: the default); nil when they show different ones
function Plot:partShown()
	local shown
	for _,t in ipairs(self.list) do
		if t.complex then
			local part = t.part or self.part or "db"
			if shown and shown ~= part then return nil end
			shown = part
		end
	end
	return shown or self.part or "db"
end

-- Take out the traces of a signal (or a curve's name); source given: only those of that source
function Plot:remove(signal,source)
	for i = #self.list,1,-1 do
		local t = self.list[i]
		if t.signal == signal and (source == nil or t.source == source) then table.remove(self.list,i) end
	end
end

-- Take out every trace and measurement
function Plot:clear()
	self.list,self.measures = {},{}
end

-- The traces: {{signal =, plot =, kind =, x =, y =, color =, label =, complex =, error =}, ...}
function Plot:traces()
	return self.list
end

-- A log x axis: as told (xlog), else for an AC plot, from the traces shown now (a transient shown after an AC plot is
-- linear again)
function Plot:isXlog()
	if self.xlog ~= nil then return self.xlog end
	return self.list[1] ~= nil and self.list[1].kind == "ac"
end

-- A log y axis
function Plot:isYlog()
	return self.ylog and true or false
end

-- Log axes: opts = {xlog =, ylog =} (the keys given; xauto = true: log x for an AC plot, linear otherwise). A zoom made
-- on the other scale is taken away
function Plot:setScale(opts)
	if opts.xlog ~= nil or opts.xauto then
		local was = self:isXlog()
		if opts.xauto then self.xlog = nil else self.xlog = opts.xlog end
		if was ~= self:isXlog() then self.xr = nil end
	end
	if opts.ylog ~= nil then
		if (opts.ylog and true or false) ~= self:isYlog() then self.yr = nil end
		self.ylog = opts.ylog and true or false
	end
end

------------------------------------------------------------------------------------------------------------------------
-- Ranges

-- A trace's extents, worked out once: {n =, xa =, xb =, ya =, yb =, mono = <x never goes down>}; on log axes
-- (logx, logy) only the values above 0 count
local function infoOf(t,logx,logy)
	local xs,ys = t.x,t.y
	local i = t._info
	logx,logy = logx and true or false,logy and true or false
	if i and i.n == #xs and i.x == xs and i.y == ys and i.logx == logx and i.logy == logy then return i end
	local xa,xb,ya,yb = math.huge,-math.huge,math.huge,-math.huge
	local mono,prev = true,-math.huge
	for k = 1,#xs do
		local x,y = xs[k],ys[k]
		if x < prev then mono = false end
		prev = x
		if not logx or x > 0 then
			if x < xa then xa = x end
			if x > xb then xb = x end
			if y == y and (not logy or y > 0) then
				if y < ya then ya = y end
				if y > yb then yb = y end
			end
		end
	end
	i = {n = #xs,x = xs,y = ys,xa = xa <= xb and xa or nil,xb = xa <= xb and xb or nil,ya = ya <= yb and ya or nil,
		yb = ya <= yb and yb or nil,mono = mono,logx = logx,logy = logy}
	t._info = i
	return i
end

-- The first index whose x is >= v (x never going down), from 1 to n + 1
local function lowerBound(xs,v)
	local lo,hi = 1,#xs + 1
	while lo < hi do
		local mid = (lo + hi)//2
		if xs[mid] < v then lo = mid + 1 else hi = mid end
	end
	return lo
end

-- The indices of a trace's points from x1 to x2 (with one point beyond each end): i1, i2
local function span(t,x1,x2)
	local n = #t.x
	local i = t._info
	if not (i and i.x == t.x and i.n == n) then i = infoOf(t) end
	if not x1 or not i.mono then return 1,n end
	local i1 = math.max(1,lowerBound(t.x,x1) - 1)
	local i2 = math.min(n,lowerBound(t.x,x2) + 1)
	return i1,i2
end

-- The x and y extents of the traces (y only over x1..x2 when given)
local function extents(self,x1,x2)
	local xa,xb,ya,yb
	local logx,logy = self:isXlog(),self:isYlog()
	for _,t in ipairs(self.list) do
		local i = t.x and #t.x > 0 and infoOf(t,logx,logy)
		if i and i.xa then
			xa,xb = math.min(xa or i.xa,i.xa),math.max(xb or i.xb,i.xb)
			local ta,tb
			if not x1 or (x1 <= i.xa and x2 >= i.xb) then
				ta,tb = i.ya,i.yb
			else
				local c = t._yr
				if c and c[1] == x1 and c[2] == x2 and c[5] == i then
					ta,tb = c[3],c[4]
				else
					local xs,ys = t.x,t.y
					local i1,i2 = span(t,x1,x2)
					for k = i1,i2 do
						local x,y = xs[k],ys[k]
						if y == y and x >= x1 and x <= x2 and (not logy or y > 0) then
							if not ta or y < ta then ta = y end
							if not tb or y > tb then tb = y end
						end
					end
					t._yr = {x1,x2,ta,tb,i}
				end
			end
			if ta then ya,yb = math.min(ya or ta,ta),math.max(yb or tb,tb) end
		end
	end
	return xa,xb,ya,yb
end

-- Show x from x1 to x2, and y from y1 to y2 if given (else y fits what is shown)
function Plot:zoom(x1,x2,y1,y2)
	if x1 and x2 and x1 > x2 then x1,x2 = x2,x1 end
	if y1 and y2 and y1 > y2 then y1,y2 = y2,y1 end
	self.xr = x1 and {x1,x2} or nil
	self.yr = y1 and {y1,y2} or nil
end

-- Show x from x1 to x2 (nil: all of it), the y range kept
function Plot:zoomX(x1,x2)
	if x1 and x2 and x1 > x2 then x1,x2 = x2,x1 end
	self.xr = x1 and x2 and {x1,x2} or nil
end

-- Show y from y1 to y2 (nil: fit what is shown), the x range kept
function Plot:zoomY(y1,y2)
	if y1 and y2 and y1 > y2 then y1,y2 = y2,y1 end
	self.yr = y1 and y2 and {y1,y2} or nil
end

-- Show everything: the zoom taken away
function Plot:autoscale()
	self.xr,self.yr = nil,nil
end

-- The ranges in use: x1, x2, y1, y2 (the zoom, else the data with a margin above and below)
function Plot:ranges()
	local xa,xb = extents(self)
	local logx,logy = self:isXlog(),self:isYlog()
	local x1,x2 = xa or (logx and 1 or 0),xb or (logx and 10 or 1)
	if self.xr then x1,x2 = self.xr[1],self.xr[2] end
	if x1 == x2 then
		if logx then x1,x2 = x1/2,x2*2 else x1,x2 = x1 - 0.5,x2 + 0.5 end
	end
	if self.yr then return x1,x2,self.yr[1],self.yr[2] end
	local _,_,ya,yb = extents(self,x1,x2)
	if logy then
		ya,yb = ya or 1,yb or 10
		if ya == yb then ya,yb = ya/2,yb*2 end
		local m = (yb/ya)^0.06
		return x1,x2,ya/m,yb*m
	end
	ya,yb = ya or 0,yb or 1
	if ya == yb then ya,yb = ya - 0.5,yb + 0.5 end
	local m = (yb - ya)*0.06
	return x1,x2,ya - m,yb + m
end

------------------------------------------------------------------------------------------------------------------------
-- Mapping

local function axis(v,a,b,log)
	if log then
		v,a,b = math.log(math.max(v,1e-300),10),math.log(math.max(a,1e-300),10),math.log(math.max(b,1e-300),10)
	end
	return (v - a)/(b - a)
end

local function unaxis(f,a,b,log)
	if log then
		a,b = math.log(math.max(a,1e-300),10),math.log(math.max(b,1e-300),10)
		return 10^(a + f*(b - a))
	end
	return a + f*(b - a)
end

-- The pixel of a data point in a w x h drawing
function Plot:toPixel(x,y,w,h)
	local x1,x2,y1,y2 = self:ranges()
	local px = w*MARGIN.left + axis(x,x1,x2,self:isXlog())*w*(MARGIN.right - MARGIN.left)
	local py = h*(1 - MARGIN.bottom) - axis(y,y1,y2,self:isYlog())*h*(MARGIN.top - MARGIN.bottom)
	return px,py
end

-- The data point of a pixel in a w x h drawing
function Plot:fromPixel(px,py,w,h)
	local x1,x2,y1,y2 = self:ranges()
	local fx = (px - w*MARGIN.left)/(w*(MARGIN.right - MARGIN.left))
	local fy = (h*(1 - MARGIN.bottom) - py)/(h*(MARGIN.top - MARGIN.bottom))
	return unaxis(fx,x1,x2,self:isXlog()),unaxis(fy,y1,y2,self:isYlog())
end

-- true when px,py is in the plot area of a w x h drawing
function Plot:inArea(px,py,w,h)
	return px >= w*MARGIN.left and px <= w*MARGIN.right and py >= h*(1 - MARGIN.top) and py <= h*(1 - MARGIN.bottom)
end

------------------------------------------------------------------------------------------------------------------------
-- Values, cursors and measurements

local function findTrace(self,signal)
	if type(signal) == "table" then return signal end
	for _,t in ipairs(self.list) do
		if t.signal == signal then return t end
	end
end

local function interp(t,x)
	local xs,ys = t.x,t.y
	if not xs or #xs == 0 then return nil end
	if x <= xs[1] then return ys[1] end
	if x >= xs[#xs] then return ys[#ys] end
	local lo,hi = 1,#xs
	while hi - lo > 1 do
		local mid = (lo + hi)//2
		if xs[mid] <= x then lo = mid else hi = mid end
	end
	local f = (x - xs[lo])/(xs[hi] - xs[lo])
	return ys[lo] + f*(ys[hi] - ys[lo])
end

-- A trace's value at x (linear between its points), or nil
function Plot:valueAt(signal,x)
	local t = findTrace(self,signal)
	return t and interp(t,x)
end

-- Put cursor n (1 or 2) at x; nil takes it away
function Plot:setCursor(n,x)
	self.cursors[n] = x
end

-- The values of the traces at cursor n: {{signal=, value=}, ...}, and its x
function Plot:cursorValues(n)
	local x = self.cursors[n]
	if not x then return nil end
	local out = {}
	for _,t in ipairs(self.list) do
		out[#out + 1] = {signal = t.label or t.signal,value = interp(t,x)}
	end
	return out,x
end

-- The points of a trace between a and b (default: the x range shown)
local function window(self,t,a,b)
	if not a then
		local x1,x2 = self:ranges()
		a,b = x1,x2
	end
	local xs,ys = {},{}
	for k = 1,#(t.x or {}) do
		if t.x[k] >= a and t.x[k] <= b then
			xs[#xs + 1],ys[#ys + 1] = t.x[k],t.y[k]
		end
	end
	return xs,ys
end

-- The x where the trace crosses value v (dir: "rise", "fall" or nil: either), the n-th time (default the first)
local function crossings(t,v,dir)
	local out = {}
	local xs,ys = t.x or {},t.y or {}
	for k = 2,#xs do
		local a,b = ys[k-1] - v,ys[k] - v
		local rise,fall = a < 0 and b >= 0,a > 0 and b <= 0
		if (rise and dir ~= "fall") or (fall and dir ~= "rise") then
			out[#out + 1] = xs[k-1] + (xs[k] - xs[k-1])*(-a)/(b - a)
		end
	end
	return out
end

-- A trace's measurement, or nil and why. kind: max, min, pp (peak to peak), avg, rms (over the x range shown, or
-- a..b), at (the value at x = a), cross (the first x where it crosses a; b = "rise" or "fall"), period and freq (from
-- its crossings of level, default the average of the second half of the range, where a ringing signal has settled)
function Plot:measure(signal,kind,a,b,level)
	local t = findTrace(self,signal)
	if not t or not t.x then return nil,"No trace "..tostring(signal) end
	if kind == "at" then return interp(t,a) end
	if kind == "cross" then
		return crossings(t,a,b)[1]
	end
	local xs,ys = window(self,t,a,b)
	if #ys == 0 then return nil,"No points in the range" end
	local mn,mx = math.huge,-math.huge
	for _,y in ipairs(ys) do mn,mx = math.min(mn,y),math.max(mx,y) end
	if kind == "max" then return mx end
	if kind == "min" then return mn end
	if kind == "pp" then return mx - mn end
	if kind == "avg" or kind == "rms" then
		if #xs == 1 then return kind == "avg" and ys[1] or math.abs(ys[1]) end
		-- trapezoids, as the points are not evenly spaced
		local s = 0
		for k = 2,#xs do
			local y1,y2 = ys[k-1],ys[k]
			if kind == "rms" then y1,y2 = y1*y1,y2*y2 end
			s = s + (y1 + y2)/2*(xs[k] - xs[k-1])
		end
		s = s/(xs[#xs] - xs[1])
		return kind == "rms" and math.sqrt(s) or s
	end
	if kind == "period" or kind == "freq" then
		-- Crossings of a level in one direction (rising, else falling) are whole periods apart. The level: the one
		-- given, else the average of the second half of the range, where a ringing signal has settled (its crossings
		-- of its final level are exactly one damped period apart; for a steady signal any level inside its swing will
		-- do). The halfway point of the swing would not do for a decaying ringing
		if not level then
			local s,n,half = 0,0,xs[1] + (xs[#xs] - xs[1])/2
			for k = 2,#xs do
				if xs[k] >= half then
					s = s + (ys[k] + ys[k-1])/2*(xs[k] - xs[k-1])
					n = n + (xs[k] - xs[k-1])
				end
			end
			level = n > 0 and s/n or (mn + mx)/2
			if level <= mn or level >= mx then level = (mn + mx)/2 end
		end
		local w = {x = xs,y = ys}
		local c = crossings(w,level,"rise")
		if #c < 2 then c = crossings(w,level,"fall") end
		if #c < 2 then return nil,"Less than a whole period in the range" end
		local p = (c[#c] - c[1])/(#c - 1)
		return kind == "freq" and 1/p or p
	end
	return nil,"Unknown measurement "..tostring(kind)
end

-- A measurement the hosts show (the viewer's readout), as measure
function Plot:addMeasure(signal,kind,a,b,level)
	self.measures[#self.measures + 1] = {signal = signal,kind = kind,a = a,b = b,level = level}
end

-- The measurements with their values: {{signal=, kind=, value=, error=}, ...}
function Plot:measurements()
	local out = {}
	for _,m in ipairs(self.measures) do
		local v,err = self:measure(m.signal,m.kind,m.a,m.b,m.level)
		out[#out + 1] = {signal = m.signal,kind = m.kind,a = m.a,b = m.b,value = v,error = err}
	end
	return out
end

------------------------------------------------------------------------------------------------------------------------
-- gnuplot

local PREFIX = {[-5] = "f",[-4] = "p",[-3] = "n",[-2] = "u",[-1] = "m",[0] = "",[1] = "k",[2] = "M",[3] = "G",
	[4] = "T"}

-- An engineering number: 1.5m, 500u, 2.2k
function M.eng(v)
	if type(v) ~= "number" then return tostring(v) end
	if v ~= v or v == math.huge or v == -math.huge then return tostring(v) end
	if math.abs(v) < 5e-19 then return "0" end		-- (below a thousandth of a femto: numerical noise)
	local e = math.floor(math.log(math.abs(v),10)/3)
	e = math.max(-5,math.min(4,e))
	local m = v/10^(3*e)
	if math.abs(m) >= 999.95 and e < 4 then m,e = m/1000,e + 1 end
	return string.format("%.4g",m)..PREFIX[e]
end

-- Ticks of a linear axis from a to b: about n of them at 1, 2 or 5 times a power of ten, labelled in engineering
-- notation (the gnuplot list: ("1m" 0.001, ...))
local function ticks(a,b,n)
	local raw = (b - a)/(n or 8)
	if raw <= 0 then return nil end
	local p10 = 10^math.floor(math.log(raw,10))
	local step = p10
	for _,m in ipairs{1,2,5,10} do
		if m*p10 >= raw then step = m*p10 break end
	end
	local out = {}
	local k = math.ceil(a/step - 1e-9)
	while k*step <= b + step*1e-9 and #out < 50 do
		local v = k*step
		if math.abs(v) < step*1e-9 then v = 0 end
		out[#out + 1] = string.format('"%s" %.12g',M.eng(v),v)
		k = k + 1
	end
	return "("..table.concat(out,", ")..")"
end

local function hex(c)
	return string.format("#%02x%02x%02x",c[1],c[2],c[3])
end

local function quote(s)
	return '"'..tostring(s):gsub('"',"'")..'"'
end

-- The points of a trace gnuplot needs to draw it cols pixels wide over x1..x2: of each run of points in one pixel
-- column, the first, the lowest, the highest and the last, in their order (the line looks the same, its peaks
-- kept), and the points outside the range (one column each side). Returns the array of indices (all of them when
-- there are not many). NaN values are left out. i1, i2: only the points from i1 to i2 (default all)
function M.thin(xs,ys,x1,x2,cols,logx,i1,i2)
	local n = #xs
	i1,i2 = i1 or 1,i2 or n
	local out = {}
	if i2 - i1 + 1 <= 4*cols then
		for k = i1,i2 do
			if ys[k] == ys[k] then out[#out + 1] = k end
		end
		return out
	end
	local fx = logx and function(x) return x > 0 and math.log(x,10) or -math.huge end or function(x) return x end
	local a,b = fx(x1),fx(x2)
	if not (b > a) then a,b = a - 1,a + 1 end
	local scale = cols/(b - a)
	local col,first,last,lo,hi
	local function flush()
		if not first then return end
		local idx = {first,lo,hi,last}
		table.sort(idx)
		local prev
		for _,k in ipairs(idx) do
			if k ~= prev then out[#out + 1] = k end
			prev = k
		end
	end
	for k = i1,i2 do
		local y = ys[k]
		if y == y then
			local c = math.floor((fx(xs[k]) - a)*scale)
			if c < 0 then c = -1 elseif c >= cols then c = cols end
			if c ~= col then
				flush()
				col,first,lo,hi = c,k,k,k
			else
				if y < ys[lo] then lo = k end
				if y > ys[hi] then hi = k end
			end
			last = k
		end
	end
	flush()
	return out
end

-- How a trace is drawn (opts.style): gnuplot's with clause
local STYLES = {lines = "lines lw 2",points = "points pt 7",linespoints = "linespoints lw 2 pt 7"}

-- The gnuplot commands of the plot (a list) and its data blocks ({name = text})
function Plot:script(w,h,theme)
	theme = theme or {}
	local x1,x2,y1,y2 = self:ranges()
	local text = hex(theme.text or {0,0,0})
	local cmds = {
		"reset",
		string.format("set terminal luacmd size %d,%d",w,h),
		string.format("set lmargin at screen %g",MARGIN.left),string.format("set rmargin at screen %g",MARGIN.right),
		string.format("set bmargin at screen %g",MARGIN.bottom),string.format("set tmargin at screen %g",MARGIN.top),
		string.format("set xrange [%.17g:%.17g]",x1,x2),string.format("set yrange [%.17g:%.17g]",y1,y2),
		"set border lc rgb "..quote(text),
		"set tics textcolor rgb "..quote(text),
		"set grid lc rgb "..quote(hex(theme.grid or {200,200,200})).." lw 1",
		"set key top right textcolor rgb "..quote(text),
	}
	-- linear axes: ticks of our own, labelled 500u, 1m...; log axes: gnuplot's decades as 10, 100, 1k
	if self:isXlog() then
		cmds[#cmds + 1] = "set logscale x"
		cmds[#cmds + 1] = "set format x '%.0s%c'"
	else
		local tx = ticks(x1,x2,math.max(3,math.floor(w/110)))
		if tx then cmds[#cmds + 1] = "set xtics "..tx end
	end
	if self:isYlog() then
		cmds[#cmds + 1] = "set logscale y"
		cmds[#cmds + 1] = "set format y '%.0s%c'"
	else
		local ty = ticks(y1,y2,math.max(3,math.floor(h/60)))
		if ty then cmds[#cmds + 1] = "set ytics "..ty end
	end
	if self.title then cmds[#cmds + 1] = "set title "..quote(self.title).." textcolor rgb "..quote(text) end
	local blocks,parts = {},{}
	local cols = math.max(50,math.floor(w*(MARGIN.right - MARGIN.left)))
	-- traces of more than one results: the legend says whose each is
	local whose,mixed
	for _,t in ipairs(self.list) do
		local k = t.source == nil and "" or t.source
		if whose ~= nil and whose ~= k then mixed = true end
		whose = k
	end
	for i,t in ipairs(self.list) do
		if t.x then
			local rows = {}
			local i1,i2 = span(t,x1,x2)
			for _,k in ipairs(M.thin(t.x,t.y,x1,x2,cols,self:isXlog(),i1,i2)) do
				rows[#rows + 1] = string.format("%.10g %.10g",t.x[k],t.y[k])
			end
			local name = "$T"..i
			blocks[name] = table.concat(rows,"\n")
			local with = STYLES[t.style] or STYLES.lines
			parts[#parts + 1] = name.." with "..with.." lc rgb "..quote(hex(t.color)).." title "..
				quote(t.label or (t.signal..(t.complex and (" ("..(t.part or self.part or "db")..")") or "")..
					(mixed and t.source ~= nil and self.sources[t.source] and (" ["..self.sources[t.source].name.."]")
					or "")))
		end
	end
	if #parts == 0 then
		cmds[#cmds + 1] = "set label 1 'No signals: add some' at graph 0.5,0.5 center textcolor rgb "..quote(text)
		cmds[#cmds + 1] = "plot 1/0 notitle"
	else
		cmds[#cmds + 1] = "plot "..table.concat(parts,", ")
	end
	return cmds,blocks
end

-- Render luacmd drawing commands on a DC (after luagnuplot's wxgnuplot renderer, drawing on the DC it is given)
local CMD = {MOVE = 0,VECTOR = 1,TEXT = 2,COLOR = 3,LINEWIDTH = 4,LINETYPE = 5,POINT = 6,FILLBOX = 7,ANGLE = 9,
	JUSTIFY = 10}

-- Drawn with wxDC calls only, so that any DC takes it: a memory DC, a printer DC, or the wxGCDC the canvas paints
-- with (wxLua makes no graphics context from a wxGCDC). The callers that want smooth lines give a wxGCDC (draw does)
local function render(dc,commands,ox,oy,clip)
	local floor = math.floor
	-- the lines are cut to the runs that come near the clip (a plot zoomed far in has most of them off the DC)
	local cx1,cy1,cx2,cy2
	if clip then
		cx1,cy1,cx2,cy2 = clip[1]-8,clip[2]-8,clip[1]+clip[3]+8,clip[2]+clip[4]+8
	end
	local function near(a,b)
		return not ((a[1] < cx1 and b[1] < cx1) or (a[1] > cx2 and b[1] > cx2) or
			(a[2] < cy1 and b[2] < cy1) or (a[2] > cy2 and b[2] > cy2))
	end
	local function X(v) return floor(v + ox + 0.5) end
	local function Y(v) return floor(v + oy + 0.5) end
	-- a point the DC can take: finite, and not far outside any canvas (a huge one makes GDI+ crawl)
	local LIMIT = 1e6
	local function ok(x,y) return x == x and y == y and x > -LIMIT and x < LIMIT and y > -LIMIT and y < LIMIT end
	local colour = wx.wxColour(0,0,0)
	local width,style = 1,wx.wxPENSTYLE_SOLID
	local justify,angle = 0,0
	dc:SetFont(wx.wxFont(9,wx.wxFONTFAMILY_SWISS,wx.wxFONTSTYLE_NORMAL,wx.wxFONTWEIGHT_NORMAL))
	local pts = {}
	local function colourOf(v)
		return wx.wxColour((v >> 16) & 255,(v >> 8) & 255,v & 255)
	end
	local function flush()
		if #pts > 1 then
			local pen = wx.wxPen(colour,width,style)
			pen:SetCap(wx.wxCAP_ROUND)
			pen:SetJoin(wx.wxJOIN_ROUND)
			dc:SetPen(pen)
			if not clip then
				dc:DrawLines(pts)
			else
				local run = {}
				for k = 2,#pts do
					if near(pts[k-1],pts[k]) then
						if #run == 0 then run[1] = pts[k-1] end
						run[#run + 1] = pts[k]
					elseif #run > 0 then
						dc:DrawLines(run)
						run = {}
					end
				end
				if #run > 1 then dc:DrawLines(run) end
			end
		end
		pts = {}
	end
	for _,c in ipairs(commands) do
		local t = c.type
		if (t == CMD.MOVE or t == CMD.VECTOR or t == CMD.TEXT or t == CMD.POINT or t == CMD.FILLBOX) and
				not ok(c.x or 0,c.y or 0) then
			flush()		-- a point the DC cannot take: the line breaks there
		elseif t == CMD.MOVE then
			flush()
			pts = {{X(c.x),Y(c.y)}}
		elseif t == CMD.VECTOR then
			pts[#pts + 1] = {X(c.x),Y(c.y)}
		else
			flush()
			if t == CMD.TEXT and c.text then
				dc:SetTextForeground(colour)
				local tw,th = dc:GetTextExtent(c.text)
				local dx = justify == 2 and -tw or justify == 1 and -tw/2 or 0
				local dy = -th/2
				local x,y = c.x,c.y
				if angle ~= 0 then
					local r = math.rad(angle)
					x,y = x + dx*math.cos(r) + dy*math.sin(r),y - dx*math.sin(r) + dy*math.cos(r)
					dc:DrawRotatedText(c.text,X(x),Y(y),angle)
				else
					dc:DrawText(c.text,X(x + dx),Y(y + dy))
				end
			elseif t == CMD.COLOR and c.color then
				colour = colourOf(c.color)
			elseif t == CMD.LINEWIDTH then
				width = math.max(1,math.floor(c.value or 1))
			elseif t == CMD.LINETYPE then
				local lt = c.x or 0
				style = (lt == -1 or lt == 2) and wx.wxPENSTYLE_DOT or lt == 1 and wx.wxPENSTYLE_LONG_DASH or
					lt == 3 and wx.wxPENSTYLE_SHORT_DASH or wx.wxPENSTYLE_SOLID
			elseif t == CMD.POINT then
				dc:SetPen(wx.wxPen(colour,1,wx.wxPENSTYLE_SOLID))
				dc:SetBrush(wx.wxBrush(colour,wx.wxBRUSHSTYLE_SOLID))
				dc:DrawEllipse(X(c.x - 4),Y(c.y - 4),8,8)
			elseif t == CMD.FILLBOX then
				local fill = c.color and colourOf(c.color) or colour
				dc:SetPen(wx.wxPen(fill,1,wx.wxPENSTYLE_SOLID))
				dc:SetBrush(wx.wxBrush(fill,wx.wxBRUSHSTYLE_SOLID))
				dc:DrawRectangle(X(c.x),Y(c.y),floor(c.x2 + 0.5),floor(c.y2 + 0.5))
			elseif t == CMD.JUSTIFY then
				justify = c.x
			elseif t == CMD.ANGLE then
				angle = c.value or 0
			end
		end
	end
	flush()
end

local gnuplot
-- gnuplot is running: on Windows it lets the window messages through while it works, so a paint (or a timer) can
-- come in the middle of it; gnuplot must not be started again then (it is one gnuplot, and each such paint would
-- start the next one: the window repaints forever)
local running = false
-- true while gnuplot is drawing (a paint that came in the middle of it)
function M.busy() return running end

-- gnuplot's drawing commands of the plot at w x h, to keep and draw again with drawCommands; nil while gnuplot
-- is busy
function Plot:commands(w,h,theme)
	if running then return nil end
	gnuplot = gnuplot or require("gnuplot")
	running = true
	local ok,res = pcall(function()
		if not gnuplot.is_initialized() then gnuplot.init() end
		local cmds,blocks = self:script(w,h,theme or {})
		for name,text in pairs(blocks) do gnuplot.set_datablock(name,text) end
		for _,c in ipairs(cmds) do gnuplot.cmd(c) end
		local r = gnuplot.get_commands()
		return r and r.commands or {}
	end)
	running = false
	if not ok then error(res,0) end
	return res
end

-- Draw commands (from plot:commands) with the background and the cursors on a wx DC: at x,y (default 0,0), only
-- inside clip = {x, y, w, h} if given
function Plot:drawCommands(dc,commands,w,h,theme,x,y,clip)
	theme = theme or {}
	x,y = x or 0,y or 0
	if clip then dc:SetClippingRegion(clip[1],clip[2],clip[3],clip[4]) end
	local bg = theme.background or {255,255,255}
	local bgc = wx.wxColour(bg[1],bg[2],bg[3])
	dc:SetPen(wx.wxPen(bgc,1,wx.wxPENSTYLE_SOLID))
	dc:SetBrush(wx.wxBrush(bgc,wx.wxBRUSHSTYLE_SOLID))
	dc:DrawRectangle(x,y,w,h)
	render(dc,commands,x,y,clip)
	-- the cursors over the plot
	local cc = theme.cursor or {242,177,52}
	local ccol = wx.wxColour(cc[1],cc[2],cc[3])
	for n = 1,2 do
		local cx = self.cursors[n]
		if cx then
			local px = math.floor(self:toPixel(cx,0,w,h) + x + 0.5)
			dc:SetPen(wx.wxPen(ccol,2,n == 1 and wx.wxPENSTYLE_SOLID or wx.wxPENSTYLE_SHORT_DASH))
			dc:DrawLine(px,math.floor(y + h*(1 - MARGIN.top)),px,math.floor(y + h*(1 - MARGIN.bottom)))
			dc:SetFont(wx.wxFont(9,wx.wxFONTFAMILY_SWISS,wx.wxFONTSTYLE_NORMAL,wx.wxFONTWEIGHT_BOLD))
			dc:SetTextForeground(ccol)
			dc:DrawText(tostring(n),px + 4,math.floor(y + h*(1 - MARGIN.top) + 2))
		end
	end
	if clip then dc:DestroyClippingRegion() end
end

-- Draw the plot on a wx DC at w x h: theme = {background =, text =, grid =, cursor =} ({r,g,b} each). false (nothing
-- drawn) while gnuplot is busy. (On a wxGCDC over the DC for smooth lines, when the DC is one wxGCDC takes)
function Plot:draw(dc,w,h,theme)
	if running then return false end
	theme = theme or {}
	local bg = theme.background or {255,255,255}
	dc:SetBackground(wx.wxBrush(wx.wxColour(bg[1],bg[2],bg[3]),wx.wxBRUSHSTYLE_SOLID))
	dc:Clear()
	local ok,gdc = pcall(wx.wxGCDC,dc)
	if not ok then gdc = nil end
	local commands = self:commands(w,h,theme)
	if commands then self:drawCommands(gdc or dc,commands,w,h,theme) end
	if gdc then gdc:delete() end
	return commands ~= nil
end

M.MARGIN = MARGIN
M.Object = Plot		-- the plot object's methods (plot:add ...), for help()
return M
