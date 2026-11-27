/*
 * setcon() for Qualcomm's QMS (/vendor/bin/qms) on Halium, preloaded into it by giuliac-ut's
 * qms.rc (LD_PRELOAD).
 *
 * QMS forks two child processes (qsap_qms_1, qsap_qms_2) and, in each, switches to the
 * child's SELinux domain (setcon("u:r:vendor_qms_1:s0"), ..._2) before it executes qms again.
 * Ubuntu Touch's kernel runs AppArmor and no SELinux, so setcon() fails; the child then calls
 * exit(-1), which hangs in QMS's logger (it joins a thread that exists only in the parent),
 * and the parent waits for ever for the children's acknowledgement. QMS never registers its
 * services, and the GNSS HAL, which waits for one of them (vendor.qti.qhcp.IQHDC/default),
 * asks servicemanager for it once a second all day (giuliac-ut docs/stage4-hardware.md, item 12).
 *
 * Without SELinux there is no domain to switch to, and the container's processes all run
 * unconfined, so reporting success is the right answer. Return value as libselinux's: 0 on
 * success. Only qms loads this library.
 */
int setcon(const char *context)
{
	(void)context;
	return 0;
}
