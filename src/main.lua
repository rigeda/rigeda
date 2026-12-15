-- rigeda application. Run from src/: lua main.lua [project folder]
-- The configuration is ../config.lua, overridden by the user's <home>/.rigeda/config.lua when it exists.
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

local here = files.dir(files.abs(arg and arg[0] or "main.lua"))
local configFile = files.join(here,"../config.lua")
local home = os.getenv("USERPROFILE") or os.getenv("HOME")
local userFile = home and files.join(home,".rigeda/config.lua")
local ok,msg = rigeda.loadConfig(configFile,userFile)
if not ok then
	wx.wxMessageBox(msg,"rigeda configuration",wx.wxOK + wx.wxICON_ERROR)
end

local wxgui = require("rigeda.wxgui")
wxgui.build()

local failed = rigeda.loadPlugins()
if #failed > 0 then
	wx.wxMessageBox("These plugins could not be loaded:\n"..table.concat(failed,"\n"),"rigeda plugins",
		wx.wxOK + wx.wxICON_WARNING,wxgui.frame)
end

if arg and arg[1] then
	local prj,err = rigeda.openProject(arg[1])
	if not prj then
		rigeda.report("error",err)
	end
end

wxgui.show()
wx.wxGetApp():MainLoop()
