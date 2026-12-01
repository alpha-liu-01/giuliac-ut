# Cross-build environment for qtmir's Application plugin (Ubuntu 24.04 host, arm64 target, UBports
# 24.04-2.x libraries), used by tools/qtmir/build.sh. From stone-ut's tools/qtmir/Dockerfile,
# unchanged apart from this header.
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
COPY ubports.gpg /usr/share/keyrings/ubports.gpg
RUN dpkg --add-architecture arm64 && \
    sed -i 's|^Types: deb|Types: deb\nArchitectures: amd64|' /etc/apt/sources.list.d/ubuntu.sources && \
    printf 'Types: deb\nArchitectures: arm64\nURIs: http://ports.ubuntu.com/ubuntu-ports/\nSuites: noble noble-updates noble-security\nComponents: main universe\nSigned-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg\n' > /etc/apt/sources.list.d/ports.sources && \
    echo 'deb [arch=arm64,amd64 signed-by=/usr/share/keyrings/ubports.gpg] http://repo.ubports.com/ 24.04-2.x main' > /etc/apt/sources.list.d/ubports.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends build-essential crossbuild-essential-arm64 cmake cmake-extras pkgconf \
        qtbase5-dev-tools qtdeclarative5-dev-tools ca-certificates python3 valgrind:arm64 \
        libmir1server-dev:arm64 libmir1al-dev:arm64 libmir1common-dev:arm64 libmir1wayland-dev:arm64 \
        mir1-renderer-gl-dev:arm64 libwayland-dev:arm64 libgles-dev:arm64 \
        qtbase5-dev:arm64 qtbase5-private-dev:arm64 qtdeclarative5-dev:arm64 qtdeclarative5-private-dev:arm64 \
        libqt5sensors5-dev:arm64 libgsettings-qt-dev:arm64 liblttng-ust-dev:arm64 \
        liblomiri-content-hub-dev:arm64 libprocess-cpp-dev:arm64 liblomiri-app-launch-dev:arm64 \
        liblomiri-api-dev:arm64 liblomiri-shell-api-dev:arm64 liblomiri-url-dispatcher-dev:arm64 \
        libxkbcommon-dev:arm64 libxrender-dev:arm64 libmtdev-dev:arm64 libudev-dev:arm64 \
        libfontconfig1-dev:arm64 libglib2.0-dev:arm64 uuid-dev:arm64 \
        libboost-filesystem-dev:arm64 libboost-system-dev:arm64 && \
    rm -rf /var/lib/apt/lists/*
