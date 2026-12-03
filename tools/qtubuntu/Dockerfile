# On top of tools/biometryd's image (Ubuntu 24.04, arm64 multiarch, the UBports 24.04-2.x
# repository, the arm64 cross compiler): qtubuntu's build dependencies for its Qt 5 plugin, with
# Qt's GLES variant as on the phone (libqt5gui5-gles; it replaces the image's desktop qtbase5-dev),
# and for its Qt 6 plugin, with UBports' Qt 6.10.2 as on the phone.
# A Qt 6 cross build runs this computer's (amd64) Qt tools (moc and the others) and reads their
# CMake files, so UBports' repository is also used for amd64, for the same Qt 6 build as arm64's
# (the two architectures' Qt 6 packages must have the same version to be installed together).
# The content hub and URL dispatcher libraries depend on Lomiri's application stack, which cannot
# be installed in a cross image (click-apparmor, session-migration); the plugins only need their
# headers and libraries, so those six packages are unpacked without their dependencies.
FROM giuliac-biometryd-cross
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
