import QtQuick

// Hover card under the bar: calendar and notification center, or the music player.
Island {
    id: root

    // Stays on the last card while the island slides away.
    property string kind: "panel"
    shown: Ui.card !== ""
    // Only while pinned, so a click outside closes the panel.
    grab: Ui.pinned
    onGrabCleared: Ui.unpin()
    // Panel ends level with the calendar, with the same padding as its sides.
    readonly property real panelHeight: topInset + 8 + calendar.implicitHeight + 28
    readonly property real musicHeight: topInset + 8 + 96 + 28
    cardWidth: kind === "music" ? 440 : Ui.panelWidth
    cardHeight: kind === "music" ? musicHeight : panelHeight
    maxWidth: Ui.panelWidth
    maxHeight: Math.max(panelHeight, musicHeight)

    // Going straight from one card to the other morphs the card. Opening or
    // closing never animates the size.
    property string previous: ""
    Connections {
        target: Ui
        function onCardChanged() {
            root.morph = root.previous !== "" && Ui.card !== "";
            root.previous = Ui.card;
            if (Ui.card !== "") root.kind = Ui.card;
        }
    }

    // The player went away while its card was open.
    Connections {
        target: Music
        function onPlayerChanged() { if (!Music.player && Ui.card === "music") Ui.card = ""; }
    }

    HoverHandler {
        onHoveredChanged: Ui.cardHovered = hovered
    }

    Item {
        opacity: root.kind === "panel" ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 160 } }

        Calendar {
            id: calendar
            x: 28
            y: root.topInset + 8
            width: 36 * 7 + 2 * 6
            height: implicitHeight
        }

        Rectangle {
            x: 28 + 36 * 7 + 2 * 6 + 24
            y: root.topInset + 8
            width: 1
            height: calendar.implicitHeight
            color: Config.palette.separator
        }

        NotifList {
            x: 28 + 36 * 7 + 2 * 6 + 49
            y: root.topInset + 8
            width: root.cardWidth - x - 28
            height: calendar.implicitHeight
        }
    }

    MusicCard {
        opacity: root.kind === "music" ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        x: 28
        y: root.topInset + 8
        width: root.cardWidth - 56
        height: 96
        active: Ui.card === "music"
    }
}
