# The Linux build of rigeda (tools/linux/build.sh runs in it): Ubuntu 22.04, so the package runs on that glibc and
# newer. GTK 3 for wxWidgets; nothing of Lua or wx from the system (build.sh builds them). g++ 13 (the toolchain
# PPA) for Lanes 4, which needs C++20's <format>: Lanes links its C++ library statically, so the package needs only
# 22.04's.
FROM ubuntu:22.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
	build-essential cmake git curl ca-certificates pkg-config file patchelf xz-utils bzip2 \
	software-properties-common gpg-agent libgtk-3-dev libreadline-dev \
	&& add-apt-repository -y ppa:ubuntu-toolchain-r/test && apt-get update \
	&& apt-get install -y --no-install-recommends g++-13 \
	&& rm -rf /var/lib/apt/lists/*
