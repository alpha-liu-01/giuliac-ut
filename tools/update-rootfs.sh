#!/bin/sh
# Replace ubuntu.img on a running phone without wiping userdata (the user's data, settings and
# the persistent /etc paths stay), as the Pixel 6a port's installer does: copy the new image next
# to the old one, then rename it over it. The running system keeps the old file open; the next
# boot uses the new one.
#   1. this script (on the computer): streams out/rootfs/ubuntu.img over ssh to
#      /home/phablet/ubuntu.img.new (on userdata, so the rename is not a copy), checks its
#      SHA-256, and writes /home/phablet/giuliac-install-rootfs.sh;
#   2. on the phone, the maintainer: sudo sh /home/phablet/giuliac-install-rootfs.sh
#      (needs the passcode), then a reboot.
# Needs about 6 GiB free on userdata (it is 8 GiB until the first boot that grows it).
# Usage: sh tools/update-rootfs.sh [SSH_TARGET]   (default phablet@10.15.19.82 -p 8022)
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
IMG=$ROOT/out/rootfs/ubuntu.img
[ -f "$IMG" ] || { echo "no $IMG: run tools/build-rootfs.sh" >&2; exit 1; }
if [ $# -gt 0 ]; then TARGET="$*"; else TARGET="-p 8022 phablet@10.15.19.82"; fi
SSH="ssh -o UserKnownHostsFile=$ROOT/out/known_hosts -o BatchMode=yes -o ConnectTimeout=10 $TARGET"

want=$(sha256sum "$IMG" | cut -d' ' -f1)
size=$(stat -c %s "$IMG")
free=$($SSH 'df -B1 --output=avail /home/phablet | tail -1')
[ "$free" -gt $((size + 512 * 1024 * 1024)) ] ||
	{ echo "only $free bytes free on the phone's userdata; need $size plus 512 MiB" >&2; exit 1; }

echo "sending $IMG ($size bytes) ..."
gzip -1 -c "$IMG" | $SSH 'gzip -dc > /home/phablet/ubuntu.img.new && sync'
got=$($SSH 'sha256sum /home/phablet/ubuntu.img.new' | cut -d' ' -f1)
[ "$got" = "$want" ] || { echo "checksum mismatch: phone $got, computer $want" >&2; exit 1; }
echo "copied, SHA-256 $want"

$SSH "cat > /home/phablet/giuliac-install-rootfs.sh" <<EOF
#!/bin/sh
# Written by giuliac-ut's tools/update-rootfs.sh. Run with sudo, then reboot.
set -eu
[ "\$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }
# The same file as /home/phablet/ubuntu.img.new, through the /userdata mount: a rename between
# two mount points fails (EXDEV) and mv would copy 6 GiB instead
new=/userdata/user-data/phablet/ubuntu.img.new
echo "$want  \$new" | sha256sum -c --status || { echo "\$new: checksum mismatch" >&2; exit 1; }
chown 0:0 "\$new"
chmod 644 "\$new"
mv "\$new" /userdata/ubuntu.img
# The development USB mode's flag (it replaced UBports' .force-ssh)
touch /userdata/.giuliac-usb-dev
rm -f /userdata/.force-ssh
# The live copy of the touchpanel fix: the image has its own rule now
rm -f /etc/udev/rules.d/69-giuliac-touchpanel-live.rules /etc/udev/rules.d/giuliac-fix-abs-ranges
sync
echo "installed ubuntu.img $want; reboot to use it"
EOF
$SSH 'chmod 755 /home/phablet/giuliac-install-rootfs.sh'
echo "on the phone, run: sudo sh /home/phablet/giuliac-install-rootfs.sh   then reboot"
