#!/bin/bash
# build.sh: makes the macOS package of rigeda: rigeda.app (universal: Apple silicon and Intel), in
# rigeda-<version>-macos.dmg and rigeda-<version>-macos.zip. GitHub Actions runs it (.github/workflows/mac.yml) on a
# macOS runner; it also runs on a Mac with Xcode's command line tools, Homebrew's gnu-sed and cmake. Like
# tools/linux/build.sh, with these folders:
#   RIGEDA_SRC        the folder of the Lua repositories: rigeda and the modules beside it
#   RIGEDA_LUAGNUPLOT luagnuplot's source
#   RIGEDA_OUT        where the app, the dmg and the zip go
#   RIGEDA_CACHE      what is downloaded and built once (Lua, wxWidgets, wxLua ...): the workflow keeps it
# What it builds (the versions are in versions.sh):
#   Lua 5.3 as liblua53.dylib: rigeda and every C module use it
#   wxWidgets (static, Cocoa) and wxLua into wx.so: the GUI needs nothing more than macOS
#   LuaFileSystem, Lanes, LuaSocket, luagnuplot (gnuplot.so, libgnuplot.so)
# The app is signed ad hoc (no Apple Developer ID): macOS asks once before it opens it (Privacy & Security, Open
# Anyway). Simulation uses ngspice from Homebrew (brew install ngspice): the launcher puts Homebrew's folders on the
# PATH.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/versions.sh"
SRC=${RIGEDA_SRC:?RIGEDA_SRC: the folder of the Lua repositories}
GNUPLOTSRC=${RIGEDA_LUAGNUPLOT:?RIGEDA_LUAGNUPLOT: luagnuplot source}
OUT=${RIGEDA_OUT:?RIGEDA_OUT: where the package goes}
CACHE=${RIGEDA_CACHE:-$OUT/cache}
PREFIX=$CACHE/prefix			# what is built: include/, lib/, bin/
JOBS=$(sysctl -n hw.ncpu)
mkdir -p "$CACHE" "$PREFIX/lib" "$PREFIX/include" "$OUT"
log() { echo; echo "=== $*"; }
fetch() {	# url file: downloads once
	[ -f "$CACHE/$2" ] || curl -fsSL -o "$CACHE/$2" "$1"
}
export MACOSX_DEPLOYMENT_TARGET=$MACOS_MIN
ARCHFLAGS=""
for a in $MAC_ARCHS; do ARCHFLAGS="$ARCHFLAGS -arch $a"; done
CC="clang $ARCHFLAGS -mmacosx-version-min=$MACOS_MIN"
CXX="clang++ $ARCHFLAGS -mmacosx-version-min=$MACOS_MIN"

# Lua 5.3 as a shared library (liblua53.dylib, found by @rpath) and lua (to check the package)
if [ ! -f "$PREFIX/include/lua/lua.h" ] || [ ! -x "$PREFIX/bin/lua" ]; then
	log "Lua $LUA_VERSION"
	fetch "https://www.lua.org/ftp/lua-$LUA_VERSION.tar.gz" lua.tar.gz
	rm -rf "$CACHE/lua" && mkdir -p "$CACHE/lua" && tar -xzf "$CACHE/lua.tar.gz" -C "$CACHE/lua" --strip-components=1
	cd "$CACHE/lua/src"
	CORE="lapi.c lcode.c lctype.c ldebug.c ldo.c ldump.c lfunc.c lgc.c llex.c lmem.c lobject.c lopcodes.c lparser.c
		lstate.c lstring.c ltable.c ltm.c lundump.c lvm.c lzio.c lauxlib.c lbaselib.c lbitlib.c lcorolib.c ldblib.c
		liolib.c lmathlib.c loslib.c lstrlib.c ltablib.c lutf8lib.c loadlib.c linit.c"
	$CC -O2 -fPIC -dynamiclib -DLUA_COMPAT_5_2 -DLUA_USE_POSIX -DLUA_USE_DLOPEN $CORE -o "$PREFIX/lib/liblua53.dylib" \
		-install_name @rpath/liblua53.dylib
	mkdir -p "$PREFIX/bin"
	$CC -O2 -DLUA_COMPAT_5_2 -DLUA_USE_POSIX -DLUA_USE_DLOPEN lua.c -o "$PREFIX/bin/lua" -L"$PREFIX/lib" -llua53 \
		-Wl,-rpath,@executable_path/../lib -Wl,-rpath,@executable_path
	mkdir -p "$PREFIX/include/lua"
	cp lua.h luaconf.h lualib.h lauxlib.h lua.hpp "$PREFIX/include/lua/"
fi
LUAINC=$PREFIX/include/lua
LUALIB=$PREFIX/lib/liblua53.dylib

# wxWidgets, static, Cocoa, both architectures, without the parts rigeda does not use
if [ ! -x "$PREFIX/bin/wx-config" ]; then
	log "wxWidgets $WX_VERSION"
	fetch "https://github.com/wxWidgets/wxWidgets/releases/download/v$WX_VERSION/wxWidgets-$WX_VERSION.tar.bz2" wx.tar.bz2
	rm -rf "$CACHE/wx" && mkdir -p "$CACHE/wx" && tar -xjf "$CACHE/wx.tar.bz2" -C "$CACHE/wx" --strip-components=1
	cd "$CACHE/wx"
	./configure --prefix="$PREFIX" --disable-shared --enable-unicode --with-osx_cocoa \
		--enable-universal_binary="$(echo $MAC_ARCHS | tr ' ' ',')" --with-macosx-version-min="$MACOS_MIN" \
		--with-libjpeg=builtin --with-libpng=builtin --with-zlib=sys --with-expat=builtin --with-regex=builtin \
		--without-libtiff --without-liblzma --disable-webview --disable-mediactrl --disable-richtext --without-opengl \
		--disable-sound --disable-xrc > "$CACHE/wx-configure.log" || { tail -40 "$CACHE/wx-configure.log"; exit 1; }
	make -j"$JOBS" > "$CACHE/wx-make.log" 2>&1 || { tail -60 "$CACHE/wx-make.log"; exit 1; }
	make install > /dev/null
	cd "$CACHE" && rm -rf "$CACHE/wx"		# installed in the prefix: the cache keeps only that
fi

# wxLua: the Lua module wx.so, linked to liblua53.dylib
if [ ! -f "$PREFIX/lib/wx.so" ]; then
	log "wxLua ($WXLUA_COMMIT)"
	rm -rf "$CACHE/wxlua"
	git clone -q https://github.com/pkulchenko/wxlua.git "$CACHE/wxlua"
	(cd "$CACHE/wxlua" && git checkout -q "$WXLUA_COMMIT" && echo "wxLua commit $(git rev-parse HEAD)")
	mkdir -p "$CACHE/wxlua/build" && cd "$CACHE/wxlua/build"
	cmake ../wxLua -G "Unix Makefiles" -DCMAKE_BUILD_TYPE=MinSizeRel -DBUILD_SHARED_LIBS=FALSE -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
		-DCMAKE_OSX_ARCHITECTURES="$(echo $MAC_ARCHS | tr ' ' ';')" -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOS_MIN" \
		-DwxWidgets_CONFIG_EXECUTABLE="$PREFIX/bin/wx-config" \
		-DwxWidgets_COMPONENTS="stc;html;aui;adv;core;net;base" -DwxLuaBind_COMPONENTS="stc;html;aui;adv;core;net;base" \
		-DwxLua_LUA_LIBRARY_USE_BUILTIN=FALSE -DwxLua_LUA_INCLUDE_DIR="$LUAINC" -DwxLua_LUA_LIBRARY="$LUALIB" \
		-DwxLua_LUA_LIBRARY_VERSION=5.3 > "$CACHE/wxlua-cmake.log" || { tail -40 "$CACHE/wxlua-cmake.log"; exit 1; }
	(cd modules/luamodule && make -j"$JOBS" > "$CACHE/wxlua-make.log" 2>&1) || { tail -60 "$CACHE/wxlua-make.log"; exit 1; }
	WXMOD=$(find . \( -name 'libwx.so' -o -name 'wx.so' -o -name 'libwx.dylib' -o -name 'wx.dylib' \) -type f | head -1)
	[ -n "$WXMOD" ] || { echo "wxLua made no wx module"; find . -name '*.so' -o -name '*.dylib'; exit 1; }
	cp "$WXMOD" "$PREFIX/lib/wx.so"
	cd "$CACHE" && rm -rf "$CACHE/wxlua"
fi

# A C module from a repository
module() {	# url tag dir
	local url=$1 tag=$2 dir=$3
	rm -rf "$CACHE/$dir"
	git clone -q --depth 1 --branch "$tag" "$url" "$CACHE/$dir"
	cd "$CACHE/$dir"
}
MODFLAGS="-O2 -fPIC -shared -I$LUAINC -L$PREFIX/lib -llua53"

if [ ! -f "$PREFIX/lib/lfs.so" ]; then
	log "LuaFileSystem $LFS_TAG"
	module https://github.com/lunarmodules/luafilesystem.git "$LFS_TAG" lfs
	$CC src/lfs.c -o "$PREFIX/lib/lfs.so" $MODFLAGS
fi

if [ ! -f "$PREFIX/lib/lanes_core.so" ]; then
	log "Lanes $LANES_TAG"
	module https://github.com/LuaLanes/lanes.git "$LANES_TAG" lanes
	$CXX -std=c++20 src/*.cpp -o "$PREFIX/lib/lanes_core.so" $MODFLAGS
	cp src/lanes.lua "$PREFIX/lib/lanes.lua"
fi

if [ ! -f "$PREFIX/lib/socket/core.so" ]; then
	log "LuaSocket $SOCKET_TAG"
	module https://github.com/lunarmodules/luasocket.git "$SOCKET_TAG" luasocket
	cd src
	mkdir -p "$PREFIX/lib/socket" "$PREFIX/lib/mime" "$PREFIX/lib/socketlua/socket"
	$CC luasocket.c timeout.c buffer.c io.c auxiliar.c compat.c options.c inet.c except.c select.c tcp.c udp.c \
		usocket.c -o "$PREFIX/lib/socket/core.so" $MODFLAGS -DLUASOCKET_API='__attribute__((visibility("default")))'
	$CC mime.c compat.c -o "$PREFIX/lib/mime/core.so" $MODFLAGS -DMIME_API='__attribute__((visibility("default")))'
	cp ltn12.lua socket.lua mime.lua "$PREFIX/lib/socketlua/"
	cp headers.lua http.lua url.lua tp.lua ftp.lua smtp.lua "$PREFIX/lib/socketlua/socket/"
fi

# luagnuplot: libgnuplot.so (gnuplot as a library) and gnuplot.so (the Lua module), without readline and gd. Its
# build.sh is made for Linux: it runs with GNU sed and with gcc and g++ that are clang for both architectures, that
# say no to readline (as the Linux package, which has none) and that leave a shared library's undefined symbols to be
# found when it loads, as Linux does. -no_fixup_chains: with chained fixups (the default from macOS 12) dyld binds
# every symbol when the library loads, and the undefined ones (gnuplot's terminals, readline) are never there; with
# the older binding it looks one up only when it is called. Xcode's clang makes errors of what older C allows
# (gcc only warns): gnuplot builds with them as warnings. HAVE_STPCPY: macOS has stpcpy (a macro that mouse.c's own
# stpcpy cannot be declared over). GNUPLOT_RECIPE: a new number rebuilds luagnuplot
GNUPLOT_RECIPE=4
if [ ! -f "$PREFIX/lib/gnuplot.so" ] || [ "$(cat "$PREFIX/lib/gnuplot.recipe" 2>/dev/null)" != "$GNUPLOT_RECIPE" ]; then
	log "luagnuplot"
	TOOLS=$CACHE/tools && rm -rf "$TOOLS" && mkdir -p "$TOOLS"
	for c in gcc:clang g++:clang++; do
		cat > "$TOOLS/${c%%:*}" <<WRAP
#!/bin/bash
extra=()
for a in "\$@"; do
	case "\$a" in
		-lreadline) exit 1 ;;
		-shared) extra=(-Wl,-undefined,dynamic_lookup -Wl,-no_fixup_chains) ;;
	esac
done
exec ${c##*:} $ARCHFLAGS -mmacosx-version-min=$MACOS_MIN -DHAVE_STPCPY -Wno-error=implicit-function-declaration \\
	-Wno-error=implicit-int -Wno-error=int-conversion -Wno-error=incompatible-function-pointer-types \\
	-Wno-error=incompatible-pointer-types "\$@" "\${extra[@]}"
WRAP
		chmod +x "$TOOLS/${c%%:*}"
	done
	GNUSED=$(brew --prefix gnu-sed 2>/dev/null)/libexec/gnubin
	[ -x "$GNUSED/sed" ] || { echo "needs GNU sed: brew install gnu-sed"; exit 1; }
	rm -rf "$CACHE/luagnuplot" && cp -R "$GNUPLOTSRC" "$CACHE/luagnuplot" && rm -rf "$CACHE/luagnuplot/build"
	cd "$CACHE/luagnuplot"
	mkdir -p build/inc && cp "$LUAINC"/*.h build/inc/
	PATH="$TOOLS:$GNUSED:$PATH" bash build.sh > "$CACHE/luagnuplot.log" 2>&1 || { tail -40 "$CACHE/luagnuplot.log"; exit 1; }
	[ -f libgnuplot.so ] || { tail -40 "$CACHE/luagnuplot.log"; exit 1; }
	# its build goes on past a file that does not compile: here that is an error (the file's symbols are missing)
	if grep -q "(error)" "$CACHE/luagnuplot.log"; then
		echo "luagnuplot: files that did not compile:"; grep -A3 "(error)" "$CACHE/luagnuplot.log"; exit 1
	fi
	cp libgnuplot.so "$PREFIX/lib/libgnuplot.so"
	install_name_tool -id @rpath/libgnuplot.so "$PREFIX/lib/libgnuplot.so"
	$CC -shared -fPIC -O2 -o "$PREFIX/lib/gnuplot.so" src/lua_gnuplot.c -I"$LUAINC" \
		-Isrc -Ibuild/gnuplot-source/src "$PREFIX/lib/libgnuplot.so" -L"$PREFIX/lib" -llua53 -lm -Wl,-no_fixup_chains
	echo "libgnuplot.so leaves $(nm -u "$PREFIX/lib/libgnuplot.so" | wc -l | tr -d ' ') symbols to be found when they are called"
	echo "$GNUPLOT_RECIPE" > "$PREFIX/lib/gnuplot.recipe"
fi

# The app: rigeda.app/Contents/MacOS/rigeda (tools/rigeda.c) runs the package in Contents/Resources
VERSION=$(sed -n 's/^_VERSION = "\([0-9.]*\)".*/\1/p' "$SRC/rigeda/src/rigeda.lua")
log "the app: rigeda $VERSION"
WORK=$OUT/work
rm -rf "$WORK" && mkdir -p "$WORK"
APPB=$WORK/rigeda.app
APP=$APPB/Contents/Resources
mkdir -p "$APPB/Contents/MacOS" "$APP/lua"
R=$SRC/rigeda
$CC -O2 -I"$LUAINC" "$R/tools/rigeda.c" -o "$APPB/Contents/MacOS/rigeda" -L"$PREFIX/lib" -llua53 \
	-Wl,-rpath,@executable_path/../Resources
cp "$PREFIX/lib/liblua53.dylib" "$PREFIX/lib/wx.so" "$PREFIX/lib/lfs.so" "$PREFIX/lib/lanes_core.so" \
	"$PREFIX/lib/gnuplot.so" "$PREFIX/lib/libgnuplot.so" "$APP/"
mkdir -p "$APP/socket" "$APP/mime"
cp "$PREFIX/lib/socket/core.so" "$APP/socket/" && cp "$PREFIX/lib/mime/core.so" "$APP/mime/"
cp "$PREFIX/lib/lanes.lua" "$APP/lua/" && cp -R "$PREFIX/lib/socketlua/." "$APP/lua/"
# every module finds liblua53.dylib (and libgnuplot.so) in the package's folder
for f in wx.so lfs.so lanes_core.so gnuplot.so libgnuplot.so; do
	install_name_tool -add_rpath @loader_path "$APP/$f" 2>/dev/null || true
done
for f in socket/core.so mime/core.so; do install_name_tool -add_rpath @loader_path/.. "$APP/$f" 2>/dev/null || true; done
# wxLua links liblua53 by the path it was built with: by @rpath in the app
for f in "$APP"/*.so "$APP"/socket/core.so "$APP"/mime/core.so; do
	for dep in $(otool -L "$f" | awk 'NR>1{print $1}' | grep "liblua53\|libgnuplot" | grep -v "^@rpath" || true); do
		install_name_tool -change "$dep" "@rpath/$(basename "$dep")" "$f"
	done
done
# the module repositories: their src as lua/<repository>/src
for r in lua-gl LuaTerminal logging tableUtils subModSearcher bit dkjson; do
	mkdir -p "$APP/lua/$r" && cp -R "$SRC/$r/src" "$APP/lua/$r/src"
	find "$APP/lua/$r" -name '*.orig' -delete
done
# as on Linux: require("submodsearcher") needs this name (an APFS volume may tell names by their case)
mv "$APP/lua/subModSearcher/src/subModSearcher.lua" "$APP/lua/subModSearcher/src/submodsearcher.lua.tmp"
mv "$APP/lua/subModSearcher/src/submodsearcher.lua.tmp" "$APP/lua/subModSearcher/src/submodsearcher.lua"
mv "$APP/lua/subModSearcher" "$APP/lua/submodsearcher.tmp" && mv "$APP/lua/submodsearcher.tmp" "$APP/lua/submodsearcher"
# rigeda's files
for f in src plugins libs userconfig.lua LICENSE README.md; do cp -R "$R/$f" "$APP/"; done
# switchcap, the repository beside rigeda, as switchcap/ (its plugin finds src at ../../src)
for f in src rigeda/plugin rigeda/library rigeda/README.md LICENSE README.md; do
	mkdir -p "$(dirname "$APP/switchcap/$f")" && cp -R "$SRC/switchcap/$f" "$APP/switchcap/$f"
done
# config.lua: the shipped one, with switchcap (ngspice: the system's, on the PATH)
"$PREFIX/bin/lua" "$R/tools/shipconfig.lua" "$R/config.lua" "$APP/config.lua"
mkdir -p "$APP/doc" && cp -R "$R/doc/tutorials" "$APP/doc/"
sed -e 's/liblua53\.so/liblua53.dylib/' \
	-e 's/^It uses the system.s GTK 3 and C libraries\..*/It uses only macOS. Simulation uses ngspice from Homebrew (brew install ngspice)./' \
	-e '/^manager, such as: sudo apt install ngspice)\./d' "$R/tools/linux/THIRD-PARTY.txt" > "$APP/THIRD-PARTY.txt"

# The icon: rigeda.icns from the application icon
ICONSET=$WORK/rigeda.iconset && mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
	sips -z $s $s "$R/src/rigeda/images/appicon256.png" --out "$ICONSET/icon_${s}x${s}.png" > /dev/null
	d=$((s * 2))
	sips -z $d $d "$R/src/rigeda/images/appicon256.png" --out "$ICONSET/icon_${s}x${s}@2x.png" > /dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/rigeda.icns" && rm -rf "$ICONSET"
cat > "$APPB/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key><string>rigeda</string>
	<key>CFBundleDisplayName</key><string>rigeda</string>
	<key>CFBundleIdentifier</key><string>org.rigeda.rigeda</string>
	<key>CFBundleExecutable</key><string>rigeda</string>
	<key>CFBundleIconFile</key><string>rigeda</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>$VERSION</string>
	<key>CFBundleVersion</key><string>$VERSION</string>
	<key>LSMinimumSystemVersion</key><string>$MACOS_MIN</string>
	<key>NSHighResolutionCapable</key><true/>
	<key>NSPrincipalClass</key><string>NSApplication</string>
	<key>NSHumanReadableCopyright</key><string>rigeda, MIT license</string>
</dict>
</plist>
PLIST

# Check: every program and module is for both architectures, and every module rigeda needs loads from the package
log "check"
MACHO=$(find "$APPB" -type f \( -name '*.so' -o -name '*.dylib' -o -path '*/MacOS/*' \))
for f in $MACHO; do
	archs=$(lipo -archs "$f")
	for a in $MAC_ARCHS; do
		case " $archs " in *" $a "*) ;; *) echo "$f is not for $a ($archs)"; exit 1 ;; esac
	done
done
echo "every program and module is for: $MAC_ARCHS"
# Signed ad hoc, every library and program (Apple silicon runs nothing unsigned, and changing the paths above undid
# the linker's signature); the app is signed when it is complete
for f in $MACHO; do codesign --force --sign - --timestamp=none "$f"; done
cp "$PREFIX/bin/lua" "$APP/lua-check"
install_name_tool -add_rpath @executable_path "$APP/lua-check" 2>/dev/null || true
codesign --force --sign - --timestamp=none "$APP/lua-check"
cat > "$WORK/check.lua" <<CHECK
package.path = "$APP/src/?.lua;$APP/src/?/init.lua;$APP/lua/?.lua;$APP/lua/?/init.lua;$APP/lua/?/src/?.lua"
	.. ";$APP/switchcap/src/?.lua"
local APP = "$APP"
package.cpath = "$APP/?.so;$APP/lua/?.so"
local bad = {}
for _,m in ipairs{"submodsearcher","lfs","lanes","gnuplot","socket","mime","dkjson","LuaTerminal","logging",
		"logging.file","tableUtils","bit","rigeda","switchcap"} do
	local ok,err = pcall(require,m)
	if not ok then bad[#bad + 1] = m..": "..tostring(err) end
end
-- wx: here it only has to load its library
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
for a in $MAC_ARCHS; do
	if arch -"$a" /usr/bin/true 2>/dev/null; then
		arch -"$a" "$APP/lua-check" "$WORK/check.lua"
		echo "every module loads from the package ($a)"
	else
		echo "($a: this Mac cannot run it, not checked)"
	fi
done
rm "$APP/lua-check" "$WORK/check.lua"
echo "needs from the system:"
for f in $MACHO; do otool -L "$f" | awk 'NR>1{print $1}'; done | grep -v "^@" | sort -u | tr '\n' ' '
echo

# The app signed ad hoc
log "signing (ad hoc)"
codesign --force --sign - --timestamp=none "$APPB"
codesign --verify --deep --strict --verbose=1 "$APPB"

# The dmg (the app and a link to Applications) and the zip
log "dmg and zip"
DMG=$OUT/rigeda-$VERSION-macos.dmg ZIP=$OUT/rigeda-$VERSION-macos.zip
rm -f "$DMG" "$ZIP"
STAGE=$WORK/dmg && mkdir -p "$STAGE" && cp -R "$APPB" "$STAGE/" && ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "rigeda $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" > /dev/null
(cd "$WORK" && ditto -c -k --keepParent rigeda.app "$ZIP")
rm -rf "$OUT/rigeda.app" && mv "$APPB" "$OUT/rigeda.app" && rm -rf "$WORK"
ls -la "$DMG" "$ZIP"
