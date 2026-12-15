-- rigeda application: lua <rigeda>/src/main.lua [-c <config file>] [project folder]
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

-- Log file next to the program
local logging = require("logging")
require("logging.file")
logger = logging.file{
	filename = "rigeda.log",
	logPattern = "%date %level %message\n",
	timestampPattern = "%H:%M:%S",
}
logger:setLevel(logger.INFO)
logger:info("===== rigeda started =====")
rigeda.logger = logger

-- Arguments: -c <config file>, then the project folder
local configArg,projectArg
do
	local i = 1
	while arg and arg[i] do
		if arg[i] == "-c" or arg[i] == "--config" then
			configArg = arg[i+1]
			i = i + 2
		else
			projectArg = projectArg or arg[i]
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

local wxgui = require("rigeda.wxgui")
wxgui.build()

local failed = rigeda.loadPlugins()
if #failed > 0 then
	wx.wxMessageBox("These plugins could not be loaded:\n"..table.concat(failed,"\n"),"rigeda plugins",
		wx.wxOK + wx.wxICON_WARNING,wxgui.frame)
end

if projectArg then
	local prj,err = rigeda.openProject(projectArg)
	if not prj then
		rigeda.report("error",err)
	end
end

wxgui.show()
wx.wxGetApp():MainLoop()
