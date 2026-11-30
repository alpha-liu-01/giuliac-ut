#!/bin/sh
# Builds ntsync.ko, the driver behind /dev/ntsync (NTSync: Windows' events, mutexes and semaphores in
# the kernel, so a Wine program waits on them without asking wineserver), for this phone's kernel.
# See docs/stage3-display-performance.md, item 21 (UTDeck's port item P5).
#
#   sh tools/build-ntsync.sh                the module in out/ntsync-build/ntsync.ko
#   OUT=/some/dir sh tools/build-ntsync.sh  installed there as well (tools/build-rootfs.sh does this)
#
# The source is upstream Linux v6.18's drivers/misc/ntsync.c and include/uapi/linux/ntsync.h (the
# same as v6.17), unchanged, in kernel/ntsync, with kernel/ntsync/*.patch (upstream fixes made after
# v6.18). Built as an external module against the same kernel build as boot.img (out/kernel,
# tools/build-kernel.sh), as hci_vhci.ko is, so the kernel tree stays clean. Debug info stripped,
# then signed with that build's own key (the kernel checks a signature but does not require one;
# unsigned, it would still load but mark the kernel tainted).
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
T=$ROOT/third_party
K=$ROOT/out/kernel
B=${WORK:-$ROOT/out/ntsync-build}
[ -f "$K/Module.symvers" ] || { echo "no out/kernel: run tools/build-kernel.sh" >&2; exit 1; }
rm -rf "$B"
mkdir -p "$B"
cp -r "$ROOT/kernel/ntsync/drivers" "$ROOT/kernel/ntsync/include" "$B/"
for p in "$ROOT"/kernel/ntsync/*.patch; do patch -s -p1 -d "$B" <"$p"; done
mv "$B/drivers/misc/ntsync.c" "$B/"
rm -r "$B/drivers"
# The driver includes <uapi/linux/ntsync.h>, which this 6.1 tree lacks: from the copy here instead.
printf 'obj-m := ntsync.o\nccflags-y := -I$(src)/include\n' >"$B/Kbuild"
PATH="$T/toolchain/clang-r563880c/bin:$PATH" make -s -C "$T/kernel/sm8650" O="$K" \
	ARCH=arm64 LLVM=1 LLVM_IAS=1 M="$B" modules >"$B/build.log" 2>&1 ||
	{ cat "$B/build.log" >&2; exit 1; }
if [ -s "$B/build.log" ]; then cat "$B/build.log" >&2; echo "ntsync: the build warned" >&2; exit 1; fi
KREL=$(cat "$K/include/config/kernel.release")
strings "$B/ntsync.ko" | grep -q "^vermagic=$KREL " ||
	{ echo "ntsync.ko is not from kernel $KREL" >&2; exit 1; }
"$T/toolchain/clang-r563880c/bin/llvm-strip" --strip-debug "$B/ntsync.ko"
"$K/scripts/sign-file" sha256 "$K/certs/signing_key.pem" "$K/certs/signing_key.x509" "$B/ntsync.ko"
tail -c 28 "$B/ntsync.ko" | grep -q '~Module signature appended~' ||
	{ echo "ntsync.ko: no signature" >&2; exit 1; }
chmod 644 "$B/ntsync.ko"
if [ -n "${OUT:-}" ]; then
	mkdir -p "$OUT"
	install -m 644 "$B/ntsync.ko" "$OUT/ntsync.ko"
fi
sha256sum "$B/ntsync.ko"
