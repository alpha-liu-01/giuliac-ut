#!/bin/sh
# UTDeck's port item P10 (docs/stage4-hardware.md, item 17): does playback break up while the same
# Windows process records? Runs duplex.exe (DirectSound playback of a quiet 440 Hz tone,
# DirectSoundCapture 11025 Hz mono) in a throwaway Wine prefix on tmpfs for 14 s, and measures:
# - the gaps in what PulseAudio sends to the HAL: sink.primary_output's monitor recorded at 48 kHz,
#   every run of 2 ms or more without the tone counted (the first and last second skipped);
# - the playback stream's Buffer Latency in PulseAudio, 4 times a second.
# On the phone, as phablet, UTDeck installed, about 1 GB free in $XDG_RUNTIME_DIR:
#   sh duplex-test.sh CASE...      CASE: play (playback only), both (playback and recording),
#                                  susp (both, with source.primary_input suspended),
#                                  prec (Wine plays, parec records 44.1 kHz stereo, 10 ms),
#                                  wrec (pacat plays the tone, Wine only records)
# duplex.exe is expected next to this script (built from duplex.c with UTDeck's llvm-mingw:
# x86_64-w64-mingw32-clang -O2 -o duplex.exe duplex.c -ldsound -ldxguid -lole32).
# The result is right when "both" has no gaps, as "play" has none.
HERE=$(cd "$(dirname "$0")" && pwd)
U=$(id -u)
export XDG_RUNTIME_DIR=/run/user/$U
W=/home/phablet/utdeck-probe/wine
export WINEPREFIX=/run/user/$U/duplex-prefix
. $W/env.sh
export WAYLAND_DISPLAY=wayland-0
[ -d "$WINEPREFIX" ] || { wineboot -i > /dev/null 2>&1; wineserver -w; }
M=/run/user/$U/duplex-monitor.raw
trap 'pactl suspend-source source.primary_input 0 2>/dev/null; rm -f "$M"' EXIT INT TERM
EXE=$(winepath -w "$HERE/duplex.exe")
for c in "$@"; do
    case $c in play|prec) mode=play ;; wrec) mode=rec ;; *) mode=both ;; esac
    r=; t=
    [ "$c" = prec ] && { parec --latency-msec=10 --rate=44100 --channels=2 --format=s16le > /dev/null 2>&1 & r=$!; }
    [ "$c" = wrec ] && { python3 -c '
import math, struct, sys
one = b"".join(struct.pack("<hh", v, v) for v in (int(1638 * math.sin(2 * math.pi * 440 * i / 48000)) for i in range(48000)))
sys.stdout.buffer.write(one * 15)' | pacat --format=s16le --rate=48000 --channels=2 --latency-msec=20 --client-name=duplex-pacat > /dev/null 2>&1 & t=$!; }
    parec -d sink.primary_output.monitor --rate=48000 --channels=1 --format=s16le > "$M" 2> /dev/null &
    m=$!
    sleep 0.5
    wine "$EXE" 14 $mode > /run/user/$U/duplex.out 2>&1 &
    w=$!
    [ "$c" = susp ] && { sleep 1; pactl suspend-source source.primary_input 1; }
    python3 - "$c" "$M" <<'EOF' &
import re, subprocess, sys, time
vals = []
time.sleep(2)
t0 = time.time()
while len(vals) < 40 and time.time() - t0 < 15:
    out = subprocess.run(["pactl", "list", "sink-inputs"], capture_output=True, text=True).stdout
    for block in out.split("Sink Input #")[1:]:
        if "duplex" in block.lower() and "Corked: no" in block:
            m = re.search(r"Buffer Latency: (\d+) usec", block)
            if m:
                vals.append(int(m.group(1)) / 1000)
    time.sleep(0.25)
open(sys.argv[2] + ".buf", "w").write(" ".join(map(str, vals)))
EOF
    b=$!
    wait $w; wait $b
    kill $m; wait $m 2>/dev/null
    [ -n "$r" ] && { kill $r; wait $r 2>/dev/null; }
    [ -n "$t" ] && { kill $t 2>/dev/null; wait $t 2>/dev/null; }
    src=$(pactl list sources short | grep primary_input | cut -f4-)
    python3 - "$c" "$M" "$src" <<'EOF'
import array, sys
a = array.array("h", open(sys.argv[2], "rb").read())
peak = max(map(abs, a), default=0)
level = peak // 8                                          # "silent" below 1/8 of the tone's peak
loud = [i for i, v in enumerate(a) if abs(v) > level]
gaps, total, where = [], 0, []
if loud:
    first, last = loud[0] + 48000, loud[-1] - 48000        # inside the tone, a second in from each end
    run = n = 0
    for v in a[first:last]:
        if abs(v) <= level:
            run += 1
        else:
            if run >= 96 + 55:                             # 2 ms beyond the tone's own zero crossings
                gaps.append(run / 48)
                where.append("%.2f s" % ((first + n - run) / 48000 - loud[0] / 48000))
            run = 0
        n += 1
    seconds = (last - first) / 48000
else:
    seconds = 0
vals = [float(x) for x in open(sys.argv[2] + ".buf").read().split()]
print("peak %d;" % peak, end=" ")
print("%-5s %4.1f s of tone: %2d gaps of 2 ms or more (%5.1f ms in all, longest %4.1f ms)   buffer mean %4.1f ms, min %4.1f ms   source: %s" % (
    sys.argv[1], seconds, len(gaps), sum(gaps), max(gaps, default=0),
    sum(vals) / len(vals) if vals else 0, min(vals, default=0), sys.argv[3]))
if where:
    print("      gaps at (from the tone's start):", ", ".join(where[:12]))
EOF
    grep -a "failed\|recorded" /run/user/$U/duplex.out | grep -v ShellExecute | tr -d '\r'
    [ "$c" = susp ] && pactl suspend-source source.primary_input 0
    rm -f "$M" "$M.buf"
    sleep 1
done
wineserver -k 2>/dev/null
