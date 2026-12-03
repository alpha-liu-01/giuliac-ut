#!/usr/bin/env python3
"""Watch X11 windows come and go on Lomiri's Xwayland, read only (UTDeck's port item P14; 2026-12-02).

Prints, with times in milliseconds, what happens to top-level windows: created (size, position),
mapped, configured (moved or resized), _NET_WM_STATE asked for by client messages, and the
_NET_WM_STATE the window manager (Mir) sets on them. For a game that should come up fullscreen and
does not (Lomiri restoring it right after its start), this shows who changed what, and when. After
UTDeck's xevents.py. Plain Python with libxcb through ctypes. Run as phablet while the game starts:

  ssh ... 'python3 -I - :0 [SECONDS]' < tools/phone-debug/x11-window-watch.py

It selects SubstructureNotify on the root window (allowed beside the window manager's
SubstructureRedirect) and PropertyChange on each new top-level window. Nothing is changed.
"""
import ctypes as C
import struct
import sys
import time

xcb = C.CDLL("libxcb.so.1")
libc = C.CDLL(None)
libc.free.argtypes = [C.c_void_p]
vp, u8, u16, u32 = C.c_void_p, C.c_uint8, C.c_uint16, C.c_uint32


class Cookie(C.Structure):
    _fields_ = [("sequence", C.c_uint)]


class Screen(C.Structure):
    _fields_ = [("root", u32)]


class ScreenIter(C.Structure):
    _fields_ = [("data", C.POINTER(Screen)), ("rem", C.c_int), ("index", C.c_int)]


def proto(name, res, *args):
    f = getattr(xcb, name)
    f.restype, f.argtypes = res, list(args)
    return f


connect = proto("xcb_connect", vp, C.c_char_p, vp)
has_error = proto("xcb_connection_has_error", C.c_int, vp)
get_setup = proto("xcb_get_setup", vp, vp)
roots = proto("xcb_setup_roots_iterator", ScreenIter, vp)
flush = proto("xcb_flush", C.c_int, vp)
poll_event = proto("xcb_poll_for_event", C.POINTER(u8 * 32), vp)
change_attrs = proto("xcb_change_window_attributes", Cookie, vp, u32, u32, C.POINTER(u32))
intern = proto("xcb_intern_atom", Cookie, vp, u8, u16, C.c_char_p)
intern_reply = proto("xcb_intern_atom_reply", C.POINTER(u8 * 12), vp, Cookie, vp)
get_atom_name = proto("xcb_get_atom_name", Cookie, vp, u32)
get_atom_name_reply = proto("xcb_get_atom_name_reply", vp, vp, Cookie, vp)
get_property = proto("xcb_get_property", Cookie, vp, u8, u32, u32, u32, u32, u32)
get_property_reply = proto("xcb_get_property_reply", vp, vp, Cookie, vp)


def reply_bytes(ptr):
    if not ptr:
        return None
    head = C.string_at(ptr, 32)
    data = C.string_at(ptr, 32 + 4 * struct.unpack_from("<I", head, 4)[0])
    libc.free(ptr)
    return data


argv = sys.argv[1:]
display = (argv[0] if argv and argv[0].startswith(":") else ":0").encode()
seconds = float(next((a for a in argv if not a.startswith(":")), 60))
c = connect(display, None)
if has_error(c):
    sys.exit(f"cannot connect to {display.decode()}")
root = roots(get_setup(c)).data[0].root


def atom(name):
    r = intern_reply(c, intern(c, 0, len(name), name.encode()), None)
    a = struct.unpack_from("<I", bytes(r.contents), 8)[0]
    libc.free(C.cast(r, vp))
    return a


names = {}


def atom_name(a):
    if a not in names:
        data = reply_bytes(get_atom_name_reply(c, get_atom_name(c, a), None))
        names[a] = data[32:32 + struct.unpack_from("<H", data, 8)[0]].decode() if data else str(a)
    return names[a]


NET_WM_STATE = atom("_NET_WM_STATE")


def net_wm_state(window):
    data = reply_bytes(get_property_reply(c, get_property(c, 0, window, NET_WM_STATE, 4, 0, 16), None))
    n = struct.unpack_from("<I", data, 16)[0] if data else 0
    return [atom_name(a).replace("_NET_WM_STATE_", "") for a in struct.unpack_from(f"<{n}I", data, 32)] if n else []


change_attrs(c, root, 0x800, (u32 * 1)(0x80000))  # CWEventMask: SubstructureNotify
flush(c)
start = time.time()
print(f"watching top-level windows on {display.decode()} for {seconds:g} s (times in ms)", flush=True)


def say(text):
    print(f"{time.strftime('%H:%M:%S')}.{int(time.time() * 1000) % 1000:03d} {text}", flush=True)


while time.time() < start + seconds:
    ev = poll_event(c)
    if not ev:
        time.sleep(0.001)
        continue
    b = bytes(ev.contents)
    libc.free(C.cast(ev, vp))
    kind = b[0] & 0x7F
    if kind == 16:  # CreateNotify: parent, window, x, y, w, h, border, override
        parent, win, x, y, w, h, bw, override = struct.unpack_from("<IIhhHHHB", b, 4)
        if parent == root:
            change_attrs(c, win, 0x800, (u32 * 1)(0x400000))  # PropertyChange on it
            flush(c)
            say(f"create 0x{win:x} {w}x{h}+{x}+{y}{' override-redirect' if override else ''}")
    elif kind == 19:  # MapNotify: event, window
        win = struct.unpack_from("<I", b, 8)[0]
        say(f"map 0x{win:x}")
    elif kind == 18:  # UnmapNotify
        win = struct.unpack_from("<I", b, 8)[0]
        say(f"unmap 0x{win:x}")
    elif kind == 17:  # DestroyNotify
        win = struct.unpack_from("<I", b, 8)[0]
        say(f"destroy 0x{win:x}")
    elif kind == 22:  # ConfigureNotify: event, window, above, x, y, w, h
        event, win = struct.unpack_from("<II", b, 4)
        if event == root:
            x, y, w, h = struct.unpack_from("<hhHH", b, 16)
            say(f"configure 0x{win:x} {w}x{h}+{x}+{y}")
    elif kind == 33:  # ClientMessage: format, window, type, data
        win, mtype = struct.unpack_from("<II", b, 4)
        data = struct.unpack_from("<5I", b, 12)
        if mtype == NET_WM_STATE:
            action = {0: "remove", 1: "add", 2: "toggle"}.get(data[0], str(data[0]))
            props = [atom_name(a).replace("_NET_WM_STATE_", "") for a in data[1:3] if a]
            say(f"client message 0x{win:x} _NET_WM_STATE {action} {' '.join(props)}")
        else:
            say(f"client message 0x{win:x} {atom_name(mtype)} {data}")
    elif kind == 28:  # PropertyNotify: window, atom, time, state
        win, prop = struct.unpack_from("<II", b, 4)
        if prop == NET_WM_STATE:
            say(f"_NET_WM_STATE of 0x{win:x}: {', '.join(net_wm_state(win)) or 'none'}")
print("done", flush=True)
