# On top of tools/biometryd's image (Ubuntu 24.04, arm64 multiarch, the UBports 24.04-2.x
# repository, the arm64 cross compiler): ayatana-indicator-bluetooth's build dependencies
# (its debian/control: CMake, cmake-extras, intltool, Vala, libayatana-common, GLib, libnotify).
# Vala runs natively and writes C, which the cross compiler builds.
FROM giuliac-biometryd-cross
RUN apt-get update && \
    apt-get install -y --no-install-recommends cmake cmake-extras intltool valac systemd-dev \
        libglib2.0-dev:arm64 libnotify-dev:arm64 libayatana-common-dev:arm64 && \
    rm -rf /var/lib/apt/lists/*
