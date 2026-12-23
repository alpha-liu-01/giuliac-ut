FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
COPY ubports.gpg /usr/share/keyrings/ubports.gpg
RUN dpkg --add-architecture arm64 && \
    sed -i 's|^Types: deb|Types: deb\nArchitectures: amd64|' /etc/apt/sources.list.d/ubuntu.sources && \
    printf 'Types: deb\nArchitectures: arm64\nURIs: http://ports.ubuntu.com/ubuntu-ports/\nSuites: noble noble-updates noble-security\nComponents: main universe\nSigned-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg\n' > /etc/apt/sources.list.d/ports.sources && \
    echo 'deb [arch=arm64 signed-by=/usr/share/keyrings/ubports.gpg] http://repo.ubports.com/ 24.04-2.x main' > /etc/apt/sources.list.d/ubports.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends build-essential crossbuild-essential-arm64 cmake cmake-extras pkgconf \
        qtbase5-dev-tools qtdeclarative5-dev-tools ca-certificates \
        libapparmor-dev:arm64 libboost-filesystem-dev:arm64 libboost-program-options-dev:arm64 libboost-test-dev:arm64 \
        libdbus-1-dev:arm64 libdbus-cpp-dev:arm64 libelf-dev:arm64 libgbinder-dev:arm64 libglib2.0-dev:arm64 \
        libglibutil-dev:arm64 libprocess-cpp-dev:arm64 libsqlite3-dev:arm64 nlohmann-json3-dev \
        qtbase5-dev:arm64 qtdeclarative5-dev:arm64 libgtest-dev:arm64 googletest:arm64 && \
    rm -rf /var/lib/apt/lists/*
RUN sed -i 's|\[arch=arm64 |[arch=arm64,amd64 |' /etc/apt/sources.list.d/ubports.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends qt5-qmake:arm64 qtbase5-gles-dev:arm64 \
        qtbase5-private-gles-dev:arm64 libmir1client-dev:arm64 libegl-dev:arm64 \
        libxkbcommon-dev:arm64 libfontconfig1-dev:arm64 libfreetype-dev:arm64 \
        libglib2.0-dev:arm64 libudev-dev:arm64 libmtdev-dev:arm64 libinput-dev:arm64 \
        libatspi2.0-dev:arm64 && \
    apt-get install -y --no-install-recommends qt6-base-dev-tools qt6-base-dev:amd64 \
        qt6-base-dev:arm64 qt6-base-private-dev:arm64 qt6-5compat-dev:arm64 && \
    mkdir /tmp/debs && cd /tmp/debs && \
    apt-get download liblomiri-content-hub-dev:arm64 liblomiri-content-hub1:arm64 \
        liblomiri-content-hub-qt6-dev:arm64 liblomiri-content-hub-qt6-1:arm64 \
        liblomiri-url-dispatcher-dev:arm64 liblomiri-url-dispatcher0:arm64 && \
    dpkg -i --force-depends ./*.deb && cd / && rm -rf /tmp/debs && \
    rm -rf /var/lib/apt/lists/*
