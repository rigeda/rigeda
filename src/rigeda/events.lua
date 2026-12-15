-- Core events. Plugins subscribe to them; the core and plugins send them.
-- A listener that errors is reported and the other listeners still run.
--
-- Events sent by the core (arguments after the name):
--   projectOpened(project)               projectClosed(project)
--   schematicOpened(schematic)           schematicClosed(schematic)        saved(schematic)
--   saving(schematic)                    before the file is written (schematic.modified is the new date)
--   placed(schematic, instance)          deleted(schematic, instance)
--   schematicChanged(schematic)          after any change that can be undone, and after undo and redo
--   canvasReset(cnvobj)                  the canvas was erased and set up again
--   selectionChanged(schematic, selection)   (the editor)
--   propertyChanged(instance, name, old, new)
--   contextMenu(instance, items)         items can be changed: added, removed, reordered
--   message(level, text)                 level: "info", "warning", "error"
--
-- Before the listeners, the core's forwarder gets each event (rigeda.lua passes the events of an instance or a
-- schematic to the code of the libraries concerned). events.clear does not remove it.

local table = table
local pairs = pairs
local xpcall = xpcall
local tostring = tostring
local debug = debug

local M = {}
package.loaded[...] = M
_ENV = M

local listeners = {}	-- name -> array of {id=, fn=, owner=}
local ids = 0
local reporter		-- function(level,text) to report listener errors (set by the core)
local forwarder		-- function(name,...) that gets every event before the listeners (set by the core)

function setForwarder(fn)
	forwarder = fn
end

function setReporter(fn)
	reporter = fn
end

-- Subscribe fn to the event name. owner (a plugin name) is shown when fn errors. Returns the id for unsubscribe
function subscribe(name,fn,owner)
	ids = ids + 1
	listeners[name] = listeners[name] or {}
	table.insert(listeners[name],{id = ids,fn = fn,owner = owner})
	return ids
end

function unsubscribe(id)
	for _,list in pairs(listeners) do
		for i = #list,1,-1 do
			if list[i].id == id then
				table.remove(list,i)
				return true
			end
		end
	end
	return false
end

-- Remove the listeners of an owner (when a plugin is unloaded)
function unsubscribeOwner(owner)
	for _,list in pairs(listeners) do
		for i = #list,1,-1 do
			if list[i].owner == owner then
				table.remove(list,i)
			end
		end
	end
end

-- Send the event to its listeners in the order they subscribed. Returns the number of listeners that failed
function emit(name,...)
	if forwarder then
		local ok,msg = xpcall(forwarder,debug.traceback,name,...)
		if not ok and reporter and name ~= "message" then
			reporter("error","Forwarding "..name.." failed: "..tostring(msg))
		end
	end
	local list = listeners[name]
	if not list then
		return 0
	end
	local failed = 0
	-- Copy so that listeners can unsubscribe while the event is sent
	local copy = table.move(list,1,#list,1,{})
	for i = 1,#copy do
		local ok,msg = xpcall(copy[i].fn,debug.traceback,...)
		if not ok then
			failed = failed + 1
			if reporter and name ~= "message" then
				reporter("error","Listener of "..name..(copy[i].owner and (" ("..copy[i].owner..")") or "").." failed: "..tostring(msg))
			end
		end
	end
	return failed
end

function clear()
	listeners = {}
end

return M
