// For test_rate.sh: System Settings' whole Brightness page as the addon shows it. It says what the slider shows
// and where it is, for a mouse to move it, and ends with a picture once /tmp/slider.end is there.
import QtQuick 2.12
import Lomiri.Components 1.3
import io.thp.pyotherside 1.5

MainView {
    id: main
    width: 400; height: 760
    property int seconds: 0
    function find(item, name) {
        if (item.objectName === name) return item;
        for (var i = 0; i < item.children.length; i++) {
            var f = find(item.children[i], name);
            if (f) return f;
        }
        return null;
    }
    function say() {
        var s = find(main, "refreshRateSlider"), v = find(main, "refreshRateValue");
        if (!s || !s.visible) { console.log("no slider"); return; }
        var a = s.mapToItem(null, 0, s.height / 2);
        console.log(s.minimumValue + " to " + s.maximumValue + ", at " + s.value + ", text " + v.text
            + "; from " + Math.round(a.x) + " to " + Math.round(a.x + s.width) + " in line " + Math.round(a.y));
    }
    Loader {
        anchors.fill: parent
        source: "file:///usr/share/lomiri-system-settings/qml-plugins/brightness/PageComponent.qml"
        onStatusChanged: console.log(status === Loader.Ready ? "page ready" : "page: " + status)
    }
    Python { id: py; Component.onCompleted: importModule("os", function() {}) }
    Timer {
        interval: 1000; running: true; repeat: true
        onTriggered: {
            seconds++;
            if (seconds > 2) say();
            py.call("os.path.exists", ["/tmp/slider.end"], function(end) {
                if (end) main.grabToImage(function(r) { r.saveToFile("/tmp/slider.png"); Qt.quit(); });
            });
        }
    }
}
