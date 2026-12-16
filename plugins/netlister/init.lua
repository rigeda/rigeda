-- Netlister plugin: writes a netlist of a schematic and the blocks below it (doc/Plan.md 6 and 7).
--
-- Each component's library gives its netlist guidance for a mode: Component:ask("netlist", mode) (the standard
-- format reads the component's netlist.<mode>.lua). The guidance is a table:
--   template = "$(ref) %(1) %(2) $(VALUE)?( TC1=$(TC1))",  the instance's lines (several lines with \n)
--   top = {{priority = 10, text = ".include $(COMPDIR)/models.lib"}, ...},  lines for the top of the netlist
--   bottom = {{priority = 50, text = ".tran 1u 1m"}, ...},                    lines for the bottom
--   lua = function(inst, nets, out) ... end,  (optional) nets: pin number (and name) -> net name. It can add lines
--         with out:top(priority, text) and out:bottom(priority, text), and returns the instance's lines (a string or
--         an array of strings, written as they are) or nil to use the template
-- Template language: $(NAME) the property NAME ($(ref), $(refnum) the number of the reference, $(COMPDIR) the
-- component's folder); %(n) the net at pin n (number or name); ?( ... ) written only when every $() and %() directly
-- in it has a value (an empty value is no value). Everything else is copied.
--
-- The top lines of all instances are written first in priority order (lower first; the same line once), then the
-- blocks, then the instances of the schematic, then the bottom lines and the mode's footer.
-- Hierarchy: an instance whose representation abstracts a schematic is a block: the schematic becomes a subcircuit
-- (once, named after its component) with the schematic's ports as its pins in their order, and the instance a call
-- of it with the nets at the block's ports of the same names.
-- Checks (reported, the netlist is still made): references without a number or repeated, instances without
-- guidance, values a template needs that are missing, unconnected pins, block ports the symbol lacks, nets with
-- several names (written under the first), names of different widths on one net, pins on a bus.
-- An instance without ports and without guidance (a sheet frame) is left out quietly.
--
-- Modes: P.modes[name] = {ext=, header(title), footer(), comment(text), netName(name), subcktBegin(name, ports),
-- subcktEnd(name), block(ref, nets, subckt)}. The first mode is ngspice.
--
-- Plugin functions (rigeda.plugins.get("netlister")):
--   netlist([target[, mode]])        the text and the problems (an array of strings). target: a schematic, a
--                                    schematic representation or component (default: the open schematic)
--   write([target[, mode[, file]]])  writes the netlist (default file: <component folder>/<name>.<ext>); returns the
--                                    file and the problems
--   expand(template, value, net)     the template language: value(name) and net(pin) give strings or nil; returns
--                                    the text and the array of the missing $() and %()
local _ = ...		-- the plugin name

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Netlister: netlists from the libraries' netlist guidance (ngspice), hierarchical",
	requires = {},
}

local R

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
	local function schematicLines(sch,where)
		local netOf,count = {},{}
		local schNets,buses = sch:nets()
		for _,n in ipairs(schNets) do
			if n.mixed then
				problem(where..": names of different widths on one net: "..table.concat(n.names or n.labels,", "))
			elseif n.names then
				problem(where..": a net has several names: "..table.concat(n.names,", ").."; written as "..n:name())
			end
			local nm = mode.netName(n:name())
			for _,p in ipairs(n.ports) do
				netOf[p.id] = nm
			end
			-- a port of the schematic connects the net outside (a block's pin)
			count[nm] = (count[nm] or 0) + #n.ports + #n.hierPorts
		end
		for _,b in ipairs(buses or {}) do
			for _,p in ipairs(b.ports) do
				problem(where..": "..p:fullName().." is on the bus "..b.name.." ("..#b.signals..
					" signals): a label on its wire must pick one")
			end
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
					problem(where..": "..(inst.ref or inst.id).." has no reference number (Tools > Annotate)")
				elseif refs[inst.ref] then
					problem(where..": the reference "..inst.ref.." is used more than once")
				end
				if inst.ref then refs[inst.ref] = true end
			end
		end
		local lines = {}
		for _,inst in ipairs(insts) do
			local ref = inst.ref or inst.id
			local label = where..": "..ref
			local rep = inst:representation()
			local sub = rep and rep:abstracted()
			if sub then
				if sub:kind() ~= "schematic" then
					problem(label..": the block's "..sub.name.." is not a schematic")
				else
					local sname = subcktName(sub)
					local nets = {}
					for _,sp in ipairs(sub:ports()) do
						local p = inst:port(sp.name)
						local nm = p and netOf[p.id]
						if not nm then
							problem(label..": the symbol has no pin for the block's port "..sp.name)
							nm = mode.netName("NC_"..ref.."_"..sp.name)
						end
						nets[#nets + 1] = nm
					end
					lines[#lines + 1] = mode.block(ref,nets,sname)
				end
			else
				local comp = inst:component()
				local g = comp and comp:ask("netlist",modeName)
				if type(g) ~= "table" then
					if #inst:ports() > 0 then
						problem(label.." ("..inst.lib.."/"..inst.comp..") has no "..modeName.." netlist guidance")
						lines[#lines + 1] = mode.comment(ref.." ("..inst.lib.."/"..inst.comp.."): no netlist guidance")
					end
				else
					local pinNets = {}
					for _,p in ipairs(inst:pins()) do
						local nm = p.port and netOf[p.port.id]
						if nm then
							pinNets[p.number] = nm
							if pinNets[p.name] == nil then pinNets[p.name] = nm end
							if count[nm] == 1 then
								problem(label..": pin "..p.number.." ("..p.name..") is not connected")
							end
						end
					end
					local function value(k)
						if k == "ref" then return inst.ref end
						if k == "refnum" then return inst.ref and inst.ref:match("(%d+)$") end
						if k == "COMPDIR" then return comp.folder end
						local v = inst.properties[k]
						if v ~= nil then return tostring(v) end
					end
					local function net(k)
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
						local ok,r = pcall(g.lua,inst,pinNets,out)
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
						local text,missing = P.expand(g.template,value,net)
						if #missing > 0 then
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
						end
					end
				end
			end
		end
		return lines
	end

	local where = (top.project and (top.project.name.."/") or "")..top.component.name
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
				ports[#ports + 1] = mode.netName(p.name)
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
	return table.concat(text,"\n").."\n",problems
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
	local t = wx.wxTextCtrl(f,wx.wxID_ANY,text,wx.wxDefaultPosition,wx.wxDefaultSize,
		wx.wxTE_MULTILINE + wx.wxTE_READONLY + wx.wxTE_DONTWRAP)
	t:SetFont(wx.wxFont(9,wx.wxFONTFAMILY_TELETYPE,wx.wxFONTSTYLE_NORMAL,wx.wxFONTWEIGHT_NORMAL))
	f:Show(true)
	return f
end

function P.init(rigeda)
	R = rigeda
	for mname in pairs(P.modes) do
		R.gui.addMenu("&Tools","&Netlist ("..mname..")",function()
			local file,problems = P.write(nil,mname)
			if file then
				report(problems)
				R.report(#problems > 0 and "warning" or "info","Netlist written: "..file..
					(#problems > 0 and (" ("..#problems.." problems)") or ""))
			else
				report(problems)
			end
		end)
		R.gui.addMenu("&Tools","&Show the netlist ("..mname..")",function()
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
