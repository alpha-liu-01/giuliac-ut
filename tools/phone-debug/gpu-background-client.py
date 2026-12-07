#!/usr/bin/env python3
"""A process with GPU memory, to test Performance1's GpuBackground (UTDeck's port item P19;
docs/stage3-display-performance.md, item 12, 2026-12-07).

The GPU driver (KGSL) keeps a state per process in /sys/class/kgsl/kgsl/proc/PID/state. This stands
in for one of Steam's web helper processes: it draws into textures of MB megabytes in all with the
vendor's GL (libhybris, no window: EGL_PLATFORM=null), then waits, printing every few seconds its
state and its GPU memory (KGSL's own allocations, the part pushed out by the driver, imported
buffers). Run as phablet over ssh, with Lomiri's loader settings for libhybris:

  E="GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096 LD_PRELOAD=/usr/lib/aarch64-linux-gnu/libtls-padding.so"
  ssh ... "$E python3 -I - idle 256 120" < tools/phone-debug/gpu-background-client.py
  ssh ... "$E python3 -I - draw 256 120" < tools/phone-debug/gpu-background-client.py

idle: draws once, then never again (a process whose window is closed). draw: also clears one
texture every 10 s, which submits GPU work (the driver brings a process's memory back before its
work runs). Nothing on the phone changes; everything is freed when it exits after SECONDS.
"""
import ctypes as C
import os
import sys
import time

os.environ.setdefault("EGL_PLATFORM", "null")  # read by libhybris when it loads its platform

EGL_NONE, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT, EGL_SURFACE_TYPE = 0x3038, 0x3040, 4, 0x3033
EGL_PBUFFER_BIT, EGL_WIDTH, EGL_HEIGHT, EGL_CONTEXT_CLIENT_VERSION = 1, 0x3057, 0x3056, 0x3098
EGL_EXTENSIONS, EGL_OPENGL_ES_API = 0x3055, 0x30A0
GL_TEXTURE_2D, GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0 = 0x0DE1, 0x8D40, 0x8CE0
GL_COLOR_BUFFER_BIT, GL_RGBA, GL_UNSIGNED_BYTE = 0x4000, 0x1908, 0x1401
SIDE = 1024   # each texture 1024x1024 RGBA: 4 MB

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
glGenTextures = proto(gl, "glGenTextures", None, i32, C.POINTER(u32))
glBindTexture = proto(gl, "glBindTexture", None, u32, u32)
glTexImage2D = proto(gl, "glTexImage2D", None, u32, i32, i32, i32, i32, i32, u32, u32, vp)
glGenFramebuffers = proto(gl, "glGenFramebuffers", None, i32, C.POINTER(u32))
glBindFramebuffer = proto(gl, "glBindFramebuffer", None, u32, u32)
glFramebufferTexture2D = proto(gl, "glFramebufferTexture2D", None, u32, u32, u32, u32, i32)
glClearColor = proto(gl, "glClearColor", None, C.c_float, C.c_float, C.c_float, C.c_float)
glClear = proto(gl, "glClear", None, u32)
glFinish = proto(gl, "glFinish", None)


def die(what):
    sys.exit("%s failed, EGL error 0x%x" % (what, eglGetError()))


def gl_context():
    dpy = eglGetDisplay(None)
    if not dpy or not eglInitialize(dpy, None, None):
        die("eglGetDisplay/eglInitialize")
    cfg, n = vp(), i32()
    attrs = (i32 * 5)(EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT, EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_NONE)
    if not eglBindAPI(EGL_OPENGL_ES_API) or not eglChooseConfig(dpy, attrs, C.byref(cfg), 1, C.byref(n)) or n.value < 1:
        die("eglChooseConfig")
    ctx = eglCreateContext(dpy, cfg, None, (i32 * 3)(EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE))
    if not ctx:
        die("eglCreateContext")
    surf = None
    if "EGL_KHR_surfaceless_context" not in eglQueryString(dpy, EGL_EXTENSIONS).decode().split():
        surf = eglCreatePbufferSurface(dpy, cfg, (i32 * 5)(EGL_WIDTH, 16, EGL_HEIGHT, 16, EGL_NONE))
    if not eglMakeCurrent(dpy, surf, surf, ctx):
        die("eglMakeCurrent")


def kgsl(name):
    try:
        with open("/sys/class/kgsl/kgsl/proc/%d/%s" % (os.getpid(), name)) as f:
            return f.read().strip()
    except OSError:
        return "?"


def mb(name):
    v = kgsl(name)
    return "%.1f" % (int(v) / 1048576) if v.isdigit() else v


def report(t0, note=""):
    mapped = kgsl("gpumem_mapped")
    unmapped = kgsl("gpumem_unmapped")
    total = (int(mapped) + int(unmapped)) / 1048576 if mapped.isdigit() and unmapped.isdigit() else -1
    print("%6.1f s state=%s gpumem=%.1f MB reclaimed=%s MB imported=%s MB%s" % (
        time.monotonic() - t0, kgsl("state"), total, mb("gpumem_reclaimed"), mb("imported_mem"), note),
        flush=True)


def clear(fbo, k):
    glBindFramebuffer(GL_FRAMEBUFFER, fbo)
    glClearColor((k % 7) / 7.0, 0.5, 1.0 - (k % 5) / 5.0, 1.0)
    glClear(GL_COLOR_BUFFER_BIT)


mode = sys.argv[1] if len(sys.argv) > 1 else "idle"
size_mb = int(sys.argv[2]) if len(sys.argv) > 2 else 256
seconds = float(sys.argv[3]) if len(sys.argv) > 3 else 120.0
if mode not in ("idle", "draw"):
    sys.exit("MODE is idle or draw")

t0 = time.monotonic()
gl_context()
count = max(1, size_mb // 4)
tex = (u32 * count)()
fbo = (u32 * count)()
glGenTextures(count, tex)
glGenFramebuffers(count, fbo)
for k in range(count):
    glBindTexture(GL_TEXTURE_2D, tex[k])
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, SIDE, SIDE, 0, GL_RGBA, GL_UNSIGNED_BYTE, None)
    glBindFramebuffer(GL_FRAMEBUFFER, fbo[k])
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex[k], 0)
    clear(fbo[k], k)
glFinish()
print("pid %d: %d textures of 4 MB drawn, %s; %g s" % (os.getpid(), count, mode, seconds), flush=True)
report(t0)
next_draw, k = time.monotonic() + 10, 0
while time.monotonic() - t0 < seconds:
    time.sleep(2)
    note = ""
    if mode == "draw" and time.monotonic() >= next_draw:
        clear(fbo[k % count], k)
        glFinish()
        k += 1
        next_draw += 10
        note = " (drew)"
    report(t0, note)
print("done", flush=True)
