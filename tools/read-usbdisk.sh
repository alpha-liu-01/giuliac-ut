#!/bin/sh
# Read the logs of a "giuliac.usbdisk" debug boot (ramdisk-overlay/scripts/giuliac-usbdisk):
# waits for the phone's two read-only USB disks (labels giuliac-logs and userdata), copies the
# log disk to backups/logs/<time>-usbdisk/, then ejects the log disk, which makes the phone
# reboot to the bootloader. Uses udisks (no sudo). Eject with udisks' Drive.Eject, never
# "udisksctl power-off": on stone that powered off the computer's USB port.
# Usage: sh tools/read-usbdisk.sh [--keep]   (--keep: do not eject)
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEST=$ROOT/backups/logs/$(date +%Y-%m-%d-%H%M)-usbdisk
KEEP=${1:-}

dev_of() { lsblk -rno NAME,LABEL | awk -v l="$1" '$2 == l { print "/dev/" $1; exit }'; }

i=0
while [ -z "$(dev_of giuliac-logs)" ] && [ $i -lt 90 ]; do sleep 2; i=$((i + 1)); done
LOGS=$(dev_of giuliac-logs)
[ -n "$LOGS" ] || { echo "no giuliac-logs disk after 180 s" >&2; exit 1; }
echo "log disk: $LOGS, userdata disk: $(dev_of userdata || true)"

mnt=$(udisksctl mount -b "$LOGS" -o ro --no-user-interaction | sed -n 's/^Mounted .* at \(.*\)$/\1/p')
[ -d "$mnt" ] || { echo "could not mount $LOGS" >&2; exit 1; }
mkdir -p "$DEST"
cp -a "$mnt/." "$DEST/"
udisksctl unmount -b "$LOGS" --no-user-interaction >/dev/null
echo "copied to $DEST:"
ls "$DEST"

if [ "$KEEP" != --keep ]; then
	drive=$(udisksctl info -b "$LOGS" | sed -n "s/^ *Drive: *'\(.*\)'/\1/p")
	gdbus call --system --dest org.freedesktop.UDisks2 --object-path "$drive" \
		--method org.freedesktop.UDisks2.Drive.Eject '{}' >/dev/null && echo "ejected: the phone reboots to the bootloader"
fi
