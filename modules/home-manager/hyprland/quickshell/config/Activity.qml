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

    // The music popup opens from the track (icon and label), or from the wave
    // alone while a task takes the label. The leading gap never triggers it.
    readonly property bool musicEligible: Music.player !== null && (taskText === "" ? active : Music.playing)
    readonly property bool musicHover: iconHover.hovered || rowHover.hovered
    onMusicHoverChanged: Ui.musicHovered = musicHover

    // Leading 18 px is the gap after the clock.
    width: active ? 18 + row.implicitWidth : 0
    // As tall as the bar, so the hover areas reach its top and bottom edges.
    height: 40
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
        height: root.height

        // Icon and label, without the leading gap.
        HoverHandler {
            id: rowHover
            enabled: root.musicEligible && root.taskText === ""
        }

        Item {
            width: 16
            height: root.height
            anchors.verticalCenter: parent.verticalCenter

            Text {
                anchors.centerIn: parent
                visible: !root.showWave
                text: "󰔛"
                color: Config.palette.foreground
                font.family: "SauceCodePro Nerd Font"
                font.pixelSize: 16
            }

            MusicIcon {
                anchors.centerIn: parent
                visible: root.showWave
                playing: Music.playing
            }

            HoverHandler {
                id: iconHover
                enabled: root.musicEligible
            }
        }

        // Long names are cut off. The music popup shows the full text.
        Text {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, 240)
            height: root.height
            verticalAlignment: Text.AlignVCenter
            text: root.shownText
            color: Config.palette.foreground
            font.family: "Roboto"
            font.pixelSize: 14
            elide: Text.ElideRight
        }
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
