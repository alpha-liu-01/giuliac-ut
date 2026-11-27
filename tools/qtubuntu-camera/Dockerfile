# On top of tools/biometryd's image (Ubuntu 24.04, arm64 multiarch, the UBports 24.04-2.x
# repository, the arm64 cross compiler and Qt 5): qtubuntu-camera's build dependencies.
FROM giuliac-biometryd-cross
RUN apt-get update && \
    apt-get install -y --no-install-recommends qt5-qmake:arm64 qtmultimedia5-dev:arm64 \
        libqt5opengl5-dev:arm64 libqt5sensors5-dev:arm64 libhybris-dev:arm64 libpulse-dev:arm64 \
        libexiv2-dev:arm64 libandroid-properties-dev:arm64 android-headers libdeviceinfo-dev:arm64 \
        libqtubuntu-media-signals-dev:arm64 libgles2-mesa-dev:arm64 libgl-dev:arm64 && \
    rm -rf /var/lib/apt/lists/*
