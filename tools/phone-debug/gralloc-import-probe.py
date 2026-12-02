#!/usr/bin/env python3
"""Can the vendor's gralloc and EGL use a dma-buf that gralloc did not allocate?

docs/stage3-display-performance.md, items 19 and 20 (UTDeck's port item P7). An unmodified
Mesa Turnip presents to an X server with DRI3 PixmapFromBuffers: it allocates the image itself
(from /dev/dma_heap/system on KGSL) and sends the dma-buf. A hybris Xwayland can only draw with
the vendor's EGL, which takes gralloc buffers, so it would have to wrap that dma-buf in a gralloc
handle. This probe tries exactly that, in its own process, with plain Python (the phone has no
compiler):

  layout  allocates gralloc buffers through libhybris (eglHybrisCreateNativeBuffer) with a few
          usages and prints each handle: the fds (size, which dma-buf heap made them) and the ints.
  import  allocates a gralloc buffer A, then imports handles through eglHybrisCreateRemoteBuffer
          (the mapper's importBuffer, as Lomiri does with android_wlegl buffers):
            native   A itself, no import (checks the test)
            reimport A's own fds
            pixels   a /dev/dma_heap/system dma-buf for the pixels, A's metadata fd
            both     dma_heap buffers for the pixels and for the metadata (zeroed)
            copied   dma_heap buffers for both, the metadata a copy of A's
            pitch304 as copied, with rows of 304 pixels instead of gralloc's 320; only with
                     "import pitch", as the GPU then writes past the buffer (GPU page faults in
                     this process)
          For each that imports, it makes an EGLImage and a GL texture from it, writes a
          pattern with the CPU and reads it back with the GPU, then clears with the GPU and reads
          that with the CPU.

Run as phablet over ssh, nothing is copied to the phone. libhybris is loaded after Python has
started, so it needs Lomiri's loader settings (without them: "cannot allocate memory in static
TLS block"):
  E="GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096 LD_PRELOAD=/usr/lib/aarch64-linux-gnu/libtls-padding.so"
  ssh ... "$E python3 -I - layout" < tools/phone-debug/gralloc-import-probe.py
  ssh ... "$E python3 -I - import" < tools/phone-debug/gralloc-import-probe.py

No root, no system file is changed, the screen is not used (EGL_PLATFORM=null, no surface).
Everything it allocates is freed when it exits. It prints sizes, flags and pixel match counts.
"""
import ctypes as C
import fcntl
import mmap
import os
import struct
import sys

os.environ.setdefault("EGL_PLATFORM", "null")  # read by libhybris when it loads its platform

# Android HAL formats and gralloc usage bits (libhybris hybris_nativebufferext.h)
RGBA_8888, BGRA_8888 = 1, 5
SW_READ_OFTEN, SW_WRITE_OFTEN, HW_TEXTURE, HW_RENDER = 0x3, 0x30, 0x100, 0x200
EGL_NATIVE_BUFFER_HYBRIS = 0x3140
# EGL and GLES
EGL_NONE, EGL_TRUE = 0x3038, 1
EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT, EGL_SURFACE_TYPE, EGL_PBUFFER_BIT = 0x3040, 4, 0x3033, 1
EGL_RED_SIZE, EGL_GREEN_SIZE, EGL_BLUE_SIZE, EGL_ALPHA_SIZE = 0x3024, 0x3023, 0x3022, 0x3021
EGL_WIDTH, EGL_HEIGHT, EGL_CONTEXT_CLIENT_VERSION = 0x3057, 0x3056, 0x3098
EGL_VENDOR, EGL_EXTENSIONS, EGL_OPENGL_ES_API, EGL_IMAGE_PRESERVED_KHR = 0x3053, 0x3055, 0x30A0, 0x30D2
GL_TEXTURE_2D, GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_FRAMEBUFFER_COMPLETE = 0x0DE1, 0x8D40, 0x8CE0, 0x8CD5
GL_COLOR_BUFFER_BIT, GL_RGBA, GL_UNSIGNED_BYTE, GL_VENDOR, GL_RENDERER = 0x4000, 0x1908, 0x1401, 0x1F00, 0x1F01
# Linux: DMA_HEAP_IOCTL_ALLOC, DMA_BUF_IOCTL_SYNC and its flags
DMA_HEAP_IOCTL_ALLOC, DMA_BUF_IOCTL_SYNC = 0xC0184800, 0x40086200
SYNC_READ, SYNC_WRITE, SYNC_END = 1, 2, 4

egl = C.CDLL("libEGL.so.1")
gl = C.CDLL("libGLESv2.so.2")
vp, i32, u32, pi32 = C.c_void_p, C.c_int32, C.c_uint32, C.POINTER(C.c_int32)


def proto(lib, name, res, *args):
    f = getattr(lib, name)
    f.restype, f.argtypes = res, list(args)
    return f


eglGetDisplay = proto(egl, "eglGetDisplay", vp, vp)
eglInitialize = proto(egl, "eglInitialize", u32, vp, pi32, pi32)
eglQueryString = proto(egl, "eglQueryString", C.c_char_p, vp, i32)
eglGetError = proto(egl, "eglGetError", i32)
eglBindAPI = proto(egl, "eglBindAPI", u32, u32)
eglChooseConfig = proto(egl, "eglChooseConfig", u32, vp, pi32, C.POINTER(vp), i32, pi32)
eglCreateContext = proto(egl, "eglCreateContext", vp, vp, vp, vp, pi32)
eglCreatePbufferSurface = proto(egl, "eglCreatePbufferSurface", vp, vp, vp, pi32)
eglMakeCurrent = proto(egl, "eglMakeCurrent", u32, vp, vp, vp, vp)
eglGetProcAddress = proto(egl, "eglGetProcAddress", vp, C.c_char_p)
glGetString = proto(gl, "glGetString", C.c_char_p, u32)
glGetError = proto(gl, "glGetError", u32)
glGenTextures = proto(gl, "glGenTextures", None, i32, C.POINTER(u32))
glBindTexture = proto(gl, "glBindTexture", None, u32, u32)
glDeleteTextures = proto(gl, "glDeleteTextures", None, i32, C.POINTER(u32))
glGenFramebuffers = proto(gl, "glGenFramebuffers", None, i32, C.POINTER(u32))
glBindFramebuffer = proto(gl, "glBindFramebuffer", None, u32, u32)
glDeleteFramebuffers = proto(gl, "glDeleteFramebuffers", None, i32, C.POINTER(u32))
glFramebufferTexture2D = proto(gl, "glFramebufferTexture2D", None, u32, u32, u32, u32, i32)
glCheckFramebufferStatus = proto(gl, "glCheckFramebufferStatus", u32, u32)
glClearColor = proto(gl, "glClearColor", None, C.c_float, C.c_float, C.c_float, C.c_float)
glClear = proto(gl, "glClear", None, u32)
glFinish = proto(gl, "glFinish", None)
glReadPixels = proto(gl, "glReadPixels", None, i32, i32, i32, i32, u32, u32, vp)


def ext(name, res, *args):
    a = eglGetProcAddress(name.encode())
    if not a:
        sys.exit(f"eglGetProcAddress({name}) gave NULL")
    return C.CFUNCTYPE(res, *args)(a)


def die(what):
    sys.exit(f"{what} failed, EGL error 0x{eglGetError():x}")


def gl_context():
    cfg, n = vp(), i32()
    attrs = (i32 * 13)(EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT, EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
                       EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_NONE)
    if not eglBindAPI(EGL_OPENGL_ES_API) or not eglChooseConfig(dpy, attrs, C.byref(cfg), 1, C.byref(n)) or n.value < 1:
        die("eglChooseConfig")
    ctx = eglCreateContext(dpy, cfg, None, (i32 * 3)(EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE))
    if not ctx:
        die("eglCreateContext")
    exts = eglQueryString(dpy, EGL_EXTENSIONS).decode().split()
    surf = None
    if "EGL_KHR_surfaceless_context" not in exts:
        surf = eglCreatePbufferSurface(dpy, cfg, (i32 * 5)(EGL_WIDTH, 16, EGL_HEIGHT, 16, EGL_NONE))
    if not eglMakeCurrent(dpy, surf, surf, ctx):
        die("eglMakeCurrent")
    print(f"GL: {glGetString(GL_VENDOR).decode()}, {glGetString(GL_RENDERER).decode()}; "
          f"{'surfaceless' if surf is None else 'pbuffer'} context")


dpy = eglGetDisplay(None)
if not dpy or not eglInitialize(dpy, None, None):
    die("eglGetDisplay/eglInitialize")
# glvnd sends the eglHybris* functions (which take no display) to the vendor of the current
# context; without one they do nothing and return EGL_FALSE.
gl_context()
CreateNative =ext("eglHybrisCreateNativeBuffer", u32, i32, i32, i32, i32, pi32, C.POINTER(vp))
CreateRemote = ext("eglHybrisCreateRemoteBuffer", u32, i32, i32, i32, i32, i32, i32, pi32, i32, pi32, C.POINTER(vp))
Release = ext("eglHybrisReleaseNativeBuffer", u32, vp)
GetInfo = ext("eglHybrisGetNativeBufferInfo", None, vp, pi32, pi32)
Serialize = ext("eglHybrisSerializeNativeBuffer", None, vp, pi32, pi32)


def native(w, h, usage, fmt):
    stride, buf = i32(), vp()
    if not CreateNative(w, h, usage, fmt, C.byref(stride), C.byref(buf)):
        die(f"eglHybrisCreateNativeBuffer({w}x{h}, usage 0x{usage:x}, format {fmt})")
    n_ints, n_fds = i32(), i32()
    GetInfo(buf, C.byref(n_ints), C.byref(n_fds))
    ints, fds = (i32 * n_ints.value)(), (i32 * n_fds.value)()
    Serialize(buf, ints, fds)
    return buf, stride.value, list(ints), list(fds)  # the fds stay owned by the buffer


def fd_info(fd):
    info = {}
    try:
        for line in open(f"/proc/self/fdinfo/{fd}"):
            k, _, v = line.partition(":")
            info[k.strip()] = v.strip()
    except OSError:
        pass
    size = os.lseek(fd, 0, os.SEEK_END)
    os.lseek(fd, 0, os.SEEK_SET)
    return size, info.get("exp_name", "?"), info.get("name", "")


def heap_alloc(size, heap="/dev/dma_heap/system"):
    h = os.open(heap, os.O_RDONLY | os.O_CLOEXEC)
    try:
        data = bytearray(struct.pack("<QIIQ", size, 0, os.O_RDWR | os.O_CLOEXEC, 0))
        fcntl.ioctl(h, DMA_HEAP_IOCTL_ALLOC, data)
    finally:
        os.close(h)
    return struct.unpack("<QIIQ", data)[1]


def show_handle(label, stride, ints, fds):
    print(f"{label}: stride {stride} px, {len(fds)} fds, {len(ints)} ints")
    for i, fd in enumerate(fds):
        size, heap, name = fd_info(fd)
        print(f"  fd[{i}]: {size} bytes, made by '{heap}'" + (f" ('{name}')" if name else ""))
    print("  ints: " + " ".join(f"{v & 0xffffffff:x}" for v in ints))
    if ints and ints[0] & 0xffffffff == 0x676D736D:  # 'gmsm': QTI's private_handle_t
        names = ["magic", "flags", "width", "height", "unaligned_width", "unaligned_height",
                 "format", "buffer_type", "layer_count"]
        print("  QTI handle (gr_priv_handle.h order): " +
              ", ".join(f"{n} {ints[i] & 0xffffffff:#x}" for i, n in enumerate(names) if i < len(ints)))
        if len(ints) > 15:
            print(f"    id {ints[9] & 0xffffffff | (ints[10] & 0xffffffff) << 32:#x}, "
                  f"usage {ints[11] & 0xffffffff | (ints[12] & 0xffffffff) << 32:#x}, "
                  f"size {ints[13] & 0xffffffff}, offset {ints[14]}, offset_metadata {ints[15]}")


def layout():
    print(f"EGL vendor: {eglQueryString(dpy, EGL_VENDOR).decode()}")
    for fmt, fname in ((RGBA_8888, "RGBA_8888"), (BGRA_8888, "BGRA_8888")):
        for usage, uname in ((HW_TEXTURE, "TEXTURE (the focal Xwayland's pixmaps)"),
                             (HW_TEXTURE | HW_RENDER, "TEXTURE|RENDER"),
                             (HW_TEXTURE | HW_RENDER | SW_READ_OFTEN | SW_WRITE_OFTEN, "TEXTURE|RENDER|SW_OFTEN")):
            buf, stride, ints, fds = native(300, 200, usage, fmt)
            show_handle(f"300x200 {fname}, {uname}", stride, ints, fds)
            Release(buf)


class Mapped:
    """A CPU view of a dma-buf, with the cache syncs the kernel wants around each access."""

    def __init__(self, fd, size):
        self.fd, self.m = fd, mmap.mmap(fd, size, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE)

    def sync(self, flags):
        fcntl.ioctl(self.fd, DMA_BUF_IOCTL_SYNC, struct.pack("<Q", flags))

    def close(self):
        self.m.close()


def pattern_row(r, stride):
    return bytes(b for x in range(stride) for b in (x & 255, r & 255, 0x5A, 0xFF))


def gpu_test(label, buf, pix_fd, w, h, stride, CreateImage, DestroyImage, TargetTexture):
    """EGLImage and texture from buf; CPU pattern read by the GPU; GPU clear read by the CPU."""
    img = CreateImage(dpy, None, EGL_NATIVE_BUFFER_HYBRIS, buf, (i32 * 3)(EGL_IMAGE_PRESERVED_KHR, EGL_TRUE, EGL_NONE))
    if not img:
        print(f"  {label}: eglCreateImageKHR failed, EGL error 0x{eglGetError():x}")
        return
    tex, fbo = u32(), u32()
    glGenTextures(1, C.byref(tex))
    glBindTexture(GL_TEXTURE_2D, tex)
    TargetTexture(GL_TEXTURE_2D, img)
    err = glGetError()
    glGenFramebuffers(1, C.byref(fbo))
    glBindFramebuffer(GL_FRAMEBUFFER, fbo)
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex.value, 0)
    status = glCheckFramebufferStatus(GL_FRAMEBUFFER)
    out = [f"EGLImage ok, texture GL error 0x{err:x}, framebuffer {'complete' if status == GL_FRAMEBUFFER_COMPLETE else hex(status)}"]
    if status == GL_FRAMEBUFFER_COMPLETE:
        size = os.lseek(pix_fd, 0, os.SEEK_END)
        mv = Mapped(pix_fd, size)
        rows = [pattern_row(r, stride) for r in range(h)]
        mv.sync(SYNC_WRITE)
        for r in range(h):
            mv.m[r * stride * 4:(r + 1) * stride * 4] = rows[r]
        mv.sync(SYNC_WRITE | SYNC_END)
        px = (C.c_ubyte * (w * h * 4))()
        glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, px)
        got = bytes(px)
        same = sum(got[r * w * 4:(r + 1) * w * 4] == rows[r][:w * 4] for r in range(h))
        flipped = sum(got[r * w * 4:(r + 1) * w * 4] == rows[h - 1 - r][:w * 4] for r in range(h))
        out.append(f"GPU read the CPU's pattern: {same}/{h} rows" + (f" ({flipped} if flipped)" if flipped else ""))
        glClearColor(0.25, 0.5, 0.75, 1.0)
        glClear(GL_COLOR_BUFFER_BIT)
        glFinish()
        mv.sync(SYNC_READ)
        want = bytes((0x40, 0x80, 0xBF, 0xFF))
        near = 0
        for r in range(h):
            row = mv.m[r * stride * 4:r * stride * 4 + w * 4]
            near += sum(all(abs(row[i + k] - want[k]) <= 1 for k in range(4)) for i in range(0, w * 4, 4 * 15))
        mv.sync(SYNC_READ | SYNC_END)
        mv.close()
        out.append(f"CPU read the GPU's clear: {near}/{h * len(range(0, w * 4, 60))} sampled pixels")
    glBindFramebuffer(GL_FRAMEBUFFER, 0)
    glDeleteFramebuffers(1, C.byref(fbo))
    glDeleteTextures(1, C.byref(tex))
    DestroyImage(dpy, img)
    print(f"  {label}: " + "; ".join(out))


def import_test():
    CreateImage = ext("eglCreateImageKHR", vp, vp, vp, u32, vp, pi32)
    DestroyImage = ext("eglDestroyImageKHR", u32, vp, vp)
    TargetTexture = ext("glEGLImageTargetTexture2DOES", None, u32, vp)
    w, h = 300, 200
    usage = HW_TEXTURE | HW_RENDER | SW_READ_OFTEN | SW_WRITE_OFTEN  # linear, like a Turnip WSI image
    a, stride, ints, fds = native(w, h, usage, RGBA_8888)
    show_handle(f"A: {w}x{h} RGBA_8888, usage 0x{usage:x}", stride, ints, fds)
    pix_size, meta_size = fd_info(fds[0])[0], (fd_info(fds[1])[0] if len(fds) > 1 else 0)
    print("cases:")
    gpu_test("native", a, fds[0], w, h, stride, CreateImage, DestroyImage, TargetTexture)

    def remote(label, new_fds, pix_fd, hints=ints, hstride=stride):
        n = len(new_fds)
        arr = (i32 * n)(*[os.dup(f) for f in new_fds])  # libhybris closes the ones it is given
        buf = vp()
        if not CreateRemote(w, h, usage, RGBA_8888, hstride, len(hints), (i32 * len(hints))(*hints), n, arr, C.byref(buf)):
            print(f"  {label}: eglHybrisCreateRemoteBuffer refused it (the mapper's importBuffer)")
            return
        gpu_test(label, buf, pix_fd, w, h, hstride, CreateImage, DestroyImage, TargetTexture)
        Release(buf)

    remote("reimport", fds, fds[0])
    try:
        b = heap_alloc(pix_size)
    except OSError as e:
        sys.exit(f"/dev/dma_heap/system allocation of {pix_size} bytes failed: {e}")
    print(f"B: {fd_info(b)[0]} bytes from '{fd_info(b)[1]}'")
    if len(fds) < 2:
        remote("pixels", [b], b)
    else:
        remote("pixels", [b] + fds[1:], b)
        m = heap_alloc(meta_size)
        remote("both", [b, m] + fds[2:], b)
        c = heap_alloc(meta_size)
        src, dst = Mapped(fds[1], meta_size), Mapped(c, meta_size)
        src.sync(SYNC_READ)
        dst.sync(SYNC_WRITE)
        dst.m[:] = src.m[:]
        dst.sync(SYNC_WRITE | SYNC_END)
        src.sync(SYNC_READ | SYNC_END)
        src.close()
        dst.close()
        remote("copied", [b, c] + fds[2:], b)
        # A pitch of 304 px (1216 bytes): Turnip's smallest for an explicit layout is 64 bytes,
        # gralloc's and Turnip's own choice is 64 px. Only for the QTI handle layout seen here.
        # Only with "import pitch": it makes the GPU write past the buffer (GPU page faults in
        # this process, logged by the kernel).
        if "pitch" in sys.argv[2:] and ints[0] & 0xffffffff == 0x676D736D and len(ints) > 13:
            p = 304
            psize = (p * h * 4 + 4095) & ~4095
            q = heap_alloc(psize)
            pints = list(ints)
            pints[2], pints[13] = p, psize  # aligned width, size
            remote(f"pitch{p}", [q, c] + fds[2:], q, pints, p)
    Release(a)


{"layout": layout, "import": import_test}.get(sys.argv[1] if len(sys.argv) > 1 else "", lambda: sys.exit(__doc__))()
