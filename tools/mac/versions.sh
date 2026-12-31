# What tools/mac/build.sh builds: the GitHub Actions cache of the build (.github/workflows/mac.yml) is kept while this
# file stays the same, so a change here builds them all again.
LUA_VERSION=5.3.6
WX_VERSION=3.2.10		# the Windows package has 3.2.2.1: the newer Xcode needs the libpng of 3.2.7 or later
WXLUA_COMMIT=master			# pkulchenko/wxlua (the build log has the commit)
LFS_TAG=v1_8_0
LANES_TAG=v4.0.0
SOCKET_TAG=v3.1.0
# The oldest macOS the app runs on: Lanes 4 formats numbers with C++20's std::format, which macOS has from 13.3
MACOS_MIN=13.3
# Both architectures in every program and library: one app for Apple silicon and Intel Macs
MAC_ARCHS="arm64 x86_64"
