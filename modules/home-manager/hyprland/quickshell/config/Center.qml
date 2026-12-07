import QtQuick
import Quickshell

// The clock sits at the exact center. The mute bell hangs off its right side.
Item {
    id: root
    implicitWidth: clockText.implicitWidth
    implicitHeight: clockText.implicitHeight

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Text {
        id: clockText
        text: Qt.formatTime(clock.date, "HH:mm")
        color: "white"
        font.family: "Roboto"
        font.weight: Font.Normal
        font.pixelSize: 17

        MouseArea {
            anchors.fill: parent
            anchors.margins: -8
            onClicked: Ui.panelOpen = !Ui.panelOpen
        }
    }

    Text {
        id: bell
        anchors.left: clockText.right
        anchors.leftMargin: 18
        anchors.verticalCenter: clockText.verticalCenter
        text: Notifs.dnd ? "󰂛" : "󰂚"
        color: "white"
        font.family: "SauceCodePro Nerd Font"
        font.pixelSize: 18

        MouseArea {
            anchors.fill: parent
            onClicked: Ui.panelOpen = !Ui.panelOpen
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
            color: "white"

            Text {
                id: badgeText
                anchors.centerIn: parent
                text: Notifs.count
                color: "black"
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
            color: "white"
            font.family: "Roboto"
            font.weight: Font.Bold
            font.pixelSize: 15
        }
    }
}
