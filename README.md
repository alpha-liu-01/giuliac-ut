# Ubuntu Touch for the OnePlus Ace 5 (giuliac)

A port of [Ubuntu Touch](https://ubports.com/) 24.04-2.x to the OnePlus Ace 5 (codename `giuliac`,
model PKG110, Snapdragon 8 Gen 3 / SM8650), on Halium 16 with crDroid 12.12's Android 16 vendor
partitions.

**Status: fourth public alpha, v0.1.0-alpha.4 (December 2026).** The phone is used daily by its
maintainer, and calls, mobile data, Wi-Fi, Bluetooth, cameras, fingerprint unlock and suspend work.
Expect rough edges, and read [Known limitations](#known-limitations) before installing.

- **Install:** [INSTALL.md](INSTALL.md)
- **How it was built, step by step:** the development logs in [docs/](docs/), starting with
  [docs/roadmap.md](docs/roadmap.md)
- **Licence:** MIT ([LICENSE](LICENSE)), except the files listed in [NOTICE.md](NOTICE.md), which
  come from or are based on other projects and keep their own licences

## What works

| Area | State |
| --- | --- |
| Display | 1264x2780 at 60, 90 or 120 Hz (switchable in System Settings), touch, GPU acceleration, rotation, automatic brightness; the top panel fitted around the camera cutout |
| Phone | calls with VoLTE (voice over LTE), SMS, MMS (also with Wi-Fi on), 5G and LTE data |
| Audio | speaker, earpiece, microphones, USB-C earphones, Bluetooth music and calls |
| Wi-Fi | working, and it stays connected with the screen off |
| Bluetooth | earbuds, keyboards, game controllers; on/off switch and flight mode |
| Cameras | front and rear, photos, video up to 4K at 60 fps, flashlight; hardware video decoding |
| Fingerprint | optical under-display sensor: enrolment, unlock, also with the screen off |
| Sensors | rotation, proximity, light, compass, GNSS (GPS) with assisted fixes |
| Other hardware | vibration and keyboard haptics, the three-step alert slider, the IR emitter, NFC tag reading |
| Battery | percentage, charging state, time estimates; deep sleep with the screen off |
| USB | file transfer with a computer (MTP), while the phone is unlocked; adb in developer mode |
| Security | AppArmor confinement of apps and services |
| Android apps | optional, through Waydroid with this port's own Android 16 images: each app in a window of its own, with the phone's GPU, cameras, video hardware, sensors, vibration and GPS |

## What this port adds to Ubuntu Touch

Besides making the hardware work, the port fixes and improves parts of Ubuntu Touch itself. These
are changes to Ubuntu Touch's own components, which stock Ubuntu Touch 24.04-2.x does not have.
Each one is a patch in this repository, built by the script next to it, and installed in place of
the packaged file. The build stops if the packaged file ever changes, so two versions are never
mixed.

### Display and smoothness

- **60/90/120 Hz switch, live.** A refresh rate slider in System Settings > Brightness, applied at
  once without restarting the shell (`patches/lomiri-system-settings/`, the display service in
  `overlay/.../giuliac/display-config.py`, `tools/mir-android2-platform/` patch 0001).
- **Apps animate at the panel's real rate.** The Qt platform plugins (Qt 5 and Qt 6) report the
  screen's refresh rate to Qt, so apps no longer assume 60 Hz on a 120 Hz screen
  (`tools/qtubuntu/`).
- **Morph and other web views at the panel's rate.** Qt WebEngine is rebuilt so Chromium's frame
  timer follows the screen instead of a fixed 60 Hz (`tools/qtwebengine/`).
- **No black screen after waking.** Mir's display platform answered the display hardware's redraw
  request by restarting its compositor, which could leave the screen black after pressing the
  power key; it now just draws again (`tools/mir-android2-platform/` patch 0002).
- **Less power with the screen on.** The display's vblank interrupt is no longer switched off and
  on 120 times a second, which cost a quarter of a CPU core and 3 to 5 mA
  (`overlay/.../init.qcom.early_boot.sh`).
- **Windows without transparency are drawn opaque.** X11 windows no longer let the wallpaper show
  through, and the shell skips blending them on every frame (`tools/mir1/` patch 0002, with
  Xwayland's patches below).
- **No log line on every frame** for programs that draw into subsurfaces (such as Wine games); the
  journal used to grow on every frame (`tools/mir1/` patch 0001).

### Lomiri (the shell) stability

- **No corrupted screen or crash during long games.** qtmir deleted and re-bound textures that
  belong to Mir: after about 20 minutes of a game the screen flashed to the wallpaper, icons drew
  corrupted, Lomiri's memory grew and it finally crashed (`tools/qtmir/` patches 0001, 0002).
- **No crash when a window that minimized itself is brought back** (`tools/qtmir/` patch 0003).
- **Fullscreen stays fullscreen.** A program's own fullscreen request is no longer undone by the
  shell's first state for its window (`tools/qtmir/` patch 0005, `tools/mir1/` patch 0004).

### X11 programs (Xwayland)

Stock Ubuntu Touch runs X11 programs through Xwayland drawing in software on phones like this one.
Here Xwayland is rebuilt (`tools/xwayland/`, patches 0001 to 0008):

- **Drawn on the GPU** through a libhybris backend for glamor (Xwayland's OpenGL renderer), with
  DRI3, so GPU programs hand their frames to Xwayland without a copy.
- **Fullscreen frames go straight to the shell** without a copy, for windows without
  transparency.
- **Landscape X screen.** When Lomiri is in landscape, X11 programs see a landscape screen too
  (`patches/lomiri/` patch 0002, `tools/qtmir/` patch 0004, `tools/mir1/` patch 0003).
- **Lower resolutions for games.** A game can choose 1280x720 or another mode, and Xwayland scales
  it to the screen, with touch and mouse input mapped back.
- **Pictures smaller than their window are scaled up**, for games that keep a fullscreen window but
  render at a lower resolution.
- **An app's own X screen.** An app can run a rootful Xwayland (the whole X screen as one window) as
  its own fullscreen window, under its app id, and show or hide it on request; closing its card only
  hides it, so the X programs on it keep running.
- **Morph no longer closes at its first page** when an X server is running
  (`patches/lxc-android-config/`).

### Games and performance

These serve [UTDeck](https://github.com/alpha-liu-01/UTDeck) (the maintainer's project for running
PC games on Ubuntu Touch), and any other app may use them:

- **Thermal throttling that works.** OnePlus's surface temperature estimate (horae) is brought over
  from crDroid, so the vendor's thermal engine throttles on the phone's skin temperature as OnePlus
  intended, instead of letting the phone get far too hot. Several balance levels let a game choose
  between CPU and GPU headroom.
- **A "game in front" service** (`io.github.alphaliu01.utdeck.Performance1`): lifts the vendor's
  clock caps through the vendor's own performance HAL while a game runs, and can set clock ceilings
  and let the GPU driver push a user's idle background processes' GPU memory out to swap.
- **CPU boost for a user's own threads** (`io.github.alphaliu01.utdeck.Boost1`), and a CPU floor in a
  user's own cgroups, which the kernel otherwise refuses to normal users.
- **Refresh rate follows a game's frame cap** (`io.github.alphaliu01.utdeck.DisplayTiming1`), so a
  game capped at 60 or 90 fps gets even frames.
- **NTSync** (`/dev/ntsync`), the kernel driver Wine uses for faster thread synchronisation,
  loaded at every boot.
- **Game controllers' raw HID access** for the active user, only for controller drivers
  (DualShock, DualSense, Switch Pro, Steam Controller), so Wine and SDL get the touchpad, light bar
  and gyro.
- **Bluetooth controllers no longer disconnect 5 s after they reconnect** (a Linux kernel fix
  backported, `kernel/bluetooth/`).

### Audio, Bluetooth and calls

- **Recording and playback at the same time.** PulseAudio's droid module read the microphone on the
  playback thread, so sound broke up when an app played and recorded together
  (`tools/pulseaudio-modules-droid/`).
- **Bluetooth call audio** through the vendor's Bluetooth HAL (`kernel/vhci/` patch 0001).
- **Bluetooth music at the right volume** from the first connection, not only after a call.
- **The Bluetooth switch no longer cuts the chip's power** behind the Android HAL, which left
  Bluetooth dead until a reboot (`tools/ayatana-indicator-bluetooth/`, udev rules).
- **Bluetooth audio devices reconnect** when Bluetooth comes on.
- **Less waking for nearby Bluetooth devices**: the background scan for paired devices uses the
  controller's filter (`patches/bluez/`).
- **The ringback tone** (what you hear while the other phone rings) stops when the call is
  answered (a one-byte fix to ofono's Qualcomm plugin, `patches/ofono-binder-plugin-ext-qti/`).

### Android apps (Waydroid)

Android itself is a separate download ([INSTALL.md](INSTALL.md#android-apps-waydroid)). What the system
has for it:

- **A window and an app list entry for each Android app**, upright or in landscape, and Android in a
  service of its own, so closing a window does not end it (`patches/waydroid/`).
- **The phone's hardware is found each time Android starts**, so one Android image serves every phone
  (`addons/android/autoconfig/`).
- **Android's location from Ubuntu Touch's location service**, with its switch and its permission
  question (`overlay/.../giuliac/waydroid-gnss-bridge.py`).
- **Android's vibrations with a strength of their own** (`addons/android/vibration/`).
- **A folder shared with Android** in the home folder (`overlay/.../giuliac/waydroid-share`).
- **System Settings > Android** opens
  [Waydroid Helper](https://github.com/alpha-liu-01/WaydroidHelper), where the options are.

For other phones the same parts are in the
[Android addon](https://github.com/alpha-liu-01/ut-android-addon).

### Other improvements

- **Fingerprint unlock with the screen off, with haptic feedback** (`patches/lomiri/` patch 0001).
- **60 fps video recording** in the Camera app (`patches/camera-app/`, `tools/qtubuntu-camera/`).
- **Battery time estimates** for chargers that report values in unusual units (`tools/upower/`).
- **NFC tag reading** with the NXP controller (`tools/nfcd-binder-plugin/`, `tools/libncicore/`).
- **Deep sleep with Wi-Fi and Bluetooth on**, waking for network traffic (`kernel/vhci/` patch 0002,
  Wake-on-WLAN).
- **File transfer with a computer (MTP).** Android's newer kernels, which UBports' recent ports
  use, dropped the MTP driver that Ubuntu Touch's MTP server needs, so those ports have no MTP.
  This port carries Qualcomm's driver, ported to the 6.1 kernel as a module (`kernel/mtp/`,
  `tools/build-mtp.sh`): plug the phone in, unlock it, and a computer's file manager sees its
  files.
- **USB recovers after USB-C earphones or keyboards** were used (`giuliac-usb-recheck`).
- **The first seconds of each boot are kept in the journal** (the clock no longer starts in the
  past).

## Known limitations

- Only the Chinese model `PKG110` (`giuliac`) is tested. The OnePlus 13R (`giulia`) is untested.
- The port needs **crDroid 12.12 (2026-09-15) on ColorOS 16 firmware** underneath, on slot `a`; see
  [INSTALL.md](INSTALL.md).
- Calls and data are tested on one Canadian carrier only. The second SIM slot is untested.
- **No charging screen while switched off**: plugging in a switched-off phone boots it, as on
  ColorOS.
- No over-the-air updates yet: a new release is installed by flashing (see
  [INSTALL.md](INSTALL.md)).
- Android apps: no Google apps or services, and no Widevine, so some streaming apps play in low quality
  or not at all; Android has no Bluetooth or NFC, and its alarms do not wake the phone.
- The Android system image underneath is Halium's `userdebug` build, as on every Halium port.

## Building from source

On an x86-64 Linux computer with Docker, about 50 GB free, and `fakeroot`, `e2fsprogs`, `lz4`,
`cpio` and Python 3:

```sh
sh tools/fetch-inputs.sh            # downloads the root filesystem, Halium image, toolchain, kernel
sh tools/build-kernel.sh            # the Halium kernel (out/kernel)
sh tools/make-halium-images.sh      # boot.img and init_boot.img (out/images)
sh tools/qtwebengine/build.sh       # Qt WebEngine's core library (about 25 minutes)
sh tools/build-rootfs.sh release    # ubuntu.img and userdata-ut.img (out/rootfs-release)
```

The kernel source is the `giuliac-ut` branch of
[alpha-liu-01/android_kernel_oneplus_sm8650](https://github.com/alpha-liu-01/android_kernel_oneplus_sm8650/tree/giuliac-ut):
LineageOS's kernel for this phone at the stock kernel's commit, with the patches in
`kernel/patches/` committed on top. Each release is tagged there with the same name as here. The
modules built for it (`kernel/ntsync/`, `kernel/mtp/`, `kernel/vhci/`, `kernel/bluetooth/`) are built
from this repository.

`tools/build-rootfs.sh devel` (the default) builds a development image instead, into
`out/rootfs/`: adb without authorization, `sudo` without the passcode, USB networking with ssh at
every boot, and the build computer's ssh key. Never give a development image to anyone else.
[docs/stage5-release.md](docs/stage5-release.md) lists what the two variants differ in.

The other `tools/*/build.sh` scripts rebuild the patched components; their results are already in
`overlay/`, so they are only needed to change them.

## Repository layout

| Path | Contents |
| --- | --- |
| `deviceinfo` | the device description UBports' tools read |
| `kernel/` | the kernel configuration fragment and patches (Halium, AppArmor, Bluetooth), and modules built for it (NTSync, MTP) |
| `ramdisk-overlay/`, `ramdisk-patches/` | additions to the Halium initramfs (the early boot ramdisk) |
| `overlay/` | files added to the root filesystem in every image: services, udev rules, configuration, rebuilt components |
| `overlay-devel/` | files for development images only |
| `patches/` | patches applied at build time to files of the Ubuntu Touch root filesystem |
| `tools/` | build scripts, one directory per rebuilt component, and test tools (`tools/phone-debug/`) |
| `docs/` | dated development logs, one per stage |

## Credits

Built on the work of UBports (Ubuntu Touch, Lomiri, Mir, Halium and the GKI port tooling), the
Halium project, LineageOS and crDroid (the device kernel and Android base), mer-hybris and Jolla
(libhybris, nfcd, PulseAudio droid modules), and the Google Pixel 6a and Pixel 9 Ubuntu Touch
ports. The file-by-file sources are in [NOTICE.md](NOTICE.md).
