/* rigeda.exe: the installed rigeda's program. It runs src/main.lua of its own folder with the Lua (lua53.dll) and
   the modules of that folder, and nothing else: package.path is <folder>/src, then <folder>/lua (the module
   repositories keep their layout there, lua/<name>/src/<name>.lua, as beside rigeda); package.cpath is
   <folder> (the C modules: wx.dll, lfs.dll, socket/core.dll ...). It sets arg as lua.exe would (arg[0] is
   src/main.lua, then the command line) and the global RIGEDA_EXE (this program's path). An error that ends rigeda
   shows in a message box: the program has no console.
   Built by tools/windows/package.lua (MinGW, 32 bit, like the Lua it loads). */
#include <windows.h>
#include <stdlib.h>
#include <string.h>
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"

static void fail(const char *msg)
{
	MessageBoxA(NULL,msg ? msg : "rigeda stopped with an error","rigeda",MB_OK | MB_ICONERROR);
}

/* The message handler: the error with the traceback */
static int traceback(lua_State *L)
{
	const char *msg = lua_tostring(L,1);
	luaL_traceback(L,L,msg ? msg : "(error without a message)",1);
	return 1;
}

int WINAPI WinMain(HINSTANCE instance,HINSTANCE previous,LPSTR cmdLine,int show)
{
	char dir[4 * MAX_PATH];
	char *slash,*c;
	lua_State *L;
	int i,status;
	(void)instance; (void)previous; (void)cmdLine; (void)show;

	/* the folder of this program, with / */
	DWORD n = GetModuleFileNameA(NULL,dir,sizeof dir);
	if (n == 0 || n >= sizeof dir) {
		fail("rigeda cannot find its folder");
		return 1;
	}
	for (c = dir; *c; c++) if (*c == '\\') *c = '/';
	slash = strrchr(dir,'/');
	if (!slash) {
		fail("rigeda cannot find its folder");
		return 1;
	}
	*slash = '\0';

	L = luaL_newstate();
	if (!L) {
		fail("rigeda cannot start Lua (no memory)");
		return 1;
	}
	luaL_openlibs(L);

	/* the modules of this folder only */
	lua_getglobal(L,"package");
	lua_pushfstring(L,"%s/src/?.lua;%s/src/?/init.lua;%s/lua/?.lua;%s/lua/?/init.lua;%s/lua/?/src/?.lua",
		dir,dir,dir,dir,dir);
	lua_setfield(L,-2,"path");
	lua_pushfstring(L,"%s/?.dll;%s/lua/?.dll",dir,dir);
	lua_setfield(L,-2,"cpath");
	lua_pop(L,1);

	/* arg, as lua.exe makes it */
	lua_createtable(L,__argc,1);
	lua_pushfstring(L,"%s/src/main.lua",dir);
	lua_rawseti(L,-2,0);
	for (i = 1; i < __argc; i++) {
		lua_pushstring(L,__argv[i]);
		lua_rawseti(L,-2,i);
	}
	lua_setglobal(L,"arg");
	lua_pushfstring(L,"%s/%s",dir,slash + 1);
	lua_setglobal(L,"RIGEDA_EXE");

	lua_pushcfunction(L,traceback);
	lua_getglobal(L,"arg");
	lua_rawgeti(L,-1,0);
	status = luaL_loadfile(L,lua_tostring(L,-1));
	if (status == LUA_OK) {
		lua_replace(L,-3);		/* the chunk where arg was */
		lua_pop(L,1);
		status = lua_pcall(L,0,0,-2);
	}
	if (status != LUA_OK) {
		fail(lua_tostring(L,-1));
	}
	lua_close(L);
	return status == LUA_OK ? 0 : 1;
}
