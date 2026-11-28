/*
 * The refresh rate section of System Settings > Brightness (giuliac-ut). Loaded by
 * lomiri-system-settings' brightness/PageComponent.qml (patches/lomiri-system-settings/). A
 * slider over the panel's rates, which switches the panel live when it is let go, through
 * giuliac-display.service (refresh_rate.py, pyotherside). Hidden when the service does not
 * answer. See docs/stage3-display-performance.md, item 3.
 */
import QtQuick 2.12
import Lomiri.Components 1.3
import Lomiri.Components.ListItems 1.3 as ListItem
import SystemSettings 1.0
import io.thp.pyotherside 1.5

Column {
    id: refreshRate

    property bool available: false
    property var rates: []          // ascending, from the service
    property int rate: 0            // the panel's rate now
    property bool busy: false

    visible: available

    function nearest(v) {
        var best = rates.length ? rates[0] : 0;
        for (var i = 0; i < rates.length; i++)
            if (Math.abs(rates[i] - v) < Math.abs(best - v))
                best = rates[i];
        return best;
    }

    function update(st) {
        refreshRate.rates = st.rates;
        refreshRate.rate = st.rate;
        refreshRate.available = st.available && st.rates.length > 1;
        if (!slider.pressed)
            slider.value = st.rate;
        if (st.error)
            console.warn("refresh rate: " + st.error);
    }

    function commit() {
        var want = nearest(slider.value);
        slider.value = want;
        if (want === rate || busy)
            return;
        busy = true;
        py.call("refresh_rate.set_rate", [want], function(st) {
            refreshRate.busy = false;
            refreshRate.update(st);
        });
    }

    Python {
        id: py
        Component.onCompleted: {
            addImportPath("/usr/share/giuliac/settings");
            importModule("refresh_rate", function() {
                py.call("refresh_rate.state", [], refreshRate.update);
            });
        }
        onError: console.warn("refresh rate: " + traceback)
    }

    SettingsItemTitle {
        text: i18n.tr("Refresh rate:")
    }

    Item {
        anchors { left: parent.left; right: parent.right }
        height: slider.height + units.gu(2)

        Slider {
            id: slider
            objectName: "refreshRateSlider"
            anchors {
                left: parent.left
                right: valueLabel.left
                leftMargin: units.gu(2)
                rightMargin: units.gu(1)
                verticalCenter: parent.verticalCenter
            }
            minimumValue: refreshRate.rates.length ? refreshRate.rates[0] : 0
            maximumValue: refreshRate.rates.length ? refreshRate.rates[refreshRate.rates.length - 1] : 1
            live: true
            enabled: !refreshRate.busy
            function formatValue(v) { return refreshRate.nearest(v) + " Hz" }
            onPressedChanged: if (!pressed) refreshRate.commit()
        }

        Label {
            id: valueLabel
            objectName: "refreshRateValue"
            anchors {
                right: parent.right
                rightMargin: units.gu(2)
                verticalCenter: parent.verticalCenter
            }
            width: units.gu(7)
            horizontalAlignment: Text.AlignRight
            text: (slider.pressed ? refreshRate.nearest(slider.value) : refreshRate.rate) + " Hz"
        }
    }

    ListItem.Caption {
        text: i18n.tr("Higher rates make scrolling and animations smoother, and use more battery.")
    }

    ListItem.Divider {}
}
