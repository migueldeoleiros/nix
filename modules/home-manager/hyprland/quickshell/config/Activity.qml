import QtQuick
import Quickshell
import Quickshell.Io

// Current org-mode task, or the playing track when there is no task.
// Takes no space while neither exists. While music plays, the icon is the
// animated wave, even next to a task. A paused player keeps a flat wave (when
// there is no task) so a click can resume it.
Item {
    id: root

    property string taskText: ""
    readonly property string text: taskText !== "" ? taskText : Music.text
    // Keeps the last text on screen while the widget slides away.
    property string shownText: ""
    readonly property bool active: text !== ""
    readonly property bool showWave: Music.playing || (taskText === "" && Music.player !== null)
    onTextChanged: if (text !== "") shownText = text

    // Leading 18 px is the gap after the clock.
    width: active ? 18 + row.implicitWidth : 0
    height: row.implicitHeight
    opacity: active ? 1 : 0
    clip: true

    Behavior on width {
        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
    }
    Behavior on opacity {
        NumberAnimation { duration: 200 }
    }

    Row {
        id: row
        x: 18
        spacing: 6

        Item {
            width: 16
            height: 16
            anchors.verticalCenter: parent.verticalCenter

            Text {
                anchors.centerIn: parent
                visible: !root.showWave
                text: "󰔛"
                color: "white"
                font.family: "SauceCodePro Nerd Font"
                font.pixelSize: 16
            }

            MusicIcon {
                anchors.centerIn: parent
                visible: root.showWave
                playing: Music.playing
            }
        }

        // Long names are cut off. Hovering slides the text to reveal the end.
        Item {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(full.implicitWidth, 240)
            height: full.implicitHeight
            clip: true

            readonly property real overflow: Math.max(0, full.implicitWidth - width)
            // Stays true until the text has slid back, so it is not elided mid-slide.
            property bool expanded: false

            Text {
                id: full
                width: label.expanded ? implicitWidth : label.width
                x: hover.hovered ? -label.overflow : 0
                text: root.shownText
                color: "white"
                font.family: "Roboto"
                font.pixelSize: 14
                elide: label.expanded ? Text.ElideNone : Text.ElideRight

                Behavior on x {
                    NumberAnimation {
                        duration: Math.max(250, label.overflow * 18)
                        easing.type: Easing.InOutSine
                        onRunningChanged: if (!running && !hover.hovered) label.expanded = false
                    }
                }
            }
        }
    }

    HoverHandler {
        id: hover
        onHoveredChanged: if (hovered) label.expanded = true
    }

    MouseArea {
        anchors.fill: parent
        // A task opens in Emacs. Otherwise the click plays or pauses the music.
        enabled: root.active
        onClicked: root.taskText !== "" ? open.running = true : Music.toggle()
    }

    Process {
        id: open
        command: ["sh", Quickshell.shellPath("scripts/org-clock-open")]
    }

    Process {
        id: poll
        command: ["sh", Quickshell.shellPath("scripts/org-clock")]
        stdout: StdioCollector {
            onStreamFinished: root.taskText = text.trim()
        }
    }

    Timer {
        interval: 2000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: if (!poll.running) poll.running = true
    }
}
