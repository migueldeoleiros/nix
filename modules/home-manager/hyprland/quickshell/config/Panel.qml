import QtQuick

// Calendar on the left, notification center on the right.
Island {
    shown: Ui.panelOpen
    cardWidth: 780
    // Ends level with the calendar, with the same padding as its sides.
    cardHeight: topInset + 8 + calendar.implicitHeight + 28

    HoverHandler {
        onHoveredChanged: Ui.panelHovered = hovered
    }

    Calendar {
        id: calendar
        x: 28
        y: topInset + 8
        width: 36 * 7 + 2 * 6
        height: implicitHeight
    }

    Rectangle {
        x: 28 + 36 * 7 + 2 * 6 + 24
        y: topInset + 8
        width: 1
        height: calendar.implicitHeight
        color: "#222222"
    }

    NotifList {
        x: 28 + 36 * 7 + 2 * 6 + 49
        y: topInset + 8
        width: parent.width - x - 28
        height: calendar.implicitHeight
    }
}
