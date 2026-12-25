#!/bin/sh
# Runs StillTest in Waydroid's Android: sudo sh still-test.sh [NAME]
# The results are in out-NAME/ beside this file. Android gets the test videos in a temporary folder that no gallery reads,
# and that is deleted at the end; no media of the user is opened.
set -eu
[ "$(id -u)" = 0 ] || { echo "run it with sudo" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$HERE/out-${1:-1}
U=${SUDO_USER:-phablet}
DATA=$(getent passwd "$U" | cut -d: -f6)/.local/share/waydroid/data
IN=/data/local/tmp/ut-still-test
grep -q " $DATA " /proc/self/mountinfo || [ -d "$DATA/local/tmp" ] || { echo "Android has no data here" >&2; exit 1; }
[ ! -e "$DATA/local/tmp/ut-still-test" ] || rm -r "$DATA/local/tmp/ut-still-test"
trap 'rm -r "$DATA/local/tmp/ut-still-test"' EXIT
mkdir -p "$OUT" "$DATA/local/tmp/ut-still-test/out"
cp -R "$HERE/videos" "$HERE/still-test.dex" "$DATA/local/tmp/ut-still-test/"
cat >"$DATA/local/tmp/ut-still-test/run.sh" <<END
getprop ro.build.version.incremental
since=\$(date '+%m-%d %H:%M:%S.000')
CLASSPATH=$IN/still-test.dex app_process $IN StillTest $IN/videos $IN/out
logcat -d -T "\$since" -s FrameDecoder:V ColorConverter:V CCodec:I MetadataRetrieverClient:W >$IN/out/log.txt
logcat -d -b crash -T "\$since" >$IN/out/crash.txt
END
waydroid shell -- sh $IN/run.sh 2>&1 | tee "$OUT/result.txt"
cp "$DATA/local/tmp/ut-still-test/out/"* "$OUT/"
chown -R "$U" "$OUT"
echo "Results: $OUT"
