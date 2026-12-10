import QtQuick
import Quickshell

// Clock, current task and bell are centered together as one group.
// The group re-centers smoothly when the task appears or goes away.
Item {
    id: root

    width: row.width
    height: row.height

    readonly property bool hovered: wideArea.hovered || clockArea.containsMouse || bellArea.containsMouse
    onHoveredChanged: Ui.clockHovered = hovered

    // Hover reaches as wide as the popup and the full bar height, so it is easy
    // to open. The music hover in Activity still wins over it (see Ui.qml).
    Item {
        anchors.centerIn: parent
        width: Ui.panelWidth
        height: 40

        HoverHandler { id: wideArea }
    }

    Row {
        id: row

        SystemClock {
            id: clock
            precision: SystemClock.Minutes
        }

        Text {
            id: clockText
            anchors.verticalCenter: parent.verticalCenter
            // Day and weekday join the time only while no task or player is shown.
            text: Qt.formatDateTime(clock.date, activity.active ? "HH:mm" : "d ddd HH:mm")
            color: Config.palette.foreground
            font.family: "Roboto"
            font.weight: Font.Normal
            font.pixelSize: 17

            MouseArea {
                id: clockArea
                anchors.fill: parent
                // Reaches the full bar height, up to the screen edge.
                anchors.leftMargin: -8
                anchors.rightMargin: -8
                anchors.topMargin: -12
                anchors.bottomMargin: -12
                hoverEnabled: true
                onClicked: Ui.togglePin()
            }
        }

        // Task or music, between the clock and the bell. Takes no space while idle.
        Activity {
            id: activity
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            id: bell
            anchors.verticalCenter: parent.verticalCenter
            // The gap to whatever is on its left.
            leftPadding: 18
            text: Notifs.dnd ? "󰂛" : "󰂚"
            color: Config.palette.foreground
            font.family: "SauceCodePro Nerd Font"
            font.pixelSize: 18

            MouseArea {
                id: bellArea
                anchors.fill: parent
                anchors.topMargin: -12
                anchors.bottomMargin: -12
                hoverEnabled: true
                onClicked: Ui.togglePin()
            }

            // Counter badge, overlapping the icon's bottom right corner.
            Rectangle {
                id: badge
                visible: Notifs.count > 0
                x: bell.width - 10
                y: bell.height - height + 1
                width: Math.max(14, badgeText.implicitWidth + 8)
                height: 14
                radius: 7
                color: Config.palette.inverseSurface

                Text {
                    id: badgeText
                    anchors.centerIn: parent
                    text: Notifs.count
                    color: Config.palette.inverseText
                    font.family: "Roboto"
                    font.weight: Font.Medium
                    font.pixelSize: 10
                }
            }

            // Something important is waiting.
            Text {
                visible: Notifs.hasImportant
                anchors.left: badge.right
                anchors.leftMargin: 3
                anchors.verticalCenter: parent.verticalCenter
                text: "!"
                color: Config.palette.foreground
                font.family: "Roboto"
                font.weight: Font.Bold
                font.pixelSize: 15
            }
        }
    }
}
