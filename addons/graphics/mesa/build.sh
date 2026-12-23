#!/bin/sh
# Mesa for the graphics addon: Turnip (Vulkan on Adreno 6xx and later, through Qualcomm's KGSL kernel
# driver), Zink (OpenGL 4.6 and OpenGL ES on Vulkan), and their EGL and GLX, for Ubuntu Touch 24.04-2.x.
# Mesa's source is pinned in mesa.lock, our changes are patches/ (where they come from: NOTICE.md).
#
# Usage: addons/graphics/mesa/build.sh OUT
#   OUT/usr/   the installed files, stripped;   OUT/BUILD-INFO   what they were made from
# The source and the build folder are kept in out/ut-graphics-addon/cache/.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
OUT=${1:?usage: build.sh OUT}
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
CACHE=$ROOT/out/ut-graphics-addon/cache
. "$HERE/mesa.lock"
mkdir -p "$CACHE/build"
[ -d "$CACHE/mesa.git" ] || git init -q --bare "$CACHE/mesa.git"
for try in 1 2 3; do
	git -C "$CACHE/mesa.git" cat-file -e "$MESA_COMMIT^{tree}" 2>/dev/null && break
	git -C "$CACHE/mesa.git" fetch -q --depth 1 "$MESA_URL" "refs/tags/$MESA_TAG:refs/tags/$MESA_TAG" || sleep $((try * 5))
done
# A clean tree each time, and no .git in it, so that nothing of this computer gets into the files
rm -rf "$CACHE/mesa"; mkdir "$CACHE/mesa"
git -C "$CACHE/mesa.git" archive "$MESA_COMMIT" | tar -x -C "$CACHE/mesa"
for p in "$HERE"/patches/*.patch; do
	patch -d "$CACHE/mesa" -p1 -s -F0 --no-backup-if-mismatch <"$p" || { echo "$p does not apply" >&2; exit 1; }
done
IMAGE=ut-graphics-mesa
docker build -q -t $IMAGE "$HERE" >/dev/null
docker run --rm --network none -u "$(id -u):$(id -g)" -v "$CACHE/mesa":/mesa:ro -v "$CACHE/build":/build \
	-v "$OUT":/out -v "$HERE":/cfg:ro $IMAGE sh -euc '
	# KGSL only; no fallback subprojects; X11 for programs that need it
	meson setup /build /mesa --wipe --cross-file /cfg/cross-aarch64.ini --wrap-mode=nofallback \
		--prefix=/usr --libdir=lib/aarch64-linux-gnu --buildtype release -Db_ndebug=true \
		-Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl -Dgallium-drivers=zink -Dplatforms=wayland,x11 \
		-Degl=enabled -Dglvnd=enabled -Dopengl=true -Dgles1=disabled -Dgles2=enabled -Dglx=dri \
		-Dxlib-lease=disabled -Dgbm=disabled -Dllvm=disabled -Dvulkan-layers= -Dtools= -Dvideo-codecs= \
		-Dxmlconfig=disabled >/out/setup.log 2>&1 || { tail -40 /out/setup.log; exit 1; }
	ninja -C /build >/out/ninja.log 2>&1 || { tail -40 /out/ninja.log; exit 1; }
	rm -rf /out/usr
	DESTDIR=/out meson install -C /build --no-rebuild >/out/install.log 2>&1
	find /out/usr -type f -name "*.so*" -exec aarch64-linux-gnu-strip --strip-unneeded {} +'
{
	echo "Mesa $(cat "$CACHE/mesa/VERSION"), $MESA_URL $MESA_TAG ($MESA_COMMIT)"
	echo "with addons/graphics/mesa/patches/:"
	(cd "$HERE/patches" && sha256sum -- *.patch)
	echo "files:"
	(cd "$OUT/usr" && find . -name '*.so*' -type f | LC_ALL=C sort | xargs sha256sum)
} >"$OUT/BUILD-INFO"
