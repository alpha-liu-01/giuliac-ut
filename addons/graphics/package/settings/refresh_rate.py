"""System Settings' refresh rate slider, its Python side (RefreshRate.qml, pyotherside). It talks to
ut-graphics-addon-rate.service on the system bus."""
import dbus

NAME = "io.github.alphaliu01.utgraphics.Display1"
PATH = "/" + NAME.replace(".", "/")


def _call(method, interface, *args):
    # Not started by asking, and no long wait: the page is open
    bus = dbus.SystemBus()
    return bus.call_blocking(NAME, PATH, interface, method, "s" if interface != NAME else "u", args, timeout=10)


def state():
    """{"available", "rates", "rate"}: the panel's rates and the one now."""
    try:
        props = _call("GetAll", dbus.PROPERTIES_IFACE, NAME)
        return {"available": True, "rates": [int(r) for r in props["RefreshRates"]], "rate": int(props["RefreshRate"])}
    except dbus.exceptions.DBusException as e:
        return {"available": False, "rates": [], "rate": 0, "error": str(e)}


def set_rate(hz):
    """Switch to hz now, and keep it. The new state, with "error" if it failed."""
    try:
        _call("SetRefreshRate", NAME, int(hz))
        return state()
    except dbus.exceptions.DBusException as e:
        st = state()
        st["error"] = str(e)
        return st
