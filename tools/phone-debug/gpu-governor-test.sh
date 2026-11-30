#!/bin/sh
# The GPU governor's own tunable under a GPU-bound load (docs/stage3-display-performance.md, item 6,
# UTDeck's port item P3). For each mod_percent given (msm-adreno-tz scales the busy time it sees by
# it: 100 is the vendor's), gpu-load.qml runs full screen for SECONDS, while the GPU's clock and busy
# are sampled every 0.25 s; then the screen sits idle 5 s, to see the clock fall back. mod_percent is
# put back to 100 at the end, whatever happens. As phablet, the screen on and unlocked, sudo without a
# password (the writes are root's):
#   sh gpu-governor-test.sh ITER SECONDS MOD...      for example: sh gpu-governor-test.sh 48 15 100 150 200
# gpu-load.qml next to this script; ITER is its shader's loop count (the GPU's work per frame).
set -u
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
ITER=$1; SECONDS_=$2; shift 2
K=/sys/class/kgsl/kgsl-3d0
MOD=$K/devfreq/mod_percent
export XDG_RUNTIME_DIR=/run/user/32011

sample() {   # sample SECONDS LABEL: mean clock, mean busy, and the time at each clock
	python3 -I - "$1" "$2" <<'EOF'
import sys, time, collections
secs, label = float(sys.argv[1]), sys.argv[2]
K = "/sys/class/kgsl/kgsl-3d0/"
mhz, busy, at = [], [], collections.Counter()
end = time.monotonic() + secs
while time.monotonic() < end:
    f = int(open(K + "devfreq/cur_freq").read()) // 1000000
    b = int(open(K + "gpu_busy_percentage").read().split()[0])
    mhz.append(f); busy.append(b); at[f] += 1
    time.sleep(0.25)
n = len(mhz)
print("  %s: GPU %.0f MHz mean, busy %.0f %% mean; time at each clock: %s" % (
    label, sum(mhz) / n, sum(busy) / n,
    " ".join("%d:%d%%" % (k, round(100 * v / n)) for k, v in sorted(at.items(), reverse=True))))
EOF
}

QML=/tmp/gpu-load.$$.qml
sed -e "s/property int iter: [0-9]*/property int iter: $ITER/" -e "s/property int limit: [0-9]*/property int limit: $SECONDS_/" \
	"$HERE/gpu-load.qml" > "$QML"
trap 'rm -f "$QML"; echo 100 | sudo -n tee $MOD >/dev/null; echo "mod_percent back to $(cat $MOD)"' EXIT INT TERM
for m in "$@"; do
	echo "$m" | sudo -n tee $MOD >/dev/null
	echo "mod_percent $(cat $MOD), shader loop $ITER, $SECONDS_ s"
	sample "$((SECONDS_ - 2))" load > /tmp/gpu-governor-sample.$$ &
	S=$!
	sleep 1
	GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096 QT_QPA_PLATFORM=ubuntumirclient \
		MIR_SOCKET=/run/user/32011/mir_socket QT_SELECT=qt5 \
		timeout $((SECONDS_ + 5)) qmlscene "$QML" 2>&1 |
		grep -o 'mean fps.*' | sed 's/^/  load: /'
	wait $S
	cat /tmp/gpu-governor-sample.$$
	rm -f /tmp/gpu-governor-sample.$$
	sample 5 "idle after"
done
