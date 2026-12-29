-- rigeda application: lua <rigeda>/src/main.lua [-c <config file>] [library folder]
-- The configuration (the startup file) is the first of:
--   the file given with -c
--   config.lua in the folder rigeda is launched from
--   config.lua of the application (next to src/): the shipped one
-- overridden by the user's <home>/.rigeda/config.lua when it exists. Paths in it (plugins, libraries) are relative to
-- its folder, else to the application's folder.

-- The modules of rigeda are next to this file, wherever it is launched from
local srcDir = (arg and arg[0] or "main.lua"):match("^(.*)[/\\][^/\\]*$") or "."
package.path = srcDir.."/?.lua;"..srcDir.."/?/init.lua;"..package.path

require("submodsearcher")
require("wx")	-- before lua-gl so that lua-gl uses its wx backend

rigeda = require("rigeda")
local files = rigeda.files

-- The log file, rigeda.log (also kept in memory for the log panel): in the folder rigeda is started from; when
-- rigeda runs as the installed program (rigeda.exe sets RIGEDA_EXE), or that folder cannot be written, in
-- <home>/.rigeda
local function homeLog()
	local home = os.getenv("USERPROFILE") or os.getenv("HOME")
	if not home then return nil end
	files.mkdirs(files.join(home,".rigeda"))
	return rigeda.log.open(files.join(home,".rigeda/rigeda.log"))
end
if RIGEDA_EXE then
	logger = homeLog() or rigeda.log.open("rigeda.log")
else
	logger = rigeda.log.open("rigeda.log") or homeLog()
end
logger = assert(logger,"rigeda cannot write its log file rigeda.log")
logger:info("===== rigeda started =====")
rigeda.logger = logger

-- Arguments: -c <config file>, then the folder of the library to work on
local configArg,libraryArg
do
	local i = 1
	while arg and arg[i] do
		if arg[i] == "-c" or arg[i] == "--config" then
			configArg = arg[i+1]
			i = i + 2
		else
			libraryArg = libraryArg or arg[i]
			i = i + 1
		end
	end
end

local appDir = files.dir(files.dir(files.abs(arg and arg[0] or "main.lua")))	-- the folder above src
local configFile
if configArg then
	configFile = files.abs(configArg)
elseif files.isFile(files.join(files.cwd(),"config.lua")) then
	configFile = files.join(files.cwd(),"config.lua")
else
	configFile = files.join(appDir,"config.lua")
end
local home = os.getenv("USERPROFILE") or os.getenv("HOME")
local userFile = home and files.join(home,".rigeda/config.lua")
local ok,msg = rigeda.loadConfig(configFile,userFile)
if not ok then
	wx.wxMessageBox(msg,"rigeda configuration",wx.wxOK + wx.wxICON_ERROR)
end
rigeda.config._APPDIR = appDir
logger:info("Configuration "..configFile..(userFile and files.isFile(userFile) and (", user file "..userFile) or ""))

-- The splash screen while rigeda starts (rigeda.splash), with what is being done
local splash
if rigeda.config.splash ~= false then
	splash = require("rigeda.splash")
	splash.show(rigeda._VERSION)
	splash.status("Building the window")
	rigeda.events.subscribe("pluginLoading",function(name)
		splash.status("Loading plugins: "..name)
	end,"splash")
end

local wxgui = require("rigeda.wxgui")
wxgui.build()

if splash then splash.status("Loading plugins") end
local failed = rigeda.loadPlugins()
if splash then rigeda.events.unsubscribeOwner("splash") end
if #failed > 0 then
	if splash then splash.close() end	-- not over the message
	wx.wxMessageBox("These plugins could not be loaded:\n"..table.concat(failed,"\n"),"rigeda plugins",
		wx.wxOK + wx.wxICON_WARNING,wxgui.frame)
end

if libraryArg then
	if splash then splash.status("Opening "..(libraryArg:match("([^/\\]+)[/\\]*$") or libraryArg)) end
	local prj,err = rigeda.openLibrary(libraryArg)
	if not prj then
		rigeda.report("error",err)
	end
end

wxgui.show()
if splash then splash.close(1500) end	-- shown at least 1.5 s, so it does not just flash
wx.wxGetApp():MainLoop()
