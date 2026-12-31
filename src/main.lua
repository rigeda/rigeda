-- rigeda application: lua <rigeda>/src/main.lua [-c <config file>] [library folder]
-- The configuration: the startup file userconfig.lua, Lua code that returns it (the shipped one loads config.lua, the
-- file rigeda writes, from its own folder). It is the file given with -c, else userconfig.lua of the application (next
-- to src/); when the application's folder cannot be written (an AppImage, Program Files) or is in a macOS app
-- (rigeda.app/Contents/Resources: writing there would break the app's signature), userconfig.lua of
-- <home>/.rigeda/config, which the shipped userconfig.lua and config.lua are copied to the first time. rigeda writes
-- config.lua beside the startup file. Paths in them (plugins, libraries) are relative to their folder, else to the
-- application's folder.

-- The modules of rigeda are next to this file, wherever it is launched from
local srcDir = (arg and arg[0] or "main.lua"):match("^(.*)[/\\][^/\\]*$") or "."
package.path = srcDir.."/?.lua;"..srcDir.."/?/init.lua;"..package.path

-- The modules: from the source, the repositories beside rigeda (on the package path); in a package, its lua/ folder,
-- which only the package's program (rigeda.exe, rigeda) puts on the path
if not pcall(require,"submodsearcher") then
	local appDir = srcDir:match("^(.*)[/\\][^/\\]*$") or "."
	local f = io.open(appDir.."/lua/submodsearcher/src/submodsearcher.lua") or io.open(appDir.."/lua/subModSearcher/src/subModSearcher.lua")
	if f then
		f:close()
		error("This is a rigeda package: start it with its program, rigeda (rigeda.exe on Windows) in "..appDir..
			", not with lua",0)
	end
	error("submodsearcher is not on the package path: see Dependencies in README.md",0)
end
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
-- Whether rigeda can write files in folder
local function writable(folder)
	local probe = files.join(folder,".rigeda-write-test")
	local f = io.open(probe,"w")
	if not f then
		return false
	end
	f:close()
	os.remove(probe)
	return true
end
local configFile
if configArg then
	configFile = files.abs(configArg)
else
	local dir = appDir
	local home = os.getenv("USERPROFILE") or os.getenv("HOME")
	-- a macOS app is sealed by its signature: nothing is written in it
	local inMacApp = appDir:find("%.app/Contents/Resources$") ~= nil
	if (inMacApp or not writable(appDir)) and home then
		dir = files.join(home,".rigeda/config")
		files.mkdirs(dir)
		for _,name in ipairs({"userconfig.lua","config.lua"}) do
			if not files.isFile(files.join(dir,name)) and files.isFile(files.join(appDir,name)) then
				files.copyFile(files.join(appDir,name),files.join(dir,name))
			end
		end
	end
	configFile = files.join(dir,"userconfig.lua")
end
local ok,msg = rigeda.loadConfig(configFile)
if not ok then
	wx.wxMessageBox(msg,"rigeda configuration",wx.wxOK + wx.wxICON_ERROR)
end
rigeda.config._APPDIR = appDir
logger:info("Configuration "..configFile..", rigeda writes "..tostring(rigeda.config._SAVEFILE))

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
