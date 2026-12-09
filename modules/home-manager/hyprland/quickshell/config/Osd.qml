import QtQuick
import Quickshell.Services.Pipewire

// Volume popup in the same island style as notifications. Shows briefly when
// the volume or mute state changes, from any source (keys, bar, apps).
Island {
    id: osd

    readonly property var audio: Pipewire.defaultAudioSink?.audio ?? null
    // Linear amplitude, the number pavucontrol shows. The keys (wpctl) step on
    // its cube root, so normal listening sits at low values here.
    readonly property real level: audio?.volume ?? 0
    // Cube root, only used to pick an icon that fits how loud it sounds.
    readonly property real loudness: Math.cbrt(level)
    readonly property bool muted: !audio || audio.muted || level <= 0

    // Ignore the values PipeWire reports at startup and when the output device changes.
    property bool ready: false
    property bool active: false

    // A notification popup takes the same spot, so it wins.
    shown: active && Ui.card === "" && Notifs.popup === null
    cardWidth: 300
    cardHeight: topInset + 44 + 12

    PwObjectTracker { objects: [Pipewire.defaultAudioSink] }

    function poke() {
        if (!ready) return;
        active = true;
        hide.restart();
    }

    Timer {
        id: warmup
        interval: 1500
        running: true
        onTriggered: osd.ready = true
    }

    Connections {
        target: Pipewire
        function onDefaultAudioSinkChanged() {
            osd.ready = false;
            warmup.restart();
        }
    }

    Connections {
        target: osd.audio
        function onVolumeChanged() { osd.poke(); }
        function onMutedChanged() { osd.poke(); }
    }

    Timer {
        id: hide
        interval: 1500
        onTriggered: osd.active = false
    }

    Row {
        x: 24
        y: osd.topInset + 6
        height: 32
        spacing: 14

        Text {
            width: 22
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            text: osd.muted ? "󰖁" : osd.loudness < 0.34 ? "󰕿" : osd.loudness < 0.67 ? "󰖀" : "󰕾"
            color: Config.palette.foreground
            font.family: "SauceCodePro Nerd Font"
            font.pixelSize: 20
        }

        Rectangle {
            id: track
            anchors.verticalCenter: parent.verticalCenter
            width: osd.cardWidth - 48 - 22 - 14 - 14 - 38
            height: 4
            radius: 2
            color: Config.palette.track

            Rectangle {
                width: track.width * (osd.muted ? 0 : Math.min(1, osd.level))
                height: parent.height
                radius: 2
                color: Config.palette.foreground

                Behavior on width {
                    NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                }
            }
        }

        Text {
            width: 38
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            text: osd.muted ? "mute" : Math.round(osd.level * 100)
            color: Config.palette.foreground
            font.family: "Roboto"
            font.pixelSize: 13
        }
    }
}
