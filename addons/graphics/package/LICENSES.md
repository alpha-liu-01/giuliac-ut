# Licences

| Files | From | Licence |
| --- | --- | --- |
| `install.sh`, `units/`, `settings/`, `dbus/`, `bin/` (without `bin/compositor` and `bin/refresh-rate`) | giuliac-ut; `bin/gpu-run` and `bin/gpu-check` follow droidian-graphics-addon's `zink-run` and `droidian-graphics-check` | MIT (`MIT`) |
| `bin/compositor` | giuliac-ut, after stone-ut's `display-setup.sh` | GPL-3.0 (`GPL-3`) |
| `bin/refresh-rate` | giuliac-ut's `display-config.py` and stone-ut's `display-mode.py` and `display-service.py` | GPL-3.0 (`GPL-3`) |
| `lib/vulkan/*.so`, `lib/gl/*.so*` | Mesa (gitlab.freedesktop.org/mesa/mesa), changed; the exact source and the changes are listed in `lib/BUILD-INFO` | MIT, and others for single files: `mesa/` |
| `lib/loader/libvulkan.so.1` | the Khronos Vulkan loader, Ubuntu 24.04's package, unchanged | Apache-2.0: `libvulkan1.copyright` |
| `compositor/files/` | Mir 1.8.3 (Canonical), `mir-android2-platform`, qtmir, qtubuntu and a page of lomiri-system-settings (UBports, Canonical), changed. `compositor/sets/` names the component and the commit of UBports' repository; the changes are giuliac-ut's `addons/graphics/compositor/patches/` | Mir's server library GPL-2.0 or GPL-3.0; the page GPL-3.0; the others LGPL-3.0 (`GPL-2`, `GPL-3`, `LGPL-3`) |
| the X server (`/usr/bin/Xwayland` in `compositor/sets/x11.*`) | Xwayland 23.2.6 (X.Org) as Ubuntu packages it, changed: `patches/x11/xwayland/`; its libhybris part is based on UBports' xwayland-hybris (Alfred Neumayer) | MIT/X11: `xwayland.copyright` |
| the text files in `compositor/sets/x11.*` | Lomiri (`Shell.qml`, `Xwayland.lomiri`) and lxc-android-config (`qtwebengine-gpu.sh`), UBports and Canonical, changed: `patches/x11/` | GPL-3.0 (`GPL-3`) |

Source and build scripts: https://github.com/alpha-liu-01/giuliac-ut (`addons/graphics/`).
