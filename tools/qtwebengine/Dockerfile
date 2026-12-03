# On top of tools/biometryd's image (Ubuntu 24.04, arm64 multiarch, the UBports 24.04-2.x
# repository, the arm64 cross compiler): UBports' qt6-webengine build dependencies (its
# debian/control) for arm64, against UBports' Qt 6.10.2 as on the phone.
# A Qt cross build runs this computer's (amd64) Qt tools and reads their CMake files, so UBports'
# repository is also used for amd64, for the same Qt 6 builds as arm64's (the two architectures'
# Qt packages must have the same version to be installed together). Chromium's own build tools
# (gn, the code generators, V8's snapshot builder) are built for this computer by the build itself,
# against this computer's copies of the system libraries UBports' build uses.
FROM giuliac-biometryd-cross
RUN sed -i 's|\[arch=arm64 |[arch=arm64,amd64 |' /etc/apt/sources.list.d/ubports.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends bison flex gperf jq nodejs ninja-build python3 \
        python3-html5lib re2c rollup ruby protobuf-compiler pkgconf quilt \
        libjs-jquery libjs-jquery-tablesorter \
        libicu-dev:amd64 libnss3-dev:amd64 libglib2.0-dev:amd64 libxml2-dev:amd64 libxslt1-dev:amd64 \
        zlib1g-dev:amd64 libpng-dev:amd64 libjpeg-dev:amd64 libevent-dev:amd64 libsnappy-dev:amd64 \
        libharfbuzz-dev:amd64 libfreetype-dev:amd64 libfontconfig-dev:amd64 libdbus-1-dev:amd64 \
        libopus-dev:amd64 libvpx-dev:amd64 libwebp-dev:amd64 libtiff-dev:amd64 libopenjp2-7-dev:amd64 \
        liblcms2-dev:amd64 libminizip-dev:amd64 libjsoncpp-dev:amd64 libkrb5-dev:amd64 \
        libopenh264-dev:amd64 libdrm-dev:amd64 libxkbcommon-dev:amd64 libsqlite3-dev:amd64 \
        qt6-base-dev-tools qt6-base-dev:amd64 qt6-declarative-dev:amd64 qt6-declarative-dev-tools \
        qt6-tools-dev:amd64 qt6-tools-dev-tools qt6-webchannel-dev:amd64 qt6-positioning-dev:amd64 \
        qt6-websockets-dev:amd64 qt6-svg-dev:amd64 qt6-httpserver-dev:amd64 && \
    apt-get install -y --no-install-recommends android-headers-30 libandroid-properties-dev:arm64 \
        libasound2-dev:arm64 libcups2-dev:arm64 libdbus-1-dev:arm64 libegl1-mesa-dev:arm64 \
        libevent-dev:arm64 libfontconfig-dev:arm64 libgl-dev:arm64 libgles-dev:arm64 \
        libglib2.0-dev:arm64 libglu1-mesa-dev:arm64 libgstreamer-plugins-base1.0-dev:arm64 \
        libgstreamer1.0-dev:arm64 libharfbuzz-dev:arm64 libhybris-common-dev:arm64 libhybris-dev:arm64 \
        libicu-dev:arm64 libjpeg-dev:arm64 libjsoncpp-dev:arm64 libkrb5-dev:arm64 liblcms2-dev:arm64 \
        libminizip-dev:arm64 libnss3-dev:arm64 libopenh264-dev:arm64 libopenjp2-7-dev:arm64 \
        libopus-dev:arm64 libpci-dev:arm64 libpng-dev:arm64 libprotobuf-dev:arm64 libpulse-dev:arm64 \
        libre2-dev:arm64 libsnappy-dev:arm64 libsqlite3-dev:arm64 libssl-dev:arm64 libtiff-dev:arm64 \
        libusb-1.0-0-dev:arm64 libva-dev:arm64 libvpx-dev:arm64 libvulkan-dev:arm64 \
        libwayland-dev:arm64 libwebp-dev:arm64 libx11-xcb-dev:arm64 libxcb-dri3-dev:arm64 \
        libxcomposite-dev:arm64 libxcursor-dev:arm64 libxdamage-dev:arm64 libxkbcommon-dev:arm64 \
        libxkbfile-dev:arm64 libxml2-dev:arm64 libxnvctrl-dev:arm64 libxrandr-dev:arm64 \
        libxrender-dev:arm64 libxshmfence-dev:arm64 libxslt1-dev:arm64 libxss-dev:arm64 \
        libxtst-dev:arm64 mesa-common-dev:arm64 \
        qt6-base-dev:arm64 qt6-base-private-dev:arm64 qt6-declarative-dev:arm64 \
        qt6-declarative-private-dev:arm64 qt6-httpserver-dev:arm64 qt6-positioning-dev:arm64 \
        qt6-svg-dev:arm64 qt6-tools-dev:arm64 qt6-webchannel-dev:arm64 qt6-websockets-dev:arm64 && \
    rm -rf /var/lib/apt/lists/*
# NSS, NSPR and libevent's -dev packages cannot be installed for both architectures, so the arm64
# ones are; the build tools for this computer get .pc files of their own (the headers are the same,
# the libraries this computer's), where this computer's pkg-config looks first
RUN H=/usr/local/lib/x86_64-linux-gnu && mkdir -p $H/pkgconfig $H/hostdev && \
    for l in nss3 nssutil3 smime3 ssl3 plds4 plc4 nspr4; do \
        ln -s /usr/lib/x86_64-linux-gnu/lib$l.so $H/hostdev/lib$l.so; done && \
    ln -s /usr/lib/x86_64-linux-gnu/libevent-2.1.so.7 $H/hostdev/libevent.so && \
    for pc in nss nspr libevent; do \
        sed "s|/lib/aarch64-linux-gnu|/local/lib/x86_64-linux-gnu/hostdev|g" \
            /usr/lib/aarch64-linux-gnu/pkgconfig/$pc.pc >$H/pkgconfig/$pc.pc; done
