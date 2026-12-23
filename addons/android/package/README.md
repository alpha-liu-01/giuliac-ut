# Android apps addon for Ubuntu Touch 24.04-2.x

Android apps next to Ubuntu Touch's own, each in a window of its own, with your phone's graphics,
cameras and video hardware. It builds on Waydroid, which Ubuntu Touch already has, and adds:

- a window and an icon for each Android app; the Back gesture, a swipe up from the bottom edge;
  landscape;
- your phone's hardware, found by itself each time Android starts;
- Android's location from Ubuntu Touch;
- a folder shared with Android, on phones with kernel 5.12 or later.

**This is an early version.** So far it is made for phones with a Qualcomm chip and Android 11 or later
underneath. The Android side has been used on the OnePlus Ace 5; the addon itself has not been on
a phone yet. Back up what you would not want to lose.

## Before you start

- Ubuntu Touch 24.04-2.x, and about 3 GB free.
- Developer mode, and a terminal: the Terminal app, or `adb shell` from a computer.
- If you use Waydroid already: your Android apps and data stay, but they will run on another Android
  image. That is not tested when coming from an older Android, so make a backup of
  `~/.local/share/waydroid` first.

## Install

Copy the archive to the phone, then in a terminal, in the folder where it is:

```sh
tar -xf ut-android-addon-VERSION.tar.xz
cd ut-android-addon-VERSION
sudo sh install.sh --check
```

The last line writes nothing. It says what your phone would get, and warns if something does not fit.
If you are happy with it:

```sh
sudo sh install.sh
```

Then the Android image. It is not in the archive, and has no public address yet. With the addresses you
were given for it:

```sh
sudo waydroid init -f -c SYSTEM-ADDRESS -v VENDOR-ADDRESS
```

Open **Waydroid** from the app list. The first start takes a minute or more.

For a window for each app: `waydroid prop set persist.waydroid.multi_windows true`, then
`waydroid session stop`, and open an Android app from the app list. The Waydroid Helper app of the same
project has a switch for this, and for the shared folder.

## If something is wrong

`sudo /userdata/ut-android-addon/bin/addon status` says what is in use, which hardware was found, and
what is missing. Please add its output to a report.

- **Android does not get past its start.** Run `waydroid session stop`, then
  `sudo waydroid log` shows where it stopped.
- **After an Ubuntu Touch update, all of Android is in one window again.** The update brought a Waydroid
  that this addon does not know. Nothing is broken; install a newer addon.

## Remove

```sh
waydroid session stop
sudo /userdata/ut-android-addon/bin/addon uninstall
```

Android, its apps and its data stay. The addon's Android image finds your phone's hardware only with the
addon, so install another image afterwards, or remove Waydroid's data too.

## What it changes on the phone

| Where | What |
| --- | --- |
| `/userdata/ut-android-addon/` | the addon |
| `/etc/systemd/system/` | `ut-android-addon.service`, `waydroid-share.path`, `waydroid-share.service`, `waydroid-container.service.d/ut-android-addon.conf` |
| `~/.config/systemd/user/` | `waydroid-session.service`, `waydroid-gnss.service` |
| `/var/lib/waydroid/overlay/` | the files for your phone's hardware, written at each start of Android |

Ubuntu Touch's own files are not touched. The changed Waydroid is only shown in place of the system's
while the addon runs, and only over the exact version it was made from.
