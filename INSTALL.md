# Installing Ubuntu Touch on the OnePlus Ace 5 (giuliac)

Last updated 2026-12-25, for the fourth public alpha (v0.1.0-alpha.4).

> **This erases everything on the phone.** Back up your photos, messages and files first. Installing
> an alpha release of an unofficial port carries some risk: follow the steps in order, and stop if a
> check does not give the expected answer.

## Terms used here

- **Bootloader**: the program that starts the phone before Android or Ubuntu Touch. It must be
  **unlocked** to install another system.
- **fastboot**: the bootloader's USB mode, and the computer program (part of Android's
  platform tools) that talks to it.
- **Slot**: this phone has two copies of its boot partitions, `a` and `b`. The port uses slot `a`.
- **userdata**: the large partition that holds your data. Ubuntu Touch lives in it, as a 6 GiB file
  (`ubuntu.img`) next to your files.
- **crDroid**: an Android 16 system for this phone. The port uses the Android driver partitions
  that crDroid installs (`vendor`, `odm` and others), so crDroid must be installed first.

## What you need

- A **OnePlus Ace 5, model PKG110** (the Chinese model, codename `giuliac`). The OnePlus 13R
  (`giulia`) is untested.
- An **unlocked bootloader**.
- **crDroid 12.12 of 2026-09-15** (`crDroidAndroid-16.0-20260915-giuliac-v12.12.zip`) installed on
  **ColorOS 16 firmware**, following crDroid's own instructions for this phone
  ([crDroid's download page for giuliac](https://sourceforge.net/projects/crdroid/files/giuliac/)).
  Use exactly this version: the port was built and tested against its driver partitions, and newer
  crDroid releases (12.13, 12.14, 13.x) change them.
- A computer with a recent version of Android's **platform tools** (`adb` and `fastboot`), and a
  USB-C cable.
- The release archive from this repository's Releases page, `giuliac-ut-<version>.tar.xz` (about
  730 MiB), and 9 GiB of free disk space to unpack it. It holds:

  | File | Size | Goes to |
  | --- | --- | --- |
  | `boot.img` | 34 MiB | `boot_a` (the kernel) |
  | `init_boot.img` | 6 MiB | `init_boot_a` (the early boot ramdisk) |
  | `userdata-ut.img` | 8 GiB | `userdata` (Ubuntu Touch, with `ubuntu.img` inside) |
  | `SHA256SUMS` | | checksums of the files above |

## 1. Check crDroid

In crDroid, open Settings > About phone and check:
- crDroid version **12.12**, build date **2026-09-15**;
- Android version **16**, build number **BP4A.251205.006**.

If it shows another version, install crDroid 12.12 first.

## 2. Unpack and check the files

On Linux or macOS (on Windows, 7-Zip unpacks `.tar.xz` in two steps):

```sh
sha256sum -c giuliac-ut-<version>.tar.xz.sha256   # the archive, if you downloaded its checksum
tar -xJf giuliac-ut-<version>.tar.xz
cd giuliac-ut-<version>
sha256sum -c SHA256SUMS
```

(On macOS without `sha256sum`, use `shasum -a 256 -c` instead.) Every file must say `OK`. If one
does not, download the archive again. Run the `fastboot`
commands below from this folder.

## 3. Start the bootloader and check the slot

With USB debugging on in crDroid's developer options:

```sh
adb reboot bootloader
```

(Or switch the phone off, then hold **Volume down** and **Power** together until the bootloader
screen appears.) Then, on the computer:

```sh
fastboot devices                  # the phone must be listed
fastboot getvar unlocked          # must say: unlocked: yes
fastboot getvar current-slot      # must say: current-slot: a
```

If the current slot is `b`, crDroid 12.12 is installed on slot `b`. Install crDroid 12.12 once
more from crDroid's recovery, as its instructions describe: an install always goes to the other
slot, so it lands on slot `a` and makes it the active one. Then check again.

## 4. Flash Ubuntu Touch

Still in the bootloader:

```sh
fastboot flash boot_a boot.img
fastboot flash init_boot_a init_boot.img
fastboot flash userdata userdata-ut.img
fastboot reboot
```

- The third command **erases all data** on the phone. It sends the 8 GiB image in several parts
  and takes a few minutes; each part must end with `OKAY`.
- Do not flash anything else. `vendor_boot`, `dtbo`, `vbmeta` and the firmware stay crDroid's
  (crDroid's `vbmeta` already allows the port's own boot images).

## 5. The first boot

- The bootloader's unlocked warning appears, then the OnePlus logo.
- On the first boot, the phone grows the data partition to its full size and prepares the system.
  This can take several minutes, and the screen may stay dark for a while. Do not switch the phone
  off.
- Ubuntu Touch's welcome wizard then starts: language, Wi-Fi, SIM, a passcode, and so on.

Insert your SIM card before or after. Ubuntu Touch picks the carrier's data settings (the APN) from
its database; if mobile data does not work, set the APN on System Settings' mobile network page.
Calls and data are tested on one Canadian carrier so far.

## Copying files with a computer

Connect the phone to a computer with the USB cable and **unlock it**: the computer's file manager
shows it as "OnePlus Ace 5" (MTP, the same way Android phones appear), with the Documents,
Downloads, Music, Pictures and Videos folders. While the phone is locked, no files are shown.

## Developer mode, adb and ssh

Release images have USB in file transfer (MTP) mode, with no adb and no ssh. For a terminal from a
computer:

1. Set a passcode or password (System Settings > Security & Privacy).
2. Turn on **Developer Mode** (System Settings > About > Developer Mode).
3. Connect the cable: `adb devices` asks you to accept the computer on the phone's screen.
4. `adb shell` opens a shell as the user `phablet`; `sudo` asks for your passcode.

For ssh over Wi-Fi (key login only; passwords are refused), put your public key in
`/home/phablet/.ssh/authorized_keys`, with `chmod 700 ~/.ssh` and
`chmod 600 ~/.ssh/authorized_keys` (sshd ignores a key that others could change), then run
`sudo systemctl enable --now ssh` on the phone. It then listens on every network the phone is on;
`sudo systemctl disable --now ssh` turns it off again.

## Android apps (Waydroid)

Waydroid runs Android 16 (LineageOS 23.2, without Google's apps) next to Ubuntu Touch, for things
Ubuntu Touch has no app for, such as navigation and video streaming. Each Android app has a window and
an entry in the app list of its own. It needs **release v0.1.0-alpha.4 or later**: earlier ones lack
the parts that tell Android about this phone's hardware, and Android does not get past its start.

Use this port's Android images. The images on Waydroid's own servers do not start on this phone: its
processor runs no 32-bit code, and those images need it.

You need about 3 GB free; the download is about 1 GB. There are two ways:

- **In a terminal on the phone** (the Terminal app, or `adb shell` as above):

  ```sh
  sudo waydroid init -c https://raw.githubusercontent.com/alpha-liu-01/giuliac-ut/main/waydroid/ota/system -v https://raw.githubusercontent.com/alpha-liu-01/giuliac-ut/main/waydroid/ota/vendor
  systemctl --user start waydroid-session
  ```

  The second command starts Android once, which takes up to a minute.
- **With [Waydroid Helper](https://github.com/alpha-liu-01/WaydroidHelper/releases)**, an app that
  installs the images and has switches for the options below. Copy its `.click` file to the phone's
  `/tmp` and install it with
  `sudo click install --user=phablet --allow-unauthenticated /tmp/<file>.click`. System Settings >
  Android opens it.

Then **Android Settings** and **Android Browser** are in the app list, and every app you install in
Android appears there too. Android starts by itself when you open one of them.

What to know:

- **Back** is a short swipe up from the bottom edge. The side edges stay Ubuntu Touch's.
- **Sound:** Ubuntu Touch's volume controls Android's sound; Android's own volume is fixed at full.
- **Vibration** has a strength of its own for Android, from 0 to 200 %, in Waydroid Helper's options.
- **Location** comes from Ubuntu Touch's GPS. With location off in Ubuntu Touch, Android gets none.
- **Bluetooth and NFC** stay Ubuntu Touch's; Android has neither.
- **Camera:** one app at a time, Ubuntu Touch's or Android's; the one opened last gets it.
- **Alarms** set in Android do not wake the phone from sleep.
- **Closing an app's window** leaves Android running in the background; it does not keep the phone
  from sleeping. To stop Android: `waydroid session stop`, or Stop in Waydroid Helper (if Ubuntu
  Touch's camera is in use at that moment, it loses the camera for a few seconds).
- **Files:** a folder `Android` in your home folder can show Android's storage. You can open and copy
  everything there, and put files into its `Download` folder. It is off at first; switch it on in
  Waydroid Helper, or in a terminal, without `sudo`:

  ```sh
  touch ~/.local/share/waydroid/shared-folder     # on
  rm ~/.local/share/waydroid/shared-folder        # off
  ```

- **Updates:** `sudo waydroid upgrade`, or Waydroid Helper, downloads newer images when there are any.
  Your Android apps and data stay.
- **Removing it:** switch the shared folder off first. Then `waydroid session stop`,
  `sudo systemctl stop waydroid-container` and `sudo sh -c 'rm -r /var/lib/waydroid/*'` (the images and
  settings; the folder itself is a mount point and stays) and, to delete Android's apps and data too,
  `sudo rm -r ~/.local/share/waydroid`.

## If the phone does not start

- **It stops in the bootloader after a few tries.** The bootloader counts failed boots of a slot
  and gives up after several. Ubuntu Touch marks a boot as good once its graphical session has
  started, so a boot that never got that far counts as failed. To try again:

  ```sh
  fastboot set_active a
  fastboot reboot
  ```

- **It does not come up at all**, or keeps restarting: go back to Android (below), and report what
  you saw, with your exact model and crDroid version.

## Updating to a newer release

Until over-the-air updates exist, a new release is installed in one of two ways. Its release notes
say which files changed.

**With a wipe**: steps 2 to 5 again. This erases your data.

**Keeping your data**, when the release offers an update archive,
`giuliac-ut-<version>-update.tar.xz`. It holds `ubuntu.img` (the system), and `boot.img` (the kernel)
when the kernel changed. Flashing `boot_a` does not touch your data; only flashing `userdata` does.
Unpack and check it as in step 2. Then, with developer mode on and about 7 GiB free on the phone:

```sh
adb push ubuntu.img /home/phablet/ubuntu.img.new
adb shell
```

and in that shell:

```sh
cd /userdata/user-data/phablet          # the same folder as /home/phablet, on the same partition
sha256sum ubuntu.img.new                # must match the archive's SHA256SUMS
sudo chown root:root ubuntu.img.new
sudo chmod 644 ubuntu.img.new
sudo mv ubuntu.img.new /userdata/ubuntu.img
```

The running system keeps the old file open until the reboot, so replacing it is safe. Use the
`/userdata/user-data/phablet` path as shown: moving the file from `/home/phablet` would copy all
6 GiB instead of renaming it. Then:

- **If the archive has no `boot.img`**: `sudo reboot`.
- **If it has a `boot.img`**: the new system's kernel modules need the new kernel, so do not start
  the phone again before flashing it. Run `sudo poweroff`, then hold **Volume down** and **Power**
  together until the bootloader screen appears, and on the computer:

  ```sh
  fastboot flash boot_a boot.img
  fastboot reboot
  ```

Your apps, settings and files stay.

## Going back to Android

From crDroid's download page, get the images of the same build as the zip:
`20260915-boot.img` and `20260915-init_boot.img`. In the bootloader:

```sh
fastboot flash boot_a 20260915-boot.img
fastboot flash init_boot_a 20260915-init_boot.img
fastboot reboot recovery
```

In crDroid's recovery, choose **Factory reset > Format data / factory reset** (this erases Ubuntu
Touch and your data), then **Reboot system now**. crDroid starts as a freshly installed system.
