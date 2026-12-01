#!/bin/sh
# The qtmir texture fix (docs/stage3-display-performance.md, item 11): a live test before it is in
# an image, and a status any time. From stone-ut's tools/phone-debug/stone-qtmir-texture-test.sh.
#
#   SSH="ssh -o UserKnownHostsFile=out/known_hosts -p 8022 phablet@10.15.19.82"
#   scp -o UserKnownHostsFile=out/known_hosts -P 8022 out/qtmir-build/libqtmirapplicationplugin.so \
#       tools/phone-debug/qtmir-texture-test.sh phablet@10.15.19.82:/home/phablet/
#   $SSH -t 'sudo sh /home/phablet/qtmir-texture-test.sh install'
#   $SSH 'sh /home/phablet/qtmir-texture-test.sh restart'   # restarts Lomiri
#   $SSH 'sh /home/phablet/qtmir-texture-test.sh status'    # any time
#   $SSH -t 'sudo sh /home/phablet/qtmir-texture-test.sh remove'
#
# install: copies the patched plugin to /run/giuliac-qtmir (root's) and bind-mounts it over the
#   packaged one, only if both are the expected builds. Lomiri loads it at its next start. Gone
#   after a reboot. Not needed on an image that has the fix (the overlay's plugin is at the
#   packaged path there).
# status: which plugin is on disk and which one the running Lomiri has loaded, its warnings since
#   it started, the GPU faults in the kernel log, and Lomiri's memory. With VTABLES set to two file
#   offsets in this phone's libGLESv2_adreno.so (VTABLES="0x... 0x..."), also the count of the
#   driver objects that piled up in Lomiri with Wine's windows. stone's are 0x41ce80 and 0x41cf30
#   (UTDeck's heap-types.py found them there); this phone's driver is a different build, so its
#   offsets are not known yet. Prints counts only, never memory contents.
STOCK=/usr/lib/aarch64-linux-gnu/qt5/qml/QtMir.0.1/Application/libqtmirapplicationplugin.so
STOCK_SHA=0bca91be435c6fb754ceeea0dfc59f5c12cc1878367261c76c7d803891074516
NEW=/home/phablet/libqtmirapplicationplugin.so
NEW_SHA=9f37c44d4ea6f0fd0d2e4152d6a2b00d1db3d9f369a020f3114769f8ecd66fba
RUN=/run/giuliac-qtmir
export XDG_RUNTIME_DIR=/run/user/32011 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus

sha() { sha256sum < "$1" | cut -d' ' -f1; }

case "${1:-status}" in
install)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	# A copy from an earlier install: replace it (Lomiri keeps the old one mapped).
	while mountpoint -q "$STOCK"; do umount -l "$STOCK"; done
	[ "$(sha "$STOCK")" = "$STOCK_SHA" ] || { echo "packaged plugin is not $STOCK_SHA; stop"; exit 1; }
	[ "$(sha "$NEW")" = "$NEW_SHA" ] || { echo "$NEW is not $NEW_SHA; stop"; exit 1; }
	mkdir -p "$RUN"
	install -m 644 "$NEW" "$RUN/libqtmirapplicationplugin.so.new"
	mv -f "$RUN/libqtmirapplicationplugin.so.new" "$RUN/libqtmirapplicationplugin.so"
	mount --bind "$RUN/libqtmirapplicationplugin.so" "$STOCK" && echo "mounted; restart Lomiri to load it"
	;;
remove)
	[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
	while mountpoint -q "$STOCK"; do umount -l "$STOCK"; done
	echo "unmounted; restart Lomiri to load the plugin of the image"
	;;
restart)
	systemctl --user restart lomiri-full-greeter.service && echo "Lomiri restarted"
	;;
status)
	pid=$(pgrep -u 32011 -x lomiri | head -1)
	[ -n "$pid" ] || { echo "Lomiri is not running"; exit 1; }
	since=$(systemctl --user show lomiri-full-greeter.service -p ActiveEnterTimestamp --value)
	echo "lomiri pid $pid, started $since"
	case "$(sha "$STOCK")" in
	"$NEW_SHA") what="patched" ;;
	"$STOCK_SHA") what="packaged" ;;
	*) what="unknown" ;;
	esac
	mountpoint -q "$STOCK" && how=", bind-mounted" || how=""
	echo "plugin on disk: $what ($(sha "$STOCK" | cut -c1-8)$how)"
	# What the running process mapped (a restart is needed after install/remove).
	ino=$(stat -L -c %i "$STOCK")
	if grep -q "libqtmirapplicationplugin.so" /proc/$pid/maps; then
		grep "libqtmirapplicationplugin.so" /proc/$pid/maps | awk '{print $5}' | sort -u | while read i; do
			[ "$i" = "$ino" ] && echo "loaded: the file now on disk" || echo "loaded: another file (inode $i); restart Lomiri"
		done
	fi
	log=$(mktemp)
	journalctl --user _PID="$pid" --no-pager -o cat 2>/dev/null > "$log"
	printf 'warnings since start: no context %s, framebuffer incomplete %s, buffer type switches %s, wrappers made %s\n' \
		"$(grep -c 'MirGlBuffer::~MirGlBuffer: no context' "$log")" \
		"$(grep -c 'Framebuffer incomplete' "$log")" \
		"$(grep -c 'buffer type changed' "$log")" \
		"$(grep -c 'Mir buffer is gl:' "$log")"
	grep 'buffer type changed' "$log" | tail -3
	rm -f "$log"
	printf 'kernel log: GPU page faults %s, premature free %s, GPU hang %s (kernel ring only)\n' \
		"$(dmesg 2>/dev/null | grep -c 'GPU PAGE FAULT')" \
		"$(dmesg 2>/dev/null | grep -c 'premature free')" \
		"$(dmesg 2>/dev/null | grep -c 'GPU hang')"
	echo "rss $(awk '/^VmRSS/ {print $2 " kB"}' /proc/$pid/status), kgsl maps $(grep -c kgsl /proc/$pid/maps)"
	[ -n "${VTABLES:-}" ] || exit 0
	python3 -I - "$pid" $VTABLES <<'EOF'
import struct, sys
pid = int(sys.argv[1])
offsets = [int(v, 16) for v in sys.argv[2:]]
maps = [l.split() for l in open('/proc/%d/maps' % pid)]
lib = [(int(f[0].split('-')[0], 16), int(f[0].split('-')[1], 16), int(f[2], 16))
       for f in maps if len(f) >= 6 and f[5].endswith('/libGLESv2_adreno.so')]
def addr(off):
    for b, e, o in lib:
        if o <= off < o + (e - b):
            return b + off - o
patterns = [struct.pack('<Q', a) for a in map(addr, offsets) if a]
if len(patterns) != len(offsets):
    sys.exit('libGLESv2_adreno.so mapping not found for every offset')
counts = [0] * len(patterns)
with open('/proc/%d/mem' % pid, 'rb') as mem:
    for f in maps:
        # anonymous private read-write memory: heap and malloc arenas
        if f[1] != 'rw-p' or (len(f) >= 6 and (f[5].startswith('/') or f[5] in ('[stack]', '[vvar]'))):
            continue
        b, e = (int(x, 16) for x in f[0].split('-'))
        pos = b
        while pos < e:
            n = min(1 << 22, e - pos)
            try:
                mem.seek(pos)
                data = mem.read(n)
            except OSError:
                pos += n
                continue
            for i, p in enumerate(patterns):
                counts[i] += data.count(p)
            pos += n
print('adreno driver objects (%s): %s' % (' / '.join(hex(o) for o in offsets), ' / '.join(map(str, counts))))
EOF
	;;
*)
	echo "usage: $0 install|remove|restart|status"; exit 1 ;;
esac
