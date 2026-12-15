-- Example plugin: shows the plugin interface.
--  * extends a core class (Instance:describe)
--  * adds a menu item, a right click menu item and a side panel
--  * listens to core events
local name,folder = ...

local P = {
	_VERSION = "0.1",
	_DESCRIPTION = "Example: instance list panel and descriptions",
	requires = {},
}

function P.init(rigeda,settings)
	-- Every instance gets describe(), including the ones made before
	rigeda.Instance.describe = function(inst)
		local props = {}
		for k,v in pairs(inst.properties) do
			props[#props + 1] = k.."="..tostring(v)
		end
		table.sort(props)
		return (inst.ref or inst.id).." "..inst.lib.."/"..inst.comp.."/"..inst.rep..(inst.embedded and " (embedded)" or "")..
			(#props > 0 and (" "..table.concat(props," ")) or "")
	end

	rigeda.gui.addMenu("&Tools","List instances",function()
		local sch = rigeda.schematic()
		if not sch then
			print("No schematic open")
			return
		end
		for _,inst in ipairs(sch:instances()) do
			print(inst:describe())
		end
	end)

	rigeda.events.subscribe("contextMenu",function(inst,items)
		items[#items + 1] = {label = "-"}
		items[#items + 1] = {label = "Describe",action = function(i) rigeda.report("info",i:describe()) end}
	end,name)

	-- A panel listing the instances of the open schematic, only with a window
	if wx then
		local list
		local function fill()
			if not list then return end
			list:Clear()
			local sch = rigeda.schematic()
			for _,inst in ipairs(sch and sch:instances() or {}) do
				list:Append(inst:describe())
			end
		end
		rigeda.gui.addPanel("Instances",function(parent)
			list = wx.wxListBox(parent,wx.wxID_ANY)
			fill()
			return list
		end)
		for _,ev in ipairs{"schematicOpened","schematicClosed","placed","deleted","propertyChanged"} do
			rigeda.events.subscribe(ev,fill,name)
		end
	end
end

return P
