# Instructions for AI agents

You are helping someone put this graphics addon on an Ubuntu Touch phone, or change it. Read `package/README.md` (what it
does) and `docs/porting.md` (the steps, and what each message means) first.

## Rules

- **Ask before each thing that changes the phone:** installing, removing, restarting Lomiri (it closes all open apps),
  rebooting, flashing. One yes is for one action. Reading is fine.
- **`install.sh --check --x11` first.** It writes nothing. Show the person what it says.
- **One part at a time:** drivers, then `--compositor`, then `--x11`, with a restart and an unlock by the person in between.
  Before `--compositor`, tell them the way back from a black screen (README), as they cannot read it then.
- **Never get around the check of the system's files.** Do not edit the sums in `compositor/sets/`, and do not copy the libraries
  over the system's. A library from another build can leave the phone without a screen. Build for that version instead.
- **Never try to get past the lock screen.** Ask the person to unlock it.
- **Do not guess facts about a phone; read them.** Say what you measured, on which phone, and how. "It should work" is not
  a result, and neither is a test in the container: it has no GPU.
- **Logs and screenshots can hold private things.** Filter them on the phone, and take screenshots only of your own test windows.
- UBports does not merge AI-written changes. Do not open merge requests or write comments there for the person.

## Look at a phone (read only)

```sh
uname -r; cat /sys/class/kgsl/kgsl-3d0/gpu_model; echo; grep VERSION_ID /etc/os-release
system-image-cli -i                                            # may need sudo
ls -l /dev/kgsl-3d0 /dev/dma_heap/system                       # pictures shared with X11 need the second one
device-info get XwaylandShm                                    # "true": the port keeps X11 off the GPU
grep -E " /(usr|etc)/" /proc/self/mountinfo | cut -d' ' -f4,5  # files a port already shows in place of others
sudo sh install.sh --check --x11
```

Over `adb shell`, programs for the session need `XDG_RUNTIME_DIR=/run/user/32011`, and D-Bus calls
`DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/32011/bus`. `adb push` drops the executable bit.

## Try files without installing them

`bin/compositor` takes its folder from `UT_GRAPHICS_ADDON`, so a copy in the phone's `/tmp` can be used until the next reboot:
`compositor start`, then one restart of `lightdm`, with the person's yes. Have a script that takes the files off again if
Lomiri is not up after a minute. Check the libraries before that in a private place: `unshare -m`, mount them there, and look up every symbol
with `LD_TRACE_LOADED_OBJECTS=1 LD_WARN=yes LD_BIND_NOW=1 /lib/ld-linux-aarch64.so.1 FILE`.

## Change the addon

- `mesa/`: the drivers. `compositor/`: the rebuilt files, their patches (`patches/x11/` is a set of its own) and the
  recorded versions (`releases/`). `package/`: what runs on the phone. `tests/`: run all of them after a change, on each recorded version.
- Patches apply without fuzz, in the order of their names, and say why they exist. Keep where they came from.
- The programs on the phone are plain `sh` and Python 3 with what Ubuntu Touch has. The system's own files are never written to.
- A new file that ships needs a line in `package/LICENSES.md` and in the repository's `NOTICE.md`.
- After a change to `compositor/build.sh`, build without patches (`NOPATCH=1`) and compare with the system's files: that shows
  whether the build itself is right.
