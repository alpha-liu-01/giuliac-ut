/*
 * Stand-in for Android's libcom.android.tethering.connectivity_native.so (the Tethering
 * module's "connectivity native" NDK API), for the vendor's nicmd on Halium.
 *
 * The OnePlus Ace 5's /vendor/bin/nicmd (Qualcomm's network interface connection manager,
 * which DSI and so qcril's mobile data depend on) links libnicm_modemproxy.so, which needs this
 * library. It comes from the com.android.tethering APEX, which the Halium 16 image does not
 * carry, so nicmd could not start ("CANNOT LINK EXECUTABLE ... not found"), DSI never
 * initialised and every data call failed with 4100 (giuliac-ut docs/stage4-hardware.md, item 1).
 *
 * libnicm_modemproxy.so uses three functions, which on Android ask the connectivity service to
 * keep ports free for the modem (bind() by apps on them is refused). Ubuntu Touch has no such
 * service and no Android apps binding ports in that way, so reporting success is the right
 * answer. Return value as the NDK's: 0 on success.
 */
typedef unsigned short in_port_t;

int AConnectivityNative_blockPortForBind(in_port_t port)
{
	(void)port;
	return 0;
}

int AConnectivityNative_unblockPortForBind(in_port_t port)
{
	(void)port;
	return 0;
}

int AConnectivityNative_unblockAllPortsForBind(void)
{
	return 0;
}
