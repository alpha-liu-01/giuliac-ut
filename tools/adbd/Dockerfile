# On top of tools/biometryd's image (Ubuntu 24.04, arm64 multiarch, the UBports 24.04-2.x
# repository, the arm64 cross compiler): adbd's build dependencies (UBports' packaging/adbd,
# debian/control) less the test and documentation ones. debian/rules builds with Clang.
FROM giuliac-biometryd-cross
RUN apt-get update && \
    apt-get install -y --no-install-recommends clang llvm-18-linker-tools protobuf-compiler dpkg-dev \
        android-libbase-dev:arm64 android-libcutils-dev:arm64 android-liblog-dev:arm64 \
        android-libboringssl-dev:arm64 android-libutils-dev:arm64 libandroid-properties-dev:arm64 \
        libavahi-compat-libdnssd-dev:arm64 libbrotli-dev:arm64 libcap-dev:arm64 liblz4-dev:arm64 \
        libprotobuf-dev:arm64 libsafe-iop-dev:arm64 libusb-1.0-0-dev:arm64 libzstd-dev:arm64 \
        zlib1g-dev:arm64 libsystemd-dev:arm64 libpam0g-dev:arm64 libaudit-dev:arm64 && \
    rm -rf /var/lib/apt/lists/*
