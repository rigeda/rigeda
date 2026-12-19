-- MCP server plugin: lets an AI client (Claude Code and other MCP clients) control rigeda. It serves the Model Context
-- Protocol over HTTP (the "streamable HTTP" transport, JSON responses) at http://127.0.0.1:<port>/mcp, on this
-- computer only. Every request needs the header "Authorization: Bearer <token>". There are two tokens, made once and
-- kept in the plugin's settings: token gives the editing tools; adminToken gives them and run_lua too (a higher
-- privilege: Lua with the whole API, files included). Requests are handled on the GUI thread (a timer looks at the
-- socket), like menu commands, and each change is one undo step. A long tool (simulate) answers later: its work runs
-- in the background (rigeda.jobs), the window stays live, and the client's request is answered when it ends.
--
-- Claude Code:  claude mcp add --transport http rigeda http://127.0.0.1:<port>/mcp --header "Authorization: Bearer <token>"
-- Tools > MCP server > Start, stop, connect shows the address, both commands, a Start/Stop button and the calls coming in.
--
-- Settings: port (8765), autoStart (true: the server starts when the plugin loads), token, adminToken (made when
-- missing).
--
-- Plugin functions (rigeda.plugins.get("mcpserver")):
--   start([port]), stop(), running()   the server
--   handle(body[, admin])   a request body (JSON-RPC text) to the response body (nil for notifications only); admin:
--                      the request came with the admin token
--   call(name, args[, admin])   runs a tool: its MCP result {content = {...}, isError = }, or nil for no such tool. A
--                      tool that answers later gives a later object: later:wait() waits for its result
--   later(start)       what a tool's run returns to answer later: start(reply) begins the work; reply(content) or
--                      reply(nil, error text) answers, once
--   command([admin])   the claude mcp add command
--   tools              the tool definitions; P.log: the last calls {time, tool, ok, text}
local pluginName = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "MCP server: AI clients (Claude Code) control rigeda over HTTP on this computer",
	requires = {},
}

local R
local json = require("dkjson")
local settings = {}

local PROTOCOLS = {["2025-06-18"] = true,["2025-03-26"] = true,["2024-11-05"] = true}
local LATEST = "2025-06-18"

local function object(t)
	return setmetatable(t or {},{__jsontype = "object"})
end

local function array(t)
	return setmetatable(t or {},{__jsontype = "array"})
end

------------------------------------------------------------------------------------------------------------------------
-- Helpers for the tools

local function sch()
	local s = R.schematic()
	if not s then
		error("No schematic is open (open one with open_schematic)",0)
	end
	return s
end

local function instanceOf(s,ref)
	local inst = s:instance(ref)
	if not inst then
		error("No instance "..tostring(ref).." in the schematic",0)
	end
	return inst
end

local function pinsOf(inst,netOf)
	local out = {}
	for _,p in ipairs(inst:pins()) do
		local x,y
		if p.port then x,y = p.port:position() end
		out[#out + 1] = {number = p.number,name = p.name,x = x,y = y,net = p.port and netOf and netOf[p.port.id] or nil}
	end
	return array(out)
end

local function propsOf(inst)
	local t = object()
	for k,v in pairs(inst.properties) do t[k] = tostring(v) end
	return t
end

local function describe(inst,netOf)
	local tf = inst:transform()
	return {ref = inst.ref,id = inst.id,library = inst.lib,component = inst.comp,representation = inst.rep,
		properties = propsOf(inst),pins = pinsOf(inst,netOf),transform = tf and array(tf) or nil}
end

local function text(t)
	return {type = "text",text = type(t) == "string" and t or json.encode(t,{indent = true})}
end

-- One undo step for the change f makes
local function change(s,f)
	return s.undo:group(f)
end

------------------------------------------------------------------------------------------------------------------------
-- The tools: {name=, description=, inputSchema=, run = function(args) return <content array> end}

local tools = {}
P.tools = tools

local function tool(name,description,props,required,run)
	tools[#tools + 1] = {name = name,description = description,run = run,
		inputSchema = {type = "object",properties = object(props),required = required and array(required) or nil}}
end

local function num(d) return {type = "number",description = d} end
local function str(d) return {type = "string",description = d} end

tool("status","rigeda's version, the open project and schematic, the loaded plugins and how coordinates work.",{},nil,
	function()
		local prj,s = R.project(),R.schematic()
		local plugins = {}
		for _,p in ipairs(R.plugins.describe and R.plugins.describe() or {}) do
			if p.state == "loaded" then plugins[#plugins + 1] = p.name end
		end
		return {text{
			version = R._VERSION,
			project = prj and {name = prj.name,folder = prj.folder} or nil,
			schematic = s and {name = s.component and s.component.name,kind = s.kind or "schematic",
				changed = s.dirty and true or false} or nil,
			plugins = array(plugins),
			coordinates = "Database units; the grid is "..tostring(R.config.grid.x).." and pins are on it; x grows to "..
				"the right, y grows upward.",
		}}
	end)

tool("list_components","The libraries of the project and their components (name, description, pins).",
	{library = str("Only this library (default: all)")},nil,
	function(a)
		local prj = R.project()
		if not prj then error("No project is open",0) end
		local out = {}
		for _,lib in ipairs(prj:libraries()) do
			if not a.library or a.library == lib.name then
				local comps = {}
				for _,c in ipairs(lib:components()) do
					local pins = {}
					for _,p in ipairs(c:pins() or {}) do pins[#pins + 1] = tostring(p.number)..":"..tostring(p.name) end
					comps[#comps + 1] = {name = c.name,description = c:description(),pins = array(pins)}
				end
				out[#out + 1] = {library = lib.name,components = array(comps)}
			end
		end
		return {text(array(out))}
	end)

tool("open_schematic","Open a schematic of the project's own library by its component name (saving is up to you: "..
	"an unsaved schematic is not closed).",{name = str("The schematic's component name")},{"name"},
	function(a)
		local s = R.schematic()
		if s and s.dirty then
			error("The open schematic has unsaved changes: save it first (save) or undo them",0)
		end
		local res,msg = R.openSchematic(a.name)
		if not res then error(tostring(msg),0) end
		return {text("Opened "..a.name)}
	end)

tool("get_schematic","The open schematic: its instances (reference, component, properties, pins with positions and "..
	"nets), its nets (names and pins), buses and labels.",{},nil,
	function()
		local s = sch()
		local nets,buses = s:nets()
		local netOf = {}
		local outNets = {}
		for _,n in ipairs(nets) do
			local pins = {}
			for _,p in ipairs(n.ports) do
				netOf[p.id] = n:name()
				pins[#pins + 1] = p:fullName()
			end
			outNets[#outNets + 1] = {name = n:name(),names = n.names and array(n.names) or nil,pins = array(pins)}
		end
		local outBuses = {}
		for _,b in ipairs(buses or {}) do
			local pins = {}
			for _,p in ipairs(b.ports) do pins[#pins + 1] = p:fullName() end
			outBuses[#outBuses + 1] = {name = b.name,signals = array(b.signals),pins = array(pins)}
		end
		local insts = {}
		for _,inst in ipairs(s:instances()) do
			insts[#insts + 1] = describe(inst,netOf)
		end
		local labels = {}
		for _,l in ipairs(s:labels()) do
			labels[#labels + 1] = {name = l.name,x = l.x,y = l.y}
		end
		local ports = {}
		for _,e in ipairs(s:ports()) do
			ports[#ports + 1] = {name = e.name,x = e.port.x,y = e.port.y}
		end
		return {text{instances = array(insts),nets = array(outNets),buses = array(outBuses),labels = array(labels),
			ports = array(ports),wires = #s:wires()}}
	end)

tool("place","Place a component (its origin at x,y). Returns the instance with its pins' positions.",
	{library = str("Library name"),component = str("Component name"),x = num("x"),y = num("y"),
	 ref = str("Reference (e.g. R1; default: the library's, to annotate later)"),
	 properties = {type = "object",description = "Property values, e.g. {\"VALUE\":\"10k\"}"},
	 rotation = {type = "integer",description = "Turns of 90 degrees counterclockwise (0-3)"}},
	{"library","component","x","y"},
	function(a)
		local s = sch()
		local inst
		change(s,function()
			local msg
			inst,msg = s:place(a.library,a.component,nil,a.x,a.y)
			if not inst then error(tostring(msg),0) end
			if a.ref then inst:setRef(a.ref) end
			for k,v in pairs(a.properties or {}) do inst:setProperty(k,tostring(v)) end
		end)
		for _ = 1,(tonumber(a.rotation) or 0) % 4 do
			P.turn(inst,"rotate")
		end
		return {text(describe(inst))}
	end)

tool("turn","Rotate or flip an instance in place (its wires follow).",
	{ref = str("Reference or id"),how = {type = "string",enum = array{"rotate","rotateBack","flipH","flipV"},
	 description = "rotate: 90 degrees counterclockwise; rotateBack: clockwise; flipH, flipV: mirror"}},
	{"ref","how"},
	function(a)
		local inst = instanceOf(sch(),a.ref)
		P.turn(inst,a.how)
		return {text(describe(inst))}
	end)

tool("move","Move an instance by dx,dy (its wires follow).",{ref = str("Reference or id"),dx = num("dx"),dy = num("dy")},
	{"ref","dx","dy"},
	function(a)
		local s = sch()
		local inst = instanceOf(s,a.ref)
		change(s,function()
			local objs = inst:shapes()
			s.cnvobj:drag(objs,a.dx,a.dy)
		end)
		return {text(describe(inst))}
	end)

tool("wire","Draw a wire through the points (straight segments between them; make them horizontal or vertical). "..
	"Wire ends on a pin or on another wire connect.",
	{points = {type = "array",items = {type = "number"},description = "x1,y1,x2,y2,... at least two points"}},
	{"points"},
	function(a)
		local s = sch()
		local pts = a.points or {}
		if #pts < 4 or #pts % 2 ~= 0 then error("points: x1,y1,x2,y2,... (at least two points)",0) end
		change(s,function()
			local ok,msg = s:wire(pts)
			if not ok then error(tostring(msg),0) end
		end)
		return {text("Wire drawn through "..(#pts//2).." points")}
	end)

tool("label","Put a net label (names the wire under it: wires with one name are one net; D[7:0] makes a bus) or a "..
	"port of the schematic (kind \"port\": a pin of its block).",
	{name = str("The name"),x = num("x (on a wire)"),y = num("y"),kind = {type = "string",enum = array{"label","port"}}},
	{"name","x","y"},
	function(a)
		local s = sch()
		change(s,function()
			local o,msg = s:label(a.name,a.x,a.y,a.kind)
			if not o then error(tostring(msg),0) end
		end)
		return {text("Label "..a.name.." at "..a.x..","..a.y)}
	end)

tool("set_property","Set a property of an instance (name \"ref\": its reference; an empty value removes it).",
	{ref = str("Reference or id"),name = str("Property name"),value = str("The value")},{"ref","name","value"},
	function(a)
		local s = sch()
		local inst = instanceOf(s,a.ref)
		change(s,function()
			local v = a.value ~= "" and a.value or nil
			if a.name == "ref" then inst:setRef(v) else inst:setProperty(a.name,v) end
		end)
		return {text(describe(inst))}
	end)

tool("delete","Delete an instance.",{ref = str("Reference or id")},{"ref"},
	function(a)
		local s = sch()
		local inst = instanceOf(s,a.ref)
		change(s,function() s:remove(inst) end)
		return {text("Deleted "..a.ref)}
	end)

tool("undo","Undo the last change.",{},nil,function()
	return {text(sch():undoLast() and "Undone" or "Nothing to undo")}
end)

tool("redo","Redo the last change undone.",{},nil,function()
	return {text(sch():redoLast() and "Redone" or "Nothing to redo")}
end)

tool("save","Save the open schematic.",{},nil,function()
	local ok,msg = sch():save()
	if not ok then error(tostring(msg),0) end
	return {text("Saved")}
end)

tool("netlist","The netlist of the open schematic (and the blocks below it) and its problems.",
	{mode = str("Netlister mode (default ngspice)")},nil,
	function(a)
		local NL = R.plugins.get("netlister")
		if not NL then error("The netlister plugin is not loaded",0) end
		local t,problems = NL.netlist(nil,a.mode)
		if not t then error(table.concat(problems or {},"\n"),0) end
		return {text(t..(#problems > 0 and ("\nProblems:\n"..table.concat(problems,"\n")) or ""))}
	end)

local function simulator()
	local NG = R.plugins.get("ngspice")
	if not NG then error("The ngspice plugin is not loaded",0) end
	return NG
end

-- The switchcap plugin: named switchcap, or a loaded plugin that has its functions
local function switchcapPlugin()
	local SC = R.plugins.get("switchcap")
	if SC then return SC end
	for _,p in pairs(R.plugins.loaded or {}) do
		if type(p) == "table" and type(p.kinds) == "function" and type(p.start) == "function" and
				type(p.circuit) == "function" then
			return p
		end
	end
	error("The switchcap plugin is not loaded (Tools > Plugin manager: add switchcap/rigeda/plugin as switchcap)",0)
end

-- The results of the last simulation of any simulator (simulationDone)
local lastResults

-- The answer of a simulation tool: its plots and problems
local function plotsText(res)
	local plots = {}
	for _,pl in ipairs(res.plots) do
		plots[#plots + 1] = {kind = pl.kind,name = pl.name,points = pl.points,complex = pl.complex or false,
			signals = array(pl:names())}
	end
	return {text{plots = array(plots),problems = array(res.problems or {})}}
end

tool("simulate","Simulate the open schematic with ngspice (its analyses come from SPICE directive parts, e.g. "..
	".tran 1u 1m). Returns the plots (kind, points, signal names) and any problems. It runs in the background: "..
	"rigeda stays usable, and the answer comes when the simulation ends.",{},nil,
	function()
		local NG = simulator()
		return P.later(function(reply)
			NG.start(nil,function(res,problems)
				if not res then
					reply(nil,table.concat(problems or {},"\n"))
					return
				end
				reply(plotsText(res))
			end)
		end)
	end)

tool("simulate_switchcap","Analyse the open switched capacitor schematic (drawn with the switchcap library) with "..
	"switchcap: the analyses its parts ask for, SCAC (AC response) and/or SCTRAN (transient, VIN's TRAN waveform). "..
	"Returns the plots (kind, points, signal names) for get_signal. It runs in the background: rigeda stays usable, "..
	"and the answer comes when it ends.",
	{analysis = str("ac or tran: only that one (default: every analysis the schematic has)")},nil,
	function(a)
		local SC = switchcapPlugin()
		local kind = a.analysis
		if kind ~= nil and kind ~= "ac" and kind ~= "tran" then error("analysis is ac or tran",0) end
		return P.later(function(reply)
			SC.start(kind,nil,function(res,problems)
				if not res then
					reply(nil,table.concat(problems or {},"\n"))
					return
				end
				reply(plotsText(res))
			end)
		end)
	end)

tool("get_signal","A signal of the last simulation (ngspice or switchcap): a net's name (out is v(out)) or a "..
	"variable (i(v1)), as x,y "..
	"pairs thinned to at most maxPoints (AC: magnitude in dB and phase in degrees).",
	{name = str("Net or variable name"),plot = str("tran, ac, dc, op ... (default: the last plot)"),
	 maxPoints = {type = "integer",description = "At most this many points (default 200)"}},{"name"},
	function(a)
		local res = lastResults
		if not res then
			local NG = R.plugins.get("ngspice")
			res = NG and NG.last
		end
		if not res then error("No simulation yet: call simulate or simulate_switchcap",0) end
		local pl = res:plot(a.plot)
		if not pl then error("No "..tostring(a.plot).." plot in the last simulation",0) end
		local y,x = pl:get(a.name)
		if not y then error("No signal "..a.name.." (there are: "..table.concat(pl:names(),", ")..")",0) end
		local n = #y
		local step = math.max(1,math.ceil(n/(tonumber(a.maxPoints) or 200)))
		local pts = {}
		local function value(v)
			if type(v) == "table" then
				local m = math.sqrt(v[1]^2 + v[2]^2)
				return {20*math.log(math.max(m,1e-300),10),math.deg(math.atan(v[2],v[1]))}
			end
			return v
		end
		for k = 1,n,step do
			local xv = x[k]
			pts[#pts + 1] = array{type(xv) == "table" and xv[1] or xv,value(y[k])}
		end
		return {text{plot = pl.kind,x = pl.vars[1].name,signal = a.name,points = n,shown = #pts,values = array(pts)}}
	end)

tool("screenshot","A picture (PNG) of the open schematic: the whole drawing (default) or what the window shows.",
	{whole = {type = "boolean",description = "The whole drawing (default true); false: the window's view"},
	 width = {type = "integer",description = "Pixels (default 1200)"},
	 height = {type = "integer",description = "Pixels (default 800)"}},nil,
	function(a)
		local data = P.picture(sch(),a.whole ~= false,tonumber(a.width) or 1200,tonumber(a.height) or 800)
		return {{type = "image",data = require("mime").b64(data),mimeType = "image/png"}}
	end)

tool("run_lua","(Admin) Run Lua in rigeda, as in its Lua terminal: the global rigeda is the API (rigeda.schematic(), "..
	"rigeda.project(), ...; see the README's \"Using the API\"). Returns what it prints and returns.",
	{code = str("Lua code")},{"code"},
	function(a)
		local out = {}
		local env = setmetatable({print = function(...)
			local t = {}
			for i = 1,select("#",...) do t[i] = tostring((select(i,...))) end
			out[#out + 1] = table.concat(t,"\t")
		end},{__index = _G})
		local f,err = load(a.code,"=run_lua","t",env)
		if not f then error(err,0) end
		local res = table.pack(xpcall(f,debug.traceback))
		if not res[1] then error(table.concat(out,"\n").."\n"..tostring(res[2]),0) end
		for i = 2,res.n do
			local v = res[i]
			out[#out + 1] = type(v) == "table" and (select(2,pcall(R.data.serialize,v)) or tostring(v)) or tostring(v)
		end
		return {text(#out > 0 and table.concat(out,"\n") or "(no output)")}
	end)

-- Turn an instance as the editor does (the wires follow, its texts stay readable)
function P.turn(inst,how)
	local editor = require("rigeda.editor")
	editor.attach()
	local before = editor.selection
	editor.select({{kind = "instance",inst = inst}})
	local ok = editor.key(how)
	editor.select(before or {})
	if not ok then error("Cannot "..tostring(how).." "..(inst.ref or inst.id),0) end
end

-- A PNG of the schematic (wx): the whole drawing or the canvas's view, width x height pixels. Returns the bytes
function P.picture(s,whole,width,height)
	if not wx then error("A picture needs the window (wx)",0) end
	local GUIFW = require("lua-gl.guifw")
	local RENDER = require("lua-gl.render")
	local c = s.cnvobj
	local vp = c.viewPort
	if whole then
		local x1,y1,x2,y2 = RENDER.drawingExtent(c)
		if x1 then
			local zoom = math.max((x2-x1)/width,(y2-y1)/height)*1.1
			if zoom <= 0 then zoom = 1 end
			local cx,cy = (x1+x2)/2,(y1+y2)/2
			vp = {xmin = cx - zoom*width/2,ymin = cy - zoom*height/2}
			vp.xmax = vp.xmin + zoom*width - 1
		end
	else
		local w,h = GUIFW.getCanvasSize(c)
		if w and w > 0 then width,height = w,h end
	end
	local bmp = wx.wxBitmap(width,height,24)
	local mdc = wx.wxMemoryDC()
	mdc:SelectObject(bmp)
	local gdc = wx.wxGCDC(mdc)
	local ok,err = pcall(RENDER.render,c,GUIFW.contextFromDC(gdc,width,height,mdc),vp,false)
	gdc:delete()
	mdc:SelectObject(wx.wxNullBitmap)
	mdc:delete()
	if not ok then error(tostring(err),0) end
	local file = R.files.join(os.getenv("TEMP") or os.getenv("TMPDIR") or ".","rigeda_mcp_"..os.time()..".png")
	bmp:SaveFile(file,wx.wxBITMAP_TYPE_PNG)
	local data = R.files.readFile(file)
	os.remove(file)
	if not data then error("Cannot make the picture",0) end
	return data
end

------------------------------------------------------------------------------------------------------------------------
-- JSON-RPC

P.log = {}
local function logCall(name,ok,msg)
	table.insert(P.log,{time = os.date("%H:%M:%S"),tool = name,ok = ok,text = msg})
	if #P.log > 200 then table.remove(P.log,1) end
	if P.onLog then pcall(P.onLog) end
end

local ADMIN = {run_lua = true}	-- the tools that need the admin token

-- An answer that comes later. start(reply) begins the work: reply(content) or reply(nil, text) gives the result
local Later = {}
Later.__index = Later
function P.later(start)
	return setmetatable({start = start},Later)
end
-- Begin the work; done(result) gets the MCP result when it is there (maybe at once)
function Later:begin(done)
	local answered
	local function reply(content,errText)
		if answered then return end
		answered = true
		if content then
			logCall(self.name,true,"")
			done({content = array(content)})
		else
			logCall(self.name,false,tostring(errText))
			done({content = array{text(tostring(errText))},isError = true})
		end
	end
	local ok,err = pcall(self.start,reply)
	if not ok then reply(nil,err) end
end
-- Wait for the result (scripts, batches): the jobs are polled meanwhile
function Later:wait()
	local res
	self:begin(function(r) res = r end)
	while not res do
		R.jobs.poll()
		if not res then
			local sk = package.loaded.socket
			if sk then sk.sleep(0.01) end
			local wxg = rawget(_G,"wx")
			if wxg then wxg.wxGetApp():Yield(true) end
		end
	end
	return res
end

function P.call(name,args,admin)
	for _,t in ipairs(tools) do
		if t.name == name and (admin or not ADMIN[name]) then
			local ok,res = xpcall(t.run,function(e)
				return type(e) == "string" and e or tostring(e)
			end,type(args) == "table" and args or {})
			if ok and getmetatable(res) == Later then
				res.name = name
				return res
			end
			if ok then
				logCall(name,true,"")
				return {content = array(res)}
			end
			logCall(name,false,res)
			return {content = array{text(res)},isError = true}
		end
	end
	return nil
end

local function toolList(admin)
	local out = {}
	for _,t in ipairs(tools) do
		if admin or not ADMIN[t.name] then
			out[#out + 1] = {name = t.name,description = t.description,inputSchema = t.inputSchema}
		end
	end
	return array(out)
end

local INSTRUCTIONS = "rigeda is a schematic editor. Call status first. Parts come from the project's libraries "..
	"(list_components); place them, wire their pins (get_schematic gives the pins' positions) and name nets with "..
	"labels. Coordinates are on a grid of 10, y grows upward. Each change is one undo step; save when done. "..
	"screenshot shows the drawing."

local function handleOne(msg,admin,batch)
	if type(msg) ~= "table" or msg.jsonrpc ~= "2.0" or type(msg.method) ~= "string" then
		if type(msg) == "table" and msg.id ~= nil and msg.method == nil then
			return nil		-- a response from the client: nothing to do
		end
		return {jsonrpc = "2.0",id = type(msg) == "table" and msg.id or json.null,
			error = {code = -32600,message = "Invalid request"}}
	end
	if msg.id == nil then
		return nil		-- a notification
	end
	local result,err
	local m,params = msg.method,msg.params or {}
	if m == "initialize" then
		result = {protocolVersion = PROTOCOLS[params.protocolVersion] and params.protocolVersion or LATEST,
			capabilities = {tools = object{listChanged = false}},
			serverInfo = {name = "rigeda",version = R._VERSION},
			instructions = INSTRUCTIONS}
	elseif m == "ping" then
		result = object()
	elseif m == "tools/list" then
		result = {tools = toolList(admin)}
	elseif m == "tools/call" then
		local name = params.name
		result = P.call(name,params.arguments,admin)
		if getmetatable(result) == Later then
			if batch then
				result = result:wait()
			else
				return {later = result,id = msg.id}
			end
		end
		if not result then
			err = {code = -32602,message = ADMIN[name] and (name.." needs the admin token") or
				("Unknown tool: "..tostring(name))}
		end
	else
		err = {code = -32601,message = "Method not found: "..m}
	end
	if err then
		return {jsonrpc = "2.0",id = msg.id,error = err}
	end
	return {jsonrpc = "2.0",id = msg.id,result = result}
end

function P.handle(body,admin)
	local msg,_,perr = json.decode(body,1,json.null)
	if perr or msg == nil then
		return json.encode({jsonrpc = "2.0",id = json.null,error = {code = -32700,message = "Parse error"}})
	end
	if type(msg) == "table" and msg[1] ~= nil then
		local out = {}
		for _,m in ipairs(msg) do
			local r = handleOne(m,admin,true)
			if r then out[#out + 1] = r end
		end
		return #out > 0 and json.encode(array(out)) or nil
	end
	local r = handleOne(msg,admin)
	if r and r.later then
		return r		-- answered later: the server keeps the connection (P.poll)
	end
	return r and json.encode(r) or nil
end

------------------------------------------------------------------------------------------------------------------------
-- HTTP on a LuaSocket server socket, looked at by a timer

local socket
local server,clients,timer,timerOwner
local waiting = {}	-- the connections of requests answered later
local REASONS = {[200] = "OK",[202] = "Accepted",[400] = "Bad Request",[401] = "Unauthorized",[403] = "Forbidden",
	[404] = "Not Found",[405] = "Method Not Allowed",[413] = "Payload Too Large"}
local MAXBODY = 4*1024*1024

local function respond(sock,code,body,headers)
	body = body or ""
	local lines = {"HTTP/1.1 "..code.." "..(REASONS[code] or ""),"Content-Length: "..#body,"Connection: close"}
	if #body > 0 then lines[#lines + 1] = "Content-Type: application/json" end
	for k,v in pairs(headers or {}) do lines[#lines + 1] = k..": "..v end
	sock:settimeout(5)
	sock:send(table.concat(lines,"\r\n").."\r\n\r\n"..body)
end

-- The request in buf when it is complete: method, path, headers (lower case names), body
local function parseRequest(buf)
	local headEnd = buf:find("\r\n\r\n",1,true)
	if not headEnd then return nil end
	local head = buf:sub(1,headEnd-1)
	local method,path = head:match("^(%u+)%s+(%S+)")
	local headers = {}
	for line in head:gmatch("\r\n([^\r\n]*)") do
		local k,v = line:match("^([^:]+):%s*(.-)%s*$")
		if k then headers[k:lower()] = v end
	end
	local len = tonumber(headers["content-length"] or 0) or 0
	if len > MAXBODY then
		return {method = method,path = path,headers = headers,tooLarge = true}
	end
	if #buf < headEnd + 3 + len then return nil end
	return {method = method,path = path,headers = headers,body = buf:sub(headEnd+4,headEnd+3+len)}
end

local function serve(sock,req)
	local origin = req.headers.origin
	if origin and not (origin:match("^https?://localhost[:/]?") or origin:match("^https?://127%.0%.0%.1[:/]?")
			or origin == "null") then
		return respond(sock,403,"")
	end
	if req.tooLarge then return respond(sock,413,"") end
	if (req.path or ""):match("^[^?]*") ~= "/mcp" then return respond(sock,404,"") end
	local auth = req.headers.authorization
	local admin = auth == "Bearer "..tostring(settings.adminToken)
	if not admin and auth ~= "Bearer "..tostring(settings.token) then
		logCall("(refused: wrong or no token)",false,"")
		return respond(sock,401,"",{["WWW-Authenticate"] = "Bearer"})
	end
	if req.method ~= "POST" then
		return respond(sock,405,"",{Allow = "POST"})
	end
	local ok,out = pcall(P.handle,req.body or "",admin)
	if not ok then
		out = json.encode({jsonrpc = "2.0",id = json.null,error = {code = -32603,message = tostring(out)}})
	end
	if out == nil then
		return respond(sock,202,"")
	end
	if type(out) == "table" and out.later then
		-- the answer comes when the work ends: the connection waits for it
		local entry = {sock = sock}
		waiting[#waiting + 1] = entry
		out.later:begin(function(result)
			for i,e in ipairs(waiting) do
				if e == entry then table.remove(waiting,i) break end
			end
			if entry.closed then return end
			entry.closed = true
			pcall(respond,sock,200,json.encode({jsonrpc = "2.0",id = out.id,result = result}))
			sock:close()
		end)
		return "later"
	end
	return respond(sock,200,out)
end

-- Accept new connections and serve the complete requests (the timer calls it; tests call it directly)
local polling		-- a request is being served now
local function pollOnce()
	while true do
		local c = server:accept()
		if not c then break end
		c:settimeout(0)
		clients[#clients + 1] = {sock = c,buf = "",since = os.time()}
	end
	for i = #clients,1,-1 do
		local cl = clients[i]
		local data,err,partial = cl.sock:receive(65536)
		local chunk = data or partial
		if chunk and #chunk > 0 then cl.buf = cl.buf..chunk end
		local req = parseRequest(cl.buf)
		local done = req ~= nil or err == "closed" or os.time() - cl.since > 30
		local okS,how
		if req then
			okS,how = pcall(serve,cl.sock,req)
		end
		if done then
			if not (okS and how == "later") then
				cl.sock:close()		-- else the answer closes it
			end
			table.remove(clients,i)
		end
	end
end

-- Look at the socket: take new connections, read them and serve the requests that are complete (the timer calls it).
-- Not again while a request is served: a dialog the request opens (asking whether to trust a library's code, say)
-- runs the event loop, whose timer would serve the same request again, and again, a dialog each time. The other
-- requests wait until it is served
function P.poll()
	if not server or polling then return end
	polling = true
	local ok,err = pcall(pollOnce)
	polling = false
	if not ok then error(err,0) end
end

-- Whether the server is running
function P.running()
	return server ~= nil
end

-- The server's address: http://127.0.0.1:<port>/mcp
function P.url()
	return "http://127.0.0.1:"..tostring(settings.port or 8765).."/mcp"
end

function P.command(admin)
	return "claude mcp add --transport http rigeda "..P.url().." --header \"Authorization: Bearer "..
		tostring(admin and settings.adminToken or settings.token).."\""
end

-- Start the server on 127.0.0.1 at port (default the setting, 8765). true, or nil and why (a port in use)
function P.start(port)
	if server then return true end
	socket = socket or require("socket")
	settings.port = tonumber(port) or tonumber(settings.port) or 8765
	-- Not socket.bind: it sets SO_REUSEADDR, with which Windows lets a second program listen on a port in use (and the
	-- first one keeps getting the connections). Without it a port in use is refused. On Linux and macOS SO_REUSEADDR
	-- only lets it listen again while the connections of a rigeda that ended wait to close (TIME_WAIT): set it there
	local s = socket.tcp()
	if package.config:sub(1,1) ~= "\\" then s:setoption("reuseaddr",true) end
	local okB,err = s:bind("127.0.0.1",settings.port)
	if okB then okB,err = s:listen(8) end
	if not okB then
		s:close()
		return nil,"Cannot listen on 127.0.0.1:"..settings.port..": "..tostring(err)..
			" (another rigeda may be serving there: set another port in the plugin's settings)"
	end
	s:settimeout(0)
	local _,actual = s:getsockname()	-- port 0: the system picks one
	settings.port = tonumber(actual) or settings.port
	server,clients = s,{}
	if wx and not timer then
		timerOwner = wx.wxEvtHandler()
		timer = wx.wxTimer(timerOwner)
		timerOwner:Connect(wx.wxEVT_TIMER,function() P.poll() end)
		timer:Start(30)
	end
	logCall("(server started on "..P.url()..")",true,"")
	return true
end

-- Stop the server: its connections are closed and the requests waiting are dropped
function P.stop()
	if timer then
		timer:Stop()
		timer = nil
	end
	for _,cl in ipairs(clients or {}) do cl.sock:close() end
	clients = {}
	for _,e in ipairs(waiting) do
		e.closed = true
		e.sock:close()
	end
	waiting = {}
	if server then
		server:close()
		server = nil
		logCall("(server stopped)",true,"")
	end
	return true
end

------------------------------------------------------------------------------------------------------------------------
-- Window (wx): the address, the token, the command for Claude Code and the calls

local frame
local function showWindow()
	if frame then
		frame:Raise()
		return
	end
	local ok,G = pcall(require,"rigeda.wxgui")
	frame = wx.wxFrame(ok and G.frame or wx.NULL,wx.wxID_ANY,"MCP server",wx.wxDefaultPosition,wx.wxSize(640,460))
	if ok and G.setAppIcon then G.setAppIcon(frame) end
	local panel = wx.wxPanel(frame,wx.wxID_ANY)
	local s = wx.wxBoxSizer(wx.wxVERTICAL)
	local state = wx.wxStaticText(panel,wx.wxID_ANY,"")
	local startB = wx.wxButton(panel,wx.wxID_ANY,"Start")
	local row = wx.wxBoxSizer(wx.wxHORIZONTAL)
	row:Add(state,1,wx.wxALIGN_CENTER_VERTICAL)
	row:Add(startB,0)
	s:Add(row,0,wx.wxEXPAND + wx.wxALL,8)
	-- the two ways to connect: the editing tools, or with run_lua (the admin token)
	local copyB = {}
	for _,admin in ipairs{false,true} do
		s:Add(wx.wxStaticText(panel,wx.wxID_ANY,admin and
			"With run_lua too (higher privilege: Lua with the whole API, files included):" or
			"To connect Claude Code with the editing tools, run this once in a terminal:"),0,wx.wxLEFT + wx.wxRIGHT,8)
		s:Add(wx.wxTextCtrl(panel,wx.wxID_ANY,P.command(admin),wx.wxDefaultPosition,wx.wxSize(-1,48),
			wx.wxTE_MULTILINE + wx.wxTE_READONLY),0,wx.wxEXPAND + wx.wxALL,8)
		local b = wx.wxButton(panel,wx.wxID_ANY,"Copy the command")
		s:Add(b,0,wx.wxLEFT + wx.wxBOTTOM,8)
		copyB[#copyB + 1] = {button = b,admin = admin}
	end
	s:Add(wx.wxStaticText(panel,wx.wxID_ANY,"Calls:"),0,wx.wxLEFT,8)
	local logBox = wx.wxListBox(panel,wx.wxID_ANY)
	s:Add(logBox,1,wx.wxEXPAND + wx.wxALL,8)
	panel:SetSizer(s)
	local function refresh()
		if not frame then return end
		state:SetLabel(P.running() and ("Running at "..P.url()) or "Stopped")
		startB:SetLabel(P.running() and "Stop" or "Start")
		logBox:Clear()
		for i = #P.log,math.max(1,#P.log-100),-1 do
			local e = P.log[i]
			logBox:Append(e.time.."  "..e.tool..(e.ok and "" or ("  FAILED: "..tostring(e.text):gsub("\n.*",""))))
		end
	end
	P.onLog = refresh
	startB:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
		if P.running() then
			P.stop()
		else
			local okS,msg = P.start()
			if not okS then R.report("error",msg) end
		end
		refresh()
	end)
	for _,c in ipairs(copyB) do
		c.button:Connect(wx.wxEVT_COMMAND_BUTTON_CLICKED,function()
			if wx.wxTheClipboard:Open() then
				wx.wxTheClipboard:SetData(wx.wxTextDataObject(P.command(c.admin)))
				wx.wxTheClipboard:Close()
				R.report("info","Copied the claude mcp add command"..(c.admin and " (with run_lua)" or ""))
			end
		end)
	end
	frame:Connect(wx.wxEVT_CLOSE_WINDOW,function(event)
		P.onLog = nil
		frame = nil
		event:Skip()
	end)
	refresh()
	frame:Show(true)
end

------------------------------------------------------------------------------------------------------------------------

-- Unloaded or reloaded: the server stops and its window closes
function P.unload()
	P.stop()
	P.onLog = nil
	if frame then
		local f = frame
		frame = nil
		f:Destroy()
	end
end

-- The plugin's start: rigeda calls it when the plugin loads, with its settings. Makes the tokens once and
-- starts the server (unless settings.autoStart is false)
function P.init(rigeda,s)
	R = rigeda
	settings = s or {}
	R.events.subscribe("simulationDone",function(_,res) lastResults = res end,pluginName)
	-- random tokens, made once and kept in the plugin's settings
	local made
	math.randomseed(os.time() + math.floor(os.clock()*1e6))
	for _,k in ipairs{"token","adminToken"} do
		if type(settings[k]) ~= "string" or #settings[k] < 16 then
			local t = {}
			for i = 1,32 do t[i] = string.format("%x",math.random(0,15)) end
			settings[k] = table.concat(t)
			made = true
		end
	end
	if made then
		local okPM,PM = pcall(require,"rigeda.pluginmanager")
		if okPM and PM.setSettings then
			pcall(PM.setSettings,pluginName,settings)
		end
	end
	settings.port = tonumber(settings.port) or 8765
	R.gui.addMenu(nil,"&Start, stop, connect...",function()
		if wx then showWindow() end
	end)
	if settings.autoStart ~= false and not P.noAutoStart then
		local ok,msg = P.start()
		if not ok then R.report("warning",msg) end
	end
end

return P
