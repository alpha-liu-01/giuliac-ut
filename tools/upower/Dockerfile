# On top of tools/biometryd's image (Ubuntu 24.04, arm64 multiarch, the UBports 24.04-2.x
# repository, the arm64 cross compiler): UPower's build dependencies, as Ubuntu's upower
# 1.90.3-1 is built (without the documentation and the introspection data, which upowerd
# does not use).
FROM giuliac-biometryd-cross
RUN apt-get update && \
    apt-get install -y --no-install-recommends meson ninja-build gettext systemd-dev \
        libglib2.0-dev:arm64 libgudev-1.0-dev:arm64 libimobiledevice-dev:arm64 libplist-dev:arm64 \
        libudev-dev:arm64 && \
    rm -rf /var/lib/apt/lists/*
