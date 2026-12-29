-- Netlister plugin: writes a netlist of a schematic and the blocks below it (doc/Plan.md 6 and 7).
--
-- A component's netlist guidance for a mode is the file netlist.<mode>.lua of its folder (netlist.ngspice.lua), run in
-- its library's environment (Component:run). The guidance is a table:
--   template = "$(ref) %(1) %(2) $(VALUE)?( TC1=$(TC1))",  the instance's lines (several lines with \n)
--   top = {{priority = 10, text = ".include $(COMPDIR)/models.lib"}, ...},  lines for the top of the netlist
--   bottom = {{priority = 50, text = ".tran 1u 1m"}, ...},                    lines for the bottom
--   lua = function(inst, nets, out, ref) ... end,  (optional) nets: pin number (and name) -> net name; ref: the
--         reference of the copy written (an array of instances calls it once per copy). It can add lines
--         with out:top(priority, text) and out:bottom(priority, text), and returns the instance's lines (a string or
--         an array of strings, written as they are) or nil to use the template
-- Template language: $(NAME) the property NAME ($(ref), $(refnum) the number of the reference, $(COMPDIR) the
-- component's folder); %(n) the net at pin n (number or name); ?( ... ) written only when every $() and %() directly
-- in it has a value (an empty value is no value). Everything else is copied.
--
-- The top lines of all instances are written first in priority order (lower first; the same line once), then the
-- blocks, then the instances of the schematic, then the bottom lines and the mode's footer.
-- What an instance is: the traversal list of the mode (setting traversal = {<mode> = {...}}; default
-- {"(placed)", "schematic.sch", "*.sch"}) names files of the instance's component folder, in order: "(placed)" is the
-- file it was
-- placed with, other entries are file names or globs (* and ?; several matches: the first by name, with a warning).
-- The first file that resolves is used: a file the component's netlist guidance covers (guidance.files: a list of
-- file names or globs; without it the guidance covers the placed file) gives the instance's lines from the guidance;
-- otherwise a schematic (.sch) makes the instance a block. Nothing resolving is reported. So a part (a symbol with
-- guidance) is written from its guidance, and a block (a symbol, or a schematic placed as it is) from its schematic.
-- Hierarchy: the block's schematic becomes a subcircuit
-- (once, named after its component) with the schematic's ports as its pins in their order, and the instance a call
-- of it with the nets at the block's ports of the same names. A port of several signals (D[7:0]) is that many pins
-- of the subcircuit (D7 ... D0); the pin of the same name on the symbol takes a bus of the same width (its signals
-- by position) or a wire without names between such pins. Inside a block, a net is written under the name of the
-- block's port on it.
-- Checks (reported, the netlist is still made): references without a number or repeated, instances without
-- guidance, values a template needs that are missing, unconnected pins, block ports the symbol lacks, nets with
-- several names (written under the first), two nets written under one name, names of different widths on one
-- net, pins whose width differs from their wire's, block ports joined inside.
-- An instance without ports and without guidance (a sheet frame) is left out quietly.
-- Arrays of instances: a reference that is a range (R[1:10], U[3:0]) is written as that many copies (R1 ... R10),
-- each with $(ref) its own reference. A pin of width w on n copies takes from its wire the same w signals for every
-- copy, or n*w signals: a slice of w to each copy in order (the first copy of the range the first w signals).
--
-- Modes: P.modes[name] = {ext=, header(title), footer(), comment(text), netName(name), subcktBegin(name, ports),
-- subcktEnd(name), block(ref, nets, subckt)}. The first mode is ngspice.
--
-- Plugin functions (rigeda.plugins.get("netlister")):
--   netlist([target[, mode]])        the text, the problems (an array of strings) and the names: what each instance
--                                    was written as, for simulators to find it in their results.
--                                    names[<schematic file>][<instance id>] = {name = <its first word: M1, X3>,
--                                    nets = {[pin number] = <net written>}, pins = {[pin name] = number},
--                                    terms = {<pin numbers in the order the template writes their nets>}} (pin
--                                    numbers are strings, as Instance:pins gives them) or, for a
--                                    block, {name =, sub = <the
--                                    block's schematic file>, nets = {<nets of the call, in order>}, ports = {<the
--                                    subcircuit's pins, in order>}}; names.top = the file of the top schematic.
--                                    (An array of instances: its first copy.) target: a schematic, a
--                                    schematic representation or component (default: the open schematic)
--   write([target[, mode[, file]]])  writes the netlist (default file: <component folder>/<name>.<ext>); returns the
--                                    file and the problems
--   expand(template, value, net)     the template language: value(name) and net(pin) give strings or nil; returns
--                                    the text and the array of the missing $() and %()
--   resolve(inst, mode[, warn])      what an instance is for a mode (the traversal list): {guide=, file=} or
--                                    {sub = <schematic representation>, file=}, or nil and why
local _ = ...		-- the plugin name

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Netlister: netlists from the libraries' netlist guidance (ngspice), hierarchical",
	requires = {},
}

local R
local settings = {}

local DEFAULT_TRAVERSAL = {"(placed)","schematic.sch","*.sch"}

-- A glob (* and ?) as a Lua pattern, case insensitive
local function globMatch(glob,name)
	local p = "^"..glob:lower():gsub("[%^%$%(%)%%%.%[%]%+%-]","%%%0"):gsub("%*",".*"):gsub("%?",".").."$"
	return name:lower():match(p) ~= nil
end

-- What an instance resolves to for a mode: {guide = <guidance>, file = } or {sub = <schematic representation>,
-- file = }, or nil and the problem. warn(text) reports a warning
function P.resolve(inst,modeName,warn)
	local comp = inst:component()
	if not comp then return nil,"its component is missing" end
	local placed = inst:representation()
	local placedName = placed and placed:fileName()
	local list = (settings.traversal or {})[modeName] or DEFAULT_TRAVERSAL
	local guide,gerr = comp:run("netlist."..modeName..".lua")
	if gerr and warn then warn(comp.name..": netlist."..modeName..".lua: "..tostring(gerr)) end
	local function covered(f)
		if type(guide) ~= "table" then return false end
		if type(guide.files) ~= "table" then return f == placedName end
		for _,g in ipairs(guide.files) do
			if globMatch(g,f) then return true end
		end
		return false
	end
	local found = R.files.list(comp.folder,"file")
	table.sort(found)
	local tried = {}
	for _,entry in ipairs(list) do
		local cands = {}
		if entry == "(placed)" then
			cands = {placedName}
		else
			for _,f in ipairs(found) do
				if globMatch(entry,f) then cands[#cands + 1] = f end
			end
		end
		for _,f in ipairs(cands) do
			tried[#tried + 1] = f
			local res
			if covered(f) then
				res = {guide = guide,file = f}
			elseif R.files.ext(f):lower() == "sch" then
				for pass = 1,2 do
					for _,r in ipairs(comp:representations()) do
						if r:fileName():lower() == f:lower() and r:kind() == "schematic" then res = {sub = r,file = f} end
					end
					if res then break end
					comp._reps = nil		-- the file is newer than the list: read the folder again
				end
			end
			if res then
				if #cands > 1 and warn then
					warn("several files match "..entry.." ("..table.concat(cands,", ").."): "..f.." is used")
				end
				return res
			end
		end
	end
	return nil,"nothing in the traversal list ("..table.concat(list,", ")..") resolves"..
		(#tried > 0 and (": tried "..table.concat(tried,", ")) or "")
end

------------------------------------------------------------------------------------------------------------------------
-- Template language

local function expandPart(s,value,net,missing)
	local out = {}
	local i = 1
	local present = true
	while i <= #s do
		local a = s:find("[%$%%%?]%(",i)
		if not a then
			out[#out + 1] = s:sub(i)
			break
		end
		out[#out + 1] = s:sub(i,a-1)
		local kind = s:sub(a,a)
		local b1,b2 = s:find("%b()",a+1)
		if b1 ~= a+1 then
			-- not closed: the rest as it is
			out[#out + 1] = s:sub(a)
			break
		end
		local inner = s:sub(b1+1,b2-1)
		if kind == "?" then
			local text,ok = expandPart(inner,value,net,nil)
			if ok then
				out[#out + 1] = text
			end
		else
			local v
			if kind == "$" then
				v = value(inner)
			else
				v = net(inner)
			end
			if v == nil or v == "" then
				present = false
				if missing then
					missing[#missing + 1] = kind.."("..inner..")"
				end
			else
				out[#out + 1] = tostring(v)
			end
		end
		i = b2 + 1
	end
	return table.concat(out),present
end

function P.expand(template,value,net)
	local missing = {}
	local text = expandPart(template,value or function() end,net or function() end,missing)
	return text,missing
end

------------------------------------------------------------------------------------------------------------------------
-- Modes

local function sanitize(s)
	return (tostring(s):gsub("[^%w_%-%.%+]","_"))
end

P.modes = {
	ngspice = {
		ext = "cir",
		header = function(title) return {"* "..title} end,		-- the first line of a SPICE file is its title
		footer = function() return {".end"} end,
		comment = function(text) return "* "..text end,
		netName = function(n) return sanitize(n) end,
		subcktBegin = function(sname,ports)
			return ".subckt "..sname..(#ports > 0 and (" "..table.concat(ports," ")) or "")
		end,
		subcktEnd = function(sname) return ".ends "..sname end,
		block = function(ref,nets,sname) return "X"..sanitize(ref).." "..table.concat(nets," ").." "..sname end,
	},
}

------------------------------------------------------------------------------------------------------------------------
-- The engine

local function targetSchematic(target)
	target = target or R.schematic()
	if not target then
		return nil,"No schematic is open"
	end
	local mt = getmetatable(target)
	if mt == R.meta.Schematic then
		if target.kind == "drawing" then
			return nil,"A drawing has no netlist: open a schematic"
		end
		return target
	end
	if mt == R.meta.Component then
		local r = target:representation("schematic") or target:defaultRepresentation()
		if not r then
			return nil,"Component "..target.name.." has no schematic"
		end
		target = r
	end
	if getmetatable(target) == R.meta.Representation then
		if target:kind() ~= "schematic" then
			return nil,target.name.." of "..target.component.name.." is not a schematic"
		end
		return R.readSchematic(target)
	end
	return nil,"Not a schematic: "..tostring(target)
end

function P.netlist(target,modeName)
	modeName = modeName or "ngspice"
	local mode = P.modes[modeName]
	if not mode then
		return nil,{"No netlister mode "..tostring(modeName)}
	end
	local top,msg = targetSchematic(target)
	if not top then
		return nil,{msg}
	end
	local problems = {}
	local function problem(s)
		problems[#problems + 1] = s
	end
	local tops,bottoms,seen = {},{},{}
	local function section(list,priority,text)
		if text ~= "" and not seen[list] then seen[list] = {} end
		if text == "" or seen[list][text] then return end
		seen[list][text] = true
		list[#list + 1] = {priority = tonumber(priority) or 50,text = text,n = #list + 1}
	end
	local queue,subNames,taken = {},{},{}	-- blocks to write; rep.file -> subcircuit name; names in use
	local function subcktName(rep)
		local file = rep.file
		if subNames[file] then
			return subNames[file]
		end
		local base = sanitize(rep.component.name)
		local n,k = base,1
		while taken[n] do
			k = k + 1
			n = base.."_"..k
		end
		taken[n] = true
		subNames[file] = n
		queue[#queue + 1] = {rep = rep,name = n}
		return n
	end
	-- The schematic being written is not a block of itself
	subNames[top.representation.file] = sanitize(top.component.name)
	taken[subNames[top.representation.file]] = true

	-- The lines of the instances of a schematic. Everything that needs the canvas (the nets) is read first: the
	-- blocks are read later, on the same canvas
	local names = {top = top.representation.file}
	local function schematicLines(sch,where)
		local NN = R.netnames
		local fileKey = sch.representation and sch.representation.file or where
		names[fileKey] = names[fileKey] or {}
		local nameOf = names[fileKey]
		local netOfPort,busOfPort,written,count = {},{},{},{}
		local schNets,buses = sch:nets()
		buses = buses or {}
		-- The signals of the schematic's own ports on a net (a block's pins): the net is written under them
		local function portSignals(n)
			local out = {}
			local function add(s)
				if not s then return end
				for _,o in ipairs(out) do
					if o == s then return end
				end
				out[#out + 1] = s
			end
			for _,hp in ipairs(n.hierPorts) do
				if NN.width(hp) == 1 then add(NN.signal(hp) or hp) end
			end
			for _,bi in ipairs(n.buses or {}) do
				for _,hp in ipairs(bi.bus.hierPorts) do
					add(NN.signals(hp)[bi.index])
				end
			end
			table.sort(out)
			return out
		end
		for _,n in ipairs(schNets) do
			local ps = portSignals(n)
			local nm = ps[1] or n:name()
			if n.mixed then
				problem(where..": names of different widths on one net: "..table.concat(n.names or n.labels,", "))
			elseif #ps > 1 then
				problem(where..": the ports "..table.concat(ps,", ").." are joined inside; written as "..nm)
			elseif n.names then
				problem(where..": a net has several names: "..table.concat(n.names,", ").."; written as "..nm)
			end
			nm = mode.netName(nm)
			written[n] = nm
			for _,p in ipairs(n.ports) do
				netOfPort[p.id] = n
			end
			-- a port of the schematic connects the net outside (a block's pin)
			count[nm] = (count[nm] or 0) + #n.ports + #n.hierPorts
		end
		-- two names must not be written as one (names that differ only in characters SPICE does not take); nets
		-- of one name (the grounds' 0) are one net in SPICE
		local writtenBy = {}
		for _,n in ipairs(schNets) do
			local other = writtenBy[written[n]]
			if other and other:name() ~= n:name() then
				problem(where..": two nets are written as "..written[n].." ("..other:name().." and "..n:name()..
					"): rename one")
			elseif not other then
				writtenBy[written[n]] = n
			end
		end
		for _,b in ipairs(buses) do
			for _,p in ipairs(b.ports) do
				busOfPort[p.id] = b
			end
			for _,n in ipairs(b.nets) do
				count[written[n]] = count[written[n]] + #b.ports + #b.hierPorts
			end
		end
		-- The nets of each port of an instance, in order (a pin of width w has w): from its net or its bus. A pin
		-- of width w > 1 needs a bus of width w (its signals by position), or a wire without names between pins of
		-- width w (a bus of its own: <net>_1 ... <net>_w). Anything else is reported and gives nil.
		-- An array of instances: a reference that is a range (R[7:0]) is that many copies (R7 ... R0)
		local function copiesOf(inst)
			if inst.ref and NN.isRange(inst.ref) then
				local list = NN.expand(inst.ref)
				if list and #list > 1 then
					return list
				end
			end
		end
		local pinNetsOf = {}
		local function portNets(p)
			local w = NN.width(p.name)
			local copies = copiesOf(p.instance)
			local nc = copies and #copies or 1
			local b = busOfPort[p.id]
			if b then
				-- on an array: the same signals to every copy, or a slice of w to each copy
				if #b.signals == w or (nc > 1 and #b.signals == nc*w) then
					local out = {}
					for i,n in ipairs(b.nets) do out[i] = written[n] end
					return out
				end
				if nc > 1 then
					problem(where..": "..p:fullName().." ("..w.." signal"..(w > 1 and "s" or "").." on "..nc..
						" copies) is on the bus "..b.name.." ("..#b.signals.." signals): it needs "..w.." or "..
						(nc*w).." signals")
				elseif w == 1 then
					problem(where..": "..p:fullName().." is on the bus "..b.name.." ("..#b.signals..
						" signals): a label on its wire must pick one")
				else
					problem(where..": "..p:fullName().." ("..w.." signals) is on the bus "..b.name.." ("..#b.signals..
						" signals): the widths must be equal")
				end
				return nil
			end
			local n = netOfPort[p.id]
			if not n then return nil end
			if w == 1 then
				return {written[n]}
			end
			if #n.labels > 0 or #n.hierPorts > 0 then
				problem(where..": "..p:fullName().." ("..w.." signals) is on the net "..written[n].." (1 signal)")
				return nil
			end
			for _,q in ipairs(n.ports) do
				if NN.width(q.name) ~= w then
					problem(where..": "..p:fullName().." ("..w.." signals) and "..q:fullName().." ("..
						NN.width(q.name).." signals) are on one wire without a name")
					return nil
				end
			end
			local out = {}
			for i = 1,w do out[i] = mode.netName(n:name().."_"..i) end
			return out
		end
		for _,n in ipairs(schNets) do
			for _,p in ipairs(n.ports) do pinNetsOf[p.id] = portNets(p) end
		end
		for _,b in ipairs(buses) do
			for _,p in ipairs(b.ports) do pinNetsOf[p.id] = portNets(p) end
		end
		local insts = sch:instances()
		table.sort(insts,function(a,b)
			local ra,rb = a.ref or "",b.ref or ""
			if ra ~= rb then return ra < rb end
			return a.id < b.id
		end)
		-- References
		local refs = {}
		for _,inst in ipairs(insts) do
			-- references starting with # (ground, directives, sheets) are not in the netlist by name
			if inst:prefix() and not (inst.ref or inst:prefix()):match("^#") then
				if not inst.ref or inst.ref == "" or inst.ref:find("?",1,true) then
					problem(where..": "..(inst.ref or inst.id).." has no reference number (Tools > Project manager > Number the references)")
				else
					for _,r in ipairs(copiesOf(inst) or {inst.ref}) do
						if refs[r] then
							problem(where..": the reference "..r.." is used more than once")
						end
						refs[r] = true
					end
				end
			end
		end
		-- The nets of a copy (number ci of nc) from a pin's nets: all of them, or its slice of w
		local function slice(list,w,ci,nc)
			if not list or nc == 1 or #list ~= nc*w or nc*w == w then
				return list
			end
			local out = {}
			for k = 1,w do out[k] = list[(ci-1)*w+k] end
			return out
		end
		local lines = {}
		for _,inst in ipairs(insts) do
			local ref = inst.ref or inst.id
			local label = where..": "..ref
			local copies = copiesOf(inst) or {inst.ref or false}
			local nc = #copies
			local resolved,why = P.resolve(inst,modeName,function(t) problem(label..": "..t) end)
			local sub = resolved and resolved.sub
			if sub then
				if sub:kind() ~= "schematic" then
					problem(label..": the block's "..sub.name.." is not a schematic")
				else
					local sname = subcktName(sub)
					for ci,cref in ipairs(copies) do
						cref = cref or ref
						local nets = {}
						for _,sp in ipairs(sub:ports()) do
							-- a port D[7:0] is the pins D7 ... D0 of the subcircuit
							local p = inst:port(sp.name)
							if not p and ci == 1 then
								problem(label..": the symbol has no pin for the block's port "..sp.name)
							end
							local sigs = NN.signals(sp.name)
							local list = p and slice(pinNetsOf[p.id],#sigs,ci,nc)
							for i,sg in ipairs(sigs) do
								nets[#nets + 1] = list and list[i] or mode.netName("NC_"..cref.."_"..sg)
							end
						end
						local line = mode.block(cref,nets,sname)
						lines[#lines + 1] = line
						if ci == 1 then
							local ports = {}
							for _,sp in ipairs(sub:ports()) do
								for _,sg in ipairs(NN.signals(sp.name)) do ports[#ports + 1] = mode.netName(sg) end
							end
							nameOf[inst.id] = {name = line:match("^%s*(%S+)"),sub = sub.file,nets = nets,ports = ports}
						end
					end
				end
			else
				local comp = inst:component()
				local g = resolved and resolved.guide
				if type(g) ~= "table" then
					if #inst:ports() > 0 then
						problem(label.." ("..inst.lib.."/"..inst.comp..") has no "..modeName.." netlist: "..tostring(why))
						lines[#lines + 1] = mode.comment(ref.." ("..inst.lib.."/"..inst.comp.."): no netlist")
					end
				else
					for ci,cref in ipairs(copies) do
						cref = cref or nil
						local pinNets = {}
						for _,p in ipairs(inst:pins()) do
							-- a bus pin: its nets separated by spaces
							local list = p.port and slice(pinNetsOf[p.port.id],NN.width(p.port.name),ci,nc)
							local nm = list and table.concat(list," ")
							if nm then
								pinNets[p.number] = nm
								if pinNets[p.name] == nil then pinNets[p.name] = nm end
								-- (the copies of an array on one net connect each other)
								if ci == 1 and nc == 1 and #list == 1 and count[nm] == 1 then
									problem(label..": pin "..p.number.." ("..p.name..") is not connected")
								end
							end
						end
						local function value(k)
							if k == "ref" then return cref end
							if k == "refnum" then return cref and cref:match("(%d+)$") end
							if k == "COMPDIR" then return comp.folder end
							local v = inst.properties[k]
							if v ~= nil then return tostring(v) end
						end
						local terms,pinNumbers = {},{}
						for _,p in ipairs(inst:pins()) do
							pinNumbers[p.number] = p.number
							if p.name and not pinNumbers[p.name] then pinNumbers[p.name] = p.number end
						end
						local function net(k)
							-- (the order of the pins in the line: the device's terminals, for simulators)
							terms[#terms + 1] = pinNumbers[tostring(k)] or tostring(k)
							return pinNets[k]
						end
						local function addLine(list,priority,text)
							section(list,priority,(P.expand(text,value,net)))
						end
						for _,t in ipairs(g.top or {}) do addLine(tops,t.priority,t.text) end
						for _,t in ipairs(g.bottom or {}) do addLine(bottoms,t.priority,t.text) end
						local res
						if type(g.lua) == "function" then
							local out = {
								top = function(_,priority,text) section(tops,priority,text) end,
								bottom = function(_,priority,text) section(bottoms,priority,text) end,
							}
							local ok,r = pcall(g.lua,inst,pinNets,out,cref)
							if ok then
								res = r
							else
								problem(label..": netlist lua: "..tostring(r))
							end
						end
						if type(res) == "string" then
							res = {res}
						end
						if type(res) ~= "table" and g.template then
							for k in pairs(terms) do terms[k] = nil end	-- (only the template's own)
							local text,missing = P.expand(g.template,value,net)
							if #missing > 0 and ci == 1 then
								problem(label..": no value for "..table.concat(missing,", "))
							end
							res = {}
							for l in (text.."\n"):gmatch("(.-)\r?\n") do
								res[#res + 1] = l
							end
						end
						for _,l in ipairs(res or {}) do
							if l:match("%S") then
								lines[#lines + 1] = l
								if ci == 1 and not nameOf[inst.id] and not l:match("^%s*[%*%.]") then
									local nets = {}
									for _,p in ipairs(inst:pins()) do nets[p.number] = pinNets[p.number] end
									nameOf[inst.id] = {name = l:match("^%s*(%S+)"),nets = nets,pins = pinNumbers,
										terms = terms}
								end
							end
						end
					end
				end
			end
		end
		return lines
	end

	local where = (top.library and (top.library.name.."/") or "")..top.component.name
	local main = schematicLines(top,top.component.name)
	local blocks = {}
	while #queue > 0 do
		local item = table.remove(queue,1)
		local sch,err = R.readSchematic(item.rep)
		if not sch then
			problem("Cannot read the block "..item.rep.component.name..": "..tostring(err))
		else
			local ports = {}
			for _,p in ipairs(item.rep:ports()) do
				for _,sg in ipairs(R.netnames.signals(p.name)) do
					ports[#ports + 1] = mode.netName(sg)
				end
			end
			blocks[#blocks + 1] = mode.subcktBegin(item.name,ports)
			for _,l in ipairs(schematicLines(sch,item.rep.component.name)) do
				blocks[#blocks + 1] = l
			end
			blocks[#blocks + 1] = mode.subcktEnd(item.name)
		end
	end
	local function sorted(list)
		table.sort(list,function(a,b)
			if a.priority ~= b.priority then return a.priority < b.priority end
			return a.n < b.n
		end)
		local out = {}
		for _,t in ipairs(list) do
			out[#out + 1] = t.text
		end
		return out
	end
	local text = {}
	local function add(list)
		for _,l in ipairs(list) do
			text[#text + 1] = l
		end
	end
	add(mode.header("rigeda netlist of "..where))
	add(sorted(tops))
	add(blocks)
	add(main)
	add(sorted(bottoms))
	add(mode.footer())
	return table.concat(text,"\n").."\n",problems,names
end

function P.write(target,modeName,file)
	modeName = modeName or "ngspice"
	local sch,msg = targetSchematic(target)
	if not sch then
		return nil,{msg}
	end
	local text,problems = P.netlist(sch,modeName)
	if not text then
		return nil,problems
	end
	file = file or R.files.join(sch.component.folder,sch.component.name.."."..P.modes[modeName].ext)
	local ok,err = R.files.writeFile(file,text)
	if not ok then
		return nil,{err}
	end
	return file,problems
end

------------------------------------------------------------------------------------------------------------------------
-- GUI

local function report(problems)
	for i,p in ipairs(problems) do
		if i > 20 then
			R.report("warning",(#problems-20).." more problems")
			break
		end
		R.report("warning",p)
	end
end

local function showText(title,text)
	if not wx then
		return print(text)
	end
	-- a child of the main window, so it closes with it
	local ok,G = pcall(require,"rigeda.wxgui")
	local parent = ok and G.frame or wx.NULL
	local f = wx.wxFrame(parent,wx.wxID_ANY,title,wx.wxDefaultPosition,wx.wxSize(700,500))
	if ok and G.setAppIcon then G.setAppIcon(f) end
	local t = wx.wxTextCtrl(f,wx.wxID_ANY,text,wx.wxDefaultPosition,wx.wxDefaultSize,
		wx.wxTE_MULTILINE + wx.wxTE_READONLY + wx.wxTE_DONTWRAP)
	t:SetFont(wx.wxFont(9,wx.wxFONTFAMILY_TELETYPE,wx.wxFONTSTYLE_NORMAL,wx.wxFONTWEIGHT_NORMAL))
	f:Show(true)
	return f
end

-- The plugin's start: rigeda calls it when the plugin loads, with its settings. Adds Tools > Netlister > Write and
-- Show the netlist for every mode
function P.init(rigeda,s)
	R = rigeda
	settings = s or {}
	for mname in pairs(P.modes) do
		R.gui.addMenu(nil,"&Write the "..mname.." netlist",function()
			local file,problems = P.write(nil,mname)
			if file then
				report(problems)
				R.report(#problems > 0 and "warning" or "info","Netlist written: "..file..
					(#problems > 0 and (" ("..#problems.." problems)") or ""))
			else
				report(problems)
			end
		end)
		R.gui.addMenu(nil,"&Show the "..mname.." netlist",function()
			local text,problems = P.netlist(nil,mname)
			if not text then
				return report(problems)
			end
			report(problems)
			if #problems > 0 then
				text = text.."\n"..mname.." netlist problems:\n  "..table.concat(problems,"\n  ").."\n"
			end
			showText("Netlist ("..mname..")",text)
		end)
	end
end

return P
