#!/usr/bin/env python3
"""What Lomiri's Xwayland offers an X11 GPU client, and whether its DRI3 takes a client's buffer.

docs/stage3-display-performance.md, items 19 and 20 (UTDeck's port item P7). Does over X11 what
Mesa's Vulkan X11 swapchain does on this phone: allocates its image from /dev/dma_heap/system (as
Turnip on KGSL does) and gives it to the server with DRI3 PixmapFromBuffers. Plain Python with
libxcb through ctypes (the phone has no compiler and no X tools). Run as phablet; connecting to :0
makes Lomiri start Xwayland if it is not running:

  ssh ... 'python3 -I - [DISPLAY]' < tools/phone-debug/xwayland-dri3-probe.py
  ssh ... 'python3 -I - [DISPLAY] --window [SECONDS]' < tools/phone-debug/xwayland-dri3-probe.py

--window shows a window for SECONDS (default 10) instead: four stripes, red, green, blue and
white from the top, drawn by the server into its window pixmap and composited by Lomiri (the
android_wlegl path). Look at the screen (on and unlocked): the colours should be those, in that
order. Errors on that path are in Xwayland's log ("Error getting buffer", "Failed to post
damage"; xwayland-hybris-test.sh status shows them).

--opaque [SECONDS] (added 2026-12-02, UTDeck's "opaque windows are blended"): the same window and
stripes, but drawn by the client into a DRI3 buffer whose alpha bytes are 0x33 (vkcube's case: an
opaque window, a frame cleared with alpha 0.2). Half the time the server copies it into the window
(CopyArea), the other half it is presented (PresentPixmap, which Xwayland may flip). The window is
depth 24, so the alpha must not show: the stripes should be solid, with nothing of the wallpaper
through them, in both halves. "--opaque SECONDS present" presents it the whole time instead.
Added 2026-12-02 for optimization C of UTDeck's graphics paths: as a real client's swapchain, two
such buffers of the window's own size (Lomiri sizes the window itself; new buffers when it
changes) are presented in turn, and Present's CompleteNotify events are counted by mode: "flip"
means Lomiri got the client's buffer itself; a copy into the window is reported by Xwayland as
"skip" (it clears the pixmap after copying), not "copy".

It prints:
- the extensions (DRI3, Present, MIT-SHM, GLX, XWAYLAND) and DRI3's version;
- DRI3Open's answer (the hybris backend has no DRM device to give: an error is expected), and
  the modifiers offered for depth 24;
- PixmapFromBuffers with a 300x200 linear buffer: the server reads it (GetImage after the CPU
  wrote a pattern), and the server draws into it (a filled rectangle, read back by the CPU);
- PixmapFromBuffers with what the server must refuse: rows of 304 pixels (gralloc's pitch for
  300 is 320), a buffer smaller than gralloc's, a compressed (UBWC) modifier.
Nothing is changed on the phone; the buffers and pixmaps are freed when it exits. Pixel counts
only.
"""
import ctypes as C
import fcntl
import mmap
import os
import struct
import sys

DMA_HEAP_IOCTL_ALLOC, DMA_BUF_IOCTL_SYNC = 0xC0184800, 0x40086200
ION_IOC_ALLOC, ION_IOC_HEAP_QUERY = 0xC0184900, 0xC0184908
SYNC_READ, SYNC_WRITE, SYNC_END = 1, 2, 4
MOD_LINEAR, MOD_QCOM_COMPRESSED = 0, 0x0500000000000001
GC_FOREGROUND, ZPIXMAP = 4, 2

xcb = C.CDLL("libxcb.so.1")
dri3 = C.CDLL("libxcb-dri3.so.0")
libc = C.CDLL(None)
vp, u8, u16, u32, u64, i16 = C.c_void_p, C.c_uint8, C.c_uint16, C.c_uint32, C.c_uint64, C.c_int16


class Cookie(C.Structure):
    _fields_ = [("sequence", C.c_uint)]


class GenericError(C.Structure):
    _fields_ = [("response_type", u8), ("error_code", u8), ("sequence", u16), ("resource_id", u32),
                ("minor_code", u16), ("major_code", u8)]


class ScreenIter(C.Structure):
    _fields_ = [("data", vp), ("rem", C.c_int), ("index", C.c_int)]


class ExtReply(C.Structure):
    _fields_ = [("response_type", u8), ("pad0", u8), ("sequence", u16), ("length", u32),
                ("present", u8), ("major_opcode", u8), ("first_event", u8), ("first_error", u8)]


class VersionReply(C.Structure):
    _fields_ = [("response_type", u8), ("pad0", u8), ("sequence", u16), ("length", u32),
                ("major", u32), ("minor", u32)]


def proto(lib, name, res, *args):
    f = getattr(lib, name)
    f.restype, f.argtypes = res, list(args)
    return f


PErr = C.POINTER(C.POINTER(GenericError))
connect = proto(xcb, "xcb_connect", vp, C.c_char_p, C.POINTER(C.c_int))
has_error = proto(xcb, "xcb_connection_has_error", C.c_int, vp)
get_setup = proto(xcb, "xcb_get_setup", vp, vp)
roots = proto(xcb, "xcb_setup_roots_iterator", ScreenIter, vp)
gen_id = proto(xcb, "xcb_generate_id", u32, vp)
request_check = proto(xcb, "xcb_request_check", C.POINTER(GenericError), vp, Cookie)
query_ext = proto(xcb, "xcb_query_extension", Cookie, vp, u16, C.c_char_p)
query_ext_reply = proto(xcb, "xcb_query_extension_reply", C.POINTER(ExtReply), vp, Cookie, PErr)
get_image = proto(xcb, "xcb_get_image", Cookie, vp, u8, u32, i16, i16, u16, u16, u32)
get_image_reply = proto(xcb, "xcb_get_image_reply", vp, vp, Cookie, PErr)
get_image_data = proto(xcb, "xcb_get_image_data", C.POINTER(u8), vp)
get_image_len = proto(xcb, "xcb_get_image_data_length", C.c_int, vp)
create_gc = proto(xcb, "xcb_create_gc_checked", Cookie, vp, u32, u32, u32, C.POINTER(u32))
fill_rect = proto(xcb, "xcb_poly_fill_rectangle_checked", Cookie, vp, u32, u32, u32, C.POINTER(i16 * 4))
free_gc = proto(xcb, "xcb_free_gc", Cookie, vp, u32)
free_pixmap = proto(xcb, "xcb_free_pixmap", Cookie, vp, u32)
disconnect = proto(xcb, "xcb_disconnect", None, vp)
dri3_version = proto(dri3, "xcb_dri3_query_version", Cookie, vp, u32, u32)
dri3_version_reply = proto(dri3, "xcb_dri3_query_version_reply", C.POINTER(VersionReply), vp, Cookie, PErr)
dri3_open = proto(dri3, "xcb_dri3_open", Cookie, vp, u32, u32)
dri3_open_reply = proto(dri3, "xcb_dri3_open_reply", vp, vp, Cookie, PErr)
dri3_mods = proto(dri3, "xcb_dri3_get_supported_modifiers", Cookie, vp, u32, u8, u8)
dri3_mods_reply = proto(dri3, "xcb_dri3_get_supported_modifiers_reply", vp, vp, Cookie, PErr)
dri3_screen_mods = proto(dri3, "xcb_dri3_get_supported_modifiers_screen_modifiers", C.POINTER(u64), vp)
dri3_screen_mods_len = proto(dri3, "xcb_dri3_get_supported_modifiers_screen_modifiers_length", C.c_int, vp)
dri3_from_buffers = proto(dri3, "xcb_dri3_pixmap_from_buffers_checked", Cookie, vp, u32, u32, u8, u16, u16,
                          u32, u32, u32, u32, u32, u32, u32, u32, u8, u8, u64, C.POINTER(C.c_int32))
cfree = proto(libc, "free", None, vp)


def err_text(e):
    if not e:
        return "no error"
    t = f"X error {e.contents.error_code} (request {e.contents.major_code}.{e.contents.minor_code})"
    cfree(C.cast(e, vp))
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


argv = sys.argv[1:]
window_secs, opaque = None, False
present_only = "present" in argv
if present_only:
    argv.remove("present")
for opt in ("--window", "--opaque"):
    if opt in argv:
        i = argv.index(opt)
        n = 2 if len(argv) > i + 1 and argv[i + 1].replace(".", "", 1).isdigit() else 1
        window_secs = float(argv[i + 1]) if n == 2 else 10.0
        opaque = opt == "--opaque"
        del argv[i:i + n]
display = (argv[0] if argv else os.environ.get("DISPLAY", ":0")).encode()
c = connect(display, None)
if has_error(c):
    sys.exit(f"cannot connect to {display.decode()}")
root = C.cast(roots(get_setup(c)).data, C.POINTER(u32))[0]

if window_secs is not None:
    import time
    create_window = proto(xcb, "xcb_create_window_checked", Cookie, vp, u8, u32, u32, i16, i16, u16, u16,
                          u16, u16, u32, u32, C.POINTER(u32))
    map_window = proto(xcb, "xcb_map_window_checked", Cookie, vp, u32)
    change_prop = proto(xcb, "xcb_change_property", Cookie, vp, u8, u32, u32, u32, u8, u32, C.c_char_p)
    destroy_window = proto(xcb, "xcb_destroy_window", Cookie, vp, u32)
    flush = proto(xcb, "xcb_flush", C.c_int, vp)
    WW, WH = 600, 400
    win = gen_id(c)
    # InputOutput, the parent's depth and visual; a black background, exposure events.
    e = request_check(c, create_window(c, 0, win, root, 0, 0, WW, WH, 0, 1, 0, 2 | 0x800,
                                       (u32 * 2)(0x000000, 0x8000)))
    title = b"giuliac xwayland window test"
    change_prop(c, 0, win, 39, 31, 8, len(title), title)  # WM_NAME, STRING
    e2 = request_check(c, map_window(c, win))
    print(f"window {WW}x{WH}: create {err_text(e)}, map {err_text(e2)}")
    gc = gen_id(c)
    request_check(c, create_gc(c, gc, win, GC_FOREGROUND, (u32 * 1)(0)))
    change_gc = proto(xcb, "xcb_change_gc", Cookie, vp, u32, u32, C.POINTER(u32))
    if opaque:
        copy_area = proto(xcb, "xcb_copy_area_checked", Cookie, vp, u32, u32, u32, i16, i16, i16, i16, u16, u16)
        try:
            present = C.CDLL("libxcb-present.so.0")
            present_pixmap = proto(present, "xcb_present_pixmap_checked", Cookie, vp, u32, u32, u32, u32, u32,
                                   i16, i16, u32, u32, u32, u32, u64, u64, u64, u32, vp)
            select_input = proto(present, "xcb_present_select_input_checked", Cookie, vp, u32, u32, u32)
        except OSError:
            present_pixmap = None
        poll_event = proto(xcb, "xcb_poll_for_event", C.POINTER(u8 * 12), vp)
        libc.free.argtypes = [vp]
        modes = {}  # CompleteNotify mode: count
        names = {0: "copy", 1: "flip", 2: "skip", 3: "suboptimal copy"}

        def count_completes():
            while True:
                ev = poll_event(c)
                if not ev:
                    return
                b = bytes(ev.contents)
                # A generic event (35) of type 1: Present's CompleteNotify, the only one selected.
                if b[0] & 0x7F == 35 and b[8] | b[9] << 8 == 1 and b[10] == 0:
                    name = names.get(b[11], str(b[11]))
                    modes[name] = modes.get(name, 0) + 1
                libc.free(C.cast(ev, vp))

        if present_pixmap:
            se = request_check(c, select_input(c, gen_id(c), win, 2))  # CompleteNotify
            if se:
                print(f"PresentSelectInput: {err_text(se)}")
        get_geometry = proto(xcb, "xcb_get_geometry", Cookie, vp, u32)
        get_geometry_reply = proto(xcb, "xcb_get_geometry_reply", C.POINTER(u8 * 20), vp, Cookie, vp)

        def window_size():
            r = get_geometry_reply(c, get_geometry(c, win), None)
            if not r:
                return WW, WH
            b = bytes(r.contents)
            libc.free(C.cast(r, vp))
            return b[16] | b[17] << 8, b[18] | b[19] << 8

        def make_frames(w, h):
            """Two frames of the window's size, as a real client's swapchain: gralloc's pitch (rows
            padded to 64 pixels), the stripes with alpha 0x33."""
            pitch_px = (w + 63) & ~63
            pitch = pitch_px * 4
            # At least gralloc's size: rows padded to 64 too, in case gralloc pads the height.
            fsize = (pitch * ((h + 63) & ~63) + 4095) & ~4095
            made = []
            for n in range(2):
                ffd = heap_alloc(fsize)
                fm = mmap.mmap(ffd, fsize, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE)
                sync(ffd, SYNC_WRITE)
                for k, colour in enumerate((0xFF0000, 0x00FF00, 0x0000FF, 0xFFFFFF)):
                    row = bytes((colour & 255, colour >> 8 & 255, colour >> 16 & 255, 0x33)) * pitch_px
                    for y in range(k * (h // 4), h if k == 3 else (k + 1) * (h // 4)):
                        fm[y * pitch:(y + 1) * pitch] = row
                sync(ffd, SYNC_WRITE | SYNC_END)
                frame = gen_id(c)
                fe = request_check(c, dri3_from_buffers(c, frame, win, 1, w, h, pitch, 0, 0, 0, 0, 0, 0, 0,
                                                        24, 32, MOD_LINEAR, (C.c_int32 * 1)(os.dup(ffd))))
                made.append((frame, ffd, fm, err_text(fe)))
            return made

        def free_frames(made):
            for frame, ffd, fm, _ in made:
                free_pixmap(c, frame)
                fm.close()
                os.close(ffd)

        # Lomiri sizes the window itself; wait for that before the first frames.
        time.sleep(1)
        size = window_size()
        made = make_frames(*size)
        print(f"the client's frames, 2 of {size[0]}x{size[1]} (the window's size) with alpha 0x33: "
              f"PixmapFromBuffers {', '.join(m[3] for m in made)}; " +
              ("" if present_only else f"copied for {window_secs / 2:g} s, then ") +
              (f"presented for {window_secs / (1 if present_only else 2):g} s" if present_pixmap
               else "presented: no libxcb-present, copied"))
        start = time.time()
        serial = 0
        while time.time() < start + window_secs:
            now_size = window_size()
            if now_size != size:
                free_frames(made)
                size = now_size
                made = make_frames(*size)
                print(f"  the window is now {size[0]}x{size[1]}: new frames, PixmapFromBuffers "
                      f"{', '.join(m[3] for m in made)}")
            if present_pixmap and (present_only or time.time() >= start + window_secs / 2):
                serial += 1
                pe = request_check(c, present_pixmap(c, win, made[serial % 2][0], serial, 0, 0, 0, 0, 0, 0, 0,
                                                     0, 0, 0, 0, 0, None))
                if pe:
                    print(f"PresentPixmap: {err_text(pe)}")
                    present_pixmap = None
            else:
                copy_area(c, made[0][0], win, gc, 0, 0, 0, 0, size[0], size[1])
            flush(c)
            time.sleep(0.5)
            count_completes()
        count_completes()
        if serial:
            # Xwayland reports a copy as "skip" (it clears the pixmap after copying, then reports the
            # presentation without one); a flip as "flip".
            print(f"presented {serial} frames; completed: " +
                  (", ".join(f"{n} {k}" for k, n in sorted(modes.items())) or "none reported") +
                  " (Xwayland reports its copies as skip)")
        destroy_window(c, win)
        free_frames(made)
        free_gc(c, gc)
        flush(c)
        print(f"window shown for {window_secs:g} s and destroyed")
        disconnect(c)
        sys.exit(0)
    end = time.time() + window_secs
    while time.time() < end:
        # Redrawn every half second: the window may be mapped, resized or exposed by Lomiri.
        for k, colour in enumerate((0xFF0000, 0x00FF00, 0x0000FF, 0xFFFFFF)):
            change_gc(c, gc, GC_FOREGROUND, (u32 * 1)(colour))
            rect = (i16 * 4)(0, k * (WH // 4), WW, WH // 4)
            fill_rect(c, win, gc, 1, C.pointer(rect))
        flush(c)
        time.sleep(0.5)
    destroy_window(c, win)
    free_gc(c, gc)
    flush(c)
    print(f"window shown for {window_secs:g} s and destroyed")
    disconnect(c)
    sys.exit(0)

ext = {}
for name in ("DRI3", "Present", "MIT-SHM", "GLX", "XWAYLAND"):
    r = query_ext_reply(c, query_ext(c, len(name), name.encode()), None)
    ext[name] = bool(r and r.contents.present)
    cfree(C.cast(r, vp))
print("extensions: " + ", ".join(f"{n} {'yes' if v else 'no'}" for n, v in ext.items()))
if not ext["DRI3"]:
    sys.exit("no DRI3: Xwayland runs without glamor (with -shm, or glamor failed to start)")

e = C.POINTER(GenericError)()
v = dri3_version_reply(c, dri3_version(c, 1, 2), C.byref(e))
print(f"DRI3 version: {v.contents.major}.{v.contents.minor}" if v else f"DRI3 version: {err_text(e)}")
cfree(C.cast(v, vp))

e = C.POINTER(GenericError)()
r = dri3_open_reply(c, dri3_open(c, root, 0), C.byref(e))
print("DRI3Open: " + ("a device fd (unexpected)" if r else err_text(e) + " (expected: no DRM device)"))
cfree(r)

e = C.POINTER(GenericError)()
r = dri3_mods_reply(c, dri3_mods(c, root, 24, 32), C.byref(e))
if r:
    n = dri3_screen_mods_len(r)
    mods = [dri3_screen_mods(r)[i] for i in range(n)]
    print("modifiers for depth 24: " + (", ".join(hex(m) for m in mods) or "none"))
    cfree(r)
else:
    print(f"modifiers for depth 24: {err_text(e)}")

W, H = 300, 200


def from_buffers(fd, stride, modifier, size):
    """PixmapFromBuffers with a dup of fd (xcb closes what it sends). Returns (pixmap, error text)."""
    pix = gen_id(c)
    fds = (C.c_int32 * 1)(os.dup(fd))
    e = request_check(c, dri3_from_buffers(c, pix, root, 1, W, H, stride, 0, 0, 0, 0, 0, 0, 0,
                                           24, 32, modifier, fds))
    if e:
        return None, err_text(e)
    return pix, None


def image(drawable, w, h):
    e = C.POINTER(GenericError)()
    r = get_image_reply(c, get_image(c, ZPIXMAP, drawable, 0, 0, w, h, 0xFFFFFFFF), C.byref(e))
    if not r:
        return None, err_text(e)
    data = C.string_at(get_image_data(r), get_image_len(r))
    cfree(r)
    return data, None


# The accepted case: gralloc's pitch for 300 px (320 px, 1280 bytes) and gralloc's size.
stride, size = 320 * 4, (320 * 200 * 4 + 4095) & ~4095
fd = heap_alloc(size)
m = mmap.mmap(fd, size, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE)
rows = [bytes(b for x in range(320) for b in (x & 255, y & 255, 0x5A, 0xFF)) for y in range(H)]
sync(fd, SYNC_WRITE)
for y in range(H):
    m[y * stride:(y + 1) * stride] = rows[y]
sync(fd, SYNC_WRITE | SYNC_END)
pix, err = from_buffers(fd, stride, MOD_LINEAR, size)
print(f"PixmapFromBuffers {W}x{H}, pitch {stride}, {size} bytes, linear: " + (err or "accepted"))
if pix:
    data, err = image(pix, W, H)
    if err:
        print(f"  server reads it (GetImage): {err}")
    else:
        same = sum(all(data[(y * W + x) * 4 + k] == rows[y][x * 4 + k] for k in range(3))
                   for y in range(H) for x in range(0, W, 15))
        print(f"  server reads it (GetImage): {same}/{H * len(range(0, W, 15))} sampled pixels match")
    gc = gen_id(c)
    e1 = request_check(c, create_gc(c, gc, pix, GC_FOREGROUND, (u32 * 1)(0x00336699)))
    rect = (i16 * 4)(0, 0, W, H)
    e2 = request_check(c, fill_rect(c, pix, gc, 1, C.pointer(rect)))
    image(pix, 1, 1)  # a readback: the server's drawing has finished after it
    sync(fd, SYNC_READ)
    got = sum(m[y * stride + x * 4:y * stride + x * 4 + 3] == b"\x99\x66\x33"
              for y in range(H) for x in range(0, W, 15))
    sync(fd, SYNC_READ | SYNC_END)
    print(f"  server draws into it (fill, read by the CPU): {got}/{H * len(range(0, W, 15))} sampled pixels"
          + ("" if not (e1 or e2) else f" ({err_text(e1)}, {err_text(e2)})"))
    free_gc(c, gc)
    free_pixmap(c, pix)
m.close()

# What must be refused (the server logs "glamor hybris: refusing ...").
small = heap_alloc(size - 4096)
cases = [("pitch 304 px (1216 bytes)", fd, 304 * 4, MOD_LINEAR),
         (f"{size - 4096} bytes, one page short", small, stride, MOD_LINEAR),
         ("compressed modifier (UBWC)", fd, stride, MOD_QCOM_COMPRESSED)]
for label, f, s, mod in cases:
    pix, err = from_buffers(f, s, mod, size)
    print(f"PixmapFromBuffers, {label}: " + (f"refused, {err}" if err else "ACCEPTED (should be refused)"))
    if pix:
        free_pixmap(c, pix)
os.close(small)
os.close(fd)
disconnect(c)
