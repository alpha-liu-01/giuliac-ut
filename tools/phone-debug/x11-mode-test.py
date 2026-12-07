#!/usr/bin/env python3
"""A game's lower resolution on Lomiri's Xwayland (UTDeck's P15; 2026-12-03).

An X11 game changes resolution by asking RandR for a smaller mode, then sizing its fullscreen
window to it. Xwayland fakes the mode for that game alone; with giuliac-ut's xwayland-0005 it shows
the window scaled to the whole output itself (Mir has no wp_viewporter), and with mir1-0005 Lomiri's
Mir keeps the fullscreen window at the mode's size. This does what SDL2 does for a fullscreen
window with a display mode, with plain Python, libxcb and libxcb-randr through ctypes (the phone has
no compiler and no X tools). Run as phablet; connecting makes Lomiri start Xwayland if it is not
running:

  ssh ... 'python3 -I - :0' < tools/phone-debug/x11-mode-test.py                  # the modes only
  ssh ... 'python3 -I - :0 1576x720 30' < tools/phone-debug/x11-mode-test.py      # tap the corners
  ssh ... 'python3 -I - :0 1920x1080 20' < tools/phone-debug/x11-mode-test.py     # 16:9: bars

Without a mode: the RandR output's modes (the resolution list a game reads), then nothing else.
With WIDTHxHEIGHT [SECONDS]: a borderless window of the screen's size at 0,0, made fullscreen (as a
game at the desktop resolution); after 1 s RandR is set to that mode and the window sized to it
(RandR's SetCrtcConfig, then a configure request and _NET_WM_STATE FULLSCREEN, as SDL2 does); for
SECONDS (default 30) it prints the window's size and position (ConfigureNotify), _NET_WM_STATE, the
window's _XWAYLAND_RANDR_EMU_MONITOR_RECTS, the root size the game is told, and every tap or click
with its window coordinates. The window shows four stripes (red, green, blue, grey from the top), a
white frame 8 pixels wide on its edges and a yellow square of 48 pixels in each corner: scaled, the
frame should be on the screen's edges (or on the bars' inner edges, for a mode of another shape).
Then the output's own mode is set back, the window's size printed for 3 s more (it should be the
screen's again), and the window destroyed. Xwayland forgets the mode by itself when the program
ends. Nothing is changed on the phone. A last argument "controls" also draws the hit areas of
UTDeck's default touch controls (black boxes, a white square at each centre), for xwayland-0007's
test (UTDeck's P16): where they are on the whole screen, so parts on the bars are not drawn.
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
configure_window = proto(xcb, "xcb_configure_window", Cookie, vp, u32, u16, C.POINTER(u32))
map_window = proto(xcb, "xcb_map_window", Cookie, vp, u32)
destroy_window = proto(xcb, "xcb_destroy_window", Cookie, vp, u32)
send_event = proto(xcb, "xcb_send_event", Cookie, vp, u8, u32, u32, C.c_char_p)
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
rr_set_crtc = proto(randr, "xcb_randr_set_crtc_config", Cookie, vp, u32, u32, u32, i16, i16, u32, u16,
                    u32, C.POINTER(u32))
rr_set_crtc_reply = proto(randr, "xcb_randr_set_crtc_config_reply", vp, vp, Cookie, vp)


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
display = (argv[0] if argv else ":0").encode()
want = tuple(int(v) for v in argv[1].split("x")) if len(argv) > 1 else None
seconds = float(argv[2]) if len(argv) > 2 else 30.0
c = connect(display, None)
if has_error(c):
    sys.exit(f"cannot connect to {display.decode()}")
root = roots(get_setup(c)).data[0].root


def atom(name):
    r = intern_reply(c, intern(c, 0, len(name), name.encode()), None)
    a = struct.unpack_from("<I", bytes(r.contents), 8)[0]
    libc.free(C.cast(r, vp))
    return a


def atom_name(a):
    data = reply_bytes(get_atom_name_reply(c, get_atom_name(c, a), None))
    n = struct.unpack_from("<H", data, 8)[0]
    return data[32:32 + n].decode()


def prop32(win, prop):
    data = reply_bytes(get_property_reply(c, get_property(c, 0, win, prop, 0, 0, 64), None))
    n = struct.unpack_from("<I", data, 16)[0] if data else 0
    return list(struct.unpack_from(f"<{n}I", data, 32)) if n else []


def randr_state():
    """The RandR config's timestamps, the active CRTC, its output and the output's modes."""
    reply_bytes(rr_query_version_reply(c, rr_query_version(c, 1, 6), None))
    res = reply_bytes(rr_resources_reply(c, rr_resources(c, root), None))
    ts, cfg_ts, ncrtc, nout, nmode = struct.unpack_from("<IIHHH", res, 8)
    crtcs = struct.unpack_from(f"<{ncrtc}I", res, 32)
    outputs = struct.unpack_from(f"<{nout}I", res, 32 + 4 * ncrtc)
    sizes = {}
    for k in range(nmode):
        mid, mw, mh = struct.unpack_from("<IHH", res, 32 + 4 * (ncrtc + nout) + 32 * k)
        sizes[mid] = (mw, mh)
    out = outputs[0]
    info = reply_bytes(rr_output_info_reply(c, rr_output_info(c, out, 0), None))
    out_crtc = struct.unpack_from("<I", info, 12)[0]
    ncrtcs, nmodes = struct.unpack_from("<HH", info, 26)
    ids = struct.unpack_from(f"<{nmodes}I", info, 36 + 4 * ncrtcs)
    crtc = out_crtc or crtcs[0]
    cinfo = reply_bytes(rr_crtc_info_reply(c, rr_crtc_info(c, crtc, 0), None))
    current = struct.unpack_from("<I", cinfo, 20)[0]
    return ts, cfg_ts, crtc, out, [(m, sizes[m]) for m in ids if m in sizes], current


ts, cfg_ts, crtc, output, modes, current = randr_state()
print(f"RandR: {len(modes)} modes: " + ", ".join(f"{w}x{h}" for _, (w, h) in modes), flush=True)
print(f"current mode for this program: {dict(modes).get(current, ('?', '?'))[0]}x"
      f"{dict(modes).get(current, ('?', '?'))[1]}", flush=True)
if not want:
    disconnect(c)
    sys.exit(0)
target = [m for m, size in modes if size == want]
if not target:
    sys.exit(f"no mode {want[0]}x{want[1]} in the list")
native_id, native = modes[0]

NET_WM_STATE = atom("_NET_WM_STATE")
FULLSCREEN = atom("_NET_WM_STATE_FULLSCREEN")
EMU = atom("_XWAYLAND_RANDR_EMU_MONITOR_RECTS")
change_attrs(c, root, 0x800, (u32 * 1)(0x20000))  # StructureNotify on the root: its emulated size
win = gen_id(c)
# A black background; Exposure, ButtonPress, StructureNotify, PropertyChange.
create_window(c, 0, win, root, 0, 0, native[0], native[1], 0, 1, 0, 2 | 0x800,
              (u32 * 2)(0x000000, 0x8000 | 0x4 | 0x20000 | 0x400000))
motif = atom("_MOTIF_WM_HINTS")
change_prop(c, 0, win, motif, motif, 32, 5, struct.pack("<5I", 2, 0, 0, 0, 0))  # no decorations
title = b"giuliac x11 mode test"
change_prop(c, 0, win, 39, 31, 8, len(title), title)  # WM_NAME, STRING
map_window(c, win)
gc = gen_id(c)
create_gc(c, gc, win, 4, (u32 * 1)(0))
flush(c)


def ask_fullscreen():
    ev = bytearray(32)
    ev[0], ev[1] = 33, 32  # ClientMessage, format 32: _NET_WM_STATE add FULLSCREEN, from an application
    struct.pack_into("<IIIIIII", ev, 4, win, NET_WM_STATE, 1, FULLSCREEN, 0, 1, 0)
    send_event(c, 0, root, 0x80000 | 0x100000, bytes(ev))  # SubstructureNotify | SubstructureRedirect


def set_mode(mode_id):
    r = reply_bytes(rr_set_crtc_reply(c, rr_set_crtc(c, crtc, ts, cfg_ts, 0, 0, mode_id, 1, 1,
                                                   (u32 * 1)(output)), None))
    return r[1] if r else None


def draw(w, h):
    rects = [(0xFF0000, 0, 0, w, h // 4), (0x00FF00, 0, h // 4, w, h // 4),
             (0x0000FF, 0, h // 2, w, h // 4), (0x808080, 0, 3 * h // 4, w, h - 3 * h // 4),
             (0xFFFFFF, 0, 0, w, 8), (0xFFFFFF, 0, h - 8, w, 8),
             (0xFFFFFF, 0, 0, 8, h), (0xFFFFFF, w - 8, 0, 8, h),
             (0xFFFF00, 0, 0, 48, 48), (0xFFFF00, w - 48, 0, 48, 48),
             (0xFFFF00, 0, h - 48, 48, 48), (0xFFFF00, w - 48, h - 48, 48, 48)]
    if controls:
        rects += [(colour, x, y, bw, bh) for x, y, bw, bh, colour in control_boxes(w, h, native if (w, h) != tuple(native) else None)]
    for colour, x, y, rw, rh in rects:
        change_gc(c, gc, 4, (u32 * 1)(colour))
        fill_rect(c, win, gc, 1, C.pointer((i16 * 4)(x, y, rw, rh)))


start = time.time()
size, pos, last = native, (0, 0), {}


def report(t):
    global last
    now = {
        "_NET_WM_STATE": ", ".join(sorted(atom_name(a).replace("_NET_WM_STATE_", "")
                                          for a in prop32(win, NET_WM_STATE))) or "none",
        "_XWAYLAND_RANDR_EMU_MONITOR_RECTS": " ".join(str(v) for v in prop32(win, EMU)) or "none",
    }
    for k, v in now.items():
        if last.get(k) != v:
            print(f"{t:6.1f} s {k}: {v}", flush=True)
    last = now


def run(until, phase):
    global size, pos
    while time.time() < until:
        ev = poll_event(c)
        while ev:
            b = bytes(ev.contents)
            libc.free(C.cast(ev, vp))
            t = time.time() - start
            kind = b[0] & 0x7F
            if kind == 22:  # ConfigureNotify
                which = struct.unpack_from("<I", b, 8)[0]
                x, y, w, h = struct.unpack_from("<hhHH", b, 16)
                if which == win and ((w, h) != size or (x, y) != pos):
                    print(f"{t:6.1f} s window {w}x{h} at {x},{y}", flush=True)
                    size, pos = (w, h), (x, y)
                elif which == root:
                    print(f"{t:6.1f} s the root window is {w}x{h} for this program", flush=True)
            elif kind == 4:  # ButtonPress
                root_x, root_y, ev_x, ev_y = struct.unpack_from("<hhhh", b, 20)
                print(f"{t:6.1f} s press at {ev_x},{ev_y} in the window (the window is "
                      f"{size[0]}x{size[1]}, {phase})", flush=True)
            ev = poll_event(c)
        report(time.time() - start)
        draw(*size)
        flush(c)
        time.sleep(0.1)


ask_fullscreen()
flush(c)
print(f"window {native[0]}x{native[1]} at 0,0, asked for fullscreen", flush=True)
run(start + 1.0, "the output's mode")
status = set_mode(target[0])
print(f"{time.time() - start:6.1f} s RandR set to {want[0]}x{want[1]}: status {status} (0 is success)",
      flush=True)
configure_window(c, win, 1 | 2 | 4 | 8, (u32 * 4)(0, 0, want[0], want[1]))
ask_fullscreen()
flush(c)
print(f"window sized to {want[0]}x{want[1]} at 0,0 and asked for fullscreen: tap the four corners "
      f"for {seconds:g} s", flush=True)
run(time.time() + seconds, f"mode {want[0]}x{want[1]}")
status = set_mode(native_id)
print(f"{time.time() - start:6.1f} s RandR set back to {native[0]}x{native[1]}: status {status}", flush=True)
configure_window(c, win, 1 | 2 | 4 | 8, (u32 * 4)(0, 0, native[0], native[1]))
flush(c)
run(time.time() + 3.0, "the output's mode")
print(f"end: window {size[0]}x{size[1]} at {pos[0]},{pos[1]}", flush=True)
destroy_window(c, win)
flush(c)
disconnect(c)
print("window destroyed")
