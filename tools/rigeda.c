/* rigeda.exe (Windows) and rigeda (Linux, macOS): the installed rigeda's program. It runs src/main.lua of its own folder
   with the Lua of that folder (lua53.dll, liblua53.so) and the modules of that folder, and nothing else:
   package.path is <folder>/src, then <folder>/lua (the module repositories keep their layout there,
   lua/<name>/src/<name>.lua, as beside rigeda); package.cpath is <folder> (the C modules: wx, lfs, socket/core ...).
   It sets arg as lua would (arg[0] is src/main.lua, then the command line) and the global RIGEDA_EXE (this
   program's path). An error that ends rigeda shows in a message box on Windows (the program has no console) and
   on stderr on Linux and macOS.
   On macOS it is rigeda.app/Contents/MacOS/rigeda and its folder is rigeda.app/Contents/Resources (where the
   package is). An app started from the Finder has only the system's folders on its PATH: Homebrew's
   (/opt/homebrew/bin, /usr/local/bin) come first, so the ngspice installed with brew is found.
   Built by tools/windows/package.lua (MinGW, 32 bit, like the Lua it loads), tools/linux/build.sh and
   tools/mac/build.sh. */
#ifdef _WIN32
#include <windows.h>
#else
#include <unistd.h>
#include <stdio.h>
#endif
#ifdef __APPLE__
#include <mach-o/dyld.h>
#include <limits.h>
#endif
#include <stdlib.h>
#include <string.h>
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"

#ifdef _WIN32
#define DLL "dll"
#define PATHMAX (4 * MAX_PATH)
#else
#define DLL "so"
#define PATHMAX 4096
#endif

static void fail(const char *msg)
{
	if (!msg) msg = "rigeda stopped with an error";
#ifdef _WIN32
	MessageBoxA(NULL,msg,"rigeda",MB_OK | MB_ICONERROR);
#else
	fprintf(stderr,"rigeda: %s\n",msg);
#endif
}

/* The message handler: the error with the traceback */
static int traceback(lua_State *L)
{
	const char *msg = lua_tostring(L,1);
	luaL_traceback(L,L,msg ? msg : "(error without a message)",1);
	return 1;
}

/* This program's path, with /, in buf: its length, or 0 */
static size_t programPath(char *buf,size_t size)
{
	char *c;
#ifdef _WIN32
	DWORD n = GetModuleFileNameA(NULL,buf,(DWORD)size);
	if (n == 0 || n >= size) return 0;
#elif defined(__APPLE__)
	char raw[PATHMAX];
	uint32_t rawSize = sizeof raw;
	size_t n;
	if (_NSGetExecutablePath(raw,&rawSize) != 0 || size < PATH_MAX || !realpath(raw,buf)) return 0;
	n = strlen(buf);
#else
	ssize_t n = readlink("/proc/self/exe",buf,size - 1);
	if (n <= 0) return 0;
	buf[n] = '\0';
#endif
	for (c = buf; *c; c++) if (*c == '\\') *c = '/';
	return (size_t)n;
}

static int runIn(const char *dir,const char *name,int argc,char **argv);

static int run(int argc,char **argv)
{
	char dir[PATHMAX];
	char *slash;

	if (!programPath(dir,sizeof dir) || !(slash = strrchr(dir,'/'))) {
		fail("rigeda cannot find its folder");
		return 1;
	}
	*slash = '\0';		/* dir is the folder; slash + 1 the program's name */
#ifdef __APPLE__
	{
		/* in an app: the package is in Contents/Resources */
		char name[PATHMAX];
		size_t len = strlen(dir);
		const char *macos = "/Contents/MacOS";
		size_t ml = strlen(macos);
		const char *path = getenv("PATH");
		char newPath[3 * PATHMAX];
		snprintf(name,sizeof name,"%s",slash + 1);
		if (len >= ml && strcmp(dir + len - ml,macos) == 0 && len - ml + strlen("/Contents/Resources") < sizeof dir) {
			strcpy(dir + len - ml,"/Contents/Resources");
		}
		snprintf(newPath,sizeof newPath,"/opt/homebrew/bin:/usr/local/bin%s%s",path && *path ? ":" : "",
			path ? path : "");
		setenv("PATH",newPath,1);
		return runIn(dir,name,argc,argv);
	}
#else
	return runIn(dir,slash + 1,argc,argv);
#endif
}

/* Run src/main.lua of the folder dir; name is the program's name (RIGEDA_EXE is <the program's folder>/name) */
static int runIn(const char *dir,const char *name,int argc,char **argv)
{
	lua_State *L;
	int i,status;
	char exe[PATHMAX];
	if (!programPath(exe,sizeof exe)) {
		snprintf(exe,sizeof exe,"%s/%s",dir,name);
	}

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
	lua_pushfstring(L,"%s/?." DLL ";%s/lua/?." DLL,dir,dir);
	lua_setfield(L,-2,"cpath");
	lua_pop(L,1);

	/* arg, as lua makes it */
	lua_createtable(L,argc,1);
	lua_pushfstring(L,"%s/src/main.lua",dir);
	lua_rawseti(L,-2,0);
	for (i = 1; i < argc; i++) {
		lua_pushstring(L,argv[i]);
		lua_rawseti(L,-2,i);
	}
	lua_setglobal(L,"arg");
	lua_pushstring(L,exe);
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

#ifdef _WIN32
int WINAPI WinMain(HINSTANCE instance,HINSTANCE previous,LPSTR cmdLine,int show)
{
	(void)instance; (void)previous; (void)cmdLine; (void)show;
	return run(__argc,__argv);
}
#else
int main(int argc,char **argv)
{
	return run(argc,argv);
}
#endif
