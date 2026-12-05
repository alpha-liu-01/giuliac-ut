# Stage 5: daily use and release

Started 2026-12-03, for the first public alpha ([roadmap.md](roadmap.md), stage 5). Each item gets
its own dated section, as in the other stages.

Rules (roadmap D7): nothing is written to the phone without the maintainer's OK at that moment;
hardware values stay at the vendor's.

## Debugging features before the first public alpha (2026-12-03)

The maintainer: check whether debugging features that are of no use to users, or are harmful to
them, are still in the images, and build the public release with them off. Development images
keep what is still useful.

### How it was checked

- In the repository: every file of `overlay/` (in both variants), `overlay-devel/` (development
  images only), `ramdisk-overlay/` and `ramdisk-patches/`, `deviceinfo`, the boot image script, the
  log lines that the port's patches to Xwayland, Mir and qtmir add, and how each rebuilt program is
  compiled.
- On the phone, reading only (development image `8bdc2a4e...`, up 3 h 50 min): journal lines per
  program, listening network sockets, the Android container's build properties and daemons, the
  port's systemd units, and the boot partitions compared with `out/images/`.

An earlier pass, before the performance work, already took the kernel log out of the journal and
usb-moded's debug log out of development images ([stage4-hardware.md](stage4-hardware.md),
"Before stage 3: debugging turned down").

### What was found

| Item | Where it comes from | Release image | Why |
| --- | --- | --- | --- |
| adb without authorization (`ADBD_SECURE=0`) | `overlay-devel/.../default/adbd` | off: the root filesystem's `ADBD_SECURE=1` | with it, anyone with a USB cable gets a shell, passcode or not |
| sudo without the passcode | `overlay-devel/.../sudoers.d/90-giuliac-devel` | off | with it, any program running as `phablet` could become root |
| The development USB mode `giuliac_dev` (USB networking at 10.15.19.82, ssh on port 8022 and adb, chosen at every boot) | `overlay-devel/` (usb-moded's mode files, `giuliac-usb-dev.service`) and the `/userdata/.giuliac-usb-dev` flag in `userdata-ut.img` | off: USB is "charging only" at boot, and adb and ssh come from System Settings' developer mode, as on UBports' other ports | it opens a shell over USB on every boot |
| The build computer's ssh key in `/etc/ssh/authorized_keys.d/phablet`, and sshd reading that directory | `tools/build-rootfs.sh` and `overlay-devel/.../sshd_config.d/50-giuliac-devel.conf` | off | the maintainer's key would open every user's phone |
| sshd on port 22 on every interface, Wi-Fi included | `systemctl enable ssh.service`, run by hand in stage 2 (2026-11-26; [stage2-rootfs.md](stage2-rootfs.md)); the link is on userdata (`/userdata/system-data/etc/systemd/system`), not in any image | not there: a flashed release `userdata-ut.img` starts without it | |
| The ramdisk's debug boots: `giuliac.kmsglog` (the kernel log copied to the end of userdata), `giuliac.usbdisk` (logs and userdata as read-only USB disks), `giuliac.beacon` (flashlight blinks), `giuliac.hold`, `giuliac.earlyload` | `ramdisk-overlay/scripts/` | kept in `init_boot.img`, inactive | they run only when those words are on the kernel command line. `boot.img` has an empty one; the phone's `/proc/cmdline` has none of them. Changing the command line needs an unlocked bootloader and `fastboot`, which can boot anything anyway. A separate release `init_boot.img` would be a second ramdisk to test on the phone, for no change in behaviour |
| The debug boot images (`boot-debug.img`, `boot-usbdisk.img`, `boot-ram*.img`) | `tools/make-halium-images.sh` and older tests in `out/images/` | not in the release set | |
| Log lines that the port's patches add: Xwayland's "scaling window" lines, glamor's backend lines at start, Mir's opaque buffers and Xwayland outputs lines, two qtmir warnings | `tools/xwayland`, `tools/mir1`, `tools/qtmir` | kept | one line per event (a window scaled, Lomiri turned), not per frame. On the phone: about 2,000 system journal lines in 3 h 50 min; Lomiri's 7,175 lines are UBports' own (Mir's display configuration, qtmir's sessions), from the day's tests (rotations, X11 windows, app starts) |
| The Android system image is a `userdebug` build (`ro.debuggable=1`), with `logd`, `traced`, `traced_probes` and `tombstoned` running | Halium 16's system image, as on every Halium port | unchanged | no Android adbd runs (`persist.sys.usb.config` is `none`). Changing it would mean building Halium's system image |
| Kernel debug options | GKI's and the vendor's configuration | unchanged | the costly ones are off on the vendor's command line (stage 4) |
| The rebuilt programs (Xwayland, Mir, qtmir, the Qt platform plugins, Qt WebEngine, upowerd, biometryd and the others in `overlay/`) | `tools/*/build.sh` | unchanged | all stripped, built with Debian's packaging flags (`-O2` and hardening), as the packages they replace |

Also read and not debugging features: the udev rules (the raw HID node only for game controller
drivers, `/dev/rfkill` writable by root only), the D-Bus services (run by root; any local user may
make only bounded requests), the Halium overlay's vendor files (the vendor's own `debug.*`
properties in `init.qcom.early_boot.sh`). Not part of the image: a UTDeck `Xvfb` and Steam in
`/home/phablet`.

So everything that is a debugging feature and a risk for users was already in `overlay-devel/`,
which release images do not get. What was missing is a release build that had ever been made,
and a guard against sending one to the development phone by mistake.

### Changes

- `tools/build-rootfs.sh`:
  - A release build writes to `out/rootfs-release/`, not `out/rootfs/`. `tools/update-rootfs.sh`
    sends `out/rootfs/ubuntu.img`, so it can never send a release image to the development phone,
    which would then lose sudo without the passcode and the development USB mode.
  - After a release build it reads the image back and stops if any file of `overlay-devel/` is
    in it with the development content. A file that the root filesystem also has (`/etc/default/adbd`)
    may be there with the root filesystem's own content. It also checks that the ssh key, the
    sudoers file and `giuliac-usb-dev.service` are absent.
  - The header listed "kernel messages in the journal" as a development file. That was removed on
    2026-11-27; it now lists what `overlay-devel/` holds.

### The release set

Built with `sh tools/build-rootfs.sh release` (4 min; log `out/build-rootfs-release.log`).

| File | SHA-256 | Flashed to |
| --- | --- | --- |
| `out/images/boot.img` | `29bde69033f95d01ab4ca2fe7421558c7769d8aad4f9ba2ed4b36ece79e81e2e` | `boot_a` |
| `out/images/init_boot.img` | `41a48e35c3b7f0872baadd16d84bc02708ceb82ff64a884c17215ca444394362` | `init_boot_a` |
| `out/rootfs-release/userdata-ut.img` (8 GiB, with `ubuntu.img` at its root) | `95bdf4b6d5422704faae419cd6dec7d73b784708ce470deafb9d2d36a4aa05d5` | `userdata` (this erases the user's data) |
| `out/rootfs-release/ubuntu.img` (6 GiB, inside the one above) | `81e87a7b31c3916088f2c44d5134d06972bdcafd1a9cfd780e346f7936a474bd` | |

- `boot.img` and `init_boot.img` are the ones on the phone: the first bytes of `boot_a` and
  `init_boot_a`, as many as each image has, read on the phone with the same SHA-256. They are the
  same for both variants. The vendor's other partitions stay crDroid 12.12's, as in stage 0.
- The image is development image `8bdc2a4e...` without the development files: the same
  Xwayland (`91156847...`), Mir (`f83c989f...`) and qtmir (`735ab781...`), read from both images.
- Read back from the release image: `/etc/default/adbd` has `ADBD_SECURE=1`, `/etc/sudoers.d/`
  holds only its README, `/etc/ssh/sshd_config.d/` only `50-lxc-android-config.conf`, there is
  no `/etc/ssh/authorized_keys.d`, and the root of `userdata-ut.img` holds `lost+found` and
  `ubuntu.img` only (no `.giuliac-usb-dev`).
- The new check, run by hand on the development image: it finds all 10 files of
  `overlay-devel/`, so it does catch them.

Not tested yet: this image has not been booted. Flashing it erases userdata, so it needs the
maintainer's OK, and the development image (`out/rootfs/`, sent with `tools/update-rootfs.sh`)
afterwards to get back the development setup. To check on that boot:
- the first boot grows userdata and reaches Lomiri's first-run wizard;
- USB is in MTP mode (stage 4, item 18, added on 2026-12-04), with no network, no ssh and no adb;
- System Settings' developer mode, after a passcode is set, turns adb on, and adb asks the
  computer to be authorized;
- `sudo` asks for the passcode;
- the failed units and the journal look as on the development image (`console-setup` only).

Still open for stage 5 (roadmap): published install instructions (the `fastboot` steps above, the
firmware the port expects, crDroid 12.12 on ColorOS 16), and the rest of stone's release list.

## MTP, found missing before the release (2026-12-04)

The maintainer found MTP missing from the README's limitations; it was fixed in stage 4
([stage4-hardware.md](stage4-hardware.md), item 18): `usb_f_mtp.ko`, loaded before usb-moded, and the
MTP modes allowed again with UBports' default `mtp`. So release images now start USB in MTP mode, not
"charging only" as the audit above says; `mtp-server` shows no files while the phone is locked, as on
UBports' other ports. Nothing development-only is involved: the module and the configuration are in
`overlay/`, and `overlay-devel/`'s whitelist only adds the MTP modes next to `giuliac_dev`.

The release set above (`userdata-ut.img` `95bdf4b6...`) was built before this and has no MTP.

### The release set with MTP (2026-12-04)

Built again with `sh tools/build-rootfs.sh release` (4.5 min; log `out/build-rootfs-release-mtp.log`);
it replaces the set of 2026-12-03.

| File | SHA-256 | Flashed to |
| --- | --- | --- |
| `out/images/boot.img` | `29bde69033f95d01ab4ca2fe7421558c7769d8aad4f9ba2ed4b36ece79e81e2e` | `boot_a` |
| `out/images/init_boot.img` | `41a48e35c3b7f0872baadd16d84bc02708ceb82ff64a884c17215ca444394362` | `init_boot_a` |
| `out/rootfs-release/userdata-ut.img` (8 GiB, with `ubuntu.img` at its root) | `9e97d434378686c5a8b65cade5eae7ca90d42a07877a2c3d214b9fe9cf8b18c7` | `userdata` (this erases the user's data) |
| `out/rootfs-release/ubuntu.img` (6 GiB, inside the one above) | `a13f426677d07c3911dce28bf6fa151034b1bc8b77e9834434ad71fa2e918cd7` | |

- `boot.img` and `init_boot.img` are unchanged: the module is in the root filesystem.
- The build's own check: no development files. Read back from the image: `usb_f_mtp.ko` `8eaf3312...`,
  `giuliac-mtp.service` and its link in `usb-moded.service.wants`, and `90-device-specific-config.ini`
  the same as in development image `9422ecb5...`, which booted on the phone with MTP working; no
  `91-giuliac-devel.ini`; `ADBD_SECURE=1`; `userdata-ut.img` holds `lost+found` and `ubuntu.img` only.
- Not booted yet, like the set before it; the checks listed above still apply, with USB in MTP mode
  and the phone's files shown on a computer only while it is unlocked.

## v0.1.0-alpha.1 published (2026-12-04)

The release set with MTP, published as a GitHub pre-release on the maintainer's request, tag
`v0.1.0-alpha.1` on commit `975a622` (the tree the set was built from). The repository is public
(this log first said private, wrongly), so the release is public too.

- One archive, `giuliac-ut-v0.1.0-alpha.1.tar.xz` (763,925,376 bytes, `xz -9`; SHA-256 `ca538d1c...`,
  also as `giuliac-ut-v0.1.0-alpha.1.tar.xz.sha256`): a folder `giuliac-ut-v0.1.0-alpha.1/` with
  `boot.img`, `init_boot.img`, `userdata-ut.img` and `SHA256SUMS`. The userdata image is stored as a
  plain file, not a sparse one, so that 7-Zip on Windows unpacks it correctly; its zeros cost almost
  nothing compressed.
- Checked before the upload: `xz -t`, and each image unpacked from the archive matched `SHA256SUMS`.
  After it: GitHub's digest of the uploaded archive and a fresh download both `ca538d1c...`.
- The release text says that this release image has not been booted yet.
- `INSTALL.md` now describes the archive (unpack, then check); that edit came after the tag.

## The kernel source repositories (2026-12-04)

The maintainer asked whether the port needs a kernel fork of its own on GitHub. It does, for three
reasons found while checking:

1. **The base commits are gone from LineageOS's branches.** LineageOS has rewritten `lineage-23.2`
   of both trees since they were fetched. The kernel's `3127ab97` (the stock kernel's commit) is no
   longer on its branch: 10 commits of its history (among them "arm64: configs: Disable Qualcomm
   Thermal Limiter" and "PM / freezer: Reduce freeze timeout to 1 second for Android", all of
   2026-07-19) are not in the rewritten branch. `sm8650-modules`'s `9c789e62` is off its branch too
   (2 commits). GitHub still serves both by hash, but only as unreferenced objects, which it may
   drop. `tools/fetch-inputs.sh` fetched them by hash.
2. **The release string was not reproducible.** `tools/fetch-inputs.sh` applied `kernel/patches/`
   with `git am` under its own committer name, which gives other commit hashes than the
   maintainer's branch, and the kernel release string carries the hash (`LOCALVERSION_AUTO`). A
   fresh build would have been `6.1.175-halium-g<another hash>`, not the released
   `6.1.175-halium-g401c752bf56d`.
3. **The release carries GPL binaries.** `boot.img`'s kernel and the four modules in the root
   filesystem are GPL-2.0, so their source must be available to whoever gets the images. A
   public tree, tagged per release, is what UBports ports point to in `deviceinfo_kernel_source`
   (stone's kernel is a fork of crDroid's tree in the same way).

Done, as forks of LineageOS's repositories (public, as all forks of public repositories are):

| Repository | Branch `giuliac-ut` | Tag |
| --- | --- | --- |
| [alpha-liu-01/android_kernel_oneplus_sm8650](https://github.com/alpha-liu-01/android_kernel_oneplus_sm8650) | `401c752bf56d690026346e286333d31cb192eaaf`, the local `giuliac-halium` branch the released kernel was built from, pushed as it is (same hashes) | `v0.1.0-alpha.1` |
| [alpha-liu-01/android_kernel_oneplus_sm8650-modules](https://github.com/alpha-liu-01/android_kernel_oneplus_sm8650-modules) | `9c789e62f8f7f76754ff9db257ab08c4e212a6cc`, unchanged | |

- Checked first: the kernel in the release's `boot.img` is byte for byte `out/kernel`'s `Image`
  (SHA-256 `f4451f4c...`), and `out/kernel` was built from `401c752bf56d` with no changes (the
  release string has no `-dirty`).
- `giuliac-ut` is the default branch of both forks, so their pages show the port's trees.
- Checked after the push: a fresh fetch of both forks at these commits, as
  `tools/fetch-inputs.sh` does it, gives a clean tree with `401c752bf56d` as its short hash (the
  release string's) and `sm8650-modules` at `9c789e62`. 22 of the 23 symlinks resolve; the 23rd,
  `drivers/soc/oplus/power`, is broken in the original tree too, and the build does not use it.
- The kernel repository's release `v0.1.0-alpha.1` describes the tree and how to build it, with the
  full configuration attached (`config-6.1.175-halium-g401c752bf56d`, the `out/kernel/.config` the
  release was built with), so the kernel can be built from public sources alone.
- `tools/fetch-inputs.sh` now fetches both trees from the forks at these commits; the `git am`
  step is gone. `kernel/patches/` stays in this repository as the readable copy of the nine
  commits. A kernel change from now on is a commit on the fork's `giuliac-ut` branch, then
  `git format-patch` into `kernel/patches/` and the new hash in `tools/fetch-inputs.sh`.
- `deviceinfo` now names the fork and branch `giuliac-ut`. `halium-giuliac.config` stays in
  this repository's `kernel/`, outside the tree, as before.
- Not in the kernel repository: the sources of the four external modules (`kernel/ntsync/`,
  `kernel/mtp/`, `kernel/vhci/`, `kernel/bluetooth/`) and the build scripts. They are in this
  repository, which is public, next to the release; the kernel release names them.
