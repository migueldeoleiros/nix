import QtQuick
import Quickshell
import Quickshell.Io

Row {
    id: root
    spacing: 14

    property bool paused: false
    property int waiting: 0

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: Qt.formatTime(clock.date, "HH:mm")
        color: "white"
        font.family: "Roboto"
        font.weight: Font.Normal
        font.pixelSize: 17
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: (root.paused ? "󰂛" : "󰂚") + (root.waiting > 0 ? " " + root.waiting : "")
        color: "white"
        font.family: "SauceCodePro Nerd Font"
        font.pixelSize: 18

        MouseArea {
            anchors.fill: parent
            onClicked: {
                toggle.running = true;
            }
        }
    }

    Process {
        id: toggle
        command: ["dunstctl", "set-paused", "toggle"]
        onRunningChanged: if (!running) poll.running = true
    }

    Process {
        id: poll
        command: ["sh", "-c", "printf '%s %s' \"$(dunstctl is-paused)\" \"$(dunstctl count waiting)\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split(" ");
                root.paused = parts[0] === "true";
                root.waiting = parseInt(parts[1]) || 0;
            }
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: if (!poll.running) poll.running = true
    }
}
