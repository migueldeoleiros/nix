import QtQuick
import QtQuick.Shapes

// kind: 0 circle, 1 triangle, 2 square
Item {
    id: root
    property int kind: 0
    property color color: Config.palette.foreground
    property real size: 12

    implicitWidth: size
    implicitHeight: size

    Rectangle {
        visible: root.kind !== 1
        anchors.fill: parent
        radius: root.kind === 2 ? 1 : width / 2
        color: root.color
    }

    Shape {
        visible: root.kind === 1
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            id: tri
            fillColor: root.color
            strokeWidth: -1
            // Equilateral: height is sqrt(3)/2 of the side, centered in the box.
            readonly property real h: root.size * Math.sqrt(3) / 2
            readonly property real top: (root.size - h) / 2
            startX: root.size / 2; startY: top
            PathLine { x: root.size; y: tri.top + tri.h }
            PathLine { x: 0; y: tri.top + tri.h }
            PathLine { x: root.size / 2; y: tri.top }
        }
    }
}
