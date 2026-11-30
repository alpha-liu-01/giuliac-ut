// A GPU-bound load for the GPU governor (docs/stage3-display-performance.md, item 6, UTDeck's port
// item P3): a full-screen fragment shader whose per-pixel loop sets the GPU's work per frame, so the
// frame rate is held by the GPU, not the panel. Counts the frames it gets to swap, as fps-probe.qml.
// Run as phablet with the screen on and unlocked (gpu-governor-test.sh does):
//   GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096 QT_QPA_PLATFORM=ubuntumirclient \
//     MIR_SOCKET=/run/user/32011/mir_socket QT_SELECT=qt5 qmlscene /home/phablet/gpu-load.qml
// iter (the shader's loop count) and limit (seconds) below; gpu-governor-test.sh writes a copy with
// its own (qmlscene takes any further argument as another file to open).
// Prints, once a second, the frames swapped in that second; at the end their mean (without the first
// second).
import QtQuick 2.12
import QtQuick.Window 2.12

Window {
    id: win
    visible: true
    visibility: Window.FullScreen
    color: "black"
    property int iter: 48
    property int limit: 15
    property int frames: 0
    property int total: 0
    property int seconds: 0

    onFrameSwapped: frames++

    ShaderEffect {
        anchors.fill: parent
        property real t: 0
        NumberAnimation on t { from: 0; to: 1000; duration: 1000000; loops: Animation.Infinite }
        fragmentShader: "
            uniform lowp float qt_Opacity;
            uniform highp float t;
            varying highp vec2 qt_TexCoord0;
            void main() {
                highp vec2 p = qt_TexCoord0 * 3.0 - 1.5;
                highp vec2 z = p;
                highp float a = 0.0;
                for (int i = 0; i < " + win.iter + "; i++) {
                    z = vec2(z.x * z.x - z.y * z.y, 2.0 * z.x * z.y) + vec2(0.3 * sin(t), 0.6 * cos(t * 0.7));
                    a += exp(-dot(z, z));
                    z = clamp(z, -4.0, 4.0);
                }
                gl_FragColor = vec4(fract(a * 0.1), fract(a * 0.37), fract(a * 0.71), 1.0) * qt_Opacity;
            }"
    }

    Timer {
        interval: 1000; repeat: true; running: true
        onTriggered: {
            win.seconds++;
            if (win.seconds > 1)
                win.total += win.frames;
            console.log("t=" + win.seconds + "s frames=" + win.frames);
            win.frames = 0;
            if (win.seconds >= win.limit) {
                console.log("mean fps (excluding first second): " + (win.total / (win.seconds - 1)).toFixed(1));
                Qt.quit();
            }
        }
    }
}
