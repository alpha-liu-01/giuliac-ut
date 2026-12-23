#!/bin/bash
# The graphics addon's installer in a real Ubuntu Touch system, on the build computer: UBports' root
# filesystem, emulated (qemu-user), in a throwaway Docker container. Nothing outside it is written. There is
# no Adreno here: it shows that the drivers load with that system's libraries, not that they draw.
#
# Usage: addons/graphics/tests/test_package.sh ADDON ROOTFS
#   ADDON    out/ut-graphics-addon/ut-graphics-addon-<version>/
#   ROOTFS   the system/ folder of UBports' rootfs-*.tar.xz, unpacked
set -euo pipefail
if [ "${1:-}" != inside ]; then
	exec docker run --rm --network none --cap-add SYS_ADMIN --security-opt apparmor=unconfined \
		--tmpfs /w:exec,size=4g -v "$(realpath "$0"):/test.sh:ro" -v "$(realpath "$1"):/in/1:ro" \
		-v "$(realpath "$2"):/in/2:ro" debian:trixie bash /test.sh inside
fi
R=/w/r A=/userdata/ut-graphics-addon
mkdir /w/{up,work,r}
mount -t overlay -o "lowerdir=/in/2,upperdir=/w/up,workdir=/w/work" overlay "$R"
mkdir -p "$R"/{proc,dev,sys/class/kgsl/kgsl-3d0,run/user/32011,userdata,home/phablet,addon}
mount -t proc proc "$R/proc"; mount --rbind /dev "$R/dev"; mount --bind /in/1 "$R/addon"
chown 32011:32011 "$R/home/phablet" "$R/run/user/32011"; chmod 1777 "$R/tmp"
model() { printf '%s\n' "$1" >"$R/sys/class/kgsl/kgsl-3d0/gpu_model"; }
on() { chroot "$R" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root QEMU_UNAME="${KERNEL:-6.1.118}" "$@" 2>&1; }
install() { on /bin/sh /addon/install.sh "$@"; }
state() { (cd "$R" && find etc userdata home usr -newer /w/start -printf '%p %y %m %U %l\n' 2>/dev/null || true) | LC_ALL=C sort; }
files() { (cd "$R" && find userdata home/phablet -printf '%p %y %m %U %l\n') | LC_ALL=C sort; }
n=0 bad=0
ok() { n=$((n + 1)); if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; echo "$out" | sed 's/^/     | /'; bad=1; fi; }
has() { grep -qF -- "$1" <<<"$out"; }

before=$(files); touch /w/start; sleep 0.1
out=$(install || true); ok "refuses a phone without an Adreno" 'has "Not installed: this phone has no Adreno"'
: >"$R/dev/kgsl-3d0"; chmod 666 "$R/dev/kgsl-3d0"
model "Adreno540v2"; out=$(install || true); ok "refuses an Adreno 540" 'has "too old" && [ "$(files)" = "$before" ]'
model "Adreno750v2"; out=$(KERNEL=4.19.157 install --check); ok "--check: warns of kernel 4.19, writes nothing" 'has "WARNING 4.19.157" && has "Adreno750v2" && has "Nothing was written" && [ "$(files)" = "$before" ]'
out=$(KERNEL=5.4.233 install --check); ok "no warning for 5.4" '! has WARNING'
out=$(install || true); ok "installs, and says that no GPU answers here" 'has "Installed, but it does not work" && has "MISSING  Vulkan" && has "MISSING  OpenGL"'
echo "$out" | sed 's/^/     | /'
ok "only root may write to it" '[ -d "$R$A/lib" ] && [ -z "$(find "$R$A" \( ! -uid 0 -o -perm /022 \) ! -type l)" ]'
ok "the commands are the user's links" '[ "$(stat -c "%u %N" "$R/home/phablet/.local/bin/gpu-run" | tr -d "\047")" = "32011 /w/r/home/phablet/.local/bin/gpu-run -> /userdata/ut-graphics-addon/bin/gpu-run" ]'
out=$(state | grep -v "^userdata\|^home/phablet" || true); ok "the system is not changed" '[ -z "$out" ]'

# Every library, symbol by symbol, in the environment gpu-run makes
out=$(on /bin/su phablet -s /bin/sh -c "$A/bin/gpu-run /usr/bin/python3 -B -c '
import ctypes, os
for l in \"libvulkan.so.1\", \"libEGL_mesa.so.0\", \"libGLX_mesa.so.0\", os.environ[\"VK_DRIVER_FILES\"].replace(\"icd.json\", \"libvulkan_freedreno.so\"):
    ctypes.CDLL(l, os.RTLD_NOW)
print(*sorted({l.split()[-1] for l in open(\"/proc/self/maps\") if \".so\" in l and (\"vulkan\" in l or \"mesa\" in l or \"gallium\" in l)}), sep=\"\\n\")'" || true)
ok "the drivers load whole, from the addon only" '[ "$(grep -c "^/userdata/ut-graphics-addon/lib/" <<<"$out")" = 5 ] && [ "$(wc -l <<<"$out")" = 5 ]'
out=$(on $A/bin/gpu-run /usr/bin/env); ok "gpu-run's settings" 'has "VK_DRIVER_FILES=$A/lib/vulkan/icd.json" && has "GALLIUM_DRIVER=zink" && ! has MESA_VK_WSI_DEBUG'
out=$(on $A/bin/gpu-run --x11-copy /usr/bin/env); ok "--x11-copy" 'has "MESA_VK_WSI_DEBUG=sw" && has "LIBGL_KOPPER_DRI2=true"'
out=$(on $A/bin/gpu-run || true); ok "without a program: the help" 'has "gpu-run [--x11-copy] PROGRAM" && ! has "H=\$"'

first=$(files); install >/dev/null || true; out=$(diff <(echo "$first") <(files) || true); ok "installed over itself: the same" '[ -z "$out" ]'
rm "$R/home/phablet/.local/bin/gpu-check"; echo mine >"$R/home/phablet/.local/bin/gpu-check"
out=$(install || true); ok "somebody else's gpu-check is left alone" 'has "left as it is" && [ "$(cat "$R/home/phablet/.local/bin/gpu-check")" = mine ]'
out=$(on /bin/sh $A/bin/uninstall); ok "uninstalled, and that file still there" 'has "is gone" && [ ! -e "$R$A" ] && [ ! -L "$R/home/phablet/.local/bin/gpu-run" ] && [ -e "$R/home/phablet/.local/bin/gpu-check" ]'
rm "$R/home/phablet/.local/bin/gpu-check"; out=$(files | grep -v "^home/phablet/\.\(local\|cache\)" | diff <(echo "$before") - || true); ok "nothing else left" '[ -z "$out" ]'
umount "$R/addon"; cp -r /in/1/. "$R/addon/"; echo x >>"$R/addon/bin/gpu-run"; out=$(install || true); ok "refuses a damaged download" 'has "damaged" && [ ! -e "$R$A" ]'
echo "$n checks"; [ $bad = 0 ] && echo "all passed" || { echo "SOME FAILED"; exit 1; }
