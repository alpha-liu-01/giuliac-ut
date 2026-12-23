# Cross-build environment for Xwayland 23.2.6 (Ubuntu 24.04 host, arm64 target), used by
# tools/xwayland/build.sh. The arm64 packages are Ubuntu's xwayland 2:23.2.6-1ubuntu0.8 Build-Depends
# (debian/control), from the Ubuntu archive like the packaged binary's; the native ones are the
# build tools (meson, the Wayland protocol scanner, the cross compiler).
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN dpkg --add-architecture arm64 && \
    sed -i 's|^Types: deb|Types: deb\nArchitectures: amd64|' /etc/apt/sources.list.d/ubuntu.sources && \
    printf 'Types: deb\nArchitectures: arm64\nURIs: http://ports.ubuntu.com/ubuntu-ports/\nSuites: noble noble-updates noble-security\nComponents: main universe\nSigned-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg\n' > /etc/apt/sources.list.d/ports.sources && \
    apt-get update && \
    apt-get install -y --no-install-recommends build-essential crossbuild-essential-arm64 meson \
        ninja-build pkgconf ca-certificates python3 libwayland-bin wayland-protocols xfonts-utils \
        x11proto-dev xtrans-dev pkgconf:arm64 \
        libdecor-0-dev:arm64 libdrm-dev:arm64 libepoxy-dev:arm64 libgcrypt20-dev:arm64 \
        libgbm-dev:arm64 libnvidia-egl-wayland-dev:arm64 libpixman-1-dev:arm64 libtirpc-dev:arm64 \
        libxcvt-dev:arm64 libxfont-dev:arm64 libxkbfile-dev:arm64 libxshmfence-dev:arm64 \
        libxv-dev:arm64 libwayland-dev:arm64 mesa-common-dev:arm64 libgl-dev:arm64 \
        libxau-dev:arm64 libxdmcp-dev:arm64 && \
    rm -rf /var/lib/apt/lists/*
