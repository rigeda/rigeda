-- Core events. Plugins subscribe to them; the core and plugins send them.
-- A listener that errors is reported and the other listeners still run.
--
-- Events sent by the core (arguments after the name):
--   libraryOpened(library)               a library is worked on now (it is rigeda.library(); the project manager's
--                                        project)
--   libraryClosed(library)               the library worked on was closed (rigeda.library() is nil; before another
--                                        opens)
--   schematicOpened(schematic)           a schematic or drawing was opened on the canvas
--   schematicClosed(schematic)           the open schematic or drawing was closed
--   saving(schematic)                    before the file is written (schematic.modified is the new date)
--   saved(schematic)                     the file was written
--   placed(schematic, instance)          an instance was placed (pasted ones too: a third argument {pasted = true})
--   deleted(schematic, instance)         an instance was deleted
--   schematicChanged(schematic)          after any change that can be undone, and after undo and redo
--   canvasReset(cnvobj)                  the canvas was erased and set up again
--   selectionChanged(schematic, selection)   the editor's selection changed (editor.selection's items)
--   propertyChanged(instance, name, old, new)   a property of an instance changed (name "ref" for the reference)
--   contextMenu(instance, items)         its right click menu is made: items can be added, removed, reordered
--   itemMenu(item, items)                the right click menu of a wire, a label or a shape (an editor item, with
--                                        x, y: where it was clicked) is made: plugins add to items (empty at first)
--   message(level, text)                 level: "info", "warning", "error"
--   propertyTextsChanged(instance)       an instance's property texts were added, removed or changed
--   netsComputed(schematic, nets, buses) the nets were worked out again (libraries name ground nets here)
--   componentChanged(component)          its settings (component.lua) were changed
--   editorMode(mode[, detail])           the editor's mode changed: "select", "wire", "draw" (shape), "pin" (name) ...
--   pluginLoading(name)                  a plugin is about to start
--   appShown(frame)                      the main window is up (the wx GUI)
--   appClosing()                         the main window is closing: jobs are stopped, then the plugins
--   jobStarted(job)  jobProgress(job, text)  jobOutput(job, line)  jobDone(job, ok)   rigeda.jobs
--   logged(entry)                        a line was added to the log (rigeda.log): {n, time, level, source, text}
--   logCleared()                         the log's lines were cleared
--
-- Events sent by the plugins rigeda ships:
--   simulationDone(schematic, results)   a simulation ended (ngspice, switchcap): results.plots, results.problems
--   simulationPrepare(schematic, request)   before a simulation's deck is written (ngspice): request:save(path, key)
--                                        asks to save what a back annotation key needs (an instance path, gm, v.D)
--   annotatorChanged(name)               another annotator fills the slots (nil: none) (rigeda.annotators)
--   annotationsChanged(schematic)        the back annotation values changed (the waves plugin): new results, another
--                                        annotation point, reset
--   libraryAdded(owner, library)         the project manager added a library to owner's list
--   libraryChanged(library)              the project manager changed a library's components
--
-- emitEach(name, after, ...) sends an event like emit and calls after(owner) after each listener (rigeda.gui marks
-- the right click menu items a plugin adds with it).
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

-- The function that gets every event before the listeners: fn(name, ...) (the core sets it)
function setForwarder(fn)
	forwarder = fn
end

-- The function that reports a listener's error: fn(level, text) (the core sets it to rigeda.report)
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

-- Remove the listener with this id (subscribe's result). Returns true when it was there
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

local send

-- Send the event to its listeners in the order they subscribed. Returns the number of listeners that failed
function emit(name,...)
	return send(name,nil,...)
end

-- emit, calling after(owner) after each listener (owner: the one subscribe was given)
function emitEach(name,after,...)
	return send(name,after,...)
end

-- emit and emitEach: the listeners, then after(owner) after each one when it is given
function send(name,after,...)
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
		if after then after(copy[i].owner) end
		if not ok then
			failed = failed + 1
			if reporter and name ~= "message" then
				reporter("error","Listener of "..name..(copy[i].owner and (" ("..copy[i].owner..")") or "").." failed: "..tostring(msg))
			end
		end
	end
	return failed
end

-- Remove every listener (not the forwarder)
function clear()
	listeners = {}
end

return M
