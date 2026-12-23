# Cross-build environment for the graphics addon's Mesa: amd64 Ubuntu 24.04, with arm64 libraries from
# where Ubuntu Touch 24.04-2.x takes them (Ubuntu noble, and UBports' repository pinned above it).
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
RUN sed -i 's/^Types: deb$/Types: deb\nArchitectures: amd64/' /etc/apt/sources.list.d/ubuntu.sources \
 && printf '%s\n' 'Types: deb' 'Architectures: arm64' 'URIs: http://ports.ubuntu.com/ubuntu-ports/' \
      'Suites: noble noble-updates noble-security' 'Components: main universe' \
      'Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg' > /etc/apt/sources.list.d/ports.sources \
 && dpkg --add-architecture arm64
COPY ubports.gpg /etc/apt/trusted.gpg.d/ubports.gpg
RUN echo 'deb [arch=amd64,arm64] http://repo.ubports.com/ 24.04-2.x main' > /etc/apt/sources.list.d/ubports.list \
 && printf '%s\n' 'Package: *' 'Pin: release o=UBports,a=24.04-2.x' 'Pin-Priority: 2000' > /etc/apt/preferences.d/ubports.pref
# meson from pip: Mesa 26.3 needs 1.4 or later, noble has 1.3.2
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl ninja-build pkgconf file xz-utils python3 python3-pip python3-venv \
      python3-mako python3-yaml python3-ply python3-packaging bison flex glslang-tools \
      build-essential crossbuild-essential-arm64 libwayland-bin x11proto-dev \
      libwayland-dev:arm64 libdrm-dev:arm64 libexpat1-dev:arm64 zlib1g-dev:arm64 libzstd-dev:arm64 \
      libelf-dev:arm64 libglvnd-dev:arm64 libwayland-egl-backend-dev:arm64 \
      libx11-dev:arm64 libx11-xcb-dev:arm64 libxext-dev:arm64 libxxf86vm-dev:arm64 libxshmfence-dev:arm64 \
      libxcb1-dev:arm64 libxcb-glx0-dev:arm64 libxcb-shm0-dev:arm64 libxcb-present-dev:arm64 \
      libxcb-dri3-dev:arm64 libxcb-sync-dev:arm64 libxcb-xfixes0-dev:arm64 libxcb-randr0-dev:arm64 \
 && rm -rf /var/lib/apt/lists/* \
 && python3 -m venv --system-site-packages /opt/meson && /opt/meson/bin/pip install --no-cache-dir 'meson==1.6.1'
ENV PATH=/opt/meson/bin:$PATH
# wayland-protocols 1.50: Mesa 26.3 needs 1.49. Only its XML files are used, and only while building
RUN curl -fsSLo /tmp/wp.tar.xz https://gitlab.freedesktop.org/wayland/wayland-protocols/-/releases/1.50/downloads/wayland-protocols-1.50.tar.xz \
 && echo '4460c20cfcf68b994a5ee206ed15fc19ad312f16c96075186e83b0e3f4aa48a5  /tmp/wp.tar.xz' | sha256sum -c - \
 && tar -xf /tmp/wp.tar.xz -C /tmp && meson setup /tmp/wp /tmp/wayland-protocols-1.50 --prefix=/opt/wp -Dtests=false >/dev/null \
 && meson install -C /tmp/wp >/dev/null && rm -rf /tmp/wp /tmp/wp.tar.xz /tmp/wayland-protocols-1.50
