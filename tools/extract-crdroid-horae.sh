#!/bin/sh
# OnePlus's horae (the phone's surface temperature estimate, docs/stage3-display-performance.md,
# item 23) from crDroid 12.12's release, for tools/build-rootfs.sh. horae is a system-side program,
# and this port's Android system image is Halium's generic one, so it has to come from crDroid's own
# system_ext (and one library from crDroid's system), as LineageOS ships it for the OnePlus 12 family.
# Nothing of it is kept in the repository: it is extracted from the release zip that
# tools/fetch-inputs.sh downloads, once, into out/crdroid-horae/, and every file is checked against
# the SHA-256 below.
#
#   sh tools/extract-crdroid-horae.sh      -> out/crdroid-horae/{bin,lib64,etc/horae,etc/init}
#
# Needs payload_dumper (pip install payload_dumper: reads the OTA's payload.bin) and debugfs
# (e2fsprogs: reads the ext4 partition images without mounting them).
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
ZIP=$ROOT/third_party/crdroid/crDroidAndroid-16.0-20260915-giuliac-v12.12.zip
ZIP_SHA256=59b96fb998dd288e4183cbda4db2310cb8e51a7c87e843305ed57f7918d92b48
OUT=$ROOT/out/crdroid-horae
# partition, path in it, where it goes under $OUT, SHA-256
FILES="
system_ext /bin/horae bin/horae 8cb8b92a24208485fda600b70108ebf75c10794180b565f2f4296559f2556bf1
system_ext /lib64/vendor.oplus.hardware.performance-V1-ndk.so lib64/vendor.oplus.hardware.performance-V1-ndk.so 61bfee7d4b5ee99951ee4b2fc1c5593f914a31cc0331b026444e4e76b237fa02
system_ext /lib64/vendor.oplus.hardware.charger-V1-ndk.so lib64/vendor.oplus.hardware.charger-V1-ndk.so a1b601b97086c26ec083fa40a006a00974d821af879d8f8cd939290d892a346e
system_ext /lib64/vendor.oplus.hardware.displaypanelfeature@1.0.so lib64/vendor.oplus.hardware.displaypanelfeature@1.0.so ab18c2d43636b3ff9aad6f1d3b04b986c957fc0246908df71ae1159feaa4f5ce
system_ext /lib64/vendor.oplus.hardware.displaypanelfeature-V1-ndk.so lib64/vendor.oplus.hardware.displaypanelfeature-V1-ndk.so 8299eda5f19a161f12fd2bc5abf40234c7759eb893fd3772e308db952927606b
system_ext /lib64/libostatslog.so lib64/libostatslog.so 33d6358ea957f47efb9056aeee482016a2831c13f056c88c9b9f2ef8eae57e35
system_ext /lib64/libprotobuf-cpp-lite-21.7.so lib64/libprotobuf-cpp-lite-21.7.so 6edf918c116feb102a9fbf98b864592ddacf94a1df16b5aa7ab8771e74d2d38f
system /system/lib64/android.hardware.health-V1-ndk.so lib64/android.hardware.health-V1-ndk.so 23717d182c37e46c558cc0a024b0d1bb28d800fba6b764b5cf53ff5dade73e18
system_ext /etc/horae/horae.conf etc/horae/horae.conf 543010bfed2bc790c37d15c632dd00db0d5b00e55cdcbb9576774383924578bf
system_ext /etc/horae/horae_SM7675.conf etc/horae/horae_SM7675.conf 7051c55dabbb04a0f16bd5dba4803d55ee171115bae889d1fa679af9156d4c81
system_ext /etc/horae/horae_SM8635.conf etc/horae/horae_SM8635.conf 2c4d608017c005626769b69e6f2a71889e5311eae8185ac70a96d8e378be509c
system_ext /etc/horae/horae_SM8650.conf etc/horae/horae_SM8650.conf d51426475a86936413928869a4b50af488049fa6e20a3228adda64a670fae35a
system_ext /etc/horae/horae_SM8650_CAIHONG.conf etc/horae/horae_SM8650_CAIHONG.conf a66ec51b8c2f307347054ba70770839ff493d554b8f14021bd9f9d8cae310880
system_ext /etc/init/horae.rc etc/init/horae.rc f92b6488aaa8e84a89581e54ee437e30e6fa3ed1b2e343b65b3467a2d3e563ae
"

check() {
	echo "$FILES" | while read -r part src dst sum; do
		[ -n "$part" ] || continue
		echo "$sum  $OUT/$dst"
	done | sha256sum -c --quiet - 2>/dev/null
}

if [ -f "$OUT/.done" ] && check; then
	exit 0
fi
[ -f "$ZIP" ] || { echo "no $ZIP: run tools/fetch-inputs.sh crdroid" >&2; exit 1; }
echo "$ZIP_SHA256  $ZIP" | sha256sum -c --quiet - || { echo "$ZIP: checksum mismatch" >&2; exit 1; }
command -v payload_dumper > /dev/null || { echo "payload_dumper missing (pip install payload_dumper)" >&2; exit 1; }
DEBUGFS=$(command -v debugfs || echo /sbin/debugfs)
[ -x "$DEBUGFS" ] || { echo "debugfs missing (e2fsprogs)" >&2; exit 1; }

WORK=$(mktemp -d "${TMPDIR:-/tmp}/crdroid-horae.XXXXXX")
trap 'rm -rf "$WORK"' EXIT INT TERM
echo "crDroid: extracting system and system_ext from the release (a few minutes, about 5 GB in $WORK)"
unzip -q "$ZIP" payload.bin -d "$WORK"
(cd "$WORK" && payload_dumper --partitions system,system_ext --out "$WORK/img" "$WORK/payload.bin" > "$WORK/dump.log" 2>&1) ||
	{ tail -5 "$WORK/dump.log" >&2; exit 1; }
rm -f "$WORK/payload.bin"
rm -rf "$OUT"
echo "$FILES" | while read -r part src dst sum; do
	[ -n "$part" ] || continue
	mkdir -p "$OUT/$(dirname "$dst")"
	"$DEBUGFS" -R "dump $src $OUT/$dst" "$WORK/img/$part.img" > /dev/null 2>&1
done
check || { echo "crDroid's horae files differ from the expected ones" >&2; exit 1; }
touch "$OUT/.done"
echo "crDroid: horae's files in $OUT"
