import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

// A card that slides down from under the bar, like a dynamic island.
PanelWindow {
    id: win

    property bool shown: false
    property real cardWidth: 400
    property real cardHeight: 100
    // The window fits the largest card, so the card can grow and shrink inside it.
    property real maxWidth: cardWidth
    property real maxHeight: cardHeight
    // Animate size changes while open (switching between cards).
    property bool morph: false
    readonly property int radius: 22
    // Concave fillet where the card joins the bar.
    readonly property int flare: 18
    // Space under the rounded top edge that content should leave free.
    readonly property int topInset: radius + 6
    // Where the card's straight sides end (its bottom corners start to curve).
    // The fillets can only attach above this line.
    readonly property real sideEnd: Math.max(0, Math.min(flare, card.y + card.height - radius))
    property bool grab: false
    property var extraWindows: []
    signal grabCleared

    default property alias content: card.data

    WlrLayershell.namespace: "quickshell-island"
    anchors.top: true
    margins.top: 40
    exclusionMode: ExclusionMode.Ignore
    implicitWidth: maxWidth + 2 * flare
    implicitHeight: maxHeight
    color: "transparent"
    visible: shown || card.y > -card.height
    mask: Region { item: card }

    HyprlandFocusGrab {
        windows: [win].concat(win.extraWindows)
        active: win.grab && win.shown
        onCleared: win.grabCleared()
    }

    Rectangle {
        id: card
        x: win.flare + (win.maxWidth - width) / 2
        width: win.cardWidth
        height: win.cardHeight
        radius: win.radius
        color: Config.palette.background

        Behavior on width {
            enabled: win.morph
            NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
        }
        Behavior on height {
            enabled: win.morph
            NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
        }
        // The top corners tuck under the bar so the card looks attached to it.
        y: win.shown ? -win.radius : -height

        // Fast start and a soft landing on the way in, a quick accelerating exit.
        Behavior on y {
            NumberAnimation {
                duration: win.shown ? 380 : 220
                easing.type: win.shown ? Easing.OutQuint : Easing.InCubic
            }
        }
    }

    // Fillets are fixed to the bar's bottom edge (window y = 0). Each is clipped
    // to where the card's straight sides end, so it grows with the card and shrinks as it leaves.
    Item {
        x: card.x - win.flare
        width: win.flare
        height: win.sideEnd
        clip: true

        Shape {
            width: win.flare
            height: win.flare
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: Config.palette.background
                strokeWidth: -1
                startX: win.flare; startY: 0
                PathLine { x: 0; y: 0 }
                PathArc {
                    x: win.flare; y: win.flare
                    radiusX: win.flare; radiusY: win.flare
                    direction: PathArc.Clockwise
                }
                PathLine { x: win.flare; y: 0 }
            }
        }
    }

    Item {
        x: card.x + card.width
        width: win.flare
        height: win.sideEnd
        clip: true

        Shape {
            width: win.flare
            height: win.flare
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: Config.palette.background
                strokeWidth: -1
                startX: 0; startY: 0
                PathLine { x: win.flare; y: 0 }
                PathArc {
                    x: 0; y: win.flare
                    radiusX: win.flare; radiusY: win.flare
                    direction: PathArc.Counterclockwise
                }
                PathLine { x: 0; y: 0 }
            }
        }
    }
}
