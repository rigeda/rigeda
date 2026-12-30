#!/bin/bash
# package.sh [x86_64|aarch64]: makes the Linux package (build/linux/<arch>: the folder rigeda/,
# rigeda-<version>-<arch>.AppImage and rigeda-<version>-linux-<arch>.tar.gz) with Docker: builds the image of
# tools/linux/Dockerfile (AlmaLinux 8) and runs tools/linux/build.sh in it. Run it from rigeda's folder (Linux, or
# Git Bash on Windows with Docker Desktop). The architecture (default x86_64) is Docker's platform: on another
# machine Docker emulates it (slower).
#   RIGEDA_REPOS       the folder of the Lua repositories beside rigeda (default: ..)
#   RIGEDA_LUAGNUPLOT  luagnuplot's source (default: ../../C_C++/luagnuplot)
# The Docker volume rigeda-linux-cache-alma8-<arch> keeps what is downloaded and built once (wxWidgets takes the longest):
# docker volume rm rigeda-linux-cache-alma8-<arch> builds it all again.
set -euo pipefail
export MSYS_NO_PATHCONV=1
abs() { (cd "$1" && pwd -W 2>/dev/null || pwd); }
REPOS=$(abs "${RIGEDA_REPOS:-..}")
GNUPLOT=$(abs "${RIGEDA_LUAGNUPLOT:-../../C_C++/luagnuplot}")
ARCH=${1:-x86_64}
case "$ARCH" in
	x86_64) PLATFORM=linux/amd64 ;;
	aarch64) PLATFORM=linux/arm64 ;;
	*) echo "architecture x86_64 or aarch64, not $ARCH"; exit 1 ;;
esac
mkdir -p "build/linux/$ARCH"
OUT=$(abs "build/linux/$ARCH")
docker build -q --platform "$PLATFORM" -t "rigeda-linux-build:alma8-$ARCH" tools/linux > /dev/null
docker run --rm --platform "$PLATFORM" \
	--mount "type=bind,source=$REPOS,target=/src/Lua,readonly" \
	--mount "type=bind,source=$GNUPLOT,target=/src/luagnuplot,readonly" \
	--mount "type=bind,source=$OUT,target=/out" \
	--mount "type=volume,source=rigeda-linux-cache-alma8-$ARCH,target=/out/cache" \
	"rigeda-linux-build:alma8-$ARCH" bash /src/Lua/rigeda/tools/linux/build.sh
