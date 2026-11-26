#!/bin/sh
# Stage 0: read-only probe of the phone under Android (crDroid), as root.
# Nothing is written on the phone: every command's output is streamed to the computer.
# Usage: sh tools/stage0/collect-info.sh OUTDIR
# Needs: adb, a phone with crDroid's su allowed for the shell.
set -eu
OUT=${1:?usage: collect-info.sh OUTDIR}
mkdir -p "$OUT"

run() { # run NAME 'COMMAND'  -> OUT/NAME.txt (stdout and stderr)
	adb exec-out su -c "$2" >"$OUT/$1.txt" 2>&1 || echo "(exit $?)" >>"$OUT/$1.txt"
}

# Identity, boot state
run getprop 'getprop'
run cmdline 'cat /proc/cmdline'
run bootconfig 'cat /proc/bootconfig'
run uname 'uname -a; cat /proc/version'
run selinux 'getenforce'
run soc 'for f in /sys/devices/soc0/*; do [ -f "$f" ] && echo "${f##*/}: $(cat $f 2>/dev/null)"; done'
run fw-verinfo 'cat /vendor/firmware_mnt/verinfo/ver_info.txt'

# Kernel
adb exec-out su -c 'cat /proc/config.gz' >"$OUT/config.gz"
run modules 'cat /proc/modules'
run kallsyms-head 'head -5 /proc/kallsyms'
run dmesg 'dmesg'
run module-dirs 'for d in /vendor_dlkm/lib/modules /system_dlkm/lib/modules /vendor/lib/modules /lib/modules; do echo "== $d"; ls -la $d 2>&1; done; for f in /vendor_dlkm/lib/modules/modules.load /system_dlkm/lib/modules/modules.load /lib/modules/modules.load; do echo "== $f"; cat $f 2>&1; done'
run modinfo-sample 'modinfo /vendor_dlkm/lib/modules/msm_kgsl.ko 2>&1 || true'
adb exec-out su -c 'cat /sys/firmware/fdt' >"$OUT/running.dtb"

# Partitions and storage
run partitions 'cat /proc/partitions'
run by-name 'cd /dev/block/by-name; for p in *; do t=$(readlink -f $p); echo "$p ${t##*/} $(blockdev --getsize64 $t)"; done'
run lpdump 'lpdump'
run snapshot 'snapshotctl dump 2>&1; getprop | grep -i -E "virtual_ab|snapshot"'
run mounts 'cat /proc/mounts'
run df 'df -h'
run fstab 'cat /vendor/etc/fstab.* 2>&1; ls /vendor/etc/ | grep -i fstab'

# Android side: HALs, display
run vintf 'for f in /vendor/etc/vintf/manifest.xml /vendor/etc/vintf/manifest/*.xml /odm/etc/vintf/manifest*.xml /odm/etc/vintf/manifest/*.xml; do [ -f "$f" ] && { echo "== $f"; cat "$f"; }; done'
run vintf-compat 'cat /vendor/etc/vintf/compatibility_matrix.xml 2>&1 | head -400'
run service-list 'service list'
run lshal 'lshal 2>&1'
run surfaceflinger 'dumpsys SurfaceFlinger'
run display 'dumpsys display | head -300'
run gpu-props 'getprop | grep -iE "egl|vulkan|opengles|hwui|gralloc|composer|hwc"'
run vendor-gpu-libs 'ls -la /vendor/lib64/egl /vendor/lib64/hw 2>&1; ls -la /vendor/lib64 | grep -iE "vulkan|adreno|gsl|gralloc|mapper|composer"'
run smomo 'cat /vendor/etc/smomo_setting.xml 2>&1'

# Hardware
run cpuinfo 'cat /proc/cpuinfo'
run cpufreq 'for p in /sys/devices/system/cpu/cpufreq/policy*; do echo "== $p"; for f in related_cpus cpuinfo_min_freq cpuinfo_max_freq scaling_governor scaling_available_governors scaling_available_frequencies; do echo "$f: $(cat $p/$f 2>/dev/null)"; done; done'
run thermal 'for z in /sys/class/thermal/thermal_zone*; do echo "${z##*/} $(cat $z/type) $(cat $z/temp 2>/dev/null)"; done; for c in /sys/class/thermal/cooling_device*; do echo "${c##*/} $(cat $c/type) $(cat $c/max_state 2>/dev/null)"; done'
run power-supply 'for s in /sys/class/power_supply/*; do echo "== $s"; cat $s/uevent 2>&1; done'
run input 'cat /proc/bus/input/devices'
run sound 'cat /proc/asound/cards; cat /proc/asound/pcm; ls -la /dev/snd'
run kgsl 'cd /sys/class/kgsl/kgsl-3d0 && ls; for f in gpu_model gpu_chipid max_gpuclk min_clock_mhz max_clock_mhz gpu_available_frequencies devfreq/governor devfreq/available_governors thermal_pwrlevel popp; do echo "$f: $(cat $f 2>/dev/null)"; done'
run dri 'ls -la /dev/dri; for c in /sys/class/drm/*; do echo "== $c"; cat $c/status 2>/dev/null; cat $c/modes 2>/dev/null; cat $c/device/uevent 2>/dev/null; done'
run dev 'ls -la /dev /dev/dma_heap /dev/input; ls -la /dev/uinput /dev/hidraw* 2>&1'
run net 'ip link; ls /sys/class/net; ls -la /sys/class/net/wlan0/device/ 2>&1 | head'
run usb-gadget 'ls -la /config/usb_gadget/g1 2>&1; cat /config/usb_gadget/g1/UDC 2>&1; getprop sys.usb.config'
run memory 'cat /proc/meminfo; cat /proc/swaps; for z in /sys/block/zram*; do echo "== $z $(cat $z/disksize) $(cat $z/comp_algorithm)"; done'
run cgroup 'grep cgroup /proc/mounts; cat /sys/fs/cgroup/cgroup.controllers 2>&1; ls /sys/fs/cgroup | head -50'
run leds-vibrator 'ls /sys/class/leds; ls /sys/class/timed_output 2>&1; getprop | grep -i vibrator'
run sensors 'dumpsys sensorservice | head -150'
run camera 'dumpsys media.camera | head -120'
run battery 'dumpsys battery'
run keys 'getevent -pl 2>&1 | head -200'

echo "done: $(ls "$OUT" | wc -l) files in $OUT"
