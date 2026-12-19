-- Back annotation (doc/Plan.md 22), part of the waves plugin: results shown as property texts. A text $(@gm) on an
-- instance is the instance's gm, $(@v.D) the voltage at its pin D, $(@i.D) the current into it (the keys are the
-- simulator's: results:annotation, the ngspice plugin's devices.lua). A key can fix its own point: $(@gm@op),
-- $(@gm@tran=1m), $(@vout@dc=0.9). A value that is missing (not simulated, not saved) hides its text.
--
-- The annotation point of a schematic: the operating point, or an x (time, sweep value, frequency) of an analysis;
-- by default (auto) the operating point when the results have one, else the end of the last analysis. It can follow
-- cursor 1 of the waveform viewer. Reset clears the values (the texts hide) until the next simulation.
-- The values are kept in the schematic's data (schematic.data.annotation, saved with it), by instance path: a
-- schematic opens annotated, and a block shows the values of the copy it was descended through.
-- With the setting saveAnnotated the simulation saves what the texts show, the open schematic's and those inside
-- its blocks for every copy (simulationPrepare).
--
-- Made by init.lua with env = {R =, results = function() <the last results> end, settings = function() end};
-- returns the module (functions below).

return function(env)
local R = env.R
local A = {}

local SUFFIX = {f = 1e-15,p = 1e-12,n = 1e-9,u = 1e-6,m = 1e-3,k = 1e3,meg = 1e6,g = 1e9,t = 1e12}

-- A number as SPICE writes it: 1m, 2.5u, 3meg, 1e-3
function A.number(s)
	s = tostring(s):lower():gsub("%s","")
	local n = tonumber(s)
	if n then return n end
	local num,suf = s:match("^([%d%.eE%+%-]+)(%a+)$")
	n = num and tonumber(num)
	if not n then return nil end
	for k,f in pairs(SUFFIX) do
		if suf:sub(1,#k) == k and (k ~= "m" or suf:sub(1,3) ~= "meg") then return n*f end
	end
	return nil
end

-- A key and the point it fixes ("gm@tran=1m"): the key of the results and {kind =, x =} or nil
function A.parseKey(key)
	local base,spec = key:match("^(.-)@(.+)$")
	if not base then return key,nil end
	if spec:lower() == "op" then return base,{kind = "op"} end
	local kind,xs = spec:match("^(%a+)=(.+)$")
	local x = xs and A.number(xs)
	if not x then return base,nil end
	return base,{kind = kind:lower(),x = x}
end

-- The @ keys of a format
function A.keysOf(format)
	local out = {}
	for b in format:gmatch("%$(%b())") do
		local name = b:sub(2,-2)
		if name:sub(1,1) == "@" then
			local key = name:sub(2):match("^(.-)|") or name:sub(2)
			out[#out + 1] = key
		end
	end
	return out
end

-- The top of a path as kept in the file: relative to the project's folder when it is in it
local function topKey(file)
	local prj = R.project and R.project()
	local f = tostring(file or ""):gsub("\\","/")
	if prj and prj.folder then
		local base = tostring(prj.folder):gsub("\\","/"):gsub("/$","").."/"
		if f:sub(1,#base):lower() == base:lower() then return f:sub(#base + 1) end
	end
	return f
end

local function valueKey(path,key)
	return topKey(path.top).."|"..table.concat(path.ids,".").."|"..key
end

-- The annotation state of a schematic: {point = nil (auto) | false (reset) | {kind =, x =}, follow =, values = {}}
function A.state(sch)
	sch.data = sch.data or {}
	local st = sch.data.annotation
	if type(st) ~= "table" then
		st = {values = {}}
		sch.data.annotation = st
	end
	st.values = st.values or {}
	return st
end

-- The @ resolver (rigeda.formats): the kept value of the instance's key
function A.resolve(inst,key)
	local sch = inst.schematic
	if not sch or type(sch.data) ~= "table" or type(sch.data.annotation) ~= "table" then return nil end
	local e = sch.data.annotation.values and sch.data.annotation.values[valueKey(sch:instancePath(inst),key)]
	if e then return e[1],e[2] end
	return nil
end

-- The texts of a schematic's instances with their keys: calls f(inst, key) for each @ key
local function eachKey(sch,f)
	for _,inst in ipairs(sch:instances()) do
		for _,o in ipairs(inst:propertyTexts()) do
			for _,key in ipairs(A.keysOf(o.data.format)) do f(inst,key) end
		end
	end
end

-- The results that annotate a schematic (the last ones, when a simulator gives values by instance path)
local function liveResults()
	local res = env.results()
	if res and type(res.annotation) == "function" and res.top then return res end
end

-- The point in use: the state's, or auto from the results. nil when reset or nothing to annotate at
function A.point(sch,res)
	local st = A.state(sch)
	if st.point == false then return nil end
	if type(st.point) == "table" then return st.point end
	res = res or liveResults()
	if not res then return nil end
	if res:plot("op") then return {kind = "op"} end
	local pl = res.plots and res.plots[#res.plots]
	if not pl or not pl.values or not pl.values[1] then return nil end
	local xs = pl.values[1]
	local x = xs[#xs]
	return {kind = pl.kind,x = type(x) == "table" and x[1] or x}
end

-- A short text of the point: "operating point", "tran at 1m"
function A.describe(pt)
	if not pt then return "none" end
	if pt.kind == "op" then return "the operating point" end
	return tostring(pt.kind).." at "..R.formats.eng(pt.x)
end

-- Work out the values of a schematic's texts from the results at the point, keep them, and show them. Without
-- results of this schematic the kept values stay. Returns the number of values shown
function A.update(sch)
	sch = sch or R.schematic()
	if not sch or sch.kind == "drawing" then return 0 end
	local st = A.state(sch)
	local res = liveResults()
	if st.point == false then
		st.values = {}
	elseif res then
		local pt = A.point(sch,res)
		local prefix = topKey(res.top).."|"
		-- the values of these results' top are worked out again; the others (other tops) stay
		local fresh = {}
		eachKey(sch,function(inst,key)
			local path = sch:instancePath(inst)
			if path.top ~= res.top then return end
			local base,own = A.parseKey(key)
			local at = own or pt
			local v,u
			if at then v,u = res:annotation(path,base,at) end
			if v then fresh[valueKey(path,key)] = {v,u or ""} end
		end)
		for k in pairs(st.values) do
			if k:sub(1,#prefix) == prefix and not fresh[k] then st.values[k] = nil end
		end
		for k,e in pairs(fresh) do st.values[k] = e end
	end
	-- (the values are kept in the file when it is saved, but they are no change of their own: going up and down the
	-- hierarchy would ask to save after every simulation)
	sch:updateTexts()
	R.events.emit("annotationsChanged",sch)
	local n = 0
	for _ in pairs(st.values) do n = n + 1 end
	return n
end

-- The point and the following of the design annotated last (by its top): a schematic of the same design that opens
-- (going up or down the hierarchy) takes them
local shared = {}
local function topOf(sch)
	return topKey(sch.path and sch.path.top or (sch.representation and sch.representation.file))
end
local function share(sch)
	local st = A.state(sch)
	shared = {top = topOf(sch),point = st.point,follow = st.follow}
end

-- A schematic opened: the point and following of its design, then its values
function A.opened(sch)
	if sch and sch.kind ~= "drawing" and shared.top and shared.top == topOf(sch) then
		local st = A.state(sch)
		st.point,st.follow = shared.point,shared.follow
	end
	return A.update(sch)
end

-- The number of annotation texts (@ keys) of a schematic
function A.count(sch)
	local n = 0
	if sch and sch.kind ~= "drawing" then eachKey(sch,function() n = n + 1 end) end
	return n
end

-- A schematic without annotation texts shows nothing: say so, and how to add them (what: the start of the
-- message). Returns true when it has none
function A.hintNoTexts(sch,what)
	sch = sch or R.schematic()
	if sch and sch.kind ~= "drawing" and A.count(sch) == 0 then
		local msg = what.." "..sch.component.name.." has no annotation texts yet: right click a part > Waveforms > "..
			"Annotate... to add some"
		R.gui.message(msg)
		R.report("info",msg)
		return true
	end
end

-- Annotate at this point ({kind = "op"} or {kind =, x =}; nil: auto)
function A.setPoint(sch,pt)
	sch = sch or R.schematic()
	if not sch then return nil,"No schematic is open" end
	A.state(sch).point = pt
	share(sch)
	return A.update(sch)
end

-- Clear the values: the texts hide until the next simulation (or another point)
function A.reset(sch)
	sch = sch or R.schematic()
	if not sch then return nil,"No schematic is open" end
	local st = A.state(sch)
	st.point = false
	st.follow = nil
	share(sch)
	return A.update(sch)
end

-- Follow cursor 1 of the waveform viewer (on: true) or not
function A.follow(sch,on)
	sch = sch or R.schematic()
	if not sch then return nil,"No schematic is open" end
	A.state(sch).follow = on and true or nil
	share(sch)
	return true
end

-- The viewer's cursor 1 moved to x on a plot of this kind (tran, dc ...)
function A.cursorMoved(n,x,kind)
	local sch = R.schematic()
	if n ~= 1 or not sch or sch.kind == "drawing" or not x then return end
	local st = A.state(sch)
	if not st.follow then return end
	st.point = {kind = kind or "tran",x = x}
	share(sch)
	A.update(sch)
end

-- After a simulation: a reset schematic is annotated again
function A.simulationDone()
	local sch = R.schematic()
	if not sch or sch.kind == "drawing" then return end
	local st = A.state(sch)
	if st.point == false then st.point = nil end
	share(sch)
	A.update(sch)
end

-- Before a simulation: ask to save what the texts show (setting saveAnnotated), the open schematic's and those
-- inside its blocks, for every copy of a block (its instance path). A block's schematic is read once for each copy
-- (readSchematic keeps one schematic at a time: each is done before the next is read)
A.MAXDEPTH = 20
function A.prepare(sch,request)
	if not env.settings().saveAnnotated or not sch or sch.kind == "drawing" then return end
	local top = sch.path and sch.path.top or (sch.representation and sch.representation.file)
	local queue = {{sch = sch,ids = {}}}
	local first = true
	while #queue > 0 do
		local item = table.remove(queue,1)
		local s = item.sch
		if not first then s = R.readSchematic(item.rep) end
		if s then
			local function path(inst)
				if first then return sch:instancePath(inst) end
				local ids = {}
				for i,id in ipairs(item.ids) do ids[i] = id end
				ids[#ids + 1] = inst.id
				return {top = top,ids = ids}
			end
			eachKey(s,function(inst,key)
				request:save(path(inst),(A.parseKey(key)))
			end)
			if #item.ids < A.MAXDEPTH then
				for _,inst in ipairs(s:instances()) do
					local r = type(inst.descend) == "function" and inst:descend()
					if r then queue[#queue + 1] = {rep = r,ids = path(inst).ids} end
				end
			end
		end
		first = false
	end
end

-- The pin's name in keys: its name when no other pin has it, else its number
local function pinKey(inst,p)
	if p.name and p.name ~= "" and not p.name:find("[%s%.@|()]") then
		local n = 0
		for _,q in ipairs(inst:pins()) do
			if q.name == p.name then n = n + 1 end
		end
		if n == 1 then return p.name end
	end
	return p.number
end

-- What can be annotated on an instance: {{key =, label =}, ...}: its device values (those in the results, then
-- those its kind usually has) and the voltage and current of each pin
function A.choices(inst)
	local out,seen = {},{}
	local shown = A.shownKeys(inst)
	local function add(key,label)
		if not seen[key] then
			seen[key] = true
			out[#out + 1] = {key = key,label = label..(shown[key] and " (shown)" or ""),shown = shown[key] or nil}
		end
	end
	local sch = inst.schematic
	local res = liveResults()
	local path = sch and sch:instancePath(inst)
	local dev = res and path and res:deviceName(path)
	if res and path and res.deviceValues then
		for _,v in ipairs(res:deviceValues(path)) do add(v,v.." (saved)") end
	end
	-- a block (it has a schematic inside): the voltages of its pins only (a subcircuit's pin has no current, and
	-- the values are the devices' inside it)
	local sub = inst.descend and inst:descend()
	local block = sub and sub.kind and sub:kind() == "schematic"
	local NG = R.plugins and R.plugins.get and R.plugins.get("ngspice")
	local letter = (dev or inst.ref or ""):sub(1,1)
	if NG and NG.commonValues and letter ~= "" and not block then
		for _,v in ipairs(NG.commonValues(letter)) do add(v,v) end
	end
	for _,p in ipairs(inst:pins()) do
		local k = pinKey(inst,p)
		add("v."..k,"Voltage at pin "..k)
		if not block then add("i."..k,"Current into pin "..k) end
	end
	return out
end

-- The text format of a key: gm=$(@gm), V(D)=$(@v.D), I(D)=$(@i.D)
function A.formatOf(key)
	local kind,pin = key:match("^([vi])%.(.+)$")
	if kind then return kind:upper().."("..pin..")=$(@"..key..")" end
	return key.."=$(@"..key..")"
end

-- The keys an instance's texts show already ({[key] = true}: its symbol's placeholders, texts added before)
function A.shownKeys(inst)
	local out = {}
	for _,o in ipairs(inst:propertyTexts()) do
		for _,k in ipairs(A.keysOf(o.data.format)) do out[(A.parseKey(k))] = true end
	end
	return out
end

-- Add annotation texts to an instance (one per key, in a column under its texts; not a key it shows already). One
-- undo step. Returns the texts made
function A.annotate(inst,keys)
	local sch = inst.schematic
	if not sch then return nil,"The instance is not on a schematic" end
	local made = {}
	local shown = A.shownKeys(inst)
	local function addAll()
		for _,key in ipairs(keys) do
			if shown[key] then goto continue end
			do
				local o,msg = inst:addText(A.formatOf(key))
				if not o then return nil,msg end
				made[#made + 1] = o
				shown[key] = true
			end
			::continue::
		end
		return true
	end
	local ok,msg
	if sch.undo and sch.undo.group then
		sch.undo:group(function() ok,msg = addAll() end)
	else
		ok,msg = addAll()
	end
	if not ok then return nil,msg end
	A.update(sch)
	return made
end

-- The right click menu of an instance: Annotate...
function A.contextMenu(inst,items)
	if not inst.schematic or inst.schematic.kind == "drawing" then return end
	items[#items + 1] = {id = "annotate",label = "Annotate...",action = function(i)
		local choices = A.choices(i)
		if #choices == 0 or not wx then return end
		local labels = {}
		for k,c in ipairs(choices) do labels[k] = c.label end
		local okG,G = pcall(require,"rigeda.wxgui")
		local dlg = wx.wxMultiChoiceDialog(okG and G.frame or wx.NULL,"The values to show on "..(i.ref or i.id)..
			" (from the simulation results):","Annotate",labels)
		if dlg:ShowModal() == wx.wxID_OK then
			local keys = {}
			for _,k in ipairs(dlg:GetSelections()) do keys[#keys + 1] = choices[k + 1].key end
			if #keys > 0 then
				local ok,msg = A.annotate(i,keys)
				if not ok then R.report("warning",msg) end
			end
		end
		dlg:Destroy()
	end}
end

-- Annotate at an x the user types (kind and x: "tran 1m", "dc 0.9", "op")
function A.askPoint()
	local sch = R.schematic()
	if not sch then return end
	local okG,G = pcall(require,"rigeda.wxgui")
	local cur = A.point(sch)
	local text = wx.wxGetTextFromUser("Annotate at: op (the operating point), or an analysis and an x, e.g. tran 1m, "..
		"dc 0.9 (empty: auto)","Back annotation",cur and (cur.kind == "op" and "op" or (cur.kind.." "..
		R.formats.eng(cur.x))) or "",okG and G.frame or wx.NULL)
	if text == nil then return end
	text = text:gsub("^%s+",""):gsub("%s+$","")
	if text == "" then
		A.setPoint(sch,nil)
	elseif text:lower() == "op" then
		A.setPoint(sch,{kind = "op"})
	else
		local kind,xs = text:match("^(%a+)%s+(%S+)$")
		local x = xs and A.number(xs)
		if not x then
			R.report("warning","Not a point: "..text.." (write op, or an analysis and an x: tran 1m)")
			return
		end
		A.setPoint(sch,{kind = kind:lower(),x = x})
	end
	if not A.hintNoTexts(sch,"Annotating at "..A.describe(A.point(sch))..", but") then
		R.gui.message("Annotated at "..A.describe(A.point(sch)))
	end
end

return A
end
