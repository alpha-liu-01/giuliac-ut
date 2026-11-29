# Cross-build environment for pulseaudio-modules-droid (Ubuntu 24.04 host, arm64 target, UBports
# 24.04-2.x libraries), used by tools/pulseaudio-modules-droid/build.sh. As
# tools/mir-android2-platform/Dockerfile, with the droid module's build dependencies
# (debian/control of UBports' packaging). libpulse-dev:arm64 is only unpacked (its headers and
# pkg-config file): installed, it pulls in arm64 Python through GLib's development files, whose
# install scripts cannot run on the amd64 host.
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
COPY ubports.gpg /usr/share/keyrings/ubports.gpg
RUN dpkg --add-architecture arm64 && \
    sed -i 's|^Types: deb|Types: deb\nArchitectures: amd64|' /etc/apt/sources.list.d/ubuntu.sources && \
    printf 'Types: deb\nArchitectures: arm64\nURIs: http://ports.ubuntu.com/ubuntu-ports/\nSuites: noble noble-updates noble-security\nComponents: main universe\nSigned-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg\n' > /etc/apt/sources.list.d/ports.sources && \
    echo 'deb [arch=arm64 signed-by=/usr/share/keyrings/ubports.gpg] http://repo.ubports.com/ 24.04-2.x main' > /etc/apt/sources.list.d/ubports.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends build-essential crossbuild-essential-arm64 meson ninja-build \
        pkgconf intltool ca-certificates git \
        android-headers-30 pulseaudio-dev:arm64 libdbus-1-dev:arm64 libltdl-dev:arm64 \
        libexpat1-dev:arm64 libevdev-dev:arm64 libandroid-properties-dev:arm64 libhardware-dev:arm64 \
        libhybris-common-dev:arm64 libudev-dev:arm64 libasound2-dev:arm64 && \
    cd /tmp && apt-get download libpulse-dev:arm64 && dpkg-deb -x libpulse-dev_*_arm64.deb / && rm -f libpulse-dev_*.deb && \
    rm -rf /var/lib/apt/lists/*
