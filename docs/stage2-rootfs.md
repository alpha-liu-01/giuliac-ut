# Stage 2: Halium 16 and Ubuntu Touch to a shell

Planned 2026-11-25, after stage 1's kernel passed test 1 ([stage1-kernel.md](stage1-kernel.md)).
Nothing in this document has been run on the phone yet: every write below waits for the
maintainer's OK at that moment (D7).

Goal ([roadmap.md](roadmap.md), stage 2): the Halium 16 system image starts the vendor's services
in its container, the Ubuntu Touch 24.04-2.x root filesystem boots, and a shell is reachable:
first over USB networking (ssh), then over Wi-Fi.

Done when: `ssh` over Wi-Fi after a cold boot, and the vendor HALs running in the container
(compared with stage 0's 421 services). **Done 2026-11-26** (see the end of this document).

## Decisions for the maintainer

### S1. Where the root filesystem lives

| | A. `ubuntu.img` on userdata (UBports' "legacy" layout) | B. the `system` logical partition |
| --- | --- | --- |
| How | userdata formatted ext4 (it is f2fs and encrypted now), with a 5 GiB `ubuntu.img` file at its root; the Halium initramfs loop-mounts it | the root filesystem written into `system_a` from fastbootd |
| `super` | untouched: crDroid's `vendor`, `odm`, `vendor_dlkm`, `system_dlkm` stay exactly as installed | the 6.75 GB of leftover `-cow` partitions deleted, `system_a` grown to about 5 GiB (and maybe `product_a`/`system_ext_a` removed) |
| Tools | the bootloader's fastboot only | fastbootd (crDroid's recovery), which the bootloader cannot replace |
| Way back to crDroid | "Format data" in crDroid's recovery | re-create `super` (crDroid's zip, sideloaded) |
| Seen elsewhere | the Pixel 6a port moved to it after starting with B (fastbootd trouble, and so `super` stays stock) | UBports' GSI ports from new installs |

The Halium initramfs supports both (it looks for `ubuntu.img` on userdata first, then the system
partition). **Recommendation: A for this stage.** Nothing in `super` is touched, which keeps the
vendor exactly as tested in stage 1 and the way back short. B stays possible later, for example
if UBports' OTA needs it (stage 5).

**Decision (2026-11-25, the maintainer): A, `ubuntu.img` on userdata.**

### S2. How the first boots are started

- **RAM boot** (recommended): `fastboot boot` of an image with our kernel and the Halium ramdisk.
  Test 1c and 1d showed that this bootloader runs a RAM image with a ramdisk instead of
  `boot`/`init_boot`, and still adds `vendor_boot`'s ramdisk (1d loaded all 516 modules). The
  only partition written is userdata. A plain reboot goes back to crDroid's kernel (which then
  finds an ext4 userdata and stops in its recovery: harmless).
- **Flash** `boot_a` and `init_boot_a` (`out/images/boot.img`, `init_boot.img`): needed for
  everyday use, but it also changes the kernel that crDroid's recovery starts with (the recovery is
  a ramdisk on `boot`'s kernel), so the way back then needs `fastboot` first. Later in this stage,
  once a RAM boot works.

**Decision (2026-11-25, the maintainer): RAM boot for the first boots.**

## 1. Inputs

| Input | What | Pinned as |
| --- | --- | --- |
| Ubuntu Touch root filesystem | UBports CI `ubuntu-touch-rootfs/ubports%2F24.04-2.x`, `ubuntu-touch-android9plus-rootfs-arm64.tar.gz` | build 172, 971,534,975 bytes; SHA-256 at download; archived (CI deletes old builds) |
| Halium 16 system image | UBports CI `generic_arm64/halium-16.0`, `halium_halium_arm64.tar.xz` | build 144 (2026-11-24), 142,853,320 bytes; as above |
| libhybris that loads Android 16 libraries | the 26.04-1.x packages the Pixel 6a port pins (`0.1.0+git20260624+7079712-0ubports1+0~20260918102841.32+ubports26.04.1~1.gbpf11074`: libhybris, libhybris-common1, libandroid-properties1, libhardware2, libmedia1, libvulkan1-hybris, libhybris-utils, libhybris-test) | that port's SHA-256 list |
| `vndservicemanager` without SELinux checks | UBports' Pixel 9 port (`google-zumapro`, Apache-2.0) | commit `02787eaf`, as the Pixel 6a port |
| Generic GKI files | `halium-gki` (rootfs `overlay/`; its `ramdisk-overlay/` is already in `init_boot.img`) | `e05c1ebd` |

Planned steps: add them to `tools/fetch-inputs.sh` (a `rootfs` group).

Implementation notes (2026-11-25): `tools/fetch-inputs.sh rootfs` fetches and checks all of them.
- Root filesystem build 172: SHA-256 `fd8792d5...`, 971,534,975 bytes (its `.manifest`, the package
  list, is kept beside it).
- Halium 16 build 144: SHA-256 `d2d93e08...`; the image inside is `BP4A.251205.006`, SDK 36, built
  2026-11-19: the same Android build ID as crDroid's system and vendor.
- The eight libhybris packages match the Pixel 6a port's checksums.
- The Pixel 9 port's `vndservicemanager` needs exactly the libraries the stock one does
  (`libbase`, `libcutils`, `liblog`, `libselinux`, `libbinder`, `libutils`, `libc++`, libc), all
  present: it should run on this vendor (risk 2 smaller).
- CI deletes old builds: the archived copies in `third_party/` are the only ones; a mirror release
  will be needed before the repository is public (as stone's `inputs-2026-11`).

## 2. The device files (`overlay/`)

UBports' layout keeps them as a device tarball (`overlay/system/...`, applied over the root
filesystem). Planned contents, in order of application:
1. `halium-gki`'s overlay (Qualcomm udev rules, `gbinder.conf`, `mount-android-partitions`,
   `vndservicemanager.rc`, ...).
2. The Android 16 pieces the Pixel 6a port found (GPL-3.0; credited in each file), adapted:
   - `GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096` for systemd's system and user managers,
     login shells and the compositor (the newer libhybris needs more static TLS);
   - `/etc/gbinder.conf` `ApiLevel = 36`;
   - the `vndservicemanager.rc` that starts the Pixel 9 port's build with `libselinux_stubs.so`;
   - the container's `mount.sh` hook that keeps Android's init away from the host's
     `/proc/sysrq-trigger` (it is not namespaced: Android's failure path signalled every process
     on the Pixel);
   - the USB gadget HAL kept disabled (usb-moded owns USB; the HAL loops without configfs);
   - AppArmor's Android 16 graphics rules.
3. Ours: `etc/deviceinfo/devices/giuliac.yaml` (panel 1264x2780, scale), the HAL names this vendor
   uses for the systemd waits (from stage 0's `vintf.txt` and service list), udev rules for this
   phone's input and GPU nodes.
4. The development variant (as the Pixel 6a port's `overlay-devel`): adb without authorization,
   usb-moded's rescue mode with USB networking and ssh, the journal kept with kernel messages, and
   `~/.ssh/id_ed25519.pub` (if it exists) as `phablet`'s ssh key, as stone's build did.

Implementation notes (2026-11-25): `overlay/system/` (13 files) and `overlay-devel/system/` (3 files);
the files taken from or based on the Pixel 6a port are listed in `NOTICE.md`.
- Taken over unchanged: the static TLS settings (systemd system and user managers, login shells)
  and the AppArmor Android 16 graphics rules.
- Adapted: `gbinder.conf` (`ApiLevel = 36`), `vndservicemanager.rc`, the container's `mount.sh`
  (the root filesystem's own one plus the `/proc/sysrq-trigger` guard; no Trusty nodes, this
  phone's TEE is QSEE), `device-hacks` (the `/dev/ashmem<boot_id>` link), the gadget HAL disabled
  under this vendor's name (`vendor.usbgadget-hal`, `android.hardware.usb.gadget-service.qti`).
- This phone's values: lsc-wrapper waits for `vendor.qti.hardware.display.composer` and
  `vendor.qti.hardware.display.allocator`; usb-moded's controller `a600000.dwc3` (bootconfig);
  `OP5D2BL1.yaml` (`ro.product.vendor.device`), grid unit 28 (`ro.sf.lcd_density` 560). The kernel
  has no `f_mtp` (the vendor uses FunctionFS for MTP), so the MTP modes are hidden, as on the Pixel.
- Devel: `ADBD_SECURE=0`, `ReadKMsg=yes`, and an sshd drop-in that also reads
  `/etc/ssh/authorized_keys.d/%u`, where the build puts the key (`/etc/ssh` is a persistent
  writable path, copied from the image on the first boot; the key is not in git). sshd is off on
  Ubuntu Touch until it is switched on, except in usb-moded's rescue mode.

## 3. Build `ubuntu.img` and the userdata image

Planned steps, `tools/build-rootfs.sh`, without root on this computer (`fakeroot`, as stone's
build): unpack the root filesystem; put the Halium image at
`/var/lib/lxc/android/android-rootfs.img`; unpack the libhybris packages; apply `overlay/` in the
order of item 2; make `ubuntu.img` (5 GiB ext4, `mke2fs -d`); then `userdata-ut.img`: an 8 GiB ext4
image holding `ubuntu.img` at its root. The Halium initramfs grows userdata to the whole partition
(about 235 GB) on the first boot (`resize_userdata_if_needed`).

Checks (with `debugfs`, no mounting): libhybris' `linker/q.so`, the Halium image, the
`vndservicemanager` binary and every overlay file are in the image, unchanged.

UBports' own scripts for this (`prepare-fake-ota.sh`, `system-image-from-ota.sh`) mount images
with sudo; ours does the same steps as files. When the port moves to UBports' CI (stage 5), theirs
take over.

Implementation notes (2026-11-25):
- The Halium initramfs checks and grows userdata with **e2fsprogs 1.43.4**, while this computer's
  `mke2fs` 1.47 enables `orphan_file` and `metadata_csum_seed` by default; the images are made
  without them (`-O ^orphan_file,^metadata_csum_seed`). `mke2fs` on `PATH` is the Android SDK's,
  so the script calls `/usr/sbin/mke2fs`.
- Build: 85 s. `ubuntu.img` 6 GiB (2.8 GiB free, 71,253 files); `userdata-ut.img` 8 GiB with
  `ubuntu.img` (0644, root) at its root. Both pass `e2fsck -fn`.
- Checked in the image: `linker/q.so`, the Halium image, `vndservicemanager`, every overlay and devel
  file unchanged; `/usr/bin/sudo` 04755 root, `/home/phablet` 32011:32011, file capabilities on
  `ping` and `gst-ptp-helper` (set with `debugfs`, as stone's build).
- The libhybris packages are unpacked with `dpkg-deb -x`, so dpkg still lists the 24.04 versions:
  an `apt` upgrade of libhybris would replace them (as on the Pixel 6a port). To handle in stage 5.
- Not bit-for-bit reproducible yet (file times): each build's checksums are recorded in the
  Events.
- `out/images/boot-ram.img` (`tools/make-halium-images.sh`): our kernel and the Halium ramdisk.

## 4. First boot (needs the OK)

Planned steps:
1. `out/images/boot-ram.img`: our kernel plus the Halium ramdisk in one image (for `fastboot boot`).
2. In the bootloader: `fastboot flash userdata out/images/userdata-ut.img` (this erases crDroid's
   data; allowed on 2026-11-25), then `fastboot boot out/images/boot-ram.img`.
3. Expected: the initramfs checks and grows userdata (a minute or more the first time), mounts
   `ubuntu.img`, starts systemd; the Android container starts the vendor services.
4. Reach it: USB networking (usb-moded's rescue mode, `ssh phablet@10.15.19.82`) or `adb shell`.
   If nothing comes up: the initramfs' own debug options (`break=`, the telnet panic shell in
   `halium-gki`), and pstore on the next crDroid boot.

Not written: `boot`, `init_boot`, `vendor_boot`, `dtbo`, `vbmeta`, `super`, `recovery`, firmware.
Way back: `fastboot reboot`, then "Format data" in crDroid's recovery.

## 5. Then

- Read the boot: journal, the container's logcat, which HALs run (against stage 0's 421), what
  failed.
- Wi-Fi from the shell (`nmcli`), then ssh over Wi-Fi: the stage's goal.
- Flash `boot_a` and `init_boot_a` (S2), with the OK, once RAM boots work.
- Stage 3 (display and Lomiri) starts from there.

## 4a. First boot: result

Run 2026-11-25 with the maintainer's OK:
- `fastboot flash userdata out/rootfs/userdata-ut.img`: five sparse chunks, 80 s, all OKAY. The
  bootloader acknowledged each write within milliseconds, then took **194 s** before answering the
  following `fastboot boot` (it finishes writing first).
- `fastboot boot out/images/boot-ram.img` at 21:02:44: "Booting OKAY". The screen showed the
  OnePlus logo with the orange-state warning, went black, and the logo came back: a loop (the
  maintainer). After a reset the bootloader starts the flashed crDroid, which cannot use the new
  userdata, so the loop itself is crDroid's; our boot failed once before it.
- Stopped in fastboot (Volume Down + Power). crDroid's recovery (`fastboot reboot recovery`, stock
  kernel): its adb needed "Enable ADB" in the recovery menu (the maintainer), then `adb root` works.
- **pstore is empty.** ramoops is set up (`console_size` 256 KiB, `mem_address` 0xb00000000), but
  the buffer of the previous kernel run did not survive, here and after stage 1's test 1b. It is
  not a usable log on this phone (the region is placed at boot, `alloc-ranges`, or the reset
  clears it). The kernel log of the recovery boot has no reset reason either.
- **userdata was never mounted**: its superblock (read raw from the recovery) shows mount count 0,
  no last mount, 8.6 GB (not grown). The Halium initramfs stopped before its userdata step
  (module loading, then `e2fsck`, resize, mount), or the kernel died earlier.

Hypothesis: the **hardware watchdog**. On this phone the bootloader starts Qualcomm's watchdog
through the Gunyah hypervisor (`qcom,gh-watchdog`); its driver is a vendor module (`gh_virt_wdt`
on `qcom_wdt_core`, number 30 of 123 in the first-stage list). Android's first-stage init loads
the list in parallel within about two seconds (`androidboot.load_modules_parallel=true`); the
Halium initramfs loads modules only in `mountroot`, after udev and the `init-premount` scripts,
one `modprobe` at a time. If the watchdog bites first, the phone resets a few seconds after the
logo, before userdata: what was seen.

Fix to test: `ramdisk-overlay/scripts/init-top/giuliac-watchdog`, listed first in our
`scripts/init-top/ORDER`, loads `gh_virt_wdt` and its 15 dependencies from the vendor ramdisk with
`kmod insmod` before anything else. `out/images/boot-ram.img` `2a59a729...`,
`init_boot.img` `89dd60c4...` (both now include `ramdisk-overlay/`).

### Second to fourth RAM boots (2026-11-25, 21:18-21:36)

| Boot | Image | Result |
| --- | --- | --- |
| 2 | `boot-ram.img` with the early watchdog loader | loop, as the first |
| 3 | plus `giuliac.kmsglog` (`giuliac-early`: watchdog, UFS, kernel log copied to the end of userdata) | loop; back in fastboot after 22 s; **no log**: the end of userdata still holds crDroid's old encrypted data |
| 4 | plus `lsm=` with SELinux first (AppArmor idle) | loop, no log: AppArmor is not the (only) cause |
| 5 | plus `break=modules` | loop after 34 s, no log |

What these taught:
- `break=` does not stop this boot: the initramfs opens its shell on the console, which is
  `ttynull` here, so the shell exits at once and the boot goes on. Boot 5 says nothing.
- The logger cannot start early: `ufs_qcom` probes only once its clock, regulator and interconnect
  providers are loaded (not module dependencies, so `modules.dep` does not name them), which the
  Halium script does later.
- pstore is empty even after crDroid's own reboots (stage 0): the bootloader clears that memory.
- Next: `giuliac.hold=N` in `giuliac-early` sleeps after the watchdog driver is loaded, a stop that
  does not need a console (`boot-ram-hold.img`, 180 s; `giuliac.nowdt` for the comparison without
  the watchdog driver).

### RAM boot was the dead end; flashing `boot_a` and `init_boot_a`

- Boot 6 (`boot-ram-hold.img`, the watchdog loader rewritten to `modprobe` all 123 first-stage
  modules, then a 180 s hold) was back in fastboot after 33 s, as every RAM boot before.
- The maintainer pointed at stone's notes. They do not use `fastboot boot` at all. What fits every
  RAM boot here: the bootloader takes the **kernel and command line** from the RAM image (test 1c's
  marker) but the **ramdisk from the flashed `init_boot`**, which was crDroid's with KernelSU. So
  every "Halium" RAM boot really ran crDroid's first-stage init on our kernel (none of our ramdisk
  scripts ran: no log, no hold, userdata never mounted), and stage 1's test 1d proved the kernel
  with crDroid's own ramdisk, not with ours. RAM boots tell nothing about Halium on this phone; the
  AppArmor question of boot 4 is open again.
- 2026-11-25 21:49, with the maintainer's OK: `fastboot flash init_boot_a out/images/init_boot.img`
  (`91d3f15b...`), `fastboot flash boot_a out/images/boot-debug.img` (our kernel,
  `giuliac.kmsglog`), `fastboot reboot`. **No loop any more: the OnePlus logo stays** (the
  maintainer). No USB device appeared within 8 minutes. Our ramdisk now runs; nothing draws on
  the screen yet (no display stack), so the logo stays whatever happens behind it.
- Next, a debug boot as stone's `disk` image: `giuliac.usbdisk` (`boot-usbdisk.img`) hands over to
  `ramdisk-overlay/scripts/giuliac-usbdisk`. It collects the previous boot's kernel log copy, the
  userdata and `ubuntu.img` superblocks, `/userdata/system-data/var/log` and the container logs
  into a 256 MiB ext4 image in `/run`; maps `super` read-only and mounts `vendor_dlkm` (EROFS) to
  load the USB controller drivers (`dwc3-msm` with its PHY, eUSB2 repeater and `eud` drivers: on
  this phone they are second-stage modules); then exports the log image and userdata as
  read-only USB disks. Ejecting the log disk reboots the phone to the bootloader
  (`tools/reboot-bootloader/reboot-bootloader.c`, stone's helper). Reads only.

### The USB-disk boot and the beacon

- 22:07, `boot-usbdisk.img` with `init_boot` `ca9e9e3d...`: no USB device in 3 minutes.
- Added `scripts/giuliac-beacon` (the rear flashlight at 15 mA on each of channels 0 and 3, 6 % of
  the device tree's 500 mA torch limit, 0.3 s blinks) at each step. 22:13 and 22:19 (the second
  with the firmware fallback timeout cut to 2 s during the early load, and a blink as soon as the
  LED driver itself is loaded): **no blink at all**, and the phone needed **three buttons** to force
  a restart instead of a long press on Power alone (the maintainer).
- Reading: the long-press reset is set up by the PMIC power-key driver (`qpnp-power-on`, number 91
  of 123), the LED driver is number 88, the reboot-reason driver number 78; all three sit on the
  PMIC bus, which appears only when `spmi-pmic-arb` (number **102**) is loaded. So the boot never
  got that far: the early module load stalls (or the kernel stops) before it.
- Correction: the early load came from the watchdog idea, which was built on the RAM boots, and
  those never ran our ramdisk. **The plain Halium flow (UBports' order) was never tried from a
  flashed `init_boot`.** Next: `boot-plain-kmsglog.img` (`giuliac.kmsglog giuliac.nowdt`): no
  early module load, only the background log copy (it now waits up to 5 minutes for userdata).
  The log is then read from crDroid's recovery, with crDroid's `boot` flashed back for that boot
  (the recovery uses `boot`'s kernel).

### The plain Halium flow boots Ubuntu Touch (2026-11-25, 22:27)

`boot-plain-kmsglog.img` (`giuliac.kmsglog giuliac.nowdt`: no early module load) with
`init_boot` `3d6295e3...`: the logo stayed, and **Power alone** restarted the phone (the PMIC
drivers came up this time). Read back from crDroid's recovery (crDroid's `boot` and `init_boot`
flashed for that: the bootloader takes the ramdisk from `init_boot` for recovery boots too; with
ours there, a recovery boot ran the Halium ramdisk's failure handler, which brought up USB
networking at 192.168.2.15 by loading `modules.load.recovery`, but its telnet did not hold).
- The log copy (`backups/logs/2026-11-25-2227-plain-kmsglog.txt`): by **2.3 s** the Halium script
  had loaded the modules, found userdata, mounted `ubuntu.img` and the Android 16 image
  ("API level 36", "boot mode: halium", "Normal boot"). The copy stops at `switch_root`, when the
  initramfs deletes its own files (the logger's BusyBox can no longer start commands): expected.
- The journal on userdata (`backups/logs/2026-11-25-2227-plain-varlog/`, boot 0): **systemd ran for
  17 minutes**; `lxc-android-config` started the container at 3.5 s; lightdm started Mir 1.8 with
  the `android2` platform (the display is stage 3).
- So **my early module load was what stalled the earlier flashed boots**; it is now opt-in.
- Blocker 1: the container's init skipped our overlay `vndservicemanager.rc` and the gadget HAL
  `.rc`: "Skipping insecure file". Android's init refuses config files writable by group or others;
  the overlay files went into the image as 0664 (this computer's umask). The Pixel 6a port's build
  forces `go-w` for this. Fix: `tools/build-rootfs.sh` writes the overlay files without group and
  other write bits.
- Blocker 2, USB: usb-moded ran but reported "connection type 'Unknown' ... assuming
  disconnected", so it never enabled the gadget; and `msm-dwc3 a600000.ssusb` could not find its
  high-speed PHY ("unable to get hsphy device"), whose driver (`phy-msm-snps-eusb2`, with the
  eUSB2 repeater) is a second-stage `vendor_dlkm` module. `vendor_dlkm` was mounted at
  `/android/vendor_dlkm`, but nothing in the journal shows `/vendor/bin/vendor_modprobe.sh` (the
  vendor's loader of those modules) running in the container.
- Under that boot's failure handler (the recovery boot), Power alone did not restart the phone (the
  maintainer).

### What the vendor does with its second-stage modules, and the fixes

With `erofs-utils` (installed by the maintainer) the stage 0 `vendor_a` copy can be read:
`/vendor/etc/init/hw/init.qti.kernel.rc` starts `gki.modprobe` (`system_dlkm_modprobe.sh`) and
`vendor.modprobe` (`vendor_modprobe.sh`, which modprobes `vendor_dlkm`'s `modules.load` in parallel
and sets `vendor.all.modules.ready=1`) on `early-init`. In the plain boot's journal both ran in the
container (4.15 s and 4.28 s, ready at 5.88 s); the eUSB2 repeater reported "status:OK" and
**`msm-dwc3 a600000.ssusb` reached "peripheral state" at 9.44 s**: the USB hardware came up. The
earlier "unable to get hsphy device" lines were only its probe waiting for the PHY.

usb-moded started at 7.8 s, before the controller and before the ADSP (which reports the cable type
through `pmic_glink`; it booted at 6.7 s) had settled, read "Unknown" from
`/sys/class/power_supply/usb` and never re-evaluated. Its configurator had also failed once at 6.1 s,
writing the gadget's UDC before the controller existed.

Fixes (images `init_boot.img` `3fad2651...`, `userdata-ut.img` `5fca0149...`, `ubuntu.img`
`e1269198...`; `boot-debug.img` `bcc0da0c...` unchanged):
- `tools/build-rootfs.sh` writes overlay files with `--mode=go-w`, and its checks now fail on any
  group- or other-writable overlay file (the two `.rc` files are 0644 in the image).
- usb-moded: `USB_MODED_HW_ADAPTATION_ARGS="--fallback"` (connect on any voltage on the charger
  input; devel images add `--debug`), `gadget_udc_device = a600000.dwc3` (as stone), and a
  drop-in that waits up to 30 s for `/sys/class/udc/a600000.dwc3` before the configurator.
- `giuliac-early`'s module load is opt-in (`giuliac.earlyload`; `giuliac.usbdisk` turns it on).

### First boot into Lomiri (2026-11-25, 23:00)

Flashed with the maintainer's OK: `userdata-ut.img` `5fca0149...` (80 s, then 200 s of the
bootloader finishing the write before it accepted the next command), `init_boot_a` `3fad2651...`,
`boot_a` `boot-debug.img`. **The phone booted into Ubuntu Touch: Lomiri drew the first-start
wizard's language page** (the maintainer). The display stack (Mir's Android platform on the
composer3 vendor) works without further changes.
- **The touchscreen does not respond** (the maintainer): next to look at, from a shell.
- **No USB device at all**: our `90-device-specific-config.ini` sets `mode=charging_only`, and
  usb-moded's rescue mode (USB networking and ssh) ends when lightdm starts; with no password set
  yet, UBports' `force-adb` service also keeps adb off. UBports' porter switch is a marker file:
  `/userdata/.force-ssh` (developer_mode) or `/userdata/.force-adb`. The devel userdata image now
  carries `.force-ssh` (`userdata-ut.img` `f5ecec17...`, `ubuntu.img` `6ca7168c...`).

### The second Lomiri boot's journal: USB and touch causes

Read through crDroid's recovery as before (`backups/logs/2026-11-25-2313-lomiri-varlog/`). The
maintainer's replug produced no USB event at all on the computer (the stone replug trick needs a
device to re-enumerate; here none was bound).
- **USB:** with the configurator now waiting for the controller (until about 9 s), the vendor's
  `/vendor/etc/init/hw/init.qcom.usb.rc` got there first: on `zygote-start` (5.68 s) it builds the
  Android gadget `g1/configs/b.1`, and the configurator's `mkdir g1/configs/c.1` failed with
  EBUSY. usb-moded failed five times in 1.7 s and systemd stopped restarting it. stone met the
  same and replaced that file with an empty one in the Halium overlay; done here too
  (`usr/share/halium-overlay/vendor/etc/init/hw/init.qcom.usb.rc`). Also taken from stone: the
  `adbd` drop-in that waits for the FunctionFS endpoints before usb-moded binds the UDC
  (`zz-giuliac-ffs-ready.conf`).
- **Touch:** the hardware works. The chip (`S3910PA0B0-15.2`, application firmware) was found, the
  input device `touchpanel` (`event6`) registered, and OnePlus' host-based touch daemon (in
  `/odm`, "giulia.v1.3.15") ran in the container and kept talking to the chip. But the compositor's
  libinput rejected the device: "kernel bug: device has min == max on ABS_PROFILE". halium-gki's
  `generate-libinput-quirks` (made for exactly this OnePlus/OPPO driver habit) disabled
  `ABS_PRESSURE`, `ABS_MT_WIDTH_MAJOR` and `ABS_MT_PRESSURE`, but checks only six axes and misses
  `ABS_PROFILE`. Our copy (overlay, after halium-gki's) checks every absolute axis as libinput's
  `evdev_reject_device()` does, except the position axes.
- Images: `userdata-ut.img` `d5596a76...`, `ubuntu.img` `41b20347...`; `init_boot.img` and
  `boot-debug.img` unchanged.

### Third Lomiri boot (23:31): USB bound, touch still rejected

Images `userdata-ut.img` `d5596a76...` with the boot images: the phone showed up on the computer
as `04b9:0afe` "OnePlus Ace 5" (usb-moded's charging-only gadget, with an empty mass-storage LUN)
at 23:31:57: the gadget conflict is gone. Touch still dead. Journal read through the recovery cycle
(`backups/logs/2026-11-25-2331-lomiri2-varlog/`):
- **Touch:** the fixed generator disabled `ABS_PROFILE` too, but libinput then rejected the device
  for "min == max on (null)": an axis without a name. OnePlus' `synaptics_hbp/syna_tcm2.h`
  defines `ABS_TOUCH_COST_TIME_KERNEL/ALGO/DAEMON` as axes 0x21-0x23 (timing statistics; 0x21
  is the number of `ABS_PROFILE`); 0x22 and 0x23 have no name, so no quirk can name them. The
  generator now scans every axis number and, for each with min == max, sets max = min + 1 with
  `EVIOCSABS` (root may change an axis' range at run time; `0x401845e2` for axis 0x22 matches the
  kernel's `_IOW('E', 0xc0 + abs, struct input_absinfo)`). The named ones are still also
  disabled by the quirk.
- **USB:** usb-moded now saw the cable right ("online=1 type=USB", `pc_connected`) and tried
  developer_mode (rescue), but "Matching mode developer_mode was not found": it reported only
  `diag_mode` and had found no mode or appsync files. It was in **diag mode**: the devel image's
  `--debug` was taken as `-d` (diag), not `-D` (debug). My mistake; the options are now short
  (`-f`, and `-D` in devel). `force-adb` and `usb-rescue-mode-off` never ran.
- Images: `userdata-ut.img` `a4316424...`, `ubuntu.img` `d3300a78...`.

### Fourth Lomiri boot (2026-11-25, 23:55): the system is usable

Images `userdata-ut.img` `a4316424...`, `init_boot.img` `3fad2651...`, `boot-debug.img`:
- USB networking came up 14 s after the reboot (`1209:0004` RNDIS, the computer got 10.15.19.5);
  ssh with the build's key on `10.15.19.82:8022` (usb-moded's developer_mode); later adb.
- The quirk generator fixed the touchpanel's ranges (axes 0x22, 0x23, `ABS_MT_WIDTH_MAJOR`,
  `ABS_MT_PRESSURE` set to 0..1) and Lomiri added `touchpanel` as a touchscreen.
- Working (the maintainer): boot, **touch**, GPU acceleration, the display at 120 Hz (no 60/120 Hz
  switch yet; stone has one), sound from the speaker, **front and rear cameras**, power and volume
  keys, adb, charging. Checked over adb: Wi-Fi connected (`wlan0`, 10.0.0.100); the vendor composer
  and `vndservicemanager` running; `vendor.all.modules.ready=1`.
- Not working (the maintainer): baseband (no IMEI in Settings), Bluetooth, haptics. Failed units:
  `apparmor`, `biometryd`, `console-setup`, `dpkg-db-backup`, `logrotate`.
- Not yet checked: ssh over Wi-Fi. `sshd` is off on Ubuntu Touch until it is switched on
  (`ssh.socket` inactive; ports 22 and 8022 closed on `wlan0`).

### ssh over Wi-Fi, and touch lost after a cold boot (2026-11-26)

- `android-gadget-service` is gone on 24.04: ssh is plain systemd (`ssh-property-migration` only
  turns the old property into `systemctl enable ssh.service`). The maintainer ran
  `sudo systemctl enable --now ssh`.
- The key was refused on port 22: `/etc/ssh/authorized_keys.d` was `drwxrwxr-x`, and sshd's
  StrictModes refuses a key file under a group-writable directory (usb-moded's own sshd on 8022
  runs with relaxed options, so it had worked there). `tar` had created the directory with this
  computer's umask 002; `tools/build-rootfs.sh` now extracts the overlays under `umask 022`
  (eight overlay directories checked: 0755). On the phone the maintainer ran
  `sudo chmod 755 /etc/ssh/authorized_keys.d` (`/etc/ssh` is a persistent path, copied from the
  image only on the first boot). Then **ssh over Wi-Fi worked** (`phablet@10.0.0.100`).
- **After a cold boot touch was dead again.** halium-gki's `generate-libinput-quirks.service` runs
  only once (`ConditionPathExists=!/etc/libinput/local-overrides.quirks`), and the `EVIOCSABS`
  range fix lives in the kernel, so it is lost at every power-off; only the quirk for the named
  axes stays. The fix moved to a udev rule run each time the touchpanel appears (about 5 s, before
  the compositor at about 14 s): `usr/lib/udev/rules.d/70-giuliac-touchpanel.rules` with
  `usr/libexec/giuliac/fix-abs-ranges` (ioctl numbers checked against the kernel's: EVIOCSABS 0x22
  `0x401845e2`, EVIOCGABS 0x22 `0x80184562`, EVIOCGBIT(EV_ABS) `0x80084523`).
- Live, without reflashing: the maintainer ran `fix-abs-ranges /dev/input/event6` and restarted
  lightdm (axes 0x18, 0x21, 0x22, 0x23, 0x32, 0x3a set to 0..1; touch back), then
  `tools/phone-debug/install-touch-fix.sh` puts the same rule and script into
  `/etc/udev/rules.d` (persistent), as `69-giuliac-touchpanel-live.rules`.
- The phone dropped off Wi-Fi with the screen off ("No route to host"): to look at (suspend or Wi-Fi
  power saving).
- No adb: `.force-ssh` selects `developer_mode`, which is USB networking and ssh only. adb needs
  `charging_only_adb`, or `rndis_adb` for both.
- Noticed: userdata was **not** grown (7.8 GB filesystem on a 235 GB partition).
  `resize_userdata_if_needed` in halium-gki's script only knows `/dev/mmcblk*` and `/dev/disk*`
  paths; here userdata is `/dev/sda15` (UFS), so it never resizes. To fix in our ramdisk overlay.

### Stage 2 done (2026-11-26)

- The live rule's first version passed `/dev/%k` (`/dev/event6`; `%k` is only the kernel name):
  "Process '... /dev/event6' failed with exit code 1". Both rules now pass `$devnode`. The
  maintainer re-ran the installer and replayed the event (`udevadm trigger --action=add
  --sysname-match=event6`) and restarted lightdm: touch worked.
- **Cold boot: touch works on the lock screen** (the maintainer); the touchpanel appeared at 5.0 s
  with no rule failure, Lomiri added it at 15.1 s; **ssh over Wi-Fi** (`phablet@10.0.0.100`) less
  than a minute after power-on, also after the cold boot before. The stage's goal is met.
- usb-moded's USB ssh (port 8022) was gone in the later boots: to look at with the USB mode change
  below.
- Current images: `ubuntu.img` `ff2ea94e...`, `userdata-ut.img` `37c7b0db...` (both rules with
  `$devnode`; not flashed: the phone has the live install), `init_boot.img` `3fad2651...`,
  `boot-debug.img` `bcc0da0c...` (flashed to `boot_a`; the plain `boot.img` `29bde690...` drops the
  debug command line).

Left for later stages (from the maintainer's list and this stage's notes):
- Stage 3 (display): the 60/120 Hz switch (stone has one); the Wi-Fi drop with the screen off.
- Stage 4 (hardware): baseband (no IMEI), Bluetooth, haptics, sound beyond the speaker,
  `biometryd` and `apparmor.service` failing.
- Port housekeeping: nothing left. (Done since: rescue mode off, userdata grown, the `giuliac_dev`
  USB mode with networking, ssh on 8022 and adb, the plain `boot.img` on `boot_a`, the live
  `/etc/udev/rules.d` copy removed, the A/B boot marked successful at every boot.)

### Housekeeping added to stage 2 (2026-11-26)

The maintainer added two items to this stage.

**1. Grow userdata.** `mountroot` resolves userdata with `readlink -f` (here `/dev/sda15`), and
`resize_userdata_if_needed` took the partition size only for `/dev/mmcblk*` and `/dev/disk*`
paths: for `/dev/sd*` the size stayed empty and nothing was resized (7.8 GB filesystem on the
235 GB partition). `ramdisk-patches/0001-halium-resize-userdata-on-any-block-device.patch` takes
it from `/proc/partitions` by device name instead (tested against stage 0's copy: `sda15` gives
229,603,444 KiB and `sda1` does not match it). `tools/make-halium-images.sh` copies halium-gki's
`scripts/halium`, applies `ramdisk-patches/*.patch` and puts it in the last ramdisk archive.
`init_boot.img` `41a48e35...` (6,590,464 bytes). The resize runs offline in the initramfs, with
its e2fsprogs 1.43.4, before userdata is mounted: flashing `init_boot_a` alone is enough, and the
data stays.

**2. USB: networking, ssh on 8022 and adb together.** What was seen:
- `.force-ssh` selects `developer_mode`: USB networking at 10.15.19.82, usb-moded's DHCP server and
  the rescue `sshd` on 10.15.19.82:8022 (`usb-moded-ssh.service`, started by
  `run/developer_mode-ssh.ini`), but no adb.
- `rndis_adb` has networking and adb, but leaves the address to NetworkManager's tethering
  (`network = 0`, `usb-moded-tethering.service`): no 10.15.19.82, so the 8022 sshd cannot bind.
- Port 8022 was missing in some boots: `force-adb` makes a single `set_mode`, and usb-moded refuses
  it while busy ("GDBus.Error ... set_mode" at 7.99 s in the boot after the touch fix); whether 8022 came up
  then depended on rescue mode happening to be in `developer_mode` (stone saw the same refusal).
- The phone's Wi-Fi lease changed (10.0.0.113 now; 10.0.0.100 is another device on that network).

What was done (devel overlay only):
- A mode of our own, `giuliac_dev` (`etc/usb-moded/dyn-modes/giuliac_dev.ini.in`, rendered by the
  configurator like UBports' modes, and its symlink into `/run/ubports-usb-moded-conf`):
  `developer_mode` plus adb (`sysfs_value = rndis,adb`, `network = 1`, `dhcp_server = 1`), with
  app-sync files for `usb-moded-udhcpd`, `usb-moded-ssh` and `adbd` (`systemd_wait`, as
  `rndis_adb-adbd.ini`); `91-giuliac-devel.ini` adds it to the whitelist.
- `giuliac-usb-dev.service` (wanted by `usb-rescue-mode-off.service`, after `force-adb.service`,
  only when `/userdata/.giuliac-usb-dev` exists) runs `usr/libexec/giuliac/usb-dev-mode`, which
  sets `giuliac_dev` and retries for up to 30 s until usb-moded reports it.
- The devel userdata image carries `.giuliac-usb-dev` instead of `.force-ssh`.
- `tools/build-rootfs.sh`'s checks compare symlinks by target (and skip their mode).
- Images: `ubuntu.img` `0f6bafd2...`, `userdata-ut.img` `0d8f404c...`.

To bring both to the phone without wiping it: flash `init_boot_a` (grows userdata), then
`tools/update-rootfs.sh` copies the new `ubuntu.img` next to the old one (over ssh, checked by
SHA-256) and writes `/home/phablet/giuliac-install-rootfs.sh`, which the maintainer runs with sudo:
it renames it over `/userdata/ubuntu.img` (through `/userdata/user-data/phablet`, the same
directory as `/home/phablet` but on the same mount as the target, so the rename is not a 6 GiB
copy), sets `.giuliac-usb-dev`, removes `.force-ssh` and the live touch rule (the image has its
own), then a reboot.

Run 2026-11-26:
- 09:37, with the maintainer's OK: `fastboot flash init_boot_a out/images/init_boot.img`
  (`41a48e35...`), reboot. **userdata grown**: "resized userdata filesystem to fill /dev/sda15" at
  2.98 s (the check and resize together took about a second); `df`: 216 GiB, 202 GiB free. The
  phone's data stayed.
- `tools/update-rootfs.sh` over USB (10.15.19.82:8022): 6 GiB in 1 min 19 s (gzip -1 on the
  way), SHA-256 `0f6bafd2...` checked on the phone; `/home/phablet/giuliac-install-rootfs.sh`
  written.
- 09:54, the maintainer ran `sudo sh /home/phablet/giuliac-install-rootfs.sh` and rebooted:
  **the phone stopped in fastboot at every boot.** `fastboot getvar all`:
  `slot-retry-count:a:0`, `slot-unbootable:a:yes`, `slot-successful:a:no`. This is A/B boot
  accounting, not the new image: the bootloader counts down a retry counter on every boot of a
  slot not marked successful, and at 0 marks it unbootable, tries slot `_b` (no system) and stops
  in fastboot. Android marks the boot successful through the boot-control HAL once it is up;
  Ubuntu Touch never did, and each `fastboot flash` of the boot partitions had probably reset the
  counter (stone's notes have nothing on it). It ran out at this reboot.
- Also found: `boot_a` still carried `giuliac.kmsglog`, whose copy goes to the last 64 MiB of the
  partition. That was outside the filesystem; **since the resize it is inside**, and the 09:54 boot
  wrote there once (at most about 260 KiB). `ubuntu.img`'s highest block is 54,575,103 and the area
  starts at 57,384,477, so the system image is clear; whether another file owns blocks there needs
  `debugfs` as root (`/home/phablet/giuliac-checks.sh`).
- 09:59, with the maintainer's OK: `fastboot set_active a` (retry count back to 7, unbootable
  cleared), `fastboot flash boot_a out/images/boot.img` (the plain kernel, `29bde690...`),
  `fastboot reboot`. **The new image runs**: USB `1209:0005` with `adb devices` listing the phone,
  ssh on 10.15.19.82:8022, usb-moded in `giuliac_dev` (set on the 3rd try by
  `giuliac-usb-dev.service`), `.force-ssh` and the live touch rule gone, touch working through the
  image's own udev rule, no debug options on the kernel command line.
- The fix for the retry counter: `giuliac-boot-successful.service` (wanted by `graphical.target`,
  after lightdm) runs `usr/libexec/giuliac/mark-boot-successful`, which waits for the vendor's
  boot-control HAL (`vendor.boot-qti`, running in the container) and runs the Halium image's
  `/system/bin/bootctl mark-boot-successful` through `lxc-attach`. To be tried by hand first
  (`/home/phablet/giuliac-checks.sh`). Until it is in the image, `fastboot set_active a` is the way
  out if the counter runs out again.
- `giuliac-checks.sh`, run by the maintainer with sudo: **0 of the 128 blocks** at the start of the
  old log area are in use (nothing was hit). `bootctl hal-info`:
  `android.hardware.boot@aidl::IBootControl`; current slot 0; marked successful 0, then
  `mark-boot-successful`, then 1: the HAL works from the container.
- Image with `giuliac-boot-successful.service`: `ubuntu.img` `521f9582...`, `userdata-ut.img`
  `0ec34268...`; sent with `tools/update-rootfs.sh` (checksum checked on the phone).
- The maintainer installed it and rebooted: `giuliac-boot-successful.service` logged "slot 0 marked
  successful: 1" at 7.6 s on its own; `giuliac-usb-dev.service` set `giuliac_dev` (3rd try) at
  10.1 s; adb listed, 10.15.19.82:8022 open; touch added through the image's rule.

**Both housekeeping items done (2026-11-26)**, plus the A/B boot marking they ran into. Updating the
phone's system image without wiping it now works (`tools/update-rootfs.sh`), which is how the port
is updated from here on.

### Rescue mode off, and stage 2 closed (2026-11-26)

- `USB_MODED_ARGS=` in `etc/default/usb-moded.d/giuliac.conf`, as on stone (an
  `EnvironmentFile=` overrides the unit's `Environment=USB_MODED_ARGS=-r`; UBports'
  `device-specific-config.conf` names the same switch). `/etc/default/usb-moded.d` comes from the
  image (only `/etc/default/ufw` is a persistent mount there). `ubuntu.img` `667af685...`,
  `userdata-ut.img` `f2078ac9...`, installed with `tools/update-rootfs.sh`.
- Cold boot (the maintainer): touch works. usb-moded runs as
  `usb_moded --systemd --force-syslog -f -D` (no `-r`): `charging_only` at 7.82 s, then
  `giuliac_dev` at 7.88 s, set on the **first** try (with rescue mode gone usb-moded was not busy);
  the boot marked successful at 7.47 s; adb listed; 10.15.19.82:8022 open; ssh over Wi-Fi
  (`phablet@10.0.0.113`) a minute after power-on.

**Stage 2 is closed.** Its goal (a shell over Wi-Fi after a cold boot, the vendor services
running) and the items added to it (userdata grown, USB with networking, ssh and adb, rescue
mode off) are met, with the A/B boot marking found on the way.

## Events

- 2026-11-25: S1 (A) and S2 (RAM boot) decided. Inputs fetched; overlay written; images built:
  `userdata-ut.img` `3f979afb...`, `ubuntu.img` `d07e2a9c...`, `boot-ram.img` `dde4b310...`.
  Waiting for the OK for item 4.
- 2026-11-25, 21:00: OK given; userdata flashed, RAM boot: reset loop (item 4a). pstore empty,
  userdata never mounted. Watchdog loader written; second RAM boot to run.

## Risks

1. **Android 16 vendor services** on this Qualcomm vendor may need fixes the Pixel did not
   (different HAL names, Qualcomm's own services such as `qseecom`, `pd-mapper`, the display
   config service).
2. **The Pixel 9 port's `vndservicemanager`** was built for Google's vendor; it must find its
   libraries in this vendor. If not, build it from AOSP 16 with Halium's patch.
3. **libhybris from 26.04 on a 24.04 root filesystem**: works on the Pixel 6a; check its library
   dependencies here.
4. **First boot time**: e2fsck and resize of a 235 GB userdata on the first boot.

## Sources

- The Pixel 6a port: https://github.com/logicalangel/ubuntu-touch-bluejay (`build.sh`,
  `make-flashable.sh`, `docs/porting-notes.md`, `overlay/`; commit `91489c4`)
- halium-gki: https://gitlab.com/ubports/porting/community-ports/android12/generic/halium-gki
  (`ramdisk-overlay/scripts/halium`: `identify_file_layout`, `resize_userdata_if_needed`)
- UBports CI: https://ci.ubports.com/job/ubuntu-touch-rootfs/ and the `generic_arm64` Halium jobs
- The Pixel 9 port: https://gitlab.com/ubports/porting/community-ports/android16/google-pixel-9/google-zumapro
- libhybris with TLSDESC: https://gitlab.com/ubports/development/core/packaging/libhybris/-/merge_requests/65
