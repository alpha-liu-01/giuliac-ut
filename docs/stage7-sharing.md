# Stage 7: sharing the port's changes with other devices

Started 2026-12-04, on the maintainer's question: how other Ubuntu Touch devices, and people starting
a new port, can get the changes this port made to Ubuntu Touch itself (the hardware support it
drives, the games path UTDeck and dolphin-ut need). This file starts with the inventory: every change,
who else it would help, where it belongs, and whether upstream already has it.

## Terms used here

- *Upstream*: the project a component comes from (UBports' GitLab for most of Ubuntu Touch, mer-hybris
  on GitHub for the Halium audio and NFC parts, freedesktop for Xwayland and UPower). A fix that lands
  upstream reaches every device through Ubuntu Touch's normal updates.
- *MR*: a merge request (GitLab's pull request).
- *24.04-2.x* and *main*: UBports' branches. `ubports/24.04-2.x` is the release this port runs (Mir
  1.8, Qt 5 for the shell). `main` is the next one: qtmir and Lomiri moved to Qt 6 and Mir 2.32 there
  in the week of 2026-11-27.
- *GKI port*: a port on Google's generic kernel (Android 12 and later). UBports keeps a shared GKI
  tree with the Halium changes, `kernel-android-common`, branch `android14-6.1-halium`, which many
  recent ports build from.
- *Overlay*: files this port adds to the root filesystem (`overlay/`): services, configuration,
  rebuilt programs.

## How it was checked (2026-12-04)

- Each patch was tried against the current upstream file (`patch --dry-run`, forwards and reversed):
  "applies" means upstream does not have it and it still fits; "upstream has it" would mean the
  reverse patch applies (none did). Patches that build on each other were applied as a series.
- Commits and open MRs were read from GitLab's API for qtmir, qtubuntu, mir-android2-platform,
  qtubuntu-camera, biometryd, mir1, pulseaudio-modules-droid and qt6-webengine. GitLab then refused
  further API requests (rate limit), so for the other projects only their recent commits were read,
  with git; their open MRs are not checked.
- Not checked: UPower (freedesktop's site refused the automated download) and the Qt WebEngine patch
  (UBports moved to 6.11.3 since; checking needs that source).

## What the check found

1. **None of the port's changes is upstream yet.** Every patch checked still applies to upstream's
   current code, except two qtmir patches on `main` (below).
2. **Two targets for the shell and graphics patches.** All five qtmir patches apply as a series to
   `ubports/24.04-2.x` as they are (the branch has 2 commits since our version, both unrelated).
   On `main`, 0002, 0003 and 0005 apply, while 0001 (textures, rewritten there for Qt 6's RHI) and
   0004 (orientation) need rework. Mir: our `mir1-*` patches are for Mir 1.8; `main` uses Mir 2.32,
   which has `wp_viewporter`, so part of what `xwayland-0005` and `mir1-0005` do may not be needed
   there.
3. **Already done upstream, now redundant here:** the static TLS reservation for libhybris
   (`overlay/.../hybris_tls_glibc_tunables.sh` and `90-hybris-tls.conf`, from the Pixel 6a port).
   UBports added the same fix with the same value to lxc-android-config (`938ac7f`, 2026-09-20,
   backported to 24.04-2.x on 2026-10-28), and the root filesystem this port builds on already has
   it (`/etc/profile.d/hybris-static-tls.sh`, `/etc/systemd/system.conf.d/lxc-android-config.conf`).
   The port's copies can go.
4. **Upstream work that overlaps ours:**
   - biometryd MR !54 (draft, 2026-09-25): "[ubports/24.04-2.x] android: use libgbinder for
     fingerprint HAL access". That is the backend this port builds from biometryd's `main`
     (`tools/biometryd/`). A test report from a second device would help it land.
   - UBports' GKI kernel already carries two of the port's nine kernel commits (the libbpf C23 fix
     and binder without a security context) and exports the Bluetooth symbols `hci_vhci.ko` needs.
     It has no NTSync, no MTP function, and not the Bluetooth key size fix.
   - pulseaudio-modules-droid packaging MR !40 (draft, 2026-11-29): an AIDL audio HAL backend. Not
     the port's change, but it touches the same module as `pulseaudio-modules-droid-0001`.
   - `hybris-support/xwayland-hybris` exists (last change 2024-12-16), but holds only two GBM
     patches and no libhybris backend; 24.04-2.x uses Ubuntu's own Xwayland 23.2.6. What it was
     meant for is a question for UBports.

## The inventory

Sizes are changed lines in the patch. "Applies" is against the branch named, on 2026-12-04.

### A. Any Ubuntu Touch device: patches to Ubuntu Touch's own components

| Change | In this port | Upstream (branch) | State | Size |
| --- | --- | --- | --- | --- |
| Lomiri crashes and corrupts the screen after about 20 min of a game (textures) | `tools/qtmir/` 0001, 0002 | qtmir (24.04-2.x; main) | applies to 24.04-2.x; on main 0002 applies, 0001 needs rework | 125, 13 |
| Lomiri aborts when a window that minimized itself is activated | `tools/qtmir/` 0003 | qtmir (both) | applies to both | 37 |
| A client's own fullscreen undone by the shell's first state | `tools/qtmir/` 0005, `tools/mir1/` 0004 | qtmir (both); mir1 packaging (24.04-2.x) | applies; Mir 2 needs its own check | 74, 42 |
| No log line on every subsurface frame | `tools/mir1/` 0001 | mir1 packaging (24.04-2.x) | applies (no commits since our version); Mir 2 not checked | 4 |
| A refresh rate change reaches a still screen (the composer's refresh request); its 1.5 s guard fixed a black screen after wake that the patch itself caused | `tools/mir-android2-platform/` 0002 | mir-android2-platform (24.04-2.x) | applies on top of 0001; part of the refresh rate stack (corrected 2026-12-04, see Done) | 36 |
| Mir follows a live refresh rate change | `tools/mir-android2-platform/` 0001 | mir-android2-platform (24.04-2.x) | applies | 65 |
| Screen capture sessions no longer leak the system compositor's GPU memory (every capture failed after 30 to 60 sessions; UTCapture's C1, added 2026-12-04) | `tools/mir-android2-platform/` 0003, `tools/mir1/` 0006 | mir-android2-platform (main and 24.04-2.x, both still at `72f96d2`); mir1 packaging (24.04-2.x, still at `5e637dbb`) | both apply; tested live; Mir 2 not checked | 23, 38 |
| libhybris programs run with `adb shell 'command'` or ssh with a command (UTCapture's C2, added 2026-12-04) | `patches/environment/` 0001 | lxc-android-config or adbd's packaging (neither can ship `/etc/environment`, which no package owns; a `pam_env` line in adbd's PAM files would do) | not offered; tested live | 4 |
| adbd no longer crashes a moment after `adb push` or `adb pull` (a freed PAM handle used again) and no longer stops for good after every unplug (glibc's `pthread_kill`); both took adb, MTP and USB networking away until a mode change (added 2026-12-05; `docs/stage4-hardware.md`, item 19) | `tools/adbd/` 0001, 0002 | adbd packaging (24.04-2.x and latest, both at `6391ffe9`; as changes to its `debian/patches`: 0001 to `0020-services-Run-file-sync-operations-in-a-fork-with-PAM.patch`, 0002 as a new patch) | offered as !12 and !13 (2026-12-05, see Done); !12 marked ready 2026-12-06, !13 still a draft (it waits for usb-moded !28); tested live | 12, 17 |
| The USB gadget bound again when adbd's endpoints come back (Android's gadget HAL does this; Ubuntu Touch has nothing in that role) | `usb-recheck.py` (the overlay's watcher) | usb-moded (UBports packaging, or Sailfish OS upstream) | written again in C for usb-moded and offered to UBports as draft !28 (2026-12-06, see Done); Sailfish OS not yet; tested live | 189 |
| Qt apps animate at the panel's real rate | `tools/qtubuntu/` 0001 | qtubuntu (main) | applies (file unchanged since our version) | 15 |
| Web views at the panel's rate | `tools/qtwebengine/` 0001 | qt6-webengine packaging (ubports/latest) | not checked (now 6.11.3) | 21 |
| Refresh rate slider in System Settings | `patches/lomiri-system-settings/` 0001 | lomiri-system-settings (main, 24.04-2.x) | applies to main; needs a device service behind it (D) | 7 |
| Fingerprint unlock with the screen off, with haptics | `patches/lomiri/` 0001 | lomiri (main, 24.04-2.x) | applies to main | 25 |
| Recording and playback at the same time | `tools/pulseaudio-modules-droid/` 0001 | mer-hybris pulseaudio-modules-droid (master) | applies | 175 |
| 60 fps video recording | `patches/camera-app/` 0001, `tools/qtubuntu-camera/` 0001 | lomiri-camera-app (main); qtubuntu-camera (main) | both apply | 35, 6 |
| Ringback tone stops when the call is answered | `patches/ofono-binder-plugin-ext-qti/` 0001 | ofono-binder-plugin-ext-qti (main) | applies; any Qualcomm AIDL radio | 8 |
| Bluetooth switch no longer cuts the chip's power | `tools/ayatana-indicator-bluetooth/` 0001 | AyatanaIndicators (main), then UBports packaging | applies | 10 |
| NFC tag reading with NXP controllers | `tools/libncicore/` 0001, `tools/nfcd-binder-plugin/` 0001 | mer-hybris (master) | both apply | 11, 52 |
| Battery estimates for odd charger units | `tools/upower/` 0001 | freedesktop UPower (main) | not checked | 13 |
| Morph closes when an X server runs | `patches/lxc-android-config/` 0001 | lxc-android-config (main, 24.04-2.x) | applies; matters once X11 runs on the GPU | 7 |
| Short vibrations as the HAL's predefined effects | `tools/hfd-feedback/` (an `LD_PRELOAD` shim) | hfd-service (main): add `IVibrator.perform` to its AIDL backend | not upstream (no `perform` call there); to be rewritten as a change to hfd-service | |
| Fingerprint through the AIDL HAL | `tools/biometryd/` (biometryd `main`, unpatched) | biometryd MR !54 for 24.04-2.x | open upstream (draft) | |

### B. X11 programs on the GPU (Xwayland and the shell)

One design, across four components; the biggest change of the port and the one to discuss with
UBports before any MR.

| Change | In this port | Upstream | State | Size |
| --- | --- | --- | --- | --- |
| glamor accepts GLES 3.2 for border clamp | `tools/xwayland/` 0001 | freedesktop xserver | not offered; small and generic | 7 |
| A libhybris glamor backend with DRI3 | `tools/xwayland/` 0002 | none today (Ubuntu's Xwayland 23.2.6 in 24.04-2.x) | needs a home: a UBports Xwayland package, possibly `xwayland-hybris` | 785 |
| Opaque depth-24 windows, flipped without copies | `tools/xwayland/` 0003, 0004; `tools/mir1/` 0002 | same; mir1 packaging | applies to 24.04-2.x (Mir side) | 76, 64, 148 |
| Landscape X screen | `patches/lomiri/` 0002, `tools/qtmir/` 0004, `tools/mir1/` 0003 | lomiri, qtmir, mir1 | applies to 24.04-2.x; qtmir 0004 needs rework on main | 10, 72, 321 |
| Lower resolutions for games | `tools/xwayland/` 0005, `tools/mir1/` 0005 | same | Mir 2 has `wp_viewporter`, which may replace most of it | 450, 140 |
| A picture smaller than its fullscreen window, scaled | `tools/xwayland/` 0006 | same | depends on 0002 | 257 |

### C. Any GKI 6.1 port: the kernel

Each is built here as an external module against the port's own kernel. For UBports' shared GKI tree
they would be ordinary in-tree changes.

| Change | In this port | Upstream | State | Size |
| --- | --- | --- | --- | --- |
| MTP (file transfer): Qualcomm's `f_mtp` ported to 6.1 | `kernel/mtp/`, `tools/build-mtp.sh` | kernel-android-common (android14-6.1-halium) | absent there; every GKI port lacks MTP | 266 (patch) |
| NTSync (`/dev/ntsync`) for Wine | `kernel/ntsync/`, `tools/build-ntsync.sh` | kernel-android-common | absent (Linux 6.14 and later have it) | upstream driver + 2 |
| Bluetooth controllers stay connected after reconnecting (key size) | `kernel/bluetooth/` 0001 | kernel-android-common; Android's LTS may bring it later | absent, applies | 91 |
| Bluetooth call audio through the vendor HAL (legacy SCO setup) | `kernel/vhci/` 0001 | kernel-android-common | absent, applies | 12 |
| Deep sleep with Bluetooth on (no HCI commands at suspend) | `kernel/vhci/` 0002 | kernel-android-common | absent; 0001 and 0002 apply there as a series | 11 |

### D. Halium devices of a kind: services and configuration in the overlay

Not patches but programs and files. Each is general for a class of devices; most need a short note
of what they assume before anyone else can use them.

| Change | In this port | Who else it helps | Where it could live |
| --- | --- | --- | --- |
| Mark the A/B slot's boot successful (the bootloader gives up otherwise) | `mark-boot-successful`, `giuliac-boot-successful.service` | every A/B device; to check whether UBports' GKI ports already do it | a hybris-support package |
| KeyMint shared secret at boot (fingerprint enrollment needs it) | `keymint-shared-secret.py` | devices with KeyMint and an AIDL fingerprint HAL | hybris-support, next to biometryd |
| Under-display fingerprint illumination | `udfps-illumination.py` | optical UDFPS devices (the values are the vendor's) | biometryd or a device template |
| Android 16 vendor's `ashmem<boot_id>` node | `device-hacks` (from the Pixel 6a port) | Android 16 vendors | lxc-android-config |
| AppArmor graphics rules for Android 16 vendors | `apparmor-easyprof-ubuntu_android16` | Android 16 vendors | apparmor-easyprof-ubuntu (has no such file) |
| `netd` stand-in and the tethering library stub, for Qualcomm's mobile data | `netd-stub.py`, `tools/stubs/connectivity_native.c` | Qualcomm vendors on Halium 16 | hybris-support |
| `setcon()` stand-in for Qualcomm's QMS | `tools/stubs/nosetcon.c`, `qms.rc` | Qualcomm vendors with QMS | hybris-support |
| GNSS assistance (XTRA): CA certificate service, network state | `gnss-cacert.py`, `gnss-netstate.py` | Qualcomm GNSS | hybris-support |
| Call audio state from qcril to the audio HAL | `qcrilam-bridge.py` | Qualcomm AIDL radio | ofono-binder-plugin-ext-qti or pulseaudio-modules-droid |
| Bluetooth: hands-free headsets told to the audio HAL, autoconnect, volume, power watch, retry | `bt-sco-hal.py`, `bt-autoconnect.py`, `bt-volume.py`, `bt-power-watch.py`, `bt-hci-retry.py` | bluebinder devices (autoconnect and volume: every device) | bluebinder or a Bluetooth helper package |
| MMS on the cellular call while Wi-Fi is up | `mms-route.py`, `20-giuliac-mms.conf` | every device with MMS | nuntium or its packaging |
| MVNO APNs preferred | `tools/apndb-prefer-mvno.py`, ofono drop-in | MVNO users everywhere | ofono's APN database handling |
| USB mode for MTP on GKI | `90-device-specific-config.ini`, `giuliac-mtp.service` | GKI ports, with C's module | usb-moded's UBports configuration |
| Game controllers' raw HID for the active user | `70-giuliac-gamepad-hidraw.rules` | every device | a udev rules package |
| A CPU floor in a user's own cgroups | `user@.service.d/zz-giuliac-uclamp.conf` | GKI kernels | systemd configuration in UBports |
| Absolute axes with min == max (touch rejected by libinput) | `fix-abs-ranges`, `generate-libinput-quirks` changes | devices with such touch drivers | halium-gki (where `generate-libinput-quirks` comes from) |

### E. UTDeck's interfaces: one definition, a backend per device

UTDeck asks the port through D-Bus interfaces in its own namespace and never names a phone. Other
devices need the same interfaces with their own backend: the definition belongs in UTDeck, this
port's services are the first backend.

| Interface | This port's backend | What another device needs |
| --- | --- | --- |
| `io.github.alphaliu01.utdeck.Performance1` ("game in front", levels, ceilings) | `performance-service.py`, the vendor's perf HAL and thermal configs | its vendor's performance HAL or sysfs knobs |
| `io.github.alphaliu01.utdeck.Boost1` (CPU boost for a game's threads) | `boost-service.py` | the same on any GKI kernel; only the core layout differs |
| `io.github.alphaliu01.utdeck.DisplayTiming1` (refresh rate follows the frame cap) | `display-config.py` (Qualcomm's display config service) | its composer's way to switch modes |
| `io.giuliac.Display1` (the settings slider's service) | `display-config.py` | to be renamed into a device-neutral namespace if A's slider goes upstream |

### F. This phone only

Stays in giuliac-ut: the OnePlus alert slider, IR emitter, horae (OnePlus's skin temperature) and the
thermal levels, the vblank setting in `init.qcom.early_boot.sh`, OnePlus's late USB "online"
(`usb-recheck.py`), the audio policy's 16-bit inputs, Wake-on-WLAN, repowerd and sensor settings, the
touch panel rules, the vendor init files in the Halium overlay, and the kernel configuration.

## A first order (proposal)

Small, high value, and applying as they are to 24.04-2.x:

1. qtmir 0001 to 0003 (Lomiri's crashes in games), to `ubports/24.04-2.x`, with 0002 and 0003 also
   to `main`.
2. ofono-binder-plugin-ext-qti 0001 (8 lines).
3. ~~mir-android2-platform 0002~~: not a fix on its own (see Done); it goes with the refresh rate stack.
4. MTP for UBports' GKI kernel, with the usb-moded configuration, since every GKI port lacks it.
5. A test report on biometryd MR !54.
6. pulseaudio-modules-droid 0001, to mer-hybris.
7. The small upstream fixes: ayatana-indicator-bluetooth, libncicore, nfcd-binder-plugin, the
   Bluetooth kernel patches.

To discuss with UBports first: B (Xwayland on the GPU, and where it should live), the refresh rate
stack (A's slider and Mir patch with a device-neutral service), and how D's Qualcomm helpers could be
packaged once instead of per port.

Here, independent of upstream: remove the redundant TLS files (finding 3).

## Done (2026-12-04)

### The redundant TLS files removed

`overlay/system/etc/profile.d/hybris_tls_glibc_tunables.sh` and
`overlay/system/etc/systemd/{system,user}.conf.d/90-hybris-tls.conf` deleted, with their NOTICE.md
entry. Read from the release image first: lxc-android-config's own `hybris-static-tls.sh` and
`lxc-android-config.conf` (system and user managers) set the same
`glibc.rtld.optional_static_tls=4096` for login shells, system services and user services. Not yet in
an image; the next boot check should see Lomiri, the Android services and libhybris programs start as
before.

Boot check (2026-12-04, the image installed at 22:18):
- The three files are absent.
- systemd's manager has `GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096` from lxc-android-config.
- Lomiri, the vendor composer and `mirscreencast` (a libhybris client) run.
- **Done.**

### The qtmir merge requests (finding 2, first order item 1)

UBports merges fixes to `main` first and backports them to the release branch, so both go to `main`,
as drafts for the maintainer to read and mark ready, from a fork
([alpha-liu-01/qtmir](https://gitlab.com/alpha-liu-01/qtmir)). Commits under the maintainer's GitLab
noreply address, with the Co-Authored-By line.

| MR | Commits | Branch for 24.04-2.x (in the fork) |
| --- | --- | --- |
| [!192](https://gitlab.com/ubports/development/core/qtmir/-/merge_requests/192) "Application: don't delete or rebind textures that belong to Mir's buffers" | `qtmir-0001`, `qtmir-0002` | `mir-buffer-textures-24.04-2.x` (the patches unchanged) |
| [!193](https://gitlab.com/ubports/development/core/qtmir/-/merge_requests/193) "mirserver: don't abort when a window that minimized itself is activated" | `qtmir-0003` | `activate-self-minimized-24.04-2.x` |

- On `main`, `qtmir-0001` was rebased by hand: `main` keeps the old texture code for Mir before 2.20
  (what 24.04-2.x builds) beside a new Mir 2 path that does not use these wrappers. Two conflicts:
  `textureSize()` keeps `main`'s size override before the wrapper's size, and the old path's Qt 6
  `comparisonKey()` reads through the guarded wrapper too. Otherwise the same change as on 24.04-2.x.
  `qtmir-0003` needed a three-way merge only for moved context.
- Built with giuliac-ut's qtmir cross environment, `-DWerror=ON`, for Mir 1 and Qt 5: both
  24.04-2.x branches, and both `main` branches (with `main`'s extra build dependencies
  `mir1test-dev`, `libdeviceinfo-dev` and the test libraries; unpatched `main` builds the same way).
  The Mir 2 and Qt 6 builds were not possible here: their libraries are not in the 24.04-2.x archive.
- The descriptions give the tests behind them: stone's 26 minutes of a Wine game with both texture
  fixes (no flashing, no crash, no GPU fault, Lomiri's memory flat), and the minimize test on the Ace 5
  (three returns, no abort).
- Not done yet: `qtmir-0004` and `0005` (the X11 design, B), and backport MRs, which wait for the
  `main` ones.

### The next merge requests (first order items 2, 3, 6 and 7)

All as drafts again, from forks under the maintainer's accounts: GitLab commits under the GitLab
noreply address, GitHub commits under the GitHub noreply address, each with the Co-Authored-By line.

| Upstream | MR or PR | Commit | Built and tested |
| --- | --- | --- | --- |
| ofono-binder-plugin-ext-qti (`main`) | [!30](https://gitlab.com/ubports/development/core/hybris-support/ofono-binder-plugin-ext-qti/-/merge_requests/30) "qti_radio_ext_aidl: ringback tone START is 2, STOP is 1" | the patch as it is | not built from source (this repository has no build setup for it); the same comparison, changed in the binary of 0.0.1, is what the phone runs (stage 4, item 1) |
| mer-hybris libncicore (`master`) | [#46](https://github.com/mer-hybris/libncicore/pull/46) "[ncicore] Poll passively only in reader/writer mode" | the patch, plus the unit tests' expected commands | builds for arm64; `make test` 246 of 246 on x86_64, as `master` |
| mer-hybris nfcd-binder-plugin (`master`) | [#22](https://github.com/mer-hybris/nfcd-binder-plugin/pull/22) "[nfcd-binder-plugin] Report power-on after coreInitialized and prediscover" | the patch as it is | builds for arm64, no warnings (no unit tests on `master`) |
| mer-hybris pulseaudio-modules-droid (`master`) | [#147](https://github.com/mer-hybris/pulseaudio-modules-droid/pull/147) "source: Read the HAL in a thread of its own." | the patch as it is | builds for arm64 against PulseAudio 16.1, `-Wall`, no warnings in `droid-source.c` |
| AyatanaIndicators ayatana-indicator-bluetooth (`main`) | [#63](https://github.com/AyatanaIndicators/ayatana-indicator-bluetooth/pull/63) "bluez: fall back to BlueZ's Powered when /dev/rfkill cannot be opened" | the patch as it is | builds for arm64 |

- Each was tested on the phone at the version the root filesystem ships (stage 4: items 1, 2, 8 and
  17); the builds above are against each project's current branch, where all four apply unchanged.
- libncicore's own tests expected the active poll modes in reader/writer mode (8 command vectors), so
  the PR updates them; the port's patch in `tools/libncicore/` stays without them (the port does not
  run the tests).
- The two NFC changes need each other on this phone; the PRs link each other.
- Open work upstream that touches the same files: nfcd-binder-plugin #21 (Jolla's own close
  confirmation rework; a textual conflict with #22, not a logical one, said in the PR), Ayatana #62 (not
  our lines), pulseaudio-modules-droid #145 (the AIDL backend; not `droid-source.c`).
- The PulseAudio build of `master` needs UBports' `1003-Build-with-SCM_CREDENTIALS-defined.patch`
  (their headers expect it); the test build used it, the PR does not include it.
- The PR texts give only tests in this repository's logs. One claim was dropped while writing: the
  QTI tone values are given as seen on the phone, since no public copy of QTI's AIDL definition was
  found.

Item 3, corrected: `mir-android2-platform-0002` is not a fix for the black screen after a wake. It
makes Mir compose a frame when the composer asks for one, so that a refresh rate switched through the
vendor's display config service reaches a still screen; the 1.5 s guard after a power change fixed a
black screen that the patch's own compositor restart caused (stage 3, item 3). Without a service that
switches modes, stock Ubuntu Touch gains nothing from it, and it is written on top of 0001. It goes
with the refresh rate stack, to discuss with UBports first. The inventory row and the first order are
corrected above.

The maintainer marked all five ready the same day.

### The kernel merge requests (first order items 4 and 7)

To UBports' shared GKI tree, `kernel-android-common` branch `android14-6.1-halium` (6.1.145), from a
fork ([alpha-liu-01/kernel-android-common](https://gitlab.com/alpha-liu-01/kernel-android-common)),
as drafts:

| MR | Commits | From this port |
| --- | --- | --- |
| [!13](https://gitlab.com/ubports/porting/community-ports/android12/generic/kernel-android-common/-/merge_requests/13) "(halium) usb: gadget: add the MTP function back (f_mtp), for mtp-server" | 3: Qualcomm's files unchanged, the port to 6.1 with Kconfig and Makefile, `CONFIG_USB_CONFIGFS_F_MTP=y` in `halium.config` | `kernel/mtp/` (here an external module, there built in) |
| [!14](https://gitlab.com/ubports/porting/community-ports/android12/generic/kernel-android-common/-/merge_requests/14) "BACKPORT: Bluetooth: hci_event: Fix not using key encryption size when its known" | 1, with upstream's author and sign-off, the backport notes in brackets | `kernel/bluetooth/0001` |
| [!15](https://gitlab.com/ubports/porting/community-ports/android12/generic/kernel-android-common/-/merge_requests/15) "Bluetooth: hci_vhci: option to set up SCO links with the legacy command" | 1, the code comment without the port's name | `kernel/vhci/0001` |

- Build check: the three branches together (a local branch, not pushed) with `gki_defconfig` and
  `halium.config`, `CONFIG_WERROR`, clang r563880c: `Image` and `headers` built with no compiler
  warning. Built the same way, the unchanged branch gives the same `vmlinux.symvers` (15,492 exported
  symbols, the same CRCs), so vendor modules built against GKI are not affected. No kernel from this
  tree was booted (this phone runs LineageOS's 6.1.175); the tests on the phone are the port's, with
  the same source.
- `kernel/vhci/0002` (no suspend notifier) is not offered: two open MRs there already set the same
  quirk (!10, Azkali, 2026-11-19; !12, 2026-11-30). Both add their line where !15 adds its own, so
  whichever lands second has a textual conflict (both lines kept); !15's text says so.
- The usb-moded half of item 4 needs nothing upstream: UBports' `10-ubports-defaults.ini` already
  makes the configfs function `mtp`. Ports that copied a configuration hiding the MTP modes (as this
  one had) only need to stop hiding them; !13 says that.
- No Signed-off-by from the maintainer on these commits: the Halium commits in this tree have none,
  and it is the maintainer's own statement to add if UBports asks for one.
- Not offered yet: NTSync (`kernel/ntsync/`, a backport of Linux 6.14's driver for Wine), not in the
  first order; to ask UBports whether they want it in the shared tree.

The maintainer marked !13 to !15 ready the same day.

### A test report on hci_vhci !10

Posted on [!10](https://gitlab.com/ubports/porting/community-ports/android12/generic/kernel-android-common/-/merge_requests/10#note_4400722893)
(the earlier of the two MRs with the same quirk), from stage 4, item 11: without the quirk no suspend
ever succeeded (`qup_uart` pending at each attempt); with it alone the attempts got past Bluetooth and
failed on this phone's two other causes (no Wake-on-WLAN trigger, the unfiltered LE background scan,
with the LL privacy setting that fixed it); with all three, 121 suspends in 8 minutes with Bluetooth
on. The report says the quirk's own share was not measured by switching it off again.

Not done yet: item 5 (a test report on biometryd !54, which needs a build of it on the phone, so the
maintainer's OK); the qtmir backports, after !192 and !193 are merged.

## Done (2026-12-05)

### The adbd merge requests

The two adbd fixes of stage 4, item 19 (`tools/adbd/` 0001 and 0002), offered to UBports' adbd packaging
(gitlab.com/ubports/development/core/packaging/adbd), from the fork `alpha-liu-01/adbd`, as drafts
against `ubports/latest` (the same commit, `6391ffe9`, as `ubports/24.04-2.x`). Commits under the
GitLab noreply address; the patch inside 0021 too.

| MR | Branch | What |
| --- | --- | --- |
| [!12](https://gitlab.com/ubports/development/core/packaging/adbd/-/merge_requests/12) | `personal/alpha-liu-01/sync-pam-handle` | UBports' own `0020-services-Run-file-sync-operations-in-a-fork-with-PAM.patch` refreshed with the fix (the PAM handle kept until the session is closed); its header kept, the diff regenerated with git so the only change is the fix |
| [!13](https://gitlab.com/ubports/development/core/packaging/adbd/-/merge_requests/13) | `personal/alpha-liu-01/usb-worker-exit` | a new patch, `0021-daemon-usb-don-t-wait-forever-for-a-USB-worker-thread.patch` (the worker thread's exit flag for `StopWorker()`), added to `series` |

Checks before opening: `dpkg-buildpackage -b` on amd64 (Ubuntu 24.04 with the 24.04-2.x repository and
the package's build dependencies, in Docker) of each branch, of both merged, and of the unchanged
branch. All four build, `0020` and `0021` apply, the compiler warnings are the same, and the
package's dependencies are the same. One `dpkg-shlibdeps` note differs between builds (adbd "could
avoid" linking libandroid-properties): `property_get` and `property_set` are in both libcutils and
libandroid-properties, so which one it credits varies; the binaries' undefined symbols are the same.
The package has no unit tests (its build does not build Android's adb tests; the autopkgtest runs
`adb help`, which this package does not ship). The arm64 builds tested on the phone are the port's own
(`tools/adbd/build.sh`).

!13 says plainly that it should land together with a gadget rebind: with it alone, a short unplug or a
computer's suspend would leave the whole gadget unbound (MTP and USB networking too), where today only
adb is lost. On this port `usb-recheck.py` does the binding; the right place upstream is usb-moded. Not
offered yet: that usb-moded change (!13 offers to work on it).

Not done yet: marking !12 and !13 ready (the maintainer's call; !13 waits for the usb-moded side).

## Done (2026-12-06)

### adbd !12 marked ready

The maintainer's call (2026-12-06): [!12](https://gitlab.com/ubports/development/core/packaging/adbd/-/merge_requests/12)
is marked ready. It stands alone. !13 stays a draft until usb-moded's side (below) can land with it.

### The usb-moded merge request

The gadget binding of stage 4, item 19, written again in C inside usb-moded (the port's watcher does
it in Python). Offered to UBports' usb-moded packaging
(gitlab.com/ubports/development/core/packaging/usb-moded) from the new fork `alpha-liu-01/usb-moded`,
branch `personal/alpha-liu-01/gadget-rebind` (`ae6af5b`), as a draft against `ubports/latest`
(the same commit, `098e3a9`, as `ubports/24.04-2.x`):
[!28](https://gitlab.com/ubports/development/core/packaging/usb-moded/-/merge_requests/28), "d/patches:
Bind the gadget again when the kernel unbinds it". The commit is under the GitLab noreply address.

The package is Sailfish OS's usb-moded (`mer/0.86.0+mer69`) with UBports' `debian/patches`. The MR
adds `1007-worker-bind-the-gadget-again-when-the-kernel-unbinds-it.patch` (DEP-3 header,
`Forwarded: no`, 188 lines added and 1 changed in five files):

- usb-moded also watches the `udc` subsystem when it uses configfs.
- A `udc` change event sets a new request flag for the worker thread. It is not `worker_wakeup()`,
  which would make a mode switch in progress bail out.
- The worker binds the gadget again if a mode it set up is active and `UDC` is empty. It retries every
  200 ms for up to 10 s, quietly while it gets `ENODEV` (the FunctionFS daemon not ready yet), and
  stops early if a mode is requested.

Checks before opening (Docker, Ubuntu 24.04 with the 24.04-2.x repository):

- `dpkg-buildpackage -b` on amd64 with and without the patch. It applies with no fuzz, both build,
  and both have the same 68 compiler warnings and the same dependencies.
- `make check` passes. Its only test is the bundled dbus-gmain's; usb-moded has no unit tests of its
  own.
- `dpkg-buildpackage -aarm64 -B`. The unchanged build matches the packaged arm64 binary except for
  57 bytes (build ID and paths), so the binary tested on the phone differs from the package only by the
  patch.
- Live test: `docs/stage4-hardware.md`, item 19, "usb-moded binding the gadget itself".

adbd !13 has a comment pointing to !28, and !28's description says what it is for and that !13 waits
for it. In !28's description the adbd MRs are written `adbd!12` and `adbd!13`, since a bare `!13` there
would link to usb-moded's own MR 13.

Not done yet:
- Sailfish OS upstream (github.com/sailfishos/usb-moded, now at mer71). The change is not specific to
  UBports, and UBports carried patch 1006 as "pending PR #22" there. It would need porting to mer71 and
  a build there.
- Marking !13 and !28 ready, together (the maintainer's call).
- Retiring the watcher's binder (`usb-recheck.py`), once a usb-moded with !28 is in UBports'
  repository and in an image.

## State on 2026-12-22

UBports now labels merge requests "AI-generated Content (do not merge)": qtmir !192 and !193 and adbd
!12 have it, the other open ones do not. ofono-binder-plugin-ext-qti !30 was merged by hand on
2026-12-14 (`cc1011f`, on `main`). libncicore #46 is merged. What this changes for the plan is in
[stage9-addons.md](stage9-addons.md), "Upstream, since December 2026". No new merge requests go to
UBports from here.
