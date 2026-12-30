# The Linux build of rigeda (tools/linux/build.sh runs in it): AlmaLinux 8 (Red Hat Enterprise Linux 8), glibc 2.28,
# so the package runs on Red Hat 8 and its rebuilds, Ubuntu 20.04, Debian 10 and newer. GTK 3 for wxWidgets; nothing
# of Lua or wx from the system (build.sh builds them). No readline headers: nothing links readline. g++ 13
# (gcc-toolset-13, as g++-13) for Lanes 4, which needs C++20's <format>: what it needs of the newer C++ library is
# linked in, so the package needs only the system's libstdc++.
FROM almalinux:8
RUN dnf -y install epel-release dnf-plugins-core && dnf config-manager --set-enabled powertools \
	&& dnf -y install gcc gcc-c++ make cmake git curl ca-certificates pkgconf-pkg-config file patchelf xz bzip2 \
		tar gzip which findutils diffutils gtk3-devel gcc-toolset-13-gcc-c++ \
	&& ln -s /opt/rh/gcc-toolset-13/root/usr/bin/g++ /usr/local/bin/g++-13 \
	&& dnf clean all
