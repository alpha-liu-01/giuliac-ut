#!/usr/bin/env python3
"""A rootful Xwayland's window shown and hidden on request (UTDeck's P18 and its addition; 2026-12-07).

giuliac-ut's xwayland-0008: a rootful Xwayland started with XWAYLAND_HIDDEN set has the root window
property _XWAYLAND_SHOWN (CARDINAL, 1 shown, 0 hidden); an X client that sets it shows or hides
Xwayland's window on Lomiri, and a close from Lomiri (the card swiped away) hides the window and
sets it to 0 instead of ending the X server. This is such a client, with plain Python and libxcb,
libxcb-dri3 and libxcb-present through ctypes (the phone has no compiler and no X tools), after
x11-present-scale-test.py. Run as phablet, against the test Xwayland of xwayland-rootful-test.sh:

  ssh ... 'python3 -I - :51 status' < tools/phone-debug/x11-rootful-show-test.py
  ssh ... 'python3 -I - :51 watch:5 show:10 hide:10 show:10' < tools/phone-debug/x11-rootful-show-test.py
  ssh ... 'python3 -I - :51 show:5 watch:60' < tools/phone-debug/x11-rootful-show-test.py  # swipe the card

It makes a window of the X screen's size at 0,0 (a rootful screen has no window manager, so it
simply covers the screen) with three frames of that size from /dev/dma_heap/system, given to the
server with DRI3 PixmapFromBuffers as Mesa's Vulkan X11 swapchain does with Turnip's: four
stripes (red, green, blue, grey from the top), a white edge, a yellow square in each corner and a
magenta square moving across the middle. It presents them as Mesa's FIFO swapchain does: each
frame for the MSC after the last completed one (the X server's frame counter), and a new frame only
while fewer than two are waiting (PresentPixmap, at most 30 a second). Then each STEP, in order:
"show:S" sets _XWAYLAND_SHOWN to 1, "hide:S" to 0, "watch:S" sets nothing; each presents for S
seconds and prints how Xwayland completed the frames ("flip": Lomiri got the frame itself; a copy
into the window is reported as "skip"), how many a second, every change of _XWAYLAND_SHOWN (with
who made it: this client, or Xwayland after a close from Lomiri), how far the MSC went, taps on
the window, and the CPU time the test Xwayland used. A rootful Xwayland has no Present of its own
(upstream's is for rootless ones), so the X server's generic one copies every frame on a 60 Hz
clock of its own (the MSC goes up 60 a second), shown or hidden. Expected: the frames complete at
the client's 30 a second in both, the window on Lomiri while shown (fullscreen, no top bar, in
the card of the app id's app), and no window or card while hidden.
"status" only prints the property. Nothing on the phone changes; the window and its buffers go
when it exits (and the X server then resets, as its last client left).
"""
import ctypes as C
import fcntl
import mmap
import os
import struct
import sys
import time

DMA_HEAP_IOCTL_ALLOC, DMA_BUF_IOCTL_SYNC = 0xC0184800, 0x40086200
SYNC_WRITE, SYNC_END = 2, 4
MOD_LINEAR = 0
XA_CARDINAL = 6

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
create_window = proto(xcb, "xcb_create_window", Cookie, vp, u8, u32, u32, i16, i16, u16, u16, u16, u16,
                      u32, u32, C.POINTER(u32))
change_attrs = proto(xcb, "xcb_change_window_attributes", Cookie, vp, u32, u32, C.POINTER(u32))
map_window = proto(xcb, "xcb_map_window", Cookie, vp, u32)
destroy_window = proto(xcb, "xcb_destroy_window", Cookie, vp, u32)
change_prop = proto(xcb, "xcb_change_property", Cookie, vp, u8, u32, u32, u32, u8, u32, C.c_char_p)
get_prop = proto(xcb, "xcb_get_property", Cookie, vp, u8, u32, u32, u32, u32, u32)
get_prop_reply = proto(xcb, "xcb_get_property_reply", C.POINTER(u8 * 32), vp, Cookie, vp)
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


def heap_alloc(size):
    h = os.open("/dev/dma_heap/system", os.O_RDONLY | os.O_CLOEXEC)
    try:
        data = bytearray(struct.pack("<QIIQ", size, 0, os.O_RDWR | os.O_CLOEXEC, 0))
        fcntl.ioctl(h, DMA_HEAP_IOCTL_ALLOC, data)
    finally:
        os.close(h)
    return struct.unpack("<QIIQ", data)[1]


def sync(fd, flags):
    fcntl.ioctl(fd, DMA_BUF_IOCTL_SYNC, struct.pack("<Q", flags))


argv = sys.argv[1:]
display = (argv.pop(0) if argv and argv[0].startswith(":") else ":51").encode()
steps = []
for a in argv:
    if a == "status":
        continue
    kind, _, secs = a.partition(":")
    if kind not in ("show", "hide", "watch") or not secs:
        sys.exit(f"a step is show:S, hide:S or watch:S, not {a}")
    steps.append((kind, float(secs)))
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


SHOWN = atom("_XWAYLAND_SHOWN")


def shown_value():
    """_XWAYLAND_SHOWN's value on the root window, or a text saying why there is none."""
    r = get_prop_reply(c, get_prop(c, 0, root, SHOWN, 0, 0, 1), None)
    if not r:
        return "no reply"
    b = bytes(r.contents)
    fmt, ptype, n = b[1], struct.unpack_from("<I", b, 8)[0], struct.unpack_from("<I", b, 16)[0]
    if ptype == 0 or fmt != 32 or n < 1:
        libc.free(C.cast(r, vp))
        return "not set (Xwayland without XWAYLAND_HIDDEN?)" if ptype == 0 else f"format {fmt}, {n} items"
    # The value follows the 32-byte reply header, in the same allocation.
    value = struct.unpack_from("<I", bytes(C.cast(r, C.POINTER(u8 * 36)).contents), 32)[0]
    libc.free(C.cast(r, vp))
    return value


def xwayland_cpu():
    """CPU seconds the X server of this display has used, if it is this user's process."""
    want = b"\0" + display + b"\0"
    for p in os.listdir("/proc"):
        if not p.isdigit():
            continue
        try:
            with open(f"/proc/{p}/cmdline", "rb") as f:
                cmd = f.read()
            if b"Xwayland" not in cmd.split(b"\0")[0] or want not in b"\0" + cmd:
                continue
            with open(f"/proc/{p}/stat") as f:
                fields = f.read().rsplit(")", 1)[1].split()
            return (int(fields[11]) + int(fields[12])) / os.sysconf("SC_CLK_TCK")
        except OSError:
            continue
    return None


print(f"{display.decode()}: screen {sw}x{sh}, _XWAYLAND_SHOWN {shown_value()}", flush=True)
if not steps:
    disconnect(c)
    sys.exit(0)

# PropertyChange on the root window, to see Xwayland's own changes of _XWAYLAND_SHOWN.
change_attrs(c, root, 0x800, (u32 * 1)(0x400000))
win = gen_id(c)
# A black background; ButtonPress.
create_window(c, 0, win, root, 0, 0, sw, sh, 0, 1, 0, 2 | 0x800, (u32 * 2)(0x000000, 0x4))
title = b"giuliac rootful show test"
change_prop(c, 0, win, 39, 31, 8, len(title), title)  # WM_NAME, STRING
map_window(c, win)
e = request_check(c, present_select(c, gen_id(c), win, 2))  # CompleteNotify
if e:
    sys.exit(f"PresentSelectInput: {err_text(e)}")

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


frames = Frames(sw, sh)
print(f"window {sw}x{sh} at 0,0; frames: 3 of {sw}x{sh} ({', '.join(m[4] for m in frames.made)})",
      flush=True)
NAMES = {0: "copy", 1: "flip", 2: "skip", 3: "suboptimal copy"}
start = time.time()
serial = completed_total = last_msc = 0
own_sets = []  # values this client set and has not seen come back yet


def events(modes, label):
    """Reads every pending event; counts completions into modes."""
    global completed_total, last_msc
    evp = poll_event(c)
    while evp:
        b = bytes(evp.contents)
        kind = b[0] & 0x7F
        t = time.time() - start
        if kind == 35 and b[8] | b[9] << 8 == 1 and b[10] == 0:  # Present's CompleteNotify, a pixmap
            # xcb's event is packed: full_sequence at 32, then the MSC at 36.
            last_msc = struct.unpack_from("<Q", bytes(C.cast(evp, C.POINTER(u8 * 44)).contents), 36)[0]
            name = NAMES.get(b[11], str(b[11]))
            modes[name] = modes.get(name, 0) + 1
            completed_total += 1
        elif kind == 28:  # PropertyNotify
            which, prop = struct.unpack_from("<II", b, 4)
            if which == root and prop == SHOWN:
                state = "deleted" if b[16] else shown_value()
                who = "this client" if own_sets and own_sets[0] == state else "Xwayland (a close from Lomiri?)"
                if own_sets and own_sets[0] == state:
                    own_sets.pop(0)
                print(f"{t:6.1f} s _XWAYLAND_SHOWN is now {state}, set by {who} ({label})", flush=True)
        elif kind == 4:  # ButtonPress
            ev_x, ev_y = struct.unpack_from("<hh", b, 24)
            print(f"{t:6.1f} s press at {ev_x},{ev_y} ({label})", flush=True)
        libc.free(C.cast(evp, vp))
        evp = poll_event(c)


for kind, secs in steps:
    label = f"{kind} {secs:g} s"
    if kind != "watch":
        value = 1 if kind == "show" else 0
        own_sets.append(value)
        change_prop(c, 0, root, SHOWN, XA_CARDINAL, 32, 1, struct.pack("<I", value))
        flush(c)
    print(f"{time.time() - start:6.1f} s {label}" + (f": _XWAYLAND_SHOWN set to {value}" if kind != "watch" else ""),
          flush=True)
    modes, n, cpu0, msc0 = {}, 0, xwayland_cpu(), last_msc
    t0 = time.time()
    end = t0 + secs
    while time.time() < end:
        tick = time.time()
        if serial - completed_total < 2:  # a swapchain: at most two frames waiting
            serial += 1
            n += 1
            present_pixmap(c, win, frames.next(tick - start), serial, 0, 0, 0, 0, 0, 0, 0, 0,
                           last_msc + 1, 0, 0, 0, None)  # valid .. options; target MSC, divisor, remainder
            flush(c)
        events(modes, label)
        time.sleep(max(0.0, tick + 1 / 30 - time.time()))
    events(modes, label)
    cpu1 = xwayland_cpu()
    done = sum(modes.values())
    cpu = f", Xwayland CPU {cpu1 - cpu0:.2f} s" if cpu0 is not None and cpu1 is not None else ""
    print(f"{time.time() - start:6.1f} s {label}: presented {n}, completed {done} "
          f"({done / (time.time() - t0):.1f} a second: " +
          (", ".join(f"{v} {k}" for k, v in sorted(modes.items())) or "none") +
          f"), MSC +{last_msc - msc0}, _XWAYLAND_SHOWN {shown_value()}{cpu}", flush=True)

destroy_window(c, win)
frames.free()
flush(c)
disconnect(c)
print("window destroyed; the X server resets now (its last client left)")
