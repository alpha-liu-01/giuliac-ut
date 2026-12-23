#!/usr/bin/env python3
"""A picture smaller than its fullscreen window on Lomiri's Xwayland (UTDeck's P17; 2026-12-03).

Some X11 games change resolution without RandR: they keep a window of the screen's size and only
make the picture they present smaller (Aperture Desk Job's Vulkan swapchain), as a compositor that
scales (gamescope on the Steam Deck) allows. Present cannot flip such a picture, so before
giuliac-ut's xwayland-0006 it was copied 1:1 into the window's top left corner. With xwayland-0006
Xwayland scales it to the whole window itself. This does what such a game does, with plain Python
and libxcb, libxcb-dri3 and libxcb-present through ctypes (the phone has no compiler and no X
tools): its frames are allocated from /dev/dma_heap/system and given to the server with DRI3
PixmapFromBuffers, as Mesa's Vulkan X11 swapchain does with Turnip's. Run as phablet; connecting
makes Lomiri start Xwayland if it is not running:

  ssh ... 'python3 -I - :0 1576x720 30' < tools/phone-debug/x11-present-scale-test.py     # fills
  ssh ... 'python3 -I - :0 1920x1080 20' < tools/phone-debug/x11-present-scale-test.py    # bars

A borderless window of the screen's size at 0,0, made fullscreen; after 1 s, three frames of the
window's own size and three of WIDTHxHEIGHT are made, each with four stripes (red, green, blue,
grey from the top), a white frame 8 pixels wide on its edges, a yellow square of 48 pixels in each
corner, and a magenta square moving from left to right across the middle. They are presented in
turn at 30 a second (PresentPixmap): 2 s of the window's size, SECONDS (default 30) of
WIDTHxHEIGHT, 3 s of the window's size again. For each part it prints how Xwayland completed the
presentations (Present's CompleteNotify: "flip" means Lomiri got the frame itself; a copy into the
window is reported as "skip"). Expected: flips, then copies scaled to the whole screen (the frame
on the screen's edges, or on the bars' inner edges for a picture of another shape), then flips
again after one copy. Taps are printed in the window's coordinates: the window is the screen's
size, so they are not mapped to the picture (the game does that itself). Xwayland's "XWAYLAND:
scaling window ... presented ..." lines are in Lomiri's journal (xwayland-modes-test.sh status).
Nothing is changed on the phone; the buffers are freed when it exits. A last argument "controls"
draws the hit areas of UTDeck's default touch controls into every frame instead of the moving
square (black boxes, a white square at each centre), for xwayland-0007's test (UTDeck's P16): where
they are on the whole screen, so parts on the bars are not drawn.
"""
import ctypes as C
import fcntl
import mmap
import os
import struct
import sys
import time

DMA_HEAP_IOCTL_ALLOC, DMA_BUF_IOCTL_SYNC = 0xC0184800, 0x40086200
ION_IOC_ALLOC, ION_IOC_HEAP_QUERY = 0xC0184900, 0xC0184908
SYNC_WRITE, SYNC_END = 2, 4
MOD_LINEAR = 0

xcb = C.CDLL("libxcb.so.1")
dri3 = C.CDLL("libxcb-dri3.so.0")
present = C.CDLL("libxcb-present.so.0")
libc = C.CDLL(None)
libc.free.argtypes = [C.c_void_p]
vp, u8, u16, u32, u64, i16 = C.c_void_p, C.c_uint8, C.c_uint16, C.c_uint32, C.c_uint64, C.c_int16


class Cookie(C.Structure):
    _fields_ = [("sequence", C.c_uint)]


class GenericError(C.Structure):
    _fields_ = [("response_type", u8), ("error_code", u8), ("sequence", u16), ("resource_id", u32),
                ("minor_code", u16), ("major_code", u8)]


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
request_check = proto(xcb, "xcb_request_check", C.POINTER(GenericError), vp, Cookie)
poll_event = proto(xcb, "xcb_poll_for_event", C.POINTER(u8 * 32), vp)
get_geometry = proto(xcb, "xcb_get_geometry", Cookie, vp, u32)
get_geometry_reply = proto(xcb, "xcb_get_geometry_reply", C.POINTER(u8 * 24), vp, Cookie, vp)
create_window = proto(xcb, "xcb_create_window", Cookie, vp, u8, u32, u32, i16, i16, u16, u16, u16, u16,
                      u32, u32, C.POINTER(u32))
map_window = proto(xcb, "xcb_map_window", Cookie, vp, u32)
destroy_window = proto(xcb, "xcb_destroy_window", Cookie, vp, u32)
send_event = proto(xcb, "xcb_send_event", Cookie, vp, u8, u32, u32, C.c_char_p)
change_prop = proto(xcb, "xcb_change_property", Cookie, vp, u8, u32, u32, u32, u8, u32, C.c_char_p)
intern = proto(xcb, "xcb_intern_atom", Cookie, vp, u8, u16, C.c_char_p)
intern_reply = proto(xcb, "xcb_intern_atom_reply", C.POINTER(u8 * 12), vp, Cookie, vp)
free_pixmap = proto(xcb, "xcb_free_pixmap", Cookie, vp, u32)
dri3_from_buffers = proto(dri3, "xcb_dri3_pixmap_from_buffers_checked", Cookie, vp, u32, u32, u8, u16, u16,
                          u32, u32, u32, u32, u32, u32, u32, u32, u8, u8, u64, C.POINTER(C.c_int32))
present_pixmap = proto(present, "xcb_present_pixmap", Cookie, vp, u32, u32, u32, u32, u32, i16, i16, u32,
                       u32, u32, u32, u64, u64, u64, u32, vp)
present_select = proto(present, "xcb_present_select_input_checked", Cookie, vp, u32, u32, u32)


def err_text(e):
    if not e:
        return "no error"
    t = f"X error {e.contents.error_code} (request {e.contents.major_code}.{e.contents.minor_code})"
    libc.free(C.cast(e, vp))
    return t


def ion_alloc(size):
    """The same from ION, on kernels before 5.6 (the Nothing Phone (1)'s 5.4), as Turnip does there."""
    h = os.open("/dev/ion", os.O_RDONLY | os.O_CLOEXEC)
    try:
        heaps = (C.c_char * (52 * 32))()                    # struct ion_heap_data[32]
        query = bytearray(struct.pack("<IIQII", 32, 0, C.addressof(heaps), 0, 0))
        fcntl.ioctl(h, ION_IOC_HEAP_QUERY, query)
        found = [struct.unpack_from("<32sII", bytes(heaps), 52 * i) for i in range(struct.unpack_from("<I", query)[0])]
        heap = next(n for name, _, n in found if name.split(b"\0")[0] == b"system")
        data = bytearray(struct.pack("<QIIII", size, 1 << heap, 0, 0, 0))
        fcntl.ioctl(h, ION_IOC_ALLOC, data)
    finally:
        os.close(h)
    return struct.unpack("<QIIII", data)[3]


def heap_alloc(size):
    if not os.path.exists("/dev/dma_heap/system"):
        return ion_alloc(size)
    h = os.open("/dev/dma_heap/system", os.O_RDONLY | os.O_CLOEXEC)
    try:
        data = bytearray(struct.pack("<QIIQ", size, 0, os.O_RDWR | os.O_CLOEXEC, 0))
        fcntl.ioctl(h, DMA_HEAP_IOCTL_ALLOC, data)
    finally:
        os.close(h)
    return struct.unpack("<QIIQ", data)[1]


def sync(fd, flags):
    fcntl.ioctl(fd, DMA_BUF_IOCTL_SYNC, struct.pack("<Q", flags))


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
want = tuple(int(v) for v in argv[1].split("x")) if len(argv) > 1 else (1576, 720)
seconds = float(argv[2]) if len(argv) > 2 else 30.0
c = connect(display, None)
if has_error(c):
    sys.exit(f"cannot connect to {display.decode()}")
screen = roots(get_setup(c)).data[0]
root, sw, sh = screen.root, screen.width_in_pixels, screen.height_in_pixels


def atom(name):
    r = intern_reply(c, intern(c, 0, len(name), name.encode()), None)
    a = struct.unpack_from("<I", bytes(r.contents), 8)[0]
    libc.free(C.cast(r, vp))
    return a


def window_size():
    r = get_geometry_reply(c, get_geometry(c, win), None)
    b = bytes(r.contents)
    libc.free(C.cast(r, vp))
    return struct.unpack_from("<HH", b, 16)


win = gen_id(c)
# A black background; ButtonPress and StructureNotify.
create_window(c, 0, win, root, 0, 0, sw, sh, 0, 1, 0, 2 | 0x800, (u32 * 2)(0x000000, 0x4 | 0x20000))
motif = atom("_MOTIF_WM_HINTS")
change_prop(c, 0, win, motif, motif, 32, 5, struct.pack("<5I", 2, 0, 0, 0, 0))  # no decorations
title = b"giuliac x11 present scale test"
change_prop(c, 0, win, 39, 31, 8, len(title), title)  # WM_NAME, STRING
map_window(c, win)
ev = bytearray(32)
ev[0], ev[1] = 33, 32  # ClientMessage, format 32: _NET_WM_STATE add FULLSCREEN, from an application
struct.pack_into("<IIIIIII", ev, 4, win, atom("_NET_WM_STATE"), 1, atom("_NET_WM_STATE_FULLSCREEN"), 0, 1, 0)
send_event(c, 0, root, 0x80000 | 0x100000, bytes(ev))  # SubstructureNotify | SubstructureRedirect
e = request_check(c, present_select(c, gen_id(c), win, 2))  # CompleteNotify
if e:
    sys.exit(f"PresentSelectInput: {err_text(e)}")
print(f"window {sw}x{sh} at 0,0, asked for fullscreen", flush=True)
time.sleep(1)
size = window_size()
print(f"the window is {size[0]}x{size[1]}", flush=True)
if want[0] > size[0] or want[1] > size[1] or tuple(want) == tuple(size):
    sys.exit(f"{want[0]}x{want[1]} is not smaller than the window")

BGRX = {k: bytes((v & 255, v >> 8 & 255, v >> 16 & 255, 255)) for k, v in
        (("red", 0xFF0000), ("green", 0x00FF00), ("blue", 0x0000FF), ("grey", 0x808080),
         ("white", 0xFFFFFF), ("yellow", 0xFFFF00), ("magenta", 0xFF00FF))}
SQUARE = 96


class Frames:
    """Three frames of w x h, as a swapchain: gralloc's pitch (rows padded to 64 pixels)."""

    def __init__(self, w, h):
        self.w, self.h, self.rows, self.made, self.k = w, h, {}, [], 0
        self.pitch = ((w + 63) & ~63) * 4
        fsize = (self.pitch * ((h + 63) & ~63) + 4095) & ~4095
        for n in range(3):
            fd = heap_alloc(fsize)
            fm = mmap.mmap(fd, fsize, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE)
            sync(fd, SYNC_WRITE)
            for y in range(h):
                fm[y * self.pitch:y * self.pitch + 4 * w] = self.row(y)
            for bx, by, bw, bh, colour in (control_boxes(w, h, tuple(size) if (w, h) != tuple(size) else None) if controls else []):
                px = bytes((colour & 255, colour >> 8 & 255, colour >> 16 & 255, 255)) * bw
                for y in range(max(by, 0), min(by + bh, h)):
                    fm[y * self.pitch + 4 * bx:y * self.pitch + 4 * (bx + bw)] = px
            sync(fd, SYNC_WRITE | SYNC_END)
            pix = gen_id(c)
            err = request_check(c, dri3_from_buffers(c, pix, win, 1, w, h, self.pitch, 0, 0, 0, 0, 0, 0, 0,
                                                     24, 32, MOD_LINEAR, (C.c_int32 * 1)(os.dup(fd))))
            self.made.append([pix, fd, fm, None, err_text(err)])

    def row(self, y):
        w, h = self.w, self.h
        stripe = ("red", "green", "blue", "grey")[min(3, 4 * y // h)]
        key = "edge" if y < 8 or y >= h - 8 else stripe
        corner = y < 48 or y >= h - 48
        if (key, corner) not in self.rows:
            middle = BGRX["white" if key == "edge" else key]
            side = BGRX["yellow"] * 48 if corner else BGRX["white"] * 8
            self.rows[(key, corner)] = side + middle * (w - 2 * len(side) // 4) + side
        return self.rows[(key, corner)]

    def next(self, t):
        """The next frame, the moving square drawn where it is at t (and taken off where it was)."""
        pix, fd, fm, old, _ = frame = self.made[self.k % 3]
        self.k += 1
        if controls:  # the boxes stay as drawn: no moving square
            return pix
        x = int((t % 4.0) / 4.0 * (self.w - SQUARE))
        y0 = (self.h - SQUARE) // 2
        sync(fd, SYNC_WRITE)
        if old is not None:
            for y in range(y0, y0 + SQUARE):
                fm[y * self.pitch + 4 * old:y * self.pitch + 4 * (old + SQUARE)] = \
                    self.row(y)[4 * old:4 * (old + SQUARE)]
        for y in range(y0, y0 + SQUARE):
            fm[y * self.pitch + 4 * x:y * self.pitch + 4 * (x + SQUARE)] = BGRX["magenta"] * SQUARE
        sync(fd, SYNC_WRITE | SYNC_END)
        frame[3] = x
        return pix

    def free(self):
        for pix, fd, fm, _, _ in self.made:
            free_pixmap(c, pix)
            fm.close()
            os.close(fd)


full = Frames(*size)
small = Frames(*want)
print(f"frames: 3 of {size[0]}x{size[1]} ({', '.join(m[4] for m in full.made)}), 3 of "
      f"{want[0]}x{want[1]} ({', '.join(m[4] for m in small.made)})", flush=True)
NAMES = {0: "copy", 1: "flip", 2: "skip", 3: "suboptimal copy"}
start = time.time()
serial = 0


def run(frames, secs, label):
    global serial, size
    modes, n = {}, 0
    end = time.time() + secs
    while time.time() < end:
        tick = time.time()
        serial += 1
        n += 1
        present_pixmap(c, win, frames.next(tick - start), serial, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, None)
        flush(c)
        evp = poll_event(c)
        while evp:
            b = bytes(evp.contents)
            libc.free(C.cast(evp, vp))
            kind = b[0] & 0x7F
            t = time.time() - start
            if kind == 35 and b[8] | b[9] << 8 == 1 and b[10] == 0:  # Present's CompleteNotify, a pixmap
                name = NAMES.get(b[11], str(b[11]))
                modes[name] = modes.get(name, 0) + 1
            elif kind == 22:  # ConfigureNotify
                which = struct.unpack_from("<I", b, 8)[0]
                x, y, w, h = struct.unpack_from("<hhHH", b, 16)
                if which == win and (w, h) != size:
                    print(f"{t:6.1f} s the window is now {w}x{h} at {x},{y}", flush=True)
                    size = (w, h)
            elif kind == 4:  # ButtonPress
                ev_x, ev_y = struct.unpack_from("<hh", b, 24)
                print(f"{t:6.1f} s press at {ev_x},{ev_y} in the window ({label})", flush=True)
            evp = poll_event(c)
        time.sleep(max(0.0, tick + 1 / 30 - time.time()))
    time.sleep(0.2)
    evp = poll_event(c)
    while evp:
        b = bytes(evp.contents)
        libc.free(C.cast(evp, vp))
        if b[0] & 0x7F == 35 and b[8] | b[9] << 8 == 1 and b[10] == 0:
            name = NAMES.get(b[11], str(b[11]))
            modes[name] = modes.get(name, 0) + 1
        evp = poll_event(c)
    print(f"{time.time() - start:6.1f} s {label}: presented {n}, completed: " +
          (", ".join(f"{v} {k}" for k, v in sorted(modes.items())) or "none reported"), flush=True)


run(full, 2.0, f"{full.w}x{full.h}, the window's size")
print(f"{time.time() - start:6.1f} s now {want[0]}x{want[1]} for {seconds:g} s: tap the corners", flush=True)
run(small, seconds, f"{want[0]}x{want[1]}")
run(full, 3.0, f"{full.w}x{full.h} again")
destroy_window(c, win)
full.free()
small.free()
flush(c)
disconnect(c)
print("window destroyed")
