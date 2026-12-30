-- package.lua: makes the Windows package of rigeda: the folder build/windows/rigeda (rigeda.exe, the Lua, the modules,
-- rigeda's files and ngspice), the portable zip and the installer (Inno Setup).
-- > lua tools/windows/package.lua            (from rigeda's folder, with the Lua 5.3 that runs rigeda)
-- What it needs, and where (each can be changed with the environment variable named):
--   RIGEDA_LUA      the Lua 5.3 folder (32 bit): lua53.dll, the C modules and their DLLs   ../__Lua/Lua53
--   RIGEDA_REPOS    the folder of the Lua module repositories beside rigeda (lua-gl ...,    ..
--                   and switchcap)
--   RIGEDA_MINGW    MinGW 32 bit's bin folder (gcc, windres): builds rigeda.exe
--   RIGEDA_NGSPICE  the ngspice folder put in the package (bin/ngspice_con.exe)
--   RIGEDA_ISCC     Inno Setup's compiler, ISCC.exe
--   RIGEDA_7ZIP     7-Zip's 7z.exe (the zip)
-- The lists below are the package's dependencies; README.md (Windows package) lists them too.

package.path = "src/?.lua;src/?/init.lua;"..package.path
local files = require("rigeda.files")

local function env(name,default) local v = os.getenv(name) return v and v ~= "" and v or default end
local LUA = files.abs(env("RIGEDA_LUA","../__Lua/Lua53"))
local REPOS = files.abs(env("RIGEDA_REPOS",".."))
local MINGW = env("RIGEDA_MINGW","G:/Milind/Documents/Programs/msys64/mingw32/bin")
local NGSPICE = env("RIGEDA_NGSPICE","G:/Milind/Documents/Programs/Spice64")
local ISCC = env("RIGEDA_ISCC","G:/Milind/Documents/Programs/Inno Setup 7/ISCC.exe")
local SEVENZIP = env("RIGEDA_7ZIP","C:/Program Files/7-Zip/7z.exe")
local OUT = files.abs("build/windows")
local APP = OUT.."/rigeda"

-- From the Lua folder: Lua, the C modules and every DLL they load (found with objdump -p, recursively)
local DLLS = {
	"lua53.dll",
	"wx.dll",								-- wxLua (with wxWidgets in it): the GUI
	"lfs.dll",								-- LuaFileSystem
	"lanes_core.dll",						-- Lanes: background Lua jobs
	"gnuplot.dll","libgnuplot.dll",			-- luagnuplot: the waveform viewer's plots
	"socket/core.dll","mime/core.dll",		-- LuaSocket: the MCP server
	-- the DLLs those load (MinGW runtime, and gnuplot's: libgd, fonts, images, readline)
	"libgcc_s_dw2-1.dll","libstdc++-6.dll","libwinpthread-1.dll",
	"libgd.dll","libfontconfig-1.dll","libfreetype-6.dll","libharfbuzz-0.dll","libgraphite2.dll","libglib-2.0-0.dll",
	"libintl-8.dll","libiconv-2.dll","libpcre2-8-0.dll","libexpat-1.dll","libbrotlicommon.dll","libbrotlidec.dll",
	"libbz2-1.dll","zlib1.dll","libpng16-16.dll","libjpeg-8.dll","libtiff-6.dll","libwebp-7.dll","libsharpyuv-0.dll",
	"libLerc.dll","libdeflate.dll","libjbig-0.dll","liblzma-5.dll","libzstd.dll","libreadline8.dll",
	"libtermcap-0.dll",
}
-- Lua files from the Lua folder (to lua/)
local LUAFILES = {
	"lanes.lua",
	"socket.lua","ltn12.lua","mime.lua","socket/ftp.lua","socket/headers.lua","socket/http.lua","socket/smtp.lua",
	"socket/tp.lua","socket/url.lua",
}
-- Repositories beside rigeda: their src folders go to lua/<repository>/src, the layout subModSearcher expects
local REPOLIST = {
	"lua-gl",				-- the canvas rigeda draws on
	"LuaTerminal",			-- the Lua terminal
	"logging",				-- LuaLogging
	"tableUtils",
	"subModSearcher",		-- finds submodules next to their module (lua-gl's, bit's)
	"bit",					-- bit operations for Lua 5.1 and 5.3
	"dkjson",				-- JSON (the MCP server)
}
-- rigeda's own files
local RIGEDA = {"src","plugins","libs","doc/tutorials","userconfig.lua","LICENSE","README.md"}
-- switchcap, the repository beside rigeda: its files go to switchcap/ (its plugin finds src at ../../src)
local SWITCHCAP = {"src","rigeda/plugin","rigeda/library","rigeda/README.md","LICENSE","README.md"}

local function run(cmd)
	print("> "..cmd)
	-- cmd /c takes away the outer quotes
	local ok = os.execute('"'..cmd..'"')
	assert(ok,"failed: "..cmd)
end

local function copy(src,dst)
	assert(files.exists(src),"missing: "..src)
	files.mkdirs(files.dir(dst))
	if files.isDir(src) then
		assert(files.copyTree(src,dst))
	else
		assert(files.copyFile(src,dst))
	end
end

-- The version: rigeda's _VERSION (major.year.month.day.build)
local version = assert(files.readFile("src/rigeda.lua"):match('_VERSION = "([%d%.]+)"'),"no _VERSION in src/rigeda.lua")
local major,year,month,day,build = version:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)%.(%d+)$")
assert(major,"the version is not major.year.month.day.build: "..version)
print("rigeda "..version)

-- The last package goes first, with rmdir: removeTree stops at ngspice's file names Lua cannot read, and a file
-- left there (one rigeda no longer has) would be packaged again
if files.exists(APP) then
	run('rmdir /S /Q "'..APP:gsub("/","\\")..'"')
end
assert(not files.exists(APP),"the last package could not be removed: "..APP)
files.mkdirs(APP)

-- rigeda.exe
do
	local win = files.abs("tools/windows")
	local obj = OUT.."/rigeda.res.o"
	local nums = table.concat({major,year,tonumber(month)*100 + tonumber(day),tonumber(build)},",")
	assert(files.writeFile(OUT.."/version.h",'#define VERSION_NUMS '..nums..'\n#define VERSION_TEXT "'..version..'"\n'))
	run('set "PATH='..MINGW:gsub("/","\\")..';%PATH%" && cd /d "'..win..'" && windres -I "'..OUT..
		'" rigeda.rc -O coff -o "'..obj..'" && gcc -O2 -s -Wall -mwindows '..
		'-static-libgcc -I"'..LUA..'/inc" ../rigeda.c "'..obj..'" "'..LUA..'/lua53.dll" -o "'..APP..'/rigeda.exe"')
	os.remove(obj)
	os.remove(OUT.."/version.h")
end

for _,f in ipairs(DLLS) do copy(LUA.."/"..f,APP.."/"..f) end
for _,f in ipairs(LUAFILES) do copy(LUA.."/"..f,APP.."/lua/"..f) end
for _,r in ipairs(REPOLIST) do
	local src = REPOS.."/"..r.."/src"
	for _,rel in ipairs(files.tree(src)) do
		if not rel:match("%.orig$") then copy(src.."/"..rel,APP.."/lua/"..r.."/src/"..rel) end
	end
end
for _,f in ipairs(RIGEDA) do
	if f ~= "userconfig.lua" then copy(files.abs(f),APP.."/"..f) end
end
-- userconfig.lua as committed: the working copy may be someone's own (git update-index --skip-worktree userconfig.lua)
local h = assert(io.popen('git -c safe.directory=* show HEAD:userconfig.lua',"r"))
local shipped = h:read("a")
h:close()
assert(shipped:find('return dofile(DIR.."/config.lua")',1,true),"userconfig.lua of HEAD is not the shipped one")
assert(files.writeFile(APP.."/userconfig.lua",shipped))
for _,f in ipairs(SWITCHCAP) do copy(REPOS.."/switchcap/"..f,APP.."/switchcap/"..f) end

-- config.lua: the shipped one (tools/shipconfig.lua), with switchcap and the ngspice that come in the package. From
-- config.lua as committed: rigeda run from the source writes its settings to the working copy
h = assert(io.popen('git -c safe.directory=* show HEAD:config.lua',"r"))
local committedConfig = h:read("a")
h:close()
assert(committedConfig:find("plugins",1,true),"config.lua of HEAD was not read")
assert(files.writeFile(APP.."/config.lua",dofile("tools/shipconfig.lua")(committedConfig,{ngspice = "ngspice"})))
-- ngspice with xcopy: some of its examples have names Lua's file functions cannot read
assert(files.isFile(NGSPICE.."/bin/ngspice_con.exe"),"no ngspice_con.exe in "..NGSPICE.."/bin")
run('xcopy "'..NGSPICE:gsub("/","\\")..'" "'..(APP.."/ngspice"):gsub("/","\\")..'\\" /E /I /Q /Y >nul')

-- What is in the package and its licenses
assert(files.writeFile(APP.."/THIRD-PARTY.txt",[[
rigeda (MIT license, see LICENSE) comes with these programs and libraries, each under its own license:

Lua 5.3 (lua53.dll)          MIT                      https://www.lua.org
wxLua and wxWidgets (wx.dll) wxWindows Library Licence https://github.com/pkulchenko/wxlua, https://www.wxwidgets.org
LuaFileSystem (lfs.dll)      MIT                      https://github.com/lunarmodules/luafilesystem
Lanes (lanes.lua, lanes_core.dll)  MIT                https://github.com/LuaLanes/lanes
LuaSocket (socket, mime)     MIT                      https://github.com/lunarmodules/luasocket
luagnuplot (gnuplot.dll) and gnuplot (libgnuplot.dll)  gnuplot license  http://www.gnuplot.info
LuaLogging (lua/logging)     MIT                      https://github.com/lunarmodules/lualogging
dkjson (lua/dkjson.lua)      MIT                      http://dkolf.de/dkjson-lua/
lua-gl, LuaTerminal, tableUtils, subModSearcher, bit   MIT   https://github.com/aryajur
switchcap (switchcap/)       MIT                      https://github.com/rigeda/switchcap
ngspice (ngspice/)           BSD 3-clause and others (see ngspice/share/doc) https://ngspice.sourceforge.io
MinGW runtime (libgcc, libstdc++, libwinpthread)  GPL with the runtime exception
gd, fontconfig, freetype, harfbuzz, graphite2, glib, gettext (libintl), libiconv, pcre2, expat, brotli, bzip2, zlib,
libpng, libjpeg, libtiff, libwebp, Lerc, libdeflate, jbig, xz (liblzma), zstd, readline, termcap: their own
licenses (the MSYS2 packages they come from)
]]))

-- Check: every module rigeda needs loads from the package alone
do
	local mods = {"submodsearcher","wx","lfs","lanes","gnuplot","socket","mime","dkjson","LuaTerminal","logging",
		"logging.file","tableUtils","bit","lua-gl","rigeda","switchcap"}
	local script = OUT.."/check.lua"
	assert(files.writeFile(script,string.format([[
package.path = %q
package.cpath = %q
local APP = %q
local bad = {}
for _,m in ipairs{%s} do
	local ok,err = pcall(require,m)
	if not ok then bad[#bad + 1] = m..": "..tostring(err):match("[^\n]*") end
end
-- the shipped configuration, as rigeda loads it (userconfig.lua): every plugin and library it names is in the package
local cfg = loadfile(APP.."/userconfig.lua","t",setmetatable({DIR = APP},{__index = _G}))()
local function has(f) local h = io.open(APP.."/"..f,"rb") if h then h:close() end return h ~= nil end
for _,p in ipairs(cfg.plugins) do
	if not has(p.path.."/init.lua") then bad[#bad + 1] = "plugin "..p.name..": no "..p.path.."/init.lua" end
	for _,l in ipairs(p.settings and p.settings.libraries or {}) do
		if not has(l.path.."/library.data.lua") then bad[#bad + 1] = "library "..l.name..": no "..l.path end
	end
end
for _,b in ipairs(bad) do print("NOT LOADED "..b) end
os.exit(#bad == 0 and 0 or 1)
]],APP.."/src/?.lua;"..APP.."/src/?/init.lua;"..APP.."/lua/?.lua;"..APP.."/lua/?/init.lua;"..APP.."/lua/?/src/?.lua;"
		..APP.."/switchcap/src/?.lua",APP.."/?.dll;"..APP.."/lua/?.dll",APP,'"'..table.concat(mods,'","')..'"')))
	-- lua.exe in the package for the check only: Windows then finds the DLLs in the package and nowhere else
	copy(LUA.."/lua.exe",APP.."/lua.exe")
	run('set "PATH=%SystemRoot%\\system32" && "'..APP..'/lua.exe" "'..script..'"')
	os.remove(APP.."/lua.exe")
	os.remove(script)
	print("every module loads from the package")
end

-- The portable zip and the installer
local zip = OUT.."/rigeda-"..version.."-win32.zip"
os.remove(zip)
run('cd /d "'..OUT..'" && "'..SEVENZIP..'" a -tzip -mx=7 "'..zip..'" rigeda >nul')
run('"'..ISCC..'" /Q /DAppVersion='..version..' "/DSourceDir='..APP..'" "/O'..OUT..'" "'..
	files.abs("tools/windows/rigeda.iss")..'"')
print("made:")
print("  "..APP)
print("  "..zip)
print("  "..OUT.."/rigeda-"..version.."-setup.exe")
