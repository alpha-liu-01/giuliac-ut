#!/usr/bin/env python3
"""An X11 window that minimizes itself whenever it loses focus, as SDL games do (UTDeck's port item
P13, 2026-12-02).

Aperture Desk Job (SDL, "minimize on focus loss") iconified its window each time Lomiri's app
switcher took focus, and the next activation of the window aborted Lomiri in qtmir
(WrappedWindowManagementPolicy::activate(): ASSERT "extraInfo->previousState !=
Mir::MinimizedState"; tools/qtmir's qtmir-0003). This does the same without a game. Plain Python
with libxcb through ctypes (the phone has no compiler and no X tools). Run as phablet; connecting
to :0 makes Lomiri start Xwayland if it is not running:

  ssh ... 'python3 -I - :0 [SECONDS] [fullscreen]' < tools/phone-debug/x11-iconify-test.py

It maps a 600x400 window (a green fill; "fullscreen" also asks for _NET_WM_STATE_FULLSCREEN) and
for SECONDS (default 90) iconifies it (WM_CHANGE_STATE, as Xlib's XIconifyWindow) at every
FocusOut. To test: open the app switcher (the window loses focus and minimizes itself), then tap
its card to bring it back; at least twice. With qtmir before 0003 Lomiri aborts at the second
return (the session restarts); with 0003 the window comes back each time. It prints each focus
change and each WM_STATE change Mir sets (Normal, Iconic). Nothing is changed on the phone; the
window is destroyed when it ends.
"""
import ctypes as C
import sys
import time

xcb = C.CDLL("libxcb.so.1")
libc = C.CDLL(None)
libc.free.argtypes = [C.c_void_p]
vp, u8, u16, u32, i16 = C.c_void_p, C.c_uint8, C.c_uint16, C.c_uint32, C.c_int16


class Cookie(C.Structure):
    _fields_ = [("sequence", C.c_uint)]


class Screen(C.Structure):
    _fields_ = [("root", u32), ("default_colormap", u32), ("white_pixel", u32), ("black_pixel", u32),
                ("current_input_masks", u32), ("width_in_pixels", u16), ("height_in_pixels", u16),
                ("width_in_millimeters", u16), ("height_in_millimeters", u16), ("min_installed_maps", u16),
                ("max_installed_maps", u16), ("root_visual", u32), ("backing_stores", u8),
                ("save_unders", u8), ("root_depth", u8), ("allowed_depths_len", u8)]


class ScreenIter(C.Structure):
    _fields_ = [("data", C.POINTER(Screen)), ("rem", C.c_int), ("index", C.c_int)]


class AtomReply(C.Structure):
    _fields_ = [("response_type", u8), ("pad0", u8), ("sequence", u16), ("length", u32), ("atom", u32)]


def proto(lib, name, res, *args):
    f = getattr(lib, name)
    f.restype, f.argtypes = res, list(args)
    return f


connect = proto(xcb, "xcb_connect", vp, C.c_char_p, vp)
has_error = proto(xcb, "xcb_connection_has_error", C.c_int, vp)
get_setup = proto(xcb, "xcb_get_setup", vp, vp)
roots = proto(xcb, "xcb_setup_roots_iterator", ScreenIter, vp)
gen_id = proto(xcb, "xcb_generate_id", u32, vp)
create_window = proto(xcb, "xcb_create_window", Cookie, vp, u8, u32, u32, i16, i16, u16, u16, u16, u16,
                      u32, u32, C.POINTER(u32))
map_window = proto(xcb, "xcb_map_window", Cookie, vp, u32)
destroy_window = proto(xcb, "xcb_destroy_window", Cookie, vp, u32)
change_prop = proto(xcb, "xcb_change_property", Cookie, vp, u8, u32, u32, u32, u8, u32, C.c_char_p)
create_gc = proto(xcb, "xcb_create_gc", Cookie, vp, u32, u32, u32, C.POINTER(u32))
fill_rect = proto(xcb, "xcb_poly_fill_rectangle", Cookie, vp, u32, u32, u32, C.POINTER(i16 * 4))
intern = proto(xcb, "xcb_intern_atom", Cookie, vp, u8, u16, C.c_char_p)
intern_reply = proto(xcb, "xcb_intern_atom_reply", C.POINTER(AtomReply), vp, Cookie, vp)
send_event = proto(xcb, "xcb_send_event", Cookie, vp, u8, u32, u32, C.c_char_p)
get_property = proto(xcb, "xcb_get_property", Cookie, vp, u8, u32, u32, u32, u32, u32)
get_property_reply = proto(xcb, "xcb_get_property_reply", C.POINTER(u8 * 36), vp, Cookie, vp)
poll_event = proto(xcb, "xcb_poll_for_event", C.POINTER(u8 * 32), vp)
flush = proto(xcb, "xcb_flush", C.c_int, vp)
disconnect = proto(xcb, "xcb_disconnect", None, vp)

argv = sys.argv[1:]
fullscreen = "fullscreen" in argv
if fullscreen:
    argv.remove("fullscreen")
display = (argv[0] if argv and argv[0].startswith(":") else ":0").encode()
argv = [a for a in argv if not a.startswith(":")]
seconds = float(argv[0]) if argv else 90.0

c = connect(display, None)
if has_error(c):
    sys.exit(f"cannot connect to {display.decode()}")
root = roots(get_setup(c)).data[0].root


def atom(name):
    r = intern_reply(c, intern(c, 0, len(name), name.encode()), None)
    a = r.contents.atom
    libc.free(C.cast(r, vp))
    return a


WM_STATE, WM_CHANGE_STATE = atom("WM_STATE"), atom("WM_CHANGE_STATE")
NET_WM_STATE, NET_WM_STATE_FULLSCREEN = atom("_NET_WM_STATE"), atom("_NET_WM_STATE_FULLSCREEN")
SUBSTRUCTURE = 0x80000 | 0x100000  # SubstructureNotify | SubstructureRedirect


def client_message(window, type_, *data):
    """A 32-bit ClientMessage to the root window, as a window manager expects (EWMH, ICCCM)."""
    ev = bytearray(32)
    ev[0], ev[1] = 33, 32  # ClientMessage, format 32
    ev[4:8] = window.to_bytes(4, "little")
    ev[8:12] = type_.to_bytes(4, "little")
    for k, d in enumerate(data):
        ev[12 + 4 * k:16 + 4 * k] = d.to_bytes(4, "little")
    send_event(c, 0, root, SUBSTRUCTURE, bytes(ev))


def wm_state(window):
    r = get_property_reply(c, get_property(c, 0, window, WM_STATE, WM_STATE, 0, 2), None)
    if not r:
        return None
    b = bytes(r.contents)
    libc.free(C.cast(r, vp))
    length = int.from_bytes(b[16:20], "little")  # value_len
    return int.from_bytes(b[32:36], "little") if length else None


WW, WH = 600, 400
win = gen_id(c)
# A black background; StructureNotify, FocusChange and PropertyChange events.
create_window(c, 0, win, root, 0, 0, WW, WH, 0, 1, 0, 2 | 0x800,
              (u32 * 2)(0x000000, 0x20000 | 0x200000 | 0x400000))
title = b"giuliac x11 iconify test"
change_prop(c, 0, win, 39, 31, 8, len(title), title)  # WM_NAME, STRING
map_window(c, win)
if fullscreen:
    client_message(win, NET_WM_STATE, 1, NET_WM_STATE_FULLSCREEN, 0, 1)  # add, source: application
gc = gen_id(c)
create_gc(c, gc, win, 4, (u32 * 1)(0x00C000))  # GCForeground, green
flush(c)
names = {1: "Normal", 3: "Iconic", None: "none"}
print(f"window {WW}x{WH}{' (fullscreen asked)' if fullscreen else ''} for {seconds:g} s: open the app "
      "switcher, then bring the window back from its card, at least twice", flush=True)

start = time.time()
last_state, iconified, restored, focus_outs = None, 0, 0, 0
while time.time() < start + seconds:
    ev = poll_event(c)
    while ev:
        b = bytes(ev.contents)
        kind = b[0] & 0x7F
        libc.free(C.cast(ev, vp))
        t = time.time() - start
        if kind == 9:  # FocusIn
            print(f"{t:6.1f} s focus in", flush=True)
        elif kind == 10:  # FocusOut: minimize, as SDL does
            focus_outs += 1
            print(f"{t:6.1f} s focus out: iconifying (WM_CHANGE_STATE IconicState)", flush=True)
            client_message(win, WM_CHANGE_STATE, 3)
            iconified += 1
        ev = poll_event(c)
    fill_rect(c, win, gc, 1, C.pointer((i16 * 4)(0, 0, WW, WH)))
    state = wm_state(win)
    if state != last_state:
        t = time.time() - start
        print(f"{t:6.1f} s WM_STATE {names.get(state, state)}", flush=True)
        if last_state == 3 and state == 1:
            restored += 1
        last_state = state
    flush(c)
    if has_error(c):
        sys.exit("the X connection broke (did Lomiri restart?)")
    time.sleep(0.2)

destroy_window(c, win)
flush(c)
disconnect(c)
print(f"done: {focus_outs} focus losses, {iconified} iconify requests, {restored} returns from Iconic "
      "to Normal; window destroyed")
