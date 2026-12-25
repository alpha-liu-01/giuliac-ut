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

## v0.1.0-alpha.2 published (2026-12-07)

The maintainer asked for a new release, packaged as v0.1.0-alpha.1 was. Since that release: the
screen capture leak and `adb shell 'command'` fixes (`docs/utcapture-port-items.md`, C1 and C2), adb,
MTP and USB tethering lost until the USB mode is changed (stage 4, item 19), UTDeck's touch controls
for X11 games (P16), `vm.shrink_module` and the background GPU memory (P19, the kernel), and a rootful
Xwayland that is an app's window (P18).

### The release set

Built from commit `725be3d` (the same as `origin/main`) with `sh tools/build-rootfs.sh release`
(5 min; log `out/build-rootfs-release-alpha2.log`). The build's own check: no development files.

| File | SHA-256 | Flashed to |
| --- | --- | --- |
| `out/images/boot.img` | `79d58985fb55bc712ab5e1527bb01d7275aed38495bd3280bf131f0819269980` | `boot_a` |
| `out/images/init_boot.img` | `41a48e35c3b7f0872baadd16d84bc02708ceb82ff64a884c17215ca444394362` | `init_boot_a` |
| `out/rootfs-release/userdata-ut.img` (8 GiB, with `ubuntu.img` at its root) | `4afab83e1d083cda68525119ce6e52a78ffed396013cb9a5daddc863a61818ad` | `userdata` (this erases the user's data) |
| `out/rootfs-release/ubuntu.img` (6 GiB, inside the one above) | `740983a740b162098aadde6b11035e8996031e8cf7e3b18ae85f0d9e7655fbd9` | |

- `boot.img` and `init_boot.img` are the ones on the phone: the first bytes of `boot_a` and
  `init_boot_a`, as many as each image has, read on the phone (reading only) with the same SHA-256.
  The kernel in `boot.img` is byte for byte `out/kernel`'s `Image` (`1374288989d0...`,
  `6.1.175-halium-g101ab54c2109`, no `-dirty`). `init_boot.img` is v0.1.0-alpha.1's.
- Read back from the release image, the same as in development image `d79fc655...` (installed and
  booted clean the same day): Xwayland `590527b3...`, adbd `6ecb71f9...`, `libmir1server.so.53`
  `a78ef364...`, `graphics-android2.so.16` `6191ef13...`, `performance-service.py` `65a778ec...`,
  `usb-recheck.py` `91d7bea8...`.
- The external modules (`ntsync.ko`, `usb_f_mtp.ko`, `hci_vhci.ko`, `bluetooth.ko`) are built for
  `6.1.175-halium-g101ab54c2109`. Against the development image's they differ only in their
  `scmversion` (this repository's commit at the build: `725be3d` here, `db407a2` there), the build ID
  computed over it, and the signature.
- Also read back: `/etc/default/adbd` has `ADBD_SECURE=1`, `/etc/sudoers.d/` holds only its README,
  `/etc/ssh/sshd_config.d/` only `50-lxc-android-config.conf`, there is no
  `/etc/ssh/authorized_keys.d`, and the root of `userdata-ut.img` holds `lost+found` and `ubuntu.img`
  only.

### The archive and the releases

- `giuliac-ut-v0.1.0-alpha.2.tar.xz` (763,975,520 bytes, `xz -9`; SHA-256 `965117582d58...`, also as
  `giuliac-ut-v0.1.0-alpha.2.tar.xz.sha256`), packed as v0.1.0-alpha.1's: a folder
  `giuliac-ut-v0.1.0-alpha.2/` with `boot.img`, `init_boot.img`, `userdata-ut.img` (a plain file, not
  a sparse one) and `SHA256SUMS`, owned by 0:0. Staged in `out/release-staging/`.
- Checked before the upload: `xz -t`, and each file unpacked from the archive matched `SHA256SUMS`.
  After it: GitHub's digest of the uploaded archive and a fresh download both `965117582d58...`.
- The kernel fork's release `v0.1.0-alpha.2` (pre-release, tag on `101ab54c2109`), with the
  configuration attached as `config-6.1.175-halium-g101ab54c2109`. It is byte for byte the one of
  v0.1.0-alpha.1 (`e27ca283...`): the release string comes from the git hash, not the configuration.
- This repository's release `v0.1.0-alpha.2` (pre-release, tag on `725be3d`). Its text lists what is
  new, and says that this release image has not been booted yet. It first said that installing it
  erases the phone also when coming from v0.1.0-alpha.1; corrected on 2026-12-09 (below).
- `INSTALL.md` at the tag still says "for the first public alpha (v0.1.0-alpha.1)" in its first
  line; its steps are the same for this release.

## The licence, and a stray file (2026-12-09)

The maintainer asked for an MIT licence if the dependencies allow it, for the stray file to be removed,
and for `INSTALL.md` to name the new release.

- **The stray file.** Commit `1acafbc` (P16) added a file named `-` at the root of the repository: the
  phone's own `usb_moded` (`9f526143...`, the package's binary), left by the usb-moded rebind test. It
  was never in an image. Removed.
- **What the licence can cover.** Read first: every tracked binary (all 21 are in `NOTICE.md`, apart
  from that file), every patch file, and every file with a copyright header. Found missing from
  `NOTICE.md` and added there, each with the licence of what it changes:
  - `kernel/patches/0009` and `0010` (the maintainer's, on kernel files): GPL-2.0.
  - the ofono-binder-plugin-ext-qti ringback patch: GPL-2.0, the package's licence for its
    `qti_radio_ext` sources (`qti_radio_ext_aidl.c` is not named in its copyright file).
  - the Halium initramfs patch and the initramfs's `ORDER` list with the port's line:
    GPL-3.0-or-later, initramfs-tools-halium's.
- **The licence.** `LICENSE` holds the MIT licence's standard text, copyright alpha-liu-01, so that
  GitHub recognises it. Its scope is in `NOTICE.md`'s first paragraph and in the README: the
  repository is MIT except the files `NOTICE.md` lists, which keep their projects' licences. Nothing
  in the dependencies prevents this: the build scripts, configuration and documents written for the
  port are separate works, and every file taken from or based on a GPL, LGPL, BSD or vendor file stays
  under that file's licence.
- `docs/stage6-port-items-for-giuliac-ut.md` and `docs/utcapture-port-items.md` were written in UTDeck's
  and UTCapture's repositories to be copied in. They were first listed in `NOTICE.md` under those
  projects' licences; the maintainer put them under the MIT licence with the rest.
- **`INSTALL.md`** names v0.1.0-alpha.2, and the README's status line too.

### Updating from v0.1.0-alpha.1 without a wipe (2026-12-09)

The release text first said that v0.1.0-alpha.2 needs a wipe even from v0.1.0-alpha.1, as the kernel
changed. The maintainer: flashing the kernel does not need a wipe (their phone has not been wiped since
Ubuntu Touch was first installed). Only flashing `userdata` erases data; `boot_a` holds the kernel
alone. What `INSTALL.md`'s update lacked was a kernel step and a file to update from:

- **An update archive**, `giuliac-ut-v0.1.0-alpha.2-update.tar.xz` (759,197,352 bytes, `xz -9`; SHA-256
  `b24a4941...`, also as `.sha256`): a folder `giuliac-ut-v0.1.0-alpha.2-update/` with `boot.img`,
  `ubuntu.img` and `SHA256SUMS`. `ubuntu.img` was dumped from the release's `userdata-ut.img` with
  `debugfs` and is byte for byte the build's (`740983a7...`), as a plain file. Checked as the main
  archive: `xz -t`, and each file unpacked from it matched. Added to the release.
- **The order of the steps.** The new `ubuntu.img`'s external modules (`ntsync.ko`, `usb_f_mtp.ko`,
  `hci_vhci.ko`, `bluetooth.ko`) are built for `6.1.175-halium-g101ab54c2109` and do not load on
  v0.1.0-alpha.1's kernel. So `ubuntu.img` goes in place first (the running system keeps the old file
  open), then `sudo poweroff`, the bootloader by Volume down and Power, and `fastboot flash boot_a`;
  the phone never starts the new system on the old kernel. `init_boot.img` is the same in both
  releases.
- **`INSTALL.md`**'s "Updating to a newer release" now describes the update archive, with the kernel
  step when it holds a `boot.img`. The release text has the same steps for v0.1.0-alpha.1, since its
  link to `INSTALL.md` is at the tag, before this change.
- This is how the development phone is updated (a new `ubuntu.img`, then `boot_a` flashed when the
  kernel changes), but these exact steps, with a release image and adb from developer mode, have not
  been run.

## Boot errors (2026-12-09)

The maintainer: go back to the error lines every boot check counts, and fix the ones worth fixing.

### What they are

Read on the phone (read-only), the journal's error lines (`-p err`) of the boot of 2026-12-09 and the
two before: 47, 47 and 49 kinds; 433, 328 and 330 lines. Grouped by where they come from:

| Lines a boot | From | Decision |
| --- | --- | --- |
| about 300 (38 kinds) | systemd-udevd: "Unknown user/group '...', ignoring." for `70-qcom-common.rules` and `70-mtk-common.rules`, halium-gki's Android device rules, which name Android users and groups Ubuntu Touch does not have (camera, nfc, wifi, media, drmrpc and others) | fixed, without changing any device (below) |
| 3 in a quiet boot, 67 in a day of games | `lxc-start` of the Android container: `Unsupported config key "lxc.seccomp"`, at every `lxc-attach` (the port's `mark-boot-successful` and performance service) | fixed |
| 1 or 2 | dnsmasq: "failed to load names from /run/giuliac-mms/mms-hosts.tmp", the port's `mms-route.py` | fixed |
| 1, the only failed unit | `console-setup.service`: setupcon cannot write its cache into the read-only `/etc/console-setup` | fixed |
| 13 | ofono's binder plugin with this modem: `SIM_ERR`, `INTERNAL_ERR`, the facility lock query, EF `6fb7`, `session_read_info` | left: calls, SMS, MMS and data work |
| 2 of the last 8 shutdowns | ofonod `Aborting (signal 11)` while the services stop at shutdown | left for later (UBports' plugin, most likely) |
| 1 | `pam_fscrypt`: "setting groups: operation not permitted" at unlock | left: changing PAM authentication for one line is not worth the risk |
| 1 | systemd-tmpfiles: `/etc/default/locale` on the read-only root | left: Debian's rule against Ubuntu Touch's layout, on every device |
| 0 or 1 | pulseaudio's battery provider when bluetoothd restarts | left |
| 43 that day | `Failed to stop utdeck-steam-stop.timer: Unit ... not loaded` | UTDeck's, for UTDeck's repository |

### The fixes

- **The udev rules.** `70-mtk-common.rules` is not only MediaTek's: it also matches this phone's input,
  DRM, sound, rtc and media nodes, so masking it could change owners. Instead the build writes both
  files again without exactly the assignments udev skips (`tools/udev-rules-known-names.py`, run by
  `tools/build-rootfs.sh` against the root filesystem's own `/etc/passwd` and `/etc/group`, which are
  byte for byte the phone's; extrausers only adds phablet). 60 assignments left out of the qcom file
  and 42 of the MediaTek one; no rule loses all its assignments. Every name left out was checked on
  the phone with `getent`: none is known. So udev does exactly what it did, without the lines.
- **`lxc.seccomp`.** LXC 5.0.3's `lxc-attach` asks the running container for its seccomp profile
  (`fetch_seccomp`); the container has none, so it asks again under the old key `lxc.seccomp`, and the
  container's `lxc-start` logs that key as unsupported. `--elevated-privileges=LSM` skips that step.
  Live test (with the maintainer's OK; a probe run twice in the container, nothing written): the line
  count went up by 1 without the flag and by 0 with it. Uid, groups, capabilities, `NoNewPrivs`,
  `Seccomp` (0), the cgroup (`/.lxc`) and the pid, mount and network namespaces were the same. The
  AppArmor label differs: `unconfined` without the flag, `lxc-attach (unconfined)` with it, Ubuntu's
  profile for `/usr/bin/lxc-attach` (`flags=(unconfined)` with a `userns` rule only), which restricts
  nothing. `bootctl` talks to the boot HAL over binder with that label, so the boot check must show
  the slot marked successful. Both callers changed: `performance-service.py` and
  `mark-boot-successful`.
- **The MMS hosts file.** `mms-route.py` wrote `mms-hosts.tmp` in the folder dnsmasq watches
  (`hostsdir=`), then renamed it; dnsmasq saw the new file and failed to read it after the rename.
  The temporary file is now `.mms-hosts.tmp`: dnsmasq's directory scan and its inotify handler skip
  names that start with a dot (read in dnsmasq's `src/inotify.c` on a GitHub mirror; the official
  site refuses automated requests).
- **console-setup.** `/etc/systemd/system` is bind-mounted from userdata, so a mask in the image would
  not show. A drop-in, `console-setup.service.d/zz-giuliac-read-only-etc.conf`, adds
  `ConditionPathIsReadWrite=/etc/console-setup`: the unit is skipped, not failed. Checked on the phone
  with `systemd-analyze condition`: the condition fails there. Nothing uses the text console's font
  or keymap.

### Image with them

Development image `a22f8553...` (`userdata-ut.img` `2a0a8895...`; 5.5 min, log
`out/build-rootfs-boot-errors.log`). Read back: both rule files as generated (0644), the
`console-setup` drop-in, `.mms-hosts.tmp` in `mms-route.py`, and `--elevated-privileges=LSM` in
`performance-service.py` and `mark-boot-successful`. Sent over Wi-Fi (`10.0.0.113`), checksum checked
on the phone.

### The boot check (image `a22f8553...`, 2026-12-09, boot at 21:33)

Installed by the maintainer, then read on the phone (read-only) at 1 to 2 minutes up:
- **The image's files**, not mounted over: `mms-route.py`, `performance-service.py`,
  `mark-boot-successful` and both rule files with the image's checksums; Xwayland `590527b3...`.
  `ubuntu.img.new` gone. Kernel `6.1.175-halium-g101ab54c2109`.
- **No failed unit.** `console-setup.service`: inactive, its condition not met, result success.
- **The slot.** `giuliac-boot-successful`: "slot 0 marked successful: 1", through `bootctl` with the
  new label. No `lxc.seccomp` line in the journal after its three attaches.
- **udev:** no "Unknown user/group" line.
- **MMS:** `mms-route.py` wrote the hosts file, dnsmasq read it (`read /run/giuliac-mms/mms-hosts`), and
  no `.tmp` line.
- **Error lines:** 8 kinds and 16 lines, against 48, 47 and 49 kinds (437, 328 and 330 lines) the three
  boots before; none new. What is left is the list above that was left on purpose: ofono's SIM
  messages, `enum_devices_reply: no battery detected` (also seen before), `pam_fscrypt` and the
  tmpfiles locale link.
- Otherwise as before: 519 modules with ntsync, `hci_vhci`, `bluetooth` and `usb_f_mtp`; no GPU page
  fault or hang; Wi-Fi and mobile data connected; USB in `giuliac_dev` with the gadget bound;
  `Performance1` version 3.
- Not seen yet in this boot: a game hold of the performance service (three attaches each), and an MMS
  route with carrier names. The next boot checks count the `lxc.seccomp` lines after games.

## v0.1.0-alpha.3 published (2026-12-09)

The maintainer asked for a new release in the same form as v0.1.0-alpha.2, after committing the boot
error fixes (`0346e9e`, the same as `origin/main`). Since v0.1.0-alpha.2: the boot error fixes above,
and the licence.

### The release set

Built with `sh tools/build-rootfs.sh release` (5.5 min; log `out/build-rootfs-release-alpha3.log`). The
build's own check: no development files.

| File | SHA-256 | Flashed to |
| --- | --- | --- |
| `out/images/boot.img` | `79d58985fb55bc712ab5e1527bb01d7275aed38495bd3280bf131f0819269980` | `boot_a` |
| `out/images/init_boot.img` | `41a48e35c3b7f0872baadd16d84bc02708ceb82ff64a884c17215ca444394362` | `init_boot_a` |
| `out/rootfs-release/userdata-ut.img` (8 GiB, with `ubuntu.img` at its root) | `c0b13f314765a0e61641b3d2f885b98f47f391903edf2461de3b163881780c2e` | `userdata` (this erases the user's data) |
| `out/rootfs-release/ubuntu.img` (6 GiB, inside the one above) | `f4dc008d5733e69669dc81d8b80c8d83dab98b5efe68cee4afd8649a25e6c8fc` | |

- `boot.img` and `init_boot.img` are v0.1.0-alpha.2's, and the phone's `boot_a` and `init_boot_a`
  (read only). The kernel build is unchanged (`Image` `1374288989d0...`, configuration `e27ca283...`).
- Read back from the release image, the same as in development image `a22f8553...` (booted clean the
  same day): Xwayland, adbd, `libmir1server.so.53`, `graphics-android2.so.16`,
  `performance-service.py`, `usb-recheck.py`, `mms-route.py`, `mark-boot-successful`, both generated
  udev rule files and the `console-setup` drop-in. `ADBD_SECURE=1`, `/etc/sudoers.d/` only its README,
  `/etc/ssh/sshd_config.d/` only `50-lxc-android-config.conf`, no `/etc/ssh/authorized_keys.d`, and
  `userdata-ut.img` holds `lost+found` and `ubuntu.img` only. The external modules are built for
  `6.1.175-halium-g101ab54c2109` (`scmversion` `g0346e9eff80b`).

### The archives and the releases

- `giuliac-ut-v0.1.0-alpha.3.tar.xz` (763,923,052 bytes; SHA-256 `e2cda0d7...`) and
  `giuliac-ut-v0.1.0-alpha.3-update.tar.xz` (759,155,660 bytes; `d7255f18...`), each with its
  `.sha256`, packed as v0.1.0-alpha.2's (`xz -9`, owned by 0:0, plain files). The update archive's
  `ubuntu.img` was dumped from `userdata-ut.img` with `debugfs` and is the build's (`f4dc008d...`). It
  also holds `boot.img`, unchanged since v0.1.0-alpha.2, so that one archive serves an update from
  either earlier release. Checked before the upload: `xz -t`, and each file unpacked from both
  archives matched its `SHA256SUMS`.
  After it: GitHub's digests of both uploaded archives and a fresh download of each matched.
- The kernel fork's release `v0.1.0-alpha.3` (pre-release, tag on `101ab54c2109`, the same commit as
  `v0.1.0-alpha.2`), with the same configuration attached.
- This repository's release `v0.1.0-alpha.3` (pre-release, tag on `0346e9e`). Its update steps: from
  v0.1.0-alpha.2 `ubuntu.img` alone and `sudo reboot`; from v0.1.0-alpha.1 also `boot.img`, flashed
  before the phone starts again. It says that this release image has not been booted yet.
- `INSTALL.md` at the tag still names v0.1.0-alpha.2 in its first line, and the README's status
  line too; both name v0.1.0-alpha.3 since, after the tag. The update steps in `INSTALL.md` at the tag
  are already the ones for an update archive.

## v0.1.0-alpha.4, prepared 2026-12-25

The maintainer asked for the next release. Since v0.1.0-alpha.3: Android apps through Waydroid ([stage8-waydroid.md](stage8-waydroid.md),
[stage9-addons.md](stage9-addons.md)), and `display-config.py` keeps the composer's reply while it reads it. The kernel and `init_boot.img` are v0.1.0-alpha.2's.

### Why a development image first

Waydroid's hook that finds the phone's hardware, the app windows, the shared folder and the vibration bridge have never run from a system image on this phone, only from copies put there by
hand (`/var/lib/waydroid/giuliac/`, four units in `/etc/systemd/system`, two in `~/.config/systemd/user`). The addon's package has run on the Nothing Phone (1).

Development image `c62eea1d...` (`userdata-ut.img` `381dbed6...`; log `out/build-rootfs-alpha4-devel.log`), from `5028e17`. The one before it, of 2026-12-10, is kept in `out/rootfs-20261210/`.

- **Compared with that one, file by file:** new or changed are Waydroid's tools, `waydroid-autoconfig`, `waydroid-share`, the vibration bridge, their units, the Android page of System
  Settings, `display-config.py`, and the port's four kernel modules. The modules differ in the commit named in them and in their signature; code, data and symbol checksums are the same.
- Waydroid's `tools/` folder and `waydroid-session.service` are the same, byte for byte, as in ut-android-addon 0.2.5, and so is the vibration bridge. `waydroid-autoconfig` differs in
  three comment lines.
- For the phone: a script that puts the image in place, keeps the old one as `/userdata/ubuntu.img.before`, and moves the hand-made units aside, as they would win over the image's. It can
  undo all of it. Tried on a made-up folder with the phone's own unit files.

### The boot check (image `c62eea1d...`, 2026-12-25, boot at 10:56)

Put in place with the maintainer's OK, who restarted the phone and ran their tests: all passed. Then read on the phone, at 4 minutes up:

- **Everything runs from the image:** nothing is mounted over Waydroid's `tools/` folder, whose sum is the build's, and all units come from `/usr/lib/systemd`.
- **Waydroid ran `waydroid-autoconfig` itself,** for the first time on this phone. It found the graphics memory, cameras, IR emitter, vibrator, location and video codecs as before.
- Android ready 15 s after its start, with the published images of 2026-12-25; location and vibration through their bridges; the shared folder read-only and its Download writable. No report of a
  crash or a hang.
- **No failed unit,** the slot marked successful, no new kind of error line: 31 lines, 15 of them from this check's own `lxc-attach` calls (34 and 37 lines in the two boots before).
- `hci_vhci`, `bluetooth` and `usb_f_mtp` loaded. `ntsync` was not, as the phone has its switch file (`/var/lib/misc/giuliac-ntsync-off`), in earlier boots too.
- Mobile data was off in Ubuntu Touch, switched off by hand before the update, so this check says nothing about it.

### Documents

`README.md`, `INSTALL.md` and `NOTICE.md` name the new release before its tag this time. `INSTALL.md`'s section on Android is rewritten: a window for each app, no setup assistant, Back, the
shared folder, the vibration strength, and Waydroid Helper, which needs a public release of its own first: it has none.
