-- luacheck configuration (B:\Tools\luacheck.exe, run in this folder: luacheck src plugins tools test)
-- The core modules set _ENV = M: their top level names are the module's fields, which luacheck sees as globals.
-- allow_defined_top lets a file define them; module limits them to that file. A std global used after _ENV = M
-- without a local copy is nil at run time: luacheck cannot see that, test/checkglobals.lua does.
std = "lua53"
unused_args = false			-- callbacks and methods keep their full argument lists
max_line_length = 140
-- *.data.lua: table files (a library's library.data.lua), a table and no statement: not Lua chunks
exclude_files = {"test/out/**", "test/libs/**", "libs/**", "**/*.data.lua"}

files["src/rigeda.lua"] = {allow_defined_top = true, module = true, globals = {"_ENV", "_VERSION"}}
files["src/rigeda/"] = {allow_defined_top = true, module = true, globals = {"_ENV"}, read_globals = {"wx"}}
-- The application: rigeda and logger are globals on purpose (the Lua terminal uses them); RIGEDA_EXE is set by
-- rigeda.exe (the installed rigeda, tools/windows/rigeda.c)
files["src/main.lua"] = {globals = {"rigeda", "logger"}, read_globals = {"wx", "RIGEDA_EXE"}}
-- Plugins run in an environment of their own that reads the globals
files["plugins/"] = {read_globals = {"wx"}}
files["tools/"] = {read_globals = {"wx"}}
files["test/"] = {read_globals = {"wx"}}
-- The startup file runs with DIR, its folder (rigeda.settings.load)
files["userconfig.lua"] = {read_globals = {"DIR"}}
