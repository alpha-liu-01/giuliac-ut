# Cross-build environment for Mir 1.8.3's server library (Ubuntu 24.04 host, arm64 target, UBports
# 24.04-2.x libraries), used by tools/mir1/build.sh. From giuliac-ut (the same maintainer's
# OnePlus Ace 5 port), unchanged apart from this note. The arm64 packages are mir1's Build-Depends
# (UBports' packaging/mir1, debian/control) less the test and documentation ones. Mir runs its own
# Wayland wrapper generator during the build, which cannot run when built for arm64, so UBports'
# amd64 build of it (libmir1wayland-bin, the same mir1 version) is installed and used instead.
FROM ubuntu:24.04
ARG MIR1_VERSION=1.8.3-0ubports1+0~20260922183534.3+ubports24.04.2~1.gbp5e637d
ENV DEBIAN_FRONTEND=noninteractive
COPY ubports.gpg /usr/share/keyrings/ubports.gpg
RUN dpkg --add-architecture arm64 && \
    sed -i 's|^Types: deb|Types: deb\nArchitectures: amd64|' /etc/apt/sources.list.d/ubuntu.sources && \
    printf 'Types: deb\nArchitectures: arm64\nURIs: http://ports.ubuntu.com/ubuntu-ports/\nSuites: noble noble-updates noble-security\nComponents: main universe\nSigned-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg\n' > /etc/apt/sources.list.d/ports.sources && \
    echo 'deb [arch=arm64,amd64 signed-by=/usr/share/keyrings/ubports.gpg] http://repo.ubports.com/ 24.04-2.x main' > /etc/apt/sources.list.d/ubports.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends build-essential crossbuild-essential-arm64 cmake pkgconf \
        ca-certificates python3 python3-pil protobuf-compiler capnproto libwayland-bin \
        "libmir1wayland-bin=$MIR1_VERSION" \
        libboost-dev:arm64 libboost-date-time-dev:arm64 libboost-iostreams-dev:arm64 \
        libboost-program-options-dev:arm64 libboost-system-dev:arm64 libboost-thread-dev:arm64 \
        libboost-filesystem-dev:arm64 libdrm-dev:arm64 libegl1-mesa-dev:arm64 libgles2-mesa-dev:arm64 \
        libgbm-dev:arm64 libglm-dev libprotobuf-dev:arm64 libgoogle-glog-dev:arm64 \
        liblttng-ust-dev:arm64 libxkbcommon-dev:arm64 libudev-dev:arm64 libxml++2.6-dev:arm64 \
        libglib2.0-dev:arm64 libfreetype6-dev:arm64 libevdev-dev:arm64 libinput-dev:arm64 \
        uuid-dev:arm64 nettle-dev:arm64 libcapnp-dev:arm64 libepoxy-dev:arm64 linux-libc-dev:arm64 \
        libxcb-composite0-dev:arm64 libxcb-xfixes0-dev:arm64 libxcb-render0-dev:arm64 \
        libxcb-res0-dev:arm64 libxcursor-dev:arm64 libx11-xcb-dev:arm64 libyaml-cpp-dev:arm64 \
        libwayland-dev:arm64 systemtap-sdt-dev:arm64 && \
    rm -rf /var/lib/apt/lists/*
