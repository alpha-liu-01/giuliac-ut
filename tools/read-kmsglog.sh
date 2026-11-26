#!/bin/sh
# Read the kernel log that a boot with "giuliac.kmsglog" copied to the last 64 MiB of the
# userdata partition (ramdisk-overlay/scripts/init-top/giuliac-early). Run with the phone in a
# system with a root adb shell (crDroid's recovery after "adb root"). Reads only.
# Usage: sh tools/read-kmsglog.sh OUTFILE
set -eu
OUT=${1:?usage: read-kmsglog.sh OUTFILE}
dev=$(adb shell 'for d in /sys/class/block/*; do grep -qx PARTNAME=userdata $d/uevent 2>/dev/null && echo ${d##*/}; done' | tr -d '\r')
[ -n "$dev" ] || { echo "no userdata partition seen" >&2; exit 1; }
sectors=$(adb shell "cat /sys/class/block/$dev/size" | tr -d '\r')
skip=$((sectors / 8 - 16384))
adb exec-out "dd if=/dev/block/$dev bs=4096 skip=$skip count=256 2>/dev/null" >"$OUT.raw"
python3 -I - "$OUT.raw" "$OUT" <<'PY'
import sys
d = open(sys.argv[1], "rb").read()
if not d.startswith(b"GIULIAC-KMSG "):
    sys.exit("no log at the end of userdata (the boot did not get to the logger)")
end = d.find(b"\nGIULIAC-END\n")
text = d[: end if end >= 0 else len(d)].decode("utf-8", "replace")
open(sys.argv[2], "w").write(text + "\n")
print(text.splitlines()[0], "-", len(text.splitlines()), "lines")
PY
rm -f "$OUT.raw"
