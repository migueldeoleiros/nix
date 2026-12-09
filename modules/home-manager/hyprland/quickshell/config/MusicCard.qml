import QtQuick
import QtQuick.Effects

// Artwork, title, artist and transport controls for the selected player.
Item {
    id: root

    // Whether the card is on screen. The long title only loops then.
    property bool active: false
    readonly property var player: Music.player

    Rectangle {
        id: art
        width: 96
        height: 96
        radius: 12
        color: Config.palette.artworkSurface

        Rectangle {
            id: artworkMask
            anchors.fill: parent
            radius: art.radius
            visible: false
            layer.enabled: true
        }

        Image {
            id: image
            anchors.fill: parent
            source: root.player?.trackArtUrl ?? ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: status === Image.Ready
            layer.enabled: visible
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: artworkMask
            }
        }

        Text {
            anchors.centerIn: parent
            visible: image.status !== Image.Ready
            text: "󰎆"
            color: Config.palette.faint
            font.family: "SauceCodePro Nerd Font"
            font.pixelSize: 36
        }
    }

    Column {
        anchors.left: art.right
        anchors.leftMargin: 18
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Loop {
            width: parent.width
            text: root.player?.trackTitle ?? ""
            active: root.active
            color: Config.palette.foreground
            pixelSize: 17
            weight: Font.Medium
        }

        Loop {
            width: parent.width
            text: root.player?.trackArtist ?? ""
            active: root.active
            color: Config.palette.artist
            pixelSize: 13
        }

        Row {
            topPadding: 8
            spacing: 22

            Repeater {
                model: [
                    { glyph: "󰒮", size: 22, can: root.player?.canGoPrevious ?? false, act: () => Music.previous() },
                    { glyph: root.player?.isPlaying ? "󰏤" : "󰐊", size: 28, can: root.player?.canTogglePlaying ?? false, act: () => Music.toggle() },
                    { glyph: "󰒭", size: 22, can: root.player?.canGoNext ?? false, act: () => Music.next() }
                ]

                Text {
                    required property var modelData
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.glyph
                    color: modelData.can ? Config.palette.foreground : Config.palette.disabled
                    font.family: "SauceCodePro Nerd Font"
                    font.pixelSize: modelData.size

                    TapHandler {
                        onTapped: parent.modelData.act()
                    }
                }
            }
        }
    }

    // One line of text. When it does not fit, it scrolls around in a loop.
    component Loop: Item {
        id: loop
        property string text
        property bool active: false
        property color color: Config.palette.foreground
        property int pixelSize: 14
        property int weight: Font.Normal

        readonly property real gap: 48
        readonly property bool overflows: measure.implicitWidth > width
        property bool resetting: false

        height: measure.implicitHeight
        clip: true

        onTextChanged: {
            resetting = true;
            strip.x = 0;
            Qt.callLater(() => resetting = false);
        }

        Text {
            id: measure
            visible: false
            text: loop.text
            font.family: "Roboto"
            font.pixelSize: loop.pixelSize
            font.weight: loop.weight
        }

        Row {
            id: strip
            spacing: loop.gap

            Repeater {
                model: loop.overflows ? 2 : 1

                Text {
                    text: loop.text
                    color: loop.color
                    font.family: "Roboto"
                    font.pixelSize: loop.pixelSize
                    font.weight: loop.weight
                }
            }

            NumberAnimation on x {
                from: 0
                to: -(measure.implicitWidth + loop.gap)
                // About 40 px per second.
                duration: (measure.implicitWidth + loop.gap) * 25
                loops: Animation.Infinite
                running: loop.overflows && loop.active && !loop.resetting
                onRunningChanged: if (!running) strip.x = 0
            }
        }
    }
}
