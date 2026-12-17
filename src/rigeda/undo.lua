-- Undo and redo of a schematic.
-- An entry of the undo stack is a group of steps that the user undoes at once. A step is either
--   {diff = <lua-gl diff>}   a change of the canvas, recorded by lua-gl (its UNDOADDED hook)
--   {fn = <function>}         a change of rigeda's own data: fn() undoes it and returns the function that redoes it
-- Changes are grouped with begin()/finish() (nested calls make one group). Outside a group every step is a group.
-- An interactive lua-gl operation records its diff when it ends: the editor keeps the group open until then.

local setmetatable = setmetatable
local table = table
local xpcall = xpcall
local error = error
local debug = debug

local M = {}
package.loaded[...] = M
_ENV = M

local Undo = {}
local meta = {__index = Undo}

-- Make the undo stacks of a canvas. onChange() is called when the stacks change
function new(cnvobj,onChange)
	local u = setmetatable({
		cnvobj = cnvobj,
		undoStack = {},
		redoStack = {},
		depth = 0,			-- begin() nesting
		current = nil,		-- the open group
		applying = nil,		-- while undoing or redoing: the list collecting the reverse steps
		paused = 0,
		onChange = onChange,
	},meta)
	u.hook = cnvobj:addHook("UNDOADDED",function(diff)
		-- an operation that changed nothing (a move back to where it started) has no diff
		if diff then
			u:add({diff = diff})
		end
	end,"rigeda undo")
	return u
end

function Undo:changed()
	if self.onChange then
		self.onChange(self)
	end
end

-- Add a step
function Undo:add(step)
	if self.paused > 0 then
		return
	end
	if self.applying then
		table.insert(self.applying,step)
		return
	end
	if self.depth > 0 then
		if not self.current then
			self.current = {}
			table.insert(self.undoStack,self.current)
		end
		table.insert(self.current,step)
	else
		table.insert(self.undoStack,{step})
	end
	self.redoStack = {}
	self:changed()
end

-- Add a step for rigeda data: fn undoes the change and returns the function that redoes it
function Undo:func(fn)
	self:add({fn = fn})
end

function Undo:begin()
	self.depth = self.depth + 1
end

function Undo:finish()
	if self.depth > 0 then
		self.depth = self.depth - 1
		if self.depth == 0 then
			self.current = nil
		end
	end
end

-- Run f(...) inside a group. Returns what f returns
function Undo:group(f,...)
	self:begin()
	local res = table.pack(xpcall(f,debug.traceback,...))
	self:finish()
	if not res[1] then
		error(res[2],0)
	end
	return table.unpack(res,2,res.n)
end

-- Record nothing while f runs (loading, reloading)
function Undo:without(f,...)
	self.paused = self.paused + 1
	local res = table.pack(xpcall(f,debug.traceback,...))
	self.paused = self.paused - 1
	if not res[1] then
		error(res[2],0)
	end
	return table.unpack(res,2,res.n)
end

-- Apply the steps of a group backwards. Returns the group that reverses it
function Undo:apply(group)
	local reverse = {}
	self.applying = reverse
	for i = #group,1,-1 do
		local step = group[i]
		if step.diff then
			self.cnvobj:undo(step.diff,true)	-- lua-gl records the reverse diff through the hook
		else
			local back = step.fn()
			table.insert(reverse,{fn = back})
		end
	end
	self.applying = nil
	self.cnvobj:refresh()
	return reverse
end

function Undo:canUndo()
	return #self.undoStack > 0
end

function Undo:canRedo()
	return #self.redoStack > 0
end

-- Undo the last group. Returns true if there was one
function Undo:undo()
	local g = table.remove(self.undoStack)
	if not g then
		return false
	end
	self.current = nil
	table.insert(self.redoStack,self:apply(g))
	self:changed()
	return true
end

function Undo:redo()
	local g = table.remove(self.redoStack)
	if not g then
		return false
	end
	self.current = nil
	table.insert(self.undoStack,self:apply(g))
	self:changed()
	return true
end

-- Undo the last group and forget it (an aborted operation)
function Undo:drop()
	local g = table.remove(self.undoStack)
	if not g then
		return false
	end
	self.current = nil
	self:apply(g)
	self:changed()
	return true
end

function Undo:clear()
	self.undoStack,self.redoStack = {},{}
	self.current = nil
	self.depth = 0
	self:changed()
end

-- Stop recording (the schematic is closed)
function Undo:close()
	self.cnvobj:removeHook(self.hook)
end

return M
