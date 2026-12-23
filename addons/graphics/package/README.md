# Graphics addon for Ubuntu Touch 24.04-2.x

Vulkan and desktop OpenGL for programs you run yourself, on phones with an Adreno GPU: Mesa's open source
drivers, Turnip (Vulkan) and Zink (OpenGL up to 4.6), which Ubuntu Touch does not have. Ubuntu Touch's
own graphics (Lomiri and its apps) stay as they are; only programs started with `gpu-run` use this.

If you ask for it, it also fixes **Ubuntu Touch's own display**: see "Display libraries with fixes" below.

**This is an early version.** Its driver has run on the OnePlus Ace 5 (Adreno 750). The same source and
changes have also run on the Adreno 619 and 642L. The installer has not been used on a phone yet.

## Which phones

- An Adreno 6xx, 7xx or 8xx. Older ones do not work.
- Kernel 5.4 or later. Older kernels have never been tried: it may work, and a report would help.

## Install

In a terminal (the Terminal app, or `adb shell` from a computer), in the folder with the archive:

```sh
tar -xf ut-graphics-addon-VERSION.tar.xz
cd ut-graphics-addon-VERSION
sudo sh install.sh --check
sudo sh install.sh
```

The line with `--check` writes nothing and says whether your phone fits. The last one installs, then
tries the driver.

## Use

Open a new terminal, then:

```sh
gpu-run PROGRAM
```

- `gpu-check` says what works on this phone. Please add its output to a report.
- **Programs for X11** draw on the GPU at full speed only if the phone's X server can take pictures from
  it; `gpu-check --x11` says so. If not, use `gpu-run --x11-copy PROGRAM`, which is slower
  and does not wait for the screen.
- **OpenGL on Wayland** may stay below a fast screen's rate: 83 frames a second on the Ace 5's 120 Hz. With
  `vblank_mode=0 gpu-run PROGRAM` it does not wait for the screen: faster, and more heat.
- 64-bit ARM programs only.
- Apps from the OpenStore keep using the phone's own driver.

## Display libraries with fixes

```sh
sudo sh install.sh --compositor
```

Then restart the phone, and unlock it once. Lomiri and the apps then use rebuilt copies of six of Ubuntu
Touch's own files:

- on Qualcomm phones with a 90 or 120 Hz screen, more than 60 frames a second in Lomiri, where the
  display code waited one frame too long (measured on one phone: 55 to 62 before, 96 to 100 after);
- apps know the screen's real rate, and follow it when it changes;
- Lomiri no longer crashes with some programs' windows, or when a window that minimized itself comes back;
- screenshots and screen recording no longer use up the graphics memory.

This part is new. Its files have run on the OnePlus Ace 5 (Adreno 750), and the same fixes on a phone with an
Adreno 619. It has not been installed from this package on a phone yet.

They are made for **24.04-2.x stable, version 3**. On another version, or after an update that brings a newer
library, the system's own is used, and nothing breaks; a newer addon brings the fixes back.

**If the screen stays black:** hold the power button until the phone restarts. After two such starts in a row
the third one uses the system's own libraries again, and it stays that way until you say otherwise.

```sh
sudo /userdata/ut-graphics-addon/bin/compositor status   # what is used, and why not
sudo /userdata/ut-graphics-addon/bin/compositor off      # not from the next start on
sudo /userdata/ut-graphics-addon/bin/compositor on       # again
```

Two starts that end by a power cut or a forced restart before you have unlocked the phone count too, even if the
screen was fine: then use `on`.

## For app and port makers

An unconfined app may use the driver where it is: `/userdata/ut-graphics-addon/lib/vulkan/icd.json` for
`VK_DRIVER_FILES`, with the Vulkan loader in `lib/loader/`. `bin/gpu-run` shows every setting. Check that
the folder exists, and fall back to your own way if not.

## Remove

```sh
sudo sh /userdata/ut-graphics-addon/bin/uninstall
```

## What it changes on the phone

`/userdata/ut-graphics-addon/`, and the links `gpu-run` and `gpu-check` in `~/.local/bin/`. Nothing runs at
boot, unless you chose the display libraries: then also `ut-graphics-addon.service` and
`ut-graphics-addon-watch.service` in `/etc/systemd/system/`. The system's own files are never changed; the
copies are only shown in their place until the phone is turned off. Programs using it may keep compiled shaders in `~/.cache/mesa_shader_cache/`.
