"""System Settings' refresh rate slider, back end (pyotherside; RefreshRate.qml).

Talks to giuliac-display.service on the system bus (io.giuliac.Display1,
/usr/libexec/giuliac/display-config.py), which switches the panel live. See
docs/stage3-display-performance.md, item 3.
"""
import dbus

BUS_NAME = "io.giuliac.Display1"
OBJECT_PATH = "/io/giuliac/Display1"
INTERFACE = "io.giuliac.Display1"


def _display():
    return dbus.SystemBus().get_object(BUS_NAME, OBJECT_PATH)


def state():
    """{"available", "rates", "rate"}: the panel's rates and the current one."""
    try:
        props = dbus.Interface(_display(), dbus.PROPERTIES_IFACE).GetAll(INTERFACE)
        return {"available": True,
                "rates": [int(r) for r in props["RefreshRates"]],
                "rate": int(props["RefreshRate"])}
    except dbus.exceptions.DBusException as e:
        return {"available": False, "rates": [], "rate": 0, "error": str(e)}


def set_rate(hz):
    """Switch to hz now (and keep it); returns the new state, with "error" if it failed."""
    try:
        dbus.Interface(_display(), INTERFACE).SetRefreshRate(dbus.UInt32(int(hz)))
        return state()
    except dbus.exceptions.DBusException as e:
        st = state()
        st["error"] = e.get_dbus_message() or str(e)
        return st
