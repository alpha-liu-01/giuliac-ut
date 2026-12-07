#!/usr/bin/env python3
"""What screen X11 programs see on Lomiri's Xwayland, and how a screen-sized window is treated
(UTDeck's "a landscape X screen", P7; 2026-12-02).

Lomiri turns its shell inside its own scene, so Xwayland's outputs stayed portrait (1264x2780 on
the Ace 5) while a game held sideways had a landscape window. With giuliac-ut's Lomiri patch
0002, qtmir-0004 and mir1-0003, Mir tells Xwayland its outputs are turned while Lomiri shows
landscape, and makes a window covering the whole screen fullscreen. Plain Python with libxcb and
libxcb-randr through ctypes (the phone has no compiler and no X tools). Run as phablet; connecting
makes Lomiri start Xwayland if it is not running:

  ssh ... 'python3 -I - :0' < tools/phone-debug/x11-screen-probe.py              # the screen now
  ssh ... 'python3 -I - :0 --watch 30' < tools/phone-debug/x11-screen-probe.py   # turn the phone
  ssh ... 'python3 -I - :0 --window 30' < tools/phone-debug/x11-screen-probe.py  # tap the window

Default: the root window's size, and RandR's outputs (their modes, the current one first) and
CRTCs (position, size, rotation): what a game reads as the desktop and its resolution list.
--watch SECONDS: the same, then every change of the root window's size while it runs (turn the
phone between portrait and landscape).
--window SECONDS: a window without decorations at 0,0 of the screen's size, as a game's borderless
"fullscreen" (four stripes, red, green, blue and white from the top). It prints the size Lomiri
gives it (ConfigureNotify), its _NET_WM_STATE (FULLSCREEN when Mir made it fullscreen), and each
tap or click on it with its window and root coordinates (taps near the far edge show whether
touch reaches the whole window). "--window SECONDS netwm" instead maps a 1280x720 window and
then asks for fullscreen with a _NET_WM_STATE client message, as SDL does once a window is shown;
"--window SECONDS prestate" maps a 1280x720 window whose _NET_WM_STATE already says FULLSCREEN,
as SDL2 creates a window that starts fullscreen; "--window SECONDS game" maps the screen-sized
borderless window and asks for fullscreen right after mapping, as Aperture Desk Job does (UTDeck's
P14: Lomiri then undid the fullscreen in four starts out of five). "delay=MS" sets how long
netwm waits after mapping before it asks (default 500 ms): around 10-40 ms the request races
Lomiri's first frame of the window. The last line gives the window's size and _NET_WM_STATE at the
end. Nothing is changed on the phone; the window is destroyed at the
end. With "controls" the window also shows the hit areas of UTDeck's default touch
controls (black boxes, a white square at each centre), for xwayland-0007's test (UTDeck's P16).
"""
import ctypes as C
import struct
import sys
import time

xcb = C.CDLL("libxcb.so.1")
randr = C.CDLL("libxcb-randr.so.0")
libc = C.CDLL(None)
libc.free.argtypes = [C.c_void_p]
vp, u8, u16, u32, i16 = C.c_void_p, C.c_uint8, C.c_uint16, C.c_uint32, C.c_int16


class Cookie(C.Structure):
    _fields_ = [("sequence", C.c_uint)]


class Screen(C.Structure):
    _fields_ = [("root", u32), ("default_colormap", u32), ("white_pixel", u32), ("black_pixel", u32),
                ("current_input_masks", u32), ("width_in_pixels", u16), ("height_in_pixels", u16)]


class ScreenIter(C.Structure):
    _fields_ = [("data", C.POINTER(Screen)), ("rem", C.c_int), ("index", C.c_int)]


class Extension(C.Structure):
    _fields_ = [("name", C.c_char_p), ("global_id", C.c_int)]


def proto(lib, name, res, *args):
    f = getattr(lib, name)
    f.restype, f.argtypes = res, list(args)
    return f


connect = proto(xcb, "xcb_connect", vp, C.c_char_p, vp)
has_error = proto(xcb, "xcb_connection_has_error", C.c_int, vp)
get_setup = proto(xcb, "xcb_get_setup", vp, vp)
roots = proto(xcb, "xcb_setup_roots_iterator", ScreenIter, vp)
gen_id = proto(xcb, "xcb_generate_id", u32, vp)
flush = proto(xcb, "xcb_flush", C.c_int, vp)
disconnect = proto(xcb, "xcb_disconnect", None, vp)
poll_event = proto(xcb, "xcb_poll_for_event", C.POINTER(u8 * 32), vp)
get_geometry = proto(xcb, "xcb_get_geometry", Cookie, vp, u32)
get_geometry_reply = proto(xcb, "xcb_get_geometry_reply", C.POINTER(u8 * 24), vp, Cookie, vp)
change_attrs = proto(xcb, "xcb_change_window_attributes", Cookie, vp, u32, u32, C.POINTER(u32))
create_window = proto(xcb, "xcb_create_window", Cookie, vp, u8, u32, u32, i16, i16, u16, u16, u16, u16,
                      u32, u32, C.POINTER(u32))
map_window = proto(xcb, "xcb_map_window", Cookie, vp, u32)
destroy_window = proto(xcb, "xcb_destroy_window", Cookie, vp, u32)
change_prop = proto(xcb, "xcb_change_property", Cookie, vp, u8, u32, u32, u32, u8, u32, C.c_char_p)
get_property = proto(xcb, "xcb_get_property", Cookie, vp, u8, u32, u32, u32, u32, u32)
get_property_reply = proto(xcb, "xcb_get_property_reply", vp, vp, Cookie, vp)
intern = proto(xcb, "xcb_intern_atom", Cookie, vp, u8, u16, C.c_char_p)
intern_reply = proto(xcb, "xcb_intern_atom_reply", C.POINTER(u8 * 12), vp, Cookie, vp)
get_atom_name = proto(xcb, "xcb_get_atom_name", Cookie, vp, u32)
get_atom_name_reply = proto(xcb, "xcb_get_atom_name_reply", vp, vp, Cookie, vp)
create_gc = proto(xcb, "xcb_create_gc", Cookie, vp, u32, u32, u32, C.POINTER(u32))
change_gc = proto(xcb, "xcb_change_gc", Cookie, vp, u32, u32, C.POINTER(u32))
fill_rect = proto(xcb, "xcb_poly_fill_rectangle", Cookie, vp, u32, u32, u32, C.POINTER(i16 * 4))
rr_query_version = proto(randr, "xcb_randr_query_version", Cookie, vp, u32, u32)
rr_query_version_reply = proto(randr, "xcb_randr_query_version_reply", vp, vp, Cookie, vp)
rr_resources = proto(randr, "xcb_randr_get_screen_resources_current", Cookie, vp, u32)
rr_resources_reply = proto(randr, "xcb_randr_get_screen_resources_current_reply", vp, vp, Cookie, vp)
rr_output_info = proto(randr, "xcb_randr_get_output_info", Cookie, vp, u32, u32)
rr_output_info_reply = proto(randr, "xcb_randr_get_output_info_reply", vp, vp, Cookie, vp)
rr_crtc_info = proto(randr, "xcb_randr_get_crtc_info", Cookie, vp, u32, u32)
rr_crtc_info_reply = proto(randr, "xcb_randr_get_crtc_info_reply", vp, vp, Cookie, vp)


def reply_bytes(ptr):
    """A reply's bytes: 32 bytes and 4 times its length field more."""
    if not ptr:
        return None
    head = C.string_at(ptr, 32)
    data = C.string_at(ptr, 32 + 4 * struct.unpack_from("<I", head, 4)[0])
    libc.free(ptr)
    return data


# "controls": UTDeck's default touch layout (tools/ut-probe/touch-default.layout in UTDeck), each
# control's hit area drawn as a black box with a white square at its centre, for xwayland-0007's
# test (UTDeck's P16): (name, shape, centre x and y as fractions of the picture, size in heights)
CONTROLS = [("lt", "pill", .09, .1, .09), ("lb", "pill", .19, .1, .09), ("rb", "pill", .81, .1, .09),
            ("rt", "pill", .91, .1, .09), ("menu", "round", .5, .09, .085), ("back", "pill", .43, .21, .075),
            ("start", "pill", .57, .21, .075), ("y", "round", .86, .42, .13), ("x", "round", .8, .56, .13),
            ("b", "round", .92, .56, .13), ("a", "round", .86, .7, .13), ("dpad", "dpad", .1, .5, .26),
            ("ls", "stick", .22, .79, .28), ("rs", "stick", .68, .8, .24)]
HALF = {"round": (.6, .6), "pill": (1.1, .6), "dpad": (.55, .55), "stick": (.75, .75)}


def control_boxes(w, h, screen=None):
    """(x, y, width, height, colour) of each control's hit area's bounding box, then of its centre's square,
    in a w x h picture. With screen (its width and height), the controls cover the whole screen, as
    xwayland-0007 looks fingers up, and the picture is shown fitted and centred on it, as Xwayland scales
    it (bars, or filling it within 1 % of its shape): each box is drawn where it is on the screen, and
    the parts on the bars cannot be drawn."""
    sw, sh = screen or (w, h)
    k = min(sw / w, sh / h)
    if abs((w / h) / (sw / sh) - 1) <= 0.01:
        k = None
    dw, dh = (sw, sh) if k is None else (w * k, h * k)
    ox, oy = (sw - dw) / 2, (sh - dh) / 2

    def pic(x, y):
        return (x - ox) * w / dw, (y - oy) * h / dh

    out = []
    for _, shape, cx, cy, s in CONTROLS:
        hx, hy = HALF[shape][0] * s * sh, HALF[shape][1] * s * sh
        x0, y0 = pic(cx * sw - hx, cy * sh - hy)
        x1, y1 = pic(cx * sw + hx, cy * sh + hy)
        out.append((int(x0), int(y0), int(x1 - x0), int(y1 - y0), 0x000000))
    for _, _, cx, cy, _ in CONTROLS:
        x, y = pic(cx * sw, cy * sh)
        out.append((int(x) - 12, int(y) - 12, 24, 24, 0xFFFFFF))
    return [(max(x, 0), max(y, 0), min(bw + min(x, 0), w - max(x, 0)), min(bh + min(y, 0), h - max(y, 0)), c)
            for x, y, bw, bh, c in out if x < w and y < h and x + bw > 0 and y + bh > 0]


argv = sys.argv[1:]
controls = "controls" in argv
if controls:
    argv.remove("controls")
netwm = "netwm" in argv
if netwm:
    argv.remove("netwm")
prestate = "prestate" in argv
if prestate:
    argv.remove("prestate")
game = "game" in argv
if game:
    argv.remove("game")
delay_ms = 500.0
for a in list(argv):
    if a.startswith("delay="):
        delay_ms = float(a[6:])
        argv.remove(a)
mode, seconds = "show", 0.0
for opt in ("--watch", "--window"):
    if opt in argv:
        i = argv.index(opt)
        mode = opt[2:]
        n = 2 if len(argv) > i + 1 and argv[i + 1].replace(".", "", 1).isdigit() else 1
        seconds = float(argv[i + 1]) if n == 2 else 30.0
        del argv[i:i + n]
display = (argv[0] if argv else ":0").encode()
c = connect(display, None)
if has_error(c):
    sys.exit(f"cannot connect to {display.decode()}")
root = roots(get_setup(c)).data[0].root


def root_size():
    r = get_geometry_reply(c, get_geometry(c, root), None)
    b = bytes(r.contents)
    libc.free(C.cast(r, vp))
    return struct.unpack_from("<HH", b, 16)


def atom(name):
    r = intern_reply(c, intern(c, 0, len(name), name.encode()), None)
    a = struct.unpack_from("<I", bytes(r.contents), 8)[0]
    libc.free(C.cast(r, vp))
    return a


def atom_name(a):
    data = reply_bytes(get_atom_name_reply(c, get_atom_name(c, a), None))
    n = struct.unpack_from("<H", data, 8)[0]
    return data[32:32 + n].decode()


ROTATIONS = {1: "normal", 2: "90", 4: "180", 8: "270"}


def show_screen():
    w, h = root_size()
    print(f"root window (the X screen): {w}x{h}")
    reply_bytes(rr_query_version_reply(c, rr_query_version(c, 1, 6), None))
    res = reply_bytes(rr_resources_reply(c, rr_resources(c, root), None))
    if not res:
        print("RandR: no screen resources")
        return
    ncrtc, nout, nmode = struct.unpack_from("<HHH", res, 16)
    crtcs = struct.unpack_from(f"<{ncrtc}I", res, 32)
    outputs = struct.unpack_from(f"<{nout}I", res, 32 + 4 * ncrtc)
    modes = {}
    for k in range(nmode):
        mid, mw, mh = struct.unpack_from("<IHH", res, 32 + 4 * (ncrtc + nout) + 32 * k)
        modes[mid] = (mw, mh)
    for out in outputs:
        info = reply_bytes(rr_output_info_reply(c, rr_output_info(c, out, 0), None))
        nmodes, npref, nclones, name_len = struct.unpack_from("<HHHH", info, 28)
        ids = struct.unpack_from(f"<{nmodes}I", info, 36 + 4 * struct.unpack_from("<H", info, 26)[0])
        name = info[36 + 4 * (struct.unpack_from("<H", info, 26)[0] + nmodes + nclones):][:name_len].decode()
        sizes = [f"{modes[m][0]}x{modes[m][1]}" for m in ids if m in modes]
        print(f"RandR output {name}: {len(sizes)} modes: {', '.join(sizes)}")
    for crtc in crtcs:
        info = reply_bytes(rr_crtc_info_reply(c, rr_crtc_info(c, crtc, 0), None))
        x, y, cw, ch, cmode, rot = struct.unpack_from("<hhHHIH", info, 12)
        if cmode:
            print(f"RandR CRTC {crtc}: {cw}x{ch} at {x},{y}, rotation {ROTATIONS.get(rot, rot)}, "
                  f"mode {modes.get(cmode, ('?', '?'))[0]}x{modes.get(cmode, ('?', '?'))[1]}")


show_screen()
if mode == "show":
    disconnect(c)
    sys.exit(0)

start = time.time()
if mode == "watch":
    change_attrs(c, root, 0x800, (u32 * 1)(0x20000))  # CWEventMask: StructureNotify on the root
    flush(c)
    print(f"watching the screen's size for {seconds:g} s: turn the phone", flush=True)
    while time.time() < start + seconds:
        ev = poll_event(c)
        while ev:
            b = bytes(ev.contents)
            libc.free(C.cast(ev, vp))
            if b[0] & 0x7F == 22 and struct.unpack_from("<I", b, 8)[0] == root:  # ConfigureNotify
                w, h = struct.unpack_from("<HH", b, 20)
                print(f"{time.time() - start:6.1f} s the X screen is now {w}x{h}", flush=True)
            ev = poll_event(c)
        time.sleep(0.1)
    show_screen()
    disconnect(c)
    sys.exit(0)

# --window: a borderless window covering the screen, as a game's "fullscreen"
NET_WM_STATE = atom("_NET_WM_STATE")
W, H = root_size()
if netwm or prestate:
    W, H = 1280, 720
win = gen_id(c)
# A black background; Exposure, ButtonPress, StructureNotify, PropertyChange.
create_window(c, 0, win, root, 0, 0, W, H, 0, 1, 0, 2 | 0x800,
              (u32 * 2)(0x000000, 0x8000 | 0x4 | 0x20000 | 0x400000))
motif = atom("_MOTIF_WM_HINTS")
change_prop(c, 0, win, motif, motif, 32, 5, struct.pack("<5I", 2, 0, 0, 0, 0))  # no decorations
title = b"giuliac x11 screen probe"
change_prop(c, 0, win, 39, 31, 8, len(title), title)  # WM_NAME, STRING
if prestate:
    change_prop(c, 0, win, NET_WM_STATE, 4, 32, 1, struct.pack("<I", atom("_NET_WM_STATE_FULLSCREEN")))
    print("set _NET_WM_STATE to FULLSCREEN before mapping", flush=True)
map_window(c, win)
if netwm or game:
    send_event = proto(xcb, "xcb_send_event", Cookie, vp, u8, u32, u32, C.c_char_p)
    ev = bytearray(32)
    ev[0], ev[1] = 33, 32  # ClientMessage, format 32: _NET_WM_STATE add FULLSCREEN, from an application
    struct.pack_into("<IIIIIII", ev, 4, win, NET_WM_STATE, 1, atom("_NET_WM_STATE_FULLSCREEN"), 0, 1, 0)
    flush(c)
    time.sleep(0.002 if game else delay_ms / 1000)
    send_event(c, 0, root, 0x80000 | 0x100000, bytes(ev))  # SubstructureNotify | SubstructureRedirect
    print("asked for fullscreen with _NET_WM_STATE", flush=True)
gc = gen_id(c)
create_gc(c, gc, win, 4, (u32 * 1)(0))
flush(c)
print(f"window {W}x{H} at 0,0 without decorations for {seconds:g} s: tap it, near the edges too",
      flush=True) if not (netwm or prestate) else print(f"window {W}x{H} for {seconds:g} s: tap it, near the edges too",
                                          flush=True)
size, last_state = (W, H), None
while time.time() < start + seconds:
    ev = poll_event(c)
    while ev:
        b = bytes(ev.contents)
        libc.free(C.cast(ev, vp))
        t = time.time() - start
        kind = b[0] & 0x7F
        if kind == 22 and struct.unpack_from("<I", b, 8)[0] == win:  # ConfigureNotify
            x, y, w, h = struct.unpack_from("<hhHH", b, 16)
            if (w, h) != size or t < 1:
                print(f"{t:6.1f} s window {w}x{h} at {x},{y} (given by Lomiri)", flush=True)
            size = (w, h)
        elif kind == 4:  # ButtonPress
            root_x, root_y, ev_x, ev_y = struct.unpack_from("<hhhh", b, 20)
            print(f"{t:6.1f} s press at {ev_x},{ev_y} in the window ({root_x},{root_y} on the screen; "
                  f"the window is {size[0]}x{size[1]})", flush=True)
        ev = poll_event(c)
    data = reply_bytes(get_property_reply(c, get_property(c, 0, win, NET_WM_STATE, 4, 0, 16), None))
    n = struct.unpack_from("<I", data, 16)[0] if data else 0
    state = sorted(atom_name(a).replace("_NET_WM_STATE_", "") for a in struct.unpack_from(f"<{n}I", data, 32)) if n else []
    if state != last_state:
        print(f"{time.time() - start:6.1f} s _NET_WM_STATE: {', '.join(state) or 'none'}", flush=True)
        last_state = state
    for k, colour in enumerate((0xFF0000, 0x00FF00, 0x0000FF, 0xFFFFFF)):
        change_gc(c, gc, 4, (u32 * 1)(colour))
        fill_rect(c, win, gc, 1, C.pointer((i16 * 4)(0, k * (size[1] // 4), size[0], size[1] // 4)))
    for x, y, bw, bh, colour in (control_boxes(*size) if controls else []):
        change_gc(c, gc, 4, (u32 * 1)(colour))
        fill_rect(c, win, gc, 1, C.pointer((i16 * 4)(x, y, bw, bh)))
    flush(c)
    time.sleep(0.2)
print(f"end: window {size[0]}x{size[1]}, _NET_WM_STATE: {', '.join(last_state or []) or 'none'}", flush=True)
destroy_window(c, win)
flush(c)
disconnect(c)
print("window destroyed")
