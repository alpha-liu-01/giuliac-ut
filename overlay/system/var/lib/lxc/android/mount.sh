#!/bin/sh
# LXC mount hook of the Android container (giuliac). Based on the Pixel 6a port's
# (ubuntu-touch-bluejay, GPL-3.0), without its Trusty device nodes (this phone's
# TEE is Qualcomm's QSEE).

# A part of Android's first stage init. It has to happen in the mount hook, or
# later mounts can clobber it.
mknod -m 666 "${LXC_ROOTFS_MOUNT}/dev/null" c 1 3
mknod -m 600 "${LXC_ROOTFS_MOUNT}/dev/kmsg" c 1 11
mknod -m 666 "${LXC_ROOTFS_MOUNT}/dev/random" c 1 8
mknod -m 666 "${LXC_ROOTFS_MOUNT}/dev/urandom" c 1 9

# Don't expose the raw command line to unprivileged processes.
chmod 440 "${LXC_ROOTFS_MOUNT}/proc/cmdline"

# /proc/sysrq-trigger is not namespaced. Android init's failure paths
# (reboot_on_failure, critical services) write to it, and sysrq e/i signal every
# process on the HOST (seen on the Pixel 6a). Give the container a dummy file.
# Not /dev/null: init.rc changes the owner and mode of /proc/sysrq-trigger.
: > "${LXC_ROOTFS_MOUNT}/dev/.halium-sysrq-trigger"
mount --bind "${LXC_ROOTFS_MOUNT}/dev/.halium-sysrq-trigger" \
    "${LXC_ROOTFS_MOUNT}/proc/sysrq-trigger" || true

# Android 9 and later have no /socket; save a bind mount.
if [ -w "${LXC_ROOTFS_MOUNT}" ]; then
    ln -s /dev/socket "${LXC_ROOTFS_MOUNT}/socket"
fi
