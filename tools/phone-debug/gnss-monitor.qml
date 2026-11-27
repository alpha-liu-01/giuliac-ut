// Holds a QtPositioning session (lomiri-location-service through its Qt plugin, as Pure Maps
// does) and prints one line per second: updates so far, whether the position is valid, its
// accuracy, and the time of the first fix. It never prints the coordinates.
// Based on stone-ut's tools/phone-debug/gnss-monitor.qml (the same maintainer's stone port).
//   QT_QPA_PLATFORM=minimal QT_SELECT=qt5 qmlscene gnss-monitor.qml
// It runs until stopped (gnss-capture.sh stops it with timeout). sourceError 3 is NoError,
// 0 is AccessError (the trust store refused the client).
import QtQuick 2.12
import QtPositioning 5.12

Item {
    property int n: 0
    property int updates: 0
    property int firstFix: -1
    PositionSource {
        id: src
        active: true
        updateInterval: 1000
        preferredPositioningMethods: PositionSource.AllPositioningMethods
        onPositionChanged: {
            updates++
            if (firstFix < 0 && position.latitudeValid) {
                firstFix = n
                console.log("first fix at t=" + n + " s")
            }
        }
        onSourceErrorChanged: console.log("sourceError", sourceError)
        Component.onCompleted: console.log("plugin:", name, "valid:", valid)
    }
    Timer {
        interval: 1000; repeat: true; running: true
        onTriggered: {
            var p = src.position
            console.log("t=" + (++n) + " updates=" + updates + " valid=" + p.latitudeValid +
                        " acc=" + (p.horizontalAccuracyValid ? p.horizontalAccuracy.toFixed(0) : "-") +
                        " err=" + src.sourceError)
        }
    }
}
