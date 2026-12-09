import QtQuick
import Quickshell.Hyprland
import Quickshell.Io

// Nine fixed slots. Empty: dot. Occupied: shape of the monitor's role
// (A circle, B triangle, C square). The focused workspace uses inverted colors.
Item {
    id: root
    property var roles: ({})
    readonly property int cell: 32
    readonly property int focusedId: Hyprland.focusedWorkspace?.id ?? 0

    width: 9 * cell - 4
    height: 28

    // One highlight slides to the focused slot.
    Rectangle {
        width: 22
        height: 22
        radius: 5
        y: 3
        color: Config.palette.inverseSurface
        opacity: root.focusedId >= 1 && root.focusedId <= 9 ? 1 : 0
        x: (Math.max(1, Math.min(9, root.focusedId)) - 1) * root.cell + 3

        Behavior on x {
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
            NumberAnimation { duration: 150 }
        }
    }

    // Not named "focus": inside a slot that would resolve to Item.focus.
    Process {
        id: switcher
    }

    Repeater {
        model: 9

        Item {
            id: slot
            required property int index
            readonly property int wsId: index + 1
            readonly property var ws: Hyprland.workspaces.values.find(w => w.id === wsId) ?? null
            readonly property bool focused: root.focusedId === wsId
            readonly property bool occupied: ws !== null && ws.toplevels.values.length > 0
            readonly property int role: ws?.monitor ? (root.roles[ws.monitor.name] ?? -1) : -1
            readonly property int kind: role === 1 ? 1 : role === 2 ? 2 : 0

            x: index * root.cell
            width: 28
            height: 28

            Glyph {
                anchors.centerIn: parent
                // Empty and unfocused collapses to a round dot.
                kind: slot.focused || slot.occupied ? slot.kind : 0
                size: slot.focused || slot.occupied ? 12 : 5
                color: slot.focused ? Config.palette.inverseText : Config.palette.foreground
                opacity: slot.focused || slot.occupied ? 1 : 0.5

                Behavior on color {
                    ColorAnimation { duration: 180 }
                }
                Behavior on size {
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }
                Behavior on opacity {
                    NumberAnimation { duration: 180 }
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    switcher.command = ["hyprctl", "dispatch", `hl.dsp.focus({ workspace = ${slot.wsId} })`];
                    switcher.running = true;
                }
            }
        }
    }
}
