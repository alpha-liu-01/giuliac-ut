#!/bin/sh
# Stage 0: copy partitions from the phone to the computer, as root, read-only.
# Each partition is streamed over adb (nothing is written on the phone) and checked:
# the SHA-256 computed on the phone must equal the one of the copy.
# Usage: sh tools/stage0/export-partitions.sh OUTDIR
set -eu
OUT=${1:?usage: export-partitions.sh OUTDIR}
mkdir -p "$OUT"

# Boot chain, both slots: what a flash of boot images can replace, and the way back.
BOOT="boot init_boot vendor_boot dtbo vbmeta vbmeta_system vbmeta_vendor recovery"
# Unique to this unit (radio calibration, IMEI, sensor calibration): never in any download.
UNIQUE="persist modemst1 modemst2 fsg fsc oplusdycnvbk oplusstanvbk_a oplusstanvbk_b mdm1oemnvbktmp devinfo misc"
# Logical partitions of the active slot, for offline reading (modules, HALs).
LOGICAL="vendor_dlkm_a system_dlkm_a vendor_a odm_a"

export_one() { # export_one NAME DEVICE
	name=$1 dev=$2
	want=$(adb exec-out su -c "sha256sum $dev" | cut -d' ' -f1)
	adb exec-out su -c "cat $dev" >"$OUT/$name.img"
	got=$(sha256sum "$OUT/$name.img" | cut -d' ' -f1)
	if [ "$want" = "$got" ]; then
		echo "$got  $name.img" >>"$OUT/SHA256SUMS"
		echo "ok   $name ($(stat -c %s "$OUT/$name.img") bytes)"
	else
		echo "FAIL $name: phone $want, copy $got" >&2
		exit 1
	fi
}

: >"$OUT/SHA256SUMS"
for p in $BOOT; do
	for s in _a _b; do export_one "$p$s" "/dev/block/by-name/$p$s"; done
done
for p in $UNIQUE; do export_one "$p" "/dev/block/by-name/$p"; done
for p in $LOGICAL; do export_one "$p" "/dev/block/mapper/$p"; done
echo "done: $(wc -l <"$OUT/SHA256SUMS") partitions in $OUT"
