import QtQuick
import QtQuick.Shapes

// A thin sine wave that scrolls while playing and settles to a flat line when paused.
Item {
    id: root
    property bool playing: true

    implicitWidth: 16
    implicitHeight: 16

    property real amp: playing ? 1 : 0
    property real phase: 0

    Behavior on amp {
        NumberAnimation { duration: 250; easing.type: Easing.InOutSine }
    }

    NumberAnimation on phase {
        from: 0
        to: 2 * Math.PI
        duration: 1400
        loops: Animation.Infinite
        running: root.playing
    }

    readonly property var points: {
        const pts = [];
        const n = 24;
        for (let i = 0; i <= n; i++) {
            const x = i / n * width;
            pts.push(Qt.point(x, height / 2 + Math.sin(i / n * 2 * Math.PI - phase) * 5 * amp));
        }
        return pts;
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: Config.palette.foreground
            strokeWidth: 1.5
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            PathPolyline { path: root.points }
        }
    }
}
