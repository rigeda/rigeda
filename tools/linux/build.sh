#!/bin/bash
# build.sh: makes the Linux package of rigeda, in the Docker image of tools/linux/Dockerfile (AlmaLinux 8): run by
# tools/linux/package.sh, with the folders below mounted. It also runs on a Linux with what the Dockerfile installs
# (the package then needs that system's glibc or newer): set the folders with these variables.
#   RIGEDA_SRC        /src/Lua: the folder of the Lua repositories: rigeda and the modules beside it (read only)
#   RIGEDA_LUAGNUPLOT /src/luagnuplot: luagnuplot's source (read only)
#   RIGEDA_OUT        /out: build/linux of rigeda: the package folder, the AppImage and the tar.gz go there
#   RIGEDA_CACHE      $RIGEDA_OUT/cache: what is downloaded and built once (Lua, wxWidgets, wxLua ...); in Docker the
#                     volume
#                    rigeda-linux-cache
# What it builds (the versions are those of the Windows package):
#   Lua 5.3.6 as liblua53.so: rigeda and every C module use it (like lua53.dll)
#   wxWidgets 3.2.2.1 (static, GTK 3) and wxLua into wx.so: the GUI needs only GTK 3 from the system
#   LuaFileSystem 1.8.0, Lanes, LuaSocket, luagnuplot (gnuplot.so, libgnuplot.so)
set -euo pipefail
SRC=${RIGEDA_SRC:-/src/Lua}
GNUPLOTSRC=${RIGEDA_LUAGNUPLOT:-/src/luagnuplot}
OUT=${RIGEDA_OUT:-/out}
# RIGEDA_CXX20: the C++20 compiler for Lanes (default g++-13, else gcc-toolset-13's g++, else g++)
CXX20=${RIGEDA_CXX20:-$(command -v g++-13 || { [ -x /opt/rh/gcc-toolset-13/root/usr/bin/g++ ] \
	&& echo /opt/rh/gcc-toolset-13/root/usr/bin/g++; } || echo g++)}
# RIGEDA_GLIBC_MAX: the newest glibc the package may need (default 2.28, Red Hat 8; none: no check)
GLIBC_MAX=${RIGEDA_GLIBC_MAX:-2.28}

LUA_VERSION=5.3.6
WX_VERSION=3.2.2.1
WXLUA_COMMIT=master			# pkulchenko/wxlua (the build log has the commit)
LFS_TAG=v1_8_0
LANES_TAG=v4.0.0
SOCKET_TAG=v3.1.0

ARCH=$(uname -m)				# x86_64 or aarch64: the platform Docker runs
CACHE=${RIGEDA_CACHE:-$OUT/cache}
PREFIX=$CACHE/prefix			# what is built: include/, lib/, bin/
JOBS=$(nproc)
mkdir -p "$CACHE" "$PREFIX/lib" "$PREFIX/include"
log() { echo; echo "=== $*"; }

fetch() {	# url file: downloads once
	[ -f "$CACHE/$2" ] || curl -fsSL -o "$CACHE/$2" "$1"
}

# Lua 5.3.6 as a shared library (liblua53.so) and lua (to check the package)
if [ ! -f "$PREFIX/include/lua/lua.h" ] || [ ! -x "$PREFIX/bin/lua" ]; then
	log "Lua $LUA_VERSION"
	fetch "https://www.lua.org/ftp/lua-$LUA_VERSION.tar.gz" lua.tar.gz
	rm -rf "$CACHE/lua" && mkdir -p "$CACHE/lua" && tar -xzf "$CACHE/lua.tar.gz" -C "$CACHE/lua" --strip-components=1
	cd "$CACHE/lua/src"
	CORE="lapi.c lcode.c lctype.c ldebug.c ldo.c ldump.c lfunc.c lgc.c llex.c lmem.c lobject.c lopcodes.c lparser.c
		lstate.c lstring.c ltable.c ltm.c lundump.c lvm.c lzio.c lauxlib.c lbaselib.c lbitlib.c lcorolib.c ldblib.c
		liolib.c lmathlib.c loslib.c lstrlib.c ltablib.c lutf8lib.c loadlib.c linit.c"
	gcc -O2 -fPIC -shared -DLUA_COMPAT_5_2 -DLUA_USE_POSIX -DLUA_USE_DLOPEN $CORE -o "$PREFIX/lib/liblua53.so" -Wl,-soname,liblua53.so -lm -ldl
	gcc -O2 -DLUA_COMPAT_5_2 -DLUA_USE_POSIX -DLUA_USE_DLOPEN lua.c -o "$PREFIX/bin-lua" -L"$PREFIX/lib" -llua53 -Wl,-rpath,'$ORIGIN/lib' -lm -ldl
	mkdir -p "$PREFIX/bin" && mv "$PREFIX/bin-lua" "$PREFIX/bin/lua"
	mkdir -p "$PREFIX/include/lua"
	cp lua.h luaconf.h lualib.h lauxlib.h lua.hpp "$PREFIX/include/lua/"
fi
LUAINC=$PREFIX/include/lua
LUALIB=$PREFIX/lib/liblua53.so

# wxWidgets 3.2.2.1, static, GTK 3, without the parts that would need more of the system
if [ ! -x "$PREFIX/bin/wx-config" ]; then
	log "wxWidgets $WX_VERSION"
	fetch "https://github.com/wxWidgets/wxWidgets/releases/download/v$WX_VERSION/wxWidgets-$WX_VERSION.tar.bz2" wx.tar.bz2
	rm -rf "$CACHE/wx" && mkdir -p "$CACHE/wx" && tar -xjf "$CACHE/wx.tar.bz2" -C "$CACHE/wx" --strip-components=1
	cd "$CACHE/wx"
	./configure --prefix="$PREFIX" --disable-shared --enable-unicode --with-gtk=3 \
		--with-libjpeg=builtin --with-libpng=builtin --with-zlib=builtin --with-expat=builtin --without-libtiff \
		--disable-webview --disable-mediactrl --disable-secretstore --disable-richtext --without-opengl \
		--without-libnotify --without-gtkprint --without-sdl --disable-sound --disable-xrc \
		CFLAGS="-O2 -fPIC" CXXFLAGS="-O2 -fPIC" > "$CACHE/wx-configure.log"
	make -j"$JOBS" > "$CACHE/wx-make.log"
	make install > /dev/null
fi

# wxLua: the Lua module wx.so, linked to liblua53.so
if [ ! -f "$PREFIX/lib/wx.so" ]; then
	log "wxLua ($WXLUA_COMMIT)"
	rm -rf "$CACHE/wxlua"
	git clone -q https://github.com/pkulchenko/wxlua.git "$CACHE/wxlua"
	(cd "$CACHE/wxlua" && git checkout -q "$WXLUA_COMMIT" && echo "wxLua commit $(git rev-parse HEAD)")
	mkdir -p "$CACHE/wxlua/build" && cd "$CACHE/wxlua/build"
	cmake ../wxLua -G "Unix Makefiles" -DCMAKE_BUILD_TYPE=MinSizeRel -DBUILD_SHARED_LIBS=FALSE \
		-DwxWidgets_CONFIG_EXECUTABLE="$PREFIX/bin/wx-config" \
		-DwxWidgets_COMPONENTS="stc;html;aui;adv;core;net;base" -DwxLuaBind_COMPONENTS="stc;html;aui;adv;core;net;base" \
		-DwxLua_LUA_LIBRARY_USE_BUILTIN=FALSE -DwxLua_LUA_INCLUDE_DIR="$LUAINC" -DwxLua_LUA_LIBRARY="$LUALIB" \
		-DwxLua_LUA_LIBRARY_VERSION=5.3 > "$CACHE/wxlua-cmake.log"
	(cd modules/luamodule && make -j"$JOBS" > "$CACHE/wxlua-make.log")
	cp "$(find . -name 'libwx.so' -o -name 'wx.so' | head -1)" "$PREFIX/lib/wx.so"
fi

# A C module from a repository: name tag files... (built against liblua53.so)
module() {	# url tag dir build-command
	local url=$1 tag=$2 dir=$3
	rm -rf "$CACHE/$dir"
	git clone -q --depth 1 --branch "$tag" "$url" "$CACHE/$dir"
	cd "$CACHE/$dir"
}
MODFLAGS="-O2 -fPIC -shared -I$LUAINC -L$PREFIX/lib -llua53"

if [ ! -f "$PREFIX/lib/lfs.so" ]; then
	log "LuaFileSystem $LFS_TAG"
	module https://github.com/lunarmodules/luafilesystem.git "$LFS_TAG" lfs
	gcc src/lfs.c -o "$PREFIX/lib/lfs.so" $MODFLAGS
fi

if [ ! -f "$PREFIX/lib/lanes_core.so" ]; then
	log "Lanes $LANES_TAG"
	module https://github.com/LuaLanes/lanes.git "$LANES_TAG" lanes
	"$CXX20" -std=c++20 src/*.cpp -o "$PREFIX/lib/lanes_core.so" $MODFLAGS -lpthread -static-libstdc++ -static-libgcc
	cp src/lanes.lua "$PREFIX/lib/lanes.lua"
fi

if [ ! -f "$PREFIX/lib/socket/core.so" ]; then
	log "LuaSocket $SOCKET_TAG"
	module https://github.com/lunarmodules/luasocket.git "$SOCKET_TAG" luasocket
	cd src
	mkdir -p "$PREFIX/lib/socket" "$PREFIX/lib/mime" "$PREFIX/lib/socketlua/socket"
	gcc luasocket.c timeout.c buffer.c io.c auxiliar.c compat.c options.c inet.c except.c select.c tcp.c udp.c \
		usocket.c -o "$PREFIX/lib/socket/core.so" $MODFLAGS -DLUASOCKET_API='__attribute__((visibility("default")))'
	gcc mime.c compat.c -o "$PREFIX/lib/mime/core.so" $MODFLAGS -DMIME_API='__attribute__((visibility("default")))'
	cp ltn12.lua socket.lua mime.lua "$PREFIX/lib/socketlua/"
	cp headers.lua http.lua url.lua tp.lua ftp.lua smtp.lua "$PREFIX/lib/socketlua/socket/"
fi

# luagnuplot: libgnuplot.so (gnuplot as a library) and gnuplot.so (the Lua module), without readline, zlib and gd
if [ ! -f "$PREFIX/lib/gnuplot.so" ]; then
	log "luagnuplot"
	rm -rf "$CACHE/luagnuplot" && cp -r "$GNUPLOTSRC" "$CACHE/luagnuplot" && rm -rf "$CACHE/luagnuplot/build"
	cd "$CACHE/luagnuplot"
	mkdir -p build/inc && cp "$LUAINC"/*.h build/inc/
	bash build.sh > "$CACHE/luagnuplot.log" 2>&1 || { tail -30 "$CACHE/luagnuplot.log"; exit 1; }
	cp libgnuplot.so "$PREFIX/lib/libgnuplot.so"
	gcc -shared -fPIC -O2 -o "$PREFIX/lib/gnuplot.so" src/lua_gnuplot.c -I"$LUAINC" \
		-Isrc -Ibuild/gnuplot-source/src \
		-L"$PREFIX/lib" -lgnuplot -llua53 -lm
fi

# The package folder (as the tar.gz unpacks and as the AppImage's AppDir), made in the container (a Windows /out
# would not keep the exact names, the permissions and the links), then copied to $OUT/rigeda
VERSION=$(sed -n 's/^_VERSION = "\([0-9.]*\)".*/\1/p' "$SRC/rigeda/src/rigeda.lua")
WORK=${TMPDIR:-/tmp}/rigeda-pkg
APP=$WORK/rigeda
rm -rf "$WORK"
log "the package: rigeda $VERSION"
rm -rf "$APP" && mkdir -p "$APP/lua"
R=$SRC/rigeda
gcc -O2 -I"$LUAINC" "$R/tools/rigeda.c" -o "$APP/rigeda" -L"$PREFIX/lib" -llua53 -Wl,-rpath,'$ORIGIN' -lm -ldl
cp "$PREFIX/lib/liblua53.so" "$PREFIX/lib/wx.so" "$PREFIX/lib/lfs.so" "$PREFIX/lib/lanes_core.so" \
	"$PREFIX/lib/gnuplot.so" "$PREFIX/lib/libgnuplot.so" "$APP/"
mkdir -p "$APP/socket" "$APP/mime"
cp "$PREFIX/lib/socket/core.so" "$APP/socket/" && cp "$PREFIX/lib/mime/core.so" "$APP/mime/"
cp "$PREFIX/lib/lanes.lua" "$APP/lua/" && cp -r "$PREFIX/lib/socketlua/." "$APP/lua/"
# every module finds liblua53.so (and libgnuplot.so) in the package's folder
for f in wx.so lfs.so lanes_core.so gnuplot.so libgnuplot.so; do patchelf --set-rpath '$ORIGIN' "$APP/$f"; done
for f in socket/core.so mime/core.so; do patchelf --set-rpath '$ORIGIN/..' "$APP/$f"; done
# the module repositories: their src as lua/<repository>/src
for r in lua-gl LuaTerminal logging tableUtils subModSearcher bit dkjson; do
	mkdir -p "$APP/lua/$r" && cp -r "$SRC/$r/src" "$APP/lua/$r/src"
	find "$APP/lua/$r" -name '*.orig' -delete
done
# Linux finds files by their exact name: require("submodsearcher") needs this name
mv "$APP/lua/subModSearcher/src/subModSearcher.lua" "$APP/lua/subModSearcher/src/submodsearcher.lua"
mv "$APP/lua/subModSearcher" "$APP/lua/submodsearcher"
# rigeda's files
for f in src plugins libs userconfig.lua LICENSE README.md; do cp -r "$R/$f" "$APP/"; done
# switchcap, the repository beside rigeda, as switchcap/ (its plugin finds src at ../../src)
for f in src rigeda/plugin rigeda/library rigeda/README.md LICENSE README.md; do
	mkdir -p "$(dirname "$APP/switchcap/$f")" && cp -r "$SRC/switchcap/$f" "$APP/switchcap/$f"
done
# config.lua: the shipped one, with switchcap (ngspice: the system's, on the PATH)
LD_LIBRARY_PATH="$PREFIX/lib" "$PREFIX/bin/lua" "$R/tools/shipconfig.lua" "$R/config.lua" "$APP/config.lua"
mkdir -p "$APP/doc" && cp -r "$R/doc/tutorials" "$APP/doc/"
cp "$R/tools/linux/THIRD-PARTY.txt" "$APP/"

# Check: every module rigeda needs loads from the package alone
log "check"
cp "$PREFIX/bin/lua" "$APP/lua-check" && patchelf --set-rpath '$ORIGIN' "$APP/lua-check"
cat > "$WORK/check.lua" <<CHECK
package.path = "$APP/src/?.lua;$APP/src/?/init.lua;$APP/lua/?.lua;$APP/lua/?/init.lua;$APP/lua/?/src/?.lua"
	.. ";$APP/switchcap/src/?.lua"
local APP = "$APP"
package.cpath = "$APP/?.so;$APP/lua/?.so"
local bad = {}
for _,m in ipairs{"submodsearcher","lfs","lanes","gnuplot","socket","mime","dkjson","LuaTerminal","logging",
		"logging.file","tableUtils","bit","rigeda","switchcap"} do
	local ok,err = pcall(require,m)
	if not ok then bad[#bad + 1] = m..": "..tostring(err):match("[^\n]*") end
end
-- wx needs a display: here it only has to load its library
local f,err = package.loadlib("$APP/wx.so","luaopen_wx")
if not f then bad[#bad + 1] = "wx: "..tostring(err) end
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
CHECK
LD_LIBRARY_PATH= "$APP/lua-check" "$WORK/check.lua"
rm "$APP/lua-check"
echo "every module loads from the package"
echo "needs from the system:"
for f in "$APP"/rigeda "$APP"/*.so "$APP"/socket/core.so "$APP"/mime/core.so; do ldd "$f"; done \
	| awk '{print $1}' | grep -v "^/" | grep -v "liblua53\|libgnuplot\|linux-vdso" | sort -u | tr '\n' ' '
echo
# The newest glibc and C++ library the package needs: with the default RIGEDA_GLIBC_MAX, Red Hat 8's glibc (2.28) and
# C++ library (GLIBCXX 3.4.25) at most
newest() { for f in "$APP"/rigeda "$APP"/*.so "$APP"/socket/core.so "$APP"/mime/core.so; do objdump -T "$f"; done \
	| grep -o "$1[0-9.]*" | sort -V -u | tail -1 || true; }
GLIBC=$(newest 'GLIBC_2\.') GLIBCXX=$(newest 'GLIBCXX_3\.')
echo "needs $GLIBC ${GLIBCXX:-(no libstdc++)}"
if [ "$GLIBC_MAX" != none ]; then
	[ "$(printf '%s\n' "$GLIBC" "GLIBC_$GLIBC_MAX" | sort -V | tail -1)" = "GLIBC_$GLIBC_MAX" ] \
		|| { echo "needs a glibc newer than $GLIBC_MAX (RIGEDA_GLIBC_MAX=none: no check)"; exit 1; }
	[ "$GLIBC_MAX" != 2.28 ] || [ -z "$GLIBCXX" ] \
		|| [ "$(printf '%s\n' "$GLIBCXX" GLIBCXX_3.4.25 | sort -V | tail -1)" = GLIBCXX_3.4.25 ] \
		|| { echo "needs a libstdc++ newer than GLIBCXX_3.4.25, Red Hat 8's"; exit 1; }
fi

# The tar.gz (a folder rigeda-<version>) and the AppImage
log "tar.gz"
cd "$WORK" && cp -a rigeda "rigeda-$VERSION"
tar -czf "$OUT/rigeda-$VERSION-linux-$ARCH.tar.gz" "rigeda-$VERSION" && rm -rf "rigeda-$VERSION"

log "AppImage"
fetch "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-$ARCH.AppImage" appimagetool
chmod +x "$CACHE/appimagetool"
# An AppImage marks itself with "AI" 2 in the ELF header's padding (bytes 8 to 10), which stops binfmt_misc (QEMU,
# when Docker emulates the architecture) from recognizing the tool: blank them in the tool's copy
printf '\0\0\0' | dd of="$CACHE/appimagetool" bs=1 seek=8 count=3 conv=notrunc 2>/dev/null
DIR=$WORK/AppDir && cp -a "$APP" "$DIR"
ln -s rigeda "$DIR/AppRun"
cp "$R/src/rigeda/images/appicon256.png" "$DIR/rigeda.png" && ln -s rigeda.png "$DIR/.DirIcon"
cat > "$DIR/rigeda.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=rigeda
Comment=Schematic editor you can make your own
Exec=rigeda
Icon=rigeda
Categories=Development;Electronics;
Terminal=false
DESKTOP
ARCH=$ARCH "$CACHE/appimagetool" --appimage-extract-and-run "$DIR" "$OUT/rigeda-$VERSION-$ARCH.AppImage" > "$OUT/appimagetool.log" 2>&1 \
	|| { tail -20 "$OUT/appimagetool.log"; exit 1; }
rm -rf "$OUT/rigeda" && cp -r "$APP" "$OUT/rigeda" && rm -rf "$WORK"
ls -la "$OUT"/*.AppImage "$OUT"/*.tar.gz
