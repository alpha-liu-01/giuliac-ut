#!/usr/bin/env python3
"""UTDeck's stage 0 system checks on this port (docs/stage3-display-performance.md, item 9).

  python3 -I utdeck-stage0.py          (as phablet; read-only, nothing is changed)

The checks of UTDeck's docs/ut-deck/stage0-probe.md, section 1, made the same way: the kernel
configuration (/proc/config.gz), system calls called directly through ctypes (ENOSYS means the
kernel does not have the call), sysctls, device nodes and their permissions, the CPUs (types,
features, clusters, core parking), memory. Prints one line per check.
"""
import ctypes
import errno
import glob
import gzip
import os
import resource
import subprocess

libc = ctypes.CDLL(None, use_errno=True)
libc.syscall.restype = ctypes.c_long

CONFIG_KEYS = [
    "ARM64_4K_PAGES", "ARM64_VA_BITS", "USER_NS", "SECCOMP_FILTER", "FUTEX", "EVENTFD",
    "USERFAULTFD", "MEMFD_CREATE", "IO_URING", "BINFMT_MISC", "NTSYNC", "INPUT_UINPUT",
    "INPUT_EVDEV", "INPUT_JOYDEV", "HIDRAW", "UHID", "HID_SONY", "HID_PLAYSTATION", "HID_NINTENDO",
    "HID_STEAM", "HID_MICROSOFT", "HID_GENERIC", "QCOM_KGSL", "UCLAMP_TASK", "UCLAMP_TASK_GROUP",
    "PREEMPT", "PREEMPT_DYNAMIC", "HZ", "TRANSPARENT_HUGEPAGE", "CGROUPS", "MEMCG", "PSI",
    "ZRAM", "SCHED_WALT",
]

# arm64 system call numbers, each called with arguments that cannot do anything
SYSCALLS = [
    ("futex_waitv", 449, (0, 0, 0, 0, 0)),          # fsync
    ("userfaultfd", 282, (0x80000,)),                # O_CLOEXEC; an fd is closed again
    ("memfd_secret", 447, (0,)),                     # an fd is closed again
    ("clone3", 435, (0, 0)),                         # NULL args: EFAULT or EINVAL
    ("pidfd_open", 434, (0, 0)),                     # pid 0: EINVAL
    ("process_madvise", 440, (-1, 0, 0, 0, 0)),      # bad fd: EBADF
    ("close_range", 436, (0x7ffffff0, 0x7fffffff, 0)),  # no such fds: 0
    ("openat2", 437, (-1, 0, 0, 0)),                 # NULL: EFAULT
    ("epoll_pwait2", 441, (-1, 0, 0, 0, 0, 0)),      # bad fd: EBADF
    ("io_uring_setup", 425, (0, 0)),                 # 0 entries: EINVAL or EFAULT
]


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError as e:
        return "(%s)" % e.strerror


def config():
    try:
        with gzip.open("/proc/config.gz", "rt") as f:
            text = f.read().splitlines()
    except OSError as e:
        return {"error": e.strerror}
    vals = {}
    for line in text:
        if line.startswith("CONFIG_"):
            k, _, v = line[7:].partition("=")
            vals[k] = v
        elif line.startswith("# CONFIG_") and line.endswith(" is not set"):
            vals[line[9:-11]] = "not set"
    return vals


def syscall(nr, args):
    ctypes.set_errno(0)
    r = libc.syscall(ctypes.c_long(nr), *[ctypes.c_long(a) for a in args])
    e = ctypes.get_errno()
    if r >= 0:
        if nr in (282, 447):
            os.close(r)
        return "present (returned %d)" % r
    return "ENOSYS: missing" if e == errno.ENOSYS else "present (%s)" % errno.errorcode.get(e, e)


def node(pattern):
    out = []
    for p in sorted(glob.glob(pattern))[:4]:
        st = os.stat(p)
        out.append("%s %o uid %d gid %d%s" % (p, st.st_mode & 0o7777, st.st_uid, st.st_gid,
                                             " (rw for us)" if os.access(p, os.R_OK | os.W_OK) else
                                             " (r for us)" if os.access(p, os.R_OK) else ""))
    n = len(glob.glob(pattern))
    return ("; ".join(out) + (" ... (%d in all)" % n if n > 4 else "")) or "none"


def cpus():
    parts = {"0xd05": "A55", "0xd41": "A78", "0xd44": "X1", "0xd46": "A510", "0xd47": "A710",
             "0xd48": "X2", "0xd4d": "A715", "0xd4e": "X3", "0xd80": "A520", "0xd81": "A720",
             "0xd82": "X4"}
    info = read("/proc/cpuinfo").split("\n\n")
    kinds, feats = [], ""
    for blk in info:
        d = dict(l.split(":", 1) for l in blk.splitlines() if ":" in l)
        d = {k.strip(): v.strip() for k, v in d.items()}
        if "processor" in d:
            kinds.append(parts.get(d.get("CPU part", ""), d.get("CPU part", "?")))
            feats = d.get("Features", feats)
    lines = ["types: " + " ".join("cpu%d %s" % (i, k) for i, k in enumerate(kinds)),
             "features: " + feats]
    for pol in sorted(glob.glob("/sys/devices/system/cpu/cpufreq/policy*"),
                      key=lambda p: int(p.rsplit("policy", 1)[1])):
        lines.append("%s: cpus %s, %s to %s MHz, governor %s" % (
            os.path.basename(pol), read(pol + "/related_cpus"),
            int(read(pol + "/cpuinfo_min_freq")) // 1000, int(read(pol + "/cpuinfo_max_freq")) // 1000,
            read(pol + "/scaling_governor")))
    for cc in sorted(glob.glob("/sys/devices/system/cpu/cpu*/core_ctl")):
        if os.path.exists(cc + "/enable"):
            lines.append("core_ctl %s: enable %s, min_cpus %s, max_cpus %s, active %s, need %s" % (
                cc.split("/")[5], read(cc + "/enable"), read(cc + "/min_cpus"), read(cc + "/max_cpus"),
                read(cc + "/active_cpus"), read(cc + "/need_cpus")))
    nproc = subprocess.run(["nproc"], capture_output=True, text=True).stdout.strip()
    lines.append("online %s; nproc %s; sysconf online %d; affinity %d" % (
        read("/sys/devices/system/cpu/online"), nproc, os.sysconf("SC_NPROCESSORS_ONLN"),
        len(os.sched_getaffinity(0))))
    return lines


def main():
    cfg = config()
    print("== kernel: %s" % os.uname().release)
    print("page size %d" % os.sysconf("SC_PAGE_SIZE"))
    if "error" in cfg:
        print("config.gz: %s" % cfg["error"])
    for k in CONFIG_KEYS:
        print("CONFIG_%s: %s" % (k, cfg.get(k, "(absent)")))
    print("== system calls")
    for name, nr, args in SYSCALLS:
        print("%s (%d): %s" % (name, nr, syscall(nr, args)))
    print("== sysctls and limits")
    for s in ["kernel/unprivileged_userns_clone", "user/max_user_namespaces",
              "vm/unprivileged_userfaultfd", "vm/overcommit_memory", "vm/mmap_min_addr",
              "vm/swappiness", "kernel/sched_util_clamp_min"]:
        print("%s: %s" % (s, read("/proc/sys/" + s)))
    soft, hard = resource.getrlimit(resource.RLIMIT_NOFILE)
    print("open files: %d soft, %d hard" % (soft, hard))
    r = subprocess.run(["unshare", "-Ur", "id", "-u"], capture_output=True, text=True)
    print("unshare -Ur: %s" % (("uid " + r.stdout.strip()) if r.returncode == 0 else r.stderr.strip()))
    print("binfmt_misc mounted: %s" % os.path.exists("/proc/sys/fs/binfmt_misc/status"))
    print("transparent hugepages: %s" % read("/sys/kernel/mm/transparent_hugepage/enabled"))
    print("== devices")
    for p in ["/dev/kgsl-3d0", "/dev/dri/*", "/dev/dma_heap/*", "/dev/uinput", "/dev/uhid",
              "/dev/input/event*", "/dev/hidraw*", "/dev/ntsync", "/dev/adsprpc-smd*"]:
        print("%s: %s" % (p, node(p)))
    print("groups: %s" % subprocess.run(["id"], capture_output=True, text=True).stdout.strip())
    print("loaded HID modules: %s" % " ".join(sorted(
        m for m in os.listdir("/sys/module") if m.startswith("hid") or m in ("uhid", "uinput"))))
    print("== CPU")
    for line in cpus():
        print(line)
    print("== GPU")
    k = "/sys/class/kgsl/kgsl-3d0/"
    print("%s, %s, governor %s" % (read(k + "gpu_model"), read(k + "gpu_available_frequencies"),
                                   read(k + "devfreq/governor")))
    print("== memory")
    mem = dict(l.split(":", 1) for l in read("/proc/meminfo").splitlines())
    for key in ["MemTotal", "MemAvailable", "SwapTotal", "SwapFree"]:
        print("%s: %s" % (key, mem[key].strip()))
    print("cgroup: %s, controllers %s" % (
        read("/proc/self/cgroup"), read("/sys/fs/cgroup/cgroup.controllers")))
    own = "/sys/fs/cgroup" + read("/proc/self/cgroup").split("::", 1)[-1]
    print("memory.reclaim in our cgroup: %s" % os.path.exists(own + "/memory.reclaim"))
    print("load: %s" % read("/proc/loadavg"))


if __name__ == "__main__":
    main()
