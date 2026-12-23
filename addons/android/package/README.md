# Android apps addon for Ubuntu Touch 24.04-2.x

Android apps next to Ubuntu Touch's own, each in a window of its own, with your phone's graphics,
cameras and video hardware. It builds on Waydroid, which Ubuntu Touch already has, and adds:

- a window and an icon for each Android app; the Back gesture, a swipe up from the bottom edge;
  landscape;
- your phone's hardware, found by itself each time Android starts;
- a strength for all of Android's vibrations (on phones with a Qualcomm motor);
- Android's location from Ubuntu Touch;
- a folder shared with Android, on phones with kernel 5.12 or later.

**This is an early version.** So far it is made for phones with a Qualcomm chip and Android 11 or later
underneath. It has been used on the OnePlus Ace 5 (as part of its Ubuntu Touch) and the Nothing Phone (1).
Back up what you would not want to lose.

## Before you start

- Ubuntu Touch 24.04-2.x, and about 3 GB free.
- The graphics addon of the same project with `--compositor`, for a window for each app. Without its fix
  Lomiri, and all open apps with it, can end when you come back to an Android app that you left with Back.
  Android then starts in one window.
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
sudo sh install.sh --images ADDRESS
```

ADDRESS is where the Android image is: it is not in the archive, and has no public address yet. The
installer downloads it (over 1 GB) and starts Android once, in your language and time zone. After a minute or
two **Android Settings** and **Android Browser** are in the app list, and every app you install in Android
appears there too.

If the download fails, `sudo /userdata/ut-android-addon/bin/addon images ADDRESS` tries again.

To update the addon later, run `sudo sh install.sh` of the new one. The Android image stays.

The Waydroid Helper app of the same project has switches for windows, notifications and the shared folder,
the list of Android's apps, and the vibration strength.

## Vibration strength

100 % is what an Android app asks for, 0 % is off, and 200 % is the most. Above 100 % the motor never gets
more than the phone's vendor allows: what is at the limit already lasts a little longer or becomes a
heavier tap instead. On the
Nothing Phone (1), whose motor is very strong, it starts at 50 %. Without Waydroid Helper:
`echo 80 > ~/.config/ut-android-addon/vibration-strength`. Android's last
vibration then comes again at the new strength, or a sample if there was none yet.

This is only for Android; Ubuntu Touch's own vibrations stay as they are.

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
| `~/.config/systemd/user/` | `waydroid-session.service`, `waydroid-gnss.service`, `waydroid-vibrator.service` |
| `~/.config/ut-android-addon/` | the vibration strength |
| `/var/lib/waydroid/overlay/` | the files for your phone's hardware, written at each start of Android, and a mark that hides Android's setup assistant |

Ubuntu Touch's own files are not touched. The changed Waydroid is only shown in place of the system's
while the addon runs, and only over the exact version it was made from.
