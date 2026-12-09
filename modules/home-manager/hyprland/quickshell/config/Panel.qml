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
    cardWidth: kind === "music" ? 440 : 780
    // Panel ends level with the calendar, with the same padding as its sides.
    cardHeight: kind === "music" ? topInset + 8 + 96 + 28 : topInset + 8 + calendar.implicitHeight + 28

    Connections {
        target: Ui
        function onCardChanged() { if (Ui.card !== "") root.kind = Ui.card; }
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
        visible: root.kind === "panel"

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
            color: "#222222"
        }

        NotifList {
            x: 28 + 36 * 7 + 2 * 6 + 49
            y: root.topInset + 8
            width: root.cardWidth - x - 28
            height: calendar.implicitHeight
        }
    }

    MusicCard {
        visible: root.kind === "music"
        x: 28
        y: root.topInset + 8
        width: root.cardWidth - 56
        height: 96
        active: Ui.card === "music"
    }
}
