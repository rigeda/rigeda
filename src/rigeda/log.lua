-- The log: what rigeda reports (rigeda.report, the logger), what is printed and the simulators' output, kept in
-- memory for the log panel; rigeda's own lines also go to the log file (rigeda.log). No GUI here.
--
--   log.open(filename)        the log file (appended to, each line written at once): returns the LuaLogging
--                             logger that writes to it and to this log, or nil,msg. log.file is its name
--   log.logger()              that logger (nil before open)
--   log.fileLogger()          a logger to the file only, at INFO whatever the level (for lua-gl: its lines are not
--                             in the log panel)
--   log.add(level, text[, source])   one line (several for text with line ends): level DEBUG, INFO, WARN or ERROR
--                             (also info, warning, error), source "rigeda" (the default: also to the file), "print",
--                             a job's name (a simulator) or any name. Lines below the level are left out
--   log.setLevel(level), log.level()   what is recorded (in memory and in the file): DEBUG, INFO, WARN, ERROR
--   log.entries([filter])     the lines kept, oldest first: {n =, time =, level =, source =, text =} each.
--                             filter = {levels = {DEBUG = true, ...}, text = <plain text to find, any case>}
--   log.format(entry)         "12:30:05 WARN  [ngspice] text"
--   log.clear()               forget the lines kept (the file stays)
--   log.save(file[, entries]) write lines (default all kept) as text; true or nil,msg
--   log.setMax(n)             keep at most n lines (default 5000)
--   log.watchJobs()           log the background jobs: started and done (INFO), progress (DEBUG), output lines but empty ones
--                             (an error or a warning by their words, else INFO)
-- Events (rigeda.events): logged(entry), logCleared().

local require = require
local tostring = tostring
local tonumber = tonumber
local ipairs = ipairs
local os = os
local io = io
local string = string
local math = math

local events = require("rigeda.events")

local M = {}
package.loaded[...] = M
_ENV = M

LEVELS = {"DEBUG","INFO","WARN","ERROR"}
local ORDER = {DEBUG = 1,INFO = 2,WARN = 3,ERROR = 4}
local ALIAS = {debug = "DEBUG",info = "INFO",warning = "WARN",warn = "WARN",error = "ERROR",fatal = "ERROR",
	FATAL = "ERROR",WARNING = "WARN"}

local function levelName(level)
	level = tostring(level or "INFO")
	if ORDER[level] then return level end
	return ALIAS[level] or ALIAS[level:lower()] or ORDER[level:upper()] and level:upper() or nil
end

local current = "INFO"
local maxLines = 5000
local list,first,last,count = {},1,0,0		-- the kept lines are list[first .. last]; count numbers them
local fileLogger,logger
local emitting

-- Drop the oldest lines over the most kept
local function trim()
	while last - first + 1 > maxLines do
		list[first] = nil
		first = first + 1
	end
	-- compact now and then
	if first > maxLines then
		local t = {}
		for i = first,last do t[#t + 1] = list[i] end
		list,first,last = t,1,#t
	end
end

local function keep(entry)
	last = last + 1
	list[last] = entry
	trim()
end

local function record(level,text,source)
	if ORDER[level] < ORDER[current] then return end
	text = tostring(text):gsub("\r",""):gsub("\n+$","")
	for line in (text.."\n"):gmatch("(.-)\n") do
		count = count + 1
		local entry = {n = count,time = os.time(),level = level,source = source,text = line}
		keep(entry)
		if not emitting then
			emitting = true
			events.emit("logged",entry)
			emitting = false
		end
	end
end

function add(level,text,source)
	local name = levelName(level)
	if not name then
		name,text = "INFO",tostring(level)..": "..tostring(text)
	end
	source = source or "rigeda"
	if source == "rigeda" and logger then
		-- through the logger: the file and this log
		local f = logger[name:lower()]
		if f then f(logger,tostring(text)) end
		return
	end
	record(name,text,source)
end

local fileHandle
-- A line to the log file, written at once (a crash keeps it)
local function toFile(level,message)
	if not fileHandle then return end
	fileHandle:write(os.date("%H:%M:%S")," ",level," ",tostring(message),"\n")
	fileHandle:flush()
end

function open(filename)
	local logging = require("logging")
	if fileHandle then fileHandle:close() end
	local msg
	fileHandle,msg = io.open(filename,"a")
	if not fileHandle then return nil,msg end
	M.file = filename
	fileLogger = true
	logger = logging.new(function(_,level,message)
		local name = levelName(level) or "ERROR"
		toFile(name,message)
		record(name,message,"rigeda")
		return true
	end,{})
	logger:setLevel(current)
	return logger
end

M.logger = function()
	return logger
end

local libLogger
-- A logger to the log file only, at INFO (lua-gl's: its lines stay out of the log panel)
M.fileLogger = function()
	if not fileLogger then return nil end
	if not libLogger then
		local logging = require("logging")
		libLogger = logging.new(function(_,level,message)
			toFile(levelName(level) or "ERROR",message)
			return true
		end,{})
		libLogger:setLevel("INFO")
	end
	return libLogger
end

function setLevel(level)
	local name = levelName(level)
	if not name then return nil,"Not a log level: "..tostring(level) end
	current = name
	if logger then logger:setLevel(name) end
	return true
end

function level()
	return current
end

function setMax(n)
	maxLines = math.max(1,math.floor(tonumber(n) or 5000))
	trim()
end

-- true when a line passes a filter ({levels = {LEVEL = true, ...}, text = <plain text, any case>}; nil: all)
local function matches(entry,filter)
	if not filter then return true end
	if filter.levels and not filter.levels[entry.level] then return false end
	if filter.text and filter.text ~= "" then
		local hay = (entry.source.." "..entry.text):lower()
		if not hay:find(filter.text:lower(),1,true) then return false end
	end
	return true
end
M.matches = matches

function entries(filter)
	local out = {}
	for i = first,last do
		if matches(list[i],filter) then out[#out + 1] = list[i] end
	end
	return out
end

function format(entry)
	return string.format("%s %-5s [%s] %s",os.date("%H:%M:%S",entry.time),entry.level,entry.source,entry.text)
end

function clear()
	list,first,last = {},1,0
	events.emit("logCleared")
end

function save(file,lines)
	lines = lines or entries()
	local f,msg = io.open(file,"wb")
	if not f then return nil,msg end
	for _,e in ipairs(lines) do
		f:write(format(e),"\n")
	end
	f:close()
	return true
end

-- The level of a line of a program's output by its words
local function outputLevel(line)
	local l = line:lower()
	if l:find("^%s*error") or l:find("[^%w]error[%s:]") or l:find("fatal") then return "ERROR" end
	if l:find("^%s*warning") or l:find("[^%w]warning[%s:]") then return "WARN" end
	return "INFO"
end
M.outputLevel = outputLevel

local OWNER = "rigeda.log"
function watchJobs()
	events.unsubscribeOwner(OWNER)
	events.subscribe("jobStarted",function(job)
		record("INFO",job.name.." started",job.name)
	end,OWNER)
	events.subscribe("jobProgress",function(job,text)
		record("DEBUG",text,job.name)
	end,OWNER)
	events.subscribe("jobOutput",function(job,line)
		if not line:find("%S") then return end		-- empty lines are left out
		record(outputLevel(line),line,job.name)
	end,OWNER)
	events.subscribe("jobDone",function(job)
		local jobs = require("rigeda.jobs")
		local secs = string.format("%.1f s",jobs.now() - (job.started or jobs.now()))
		if job.state == "done" then
			record("INFO",job.name.." done in "..secs,job.name)
		elseif job.state == "stopped" then
			record("WARN",job.name.." stopped after "..secs,job.name)
		else
			record("ERROR",job.name.." failed: "..tostring(job.error),job.name)
		end
	end,OWNER)
end

return M
