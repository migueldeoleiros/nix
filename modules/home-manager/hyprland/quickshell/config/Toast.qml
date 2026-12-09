import QtQuick

// Popup for a new notification. Important ones stay until clicked.
Island {
    id: toast
    shown: Notifs.popup !== null && Ui.card === ""
    cardWidth: 420
    cardHeight: topInset + inner.height + 12

    // Keep the last notification's text while the card slides away.
    property var last: null
    readonly property var current: Notifs.popup ?? last
    onShownChanged: if (shown) last = Notifs.popup
    Connections {
        target: Notifs
        function onPopupChanged() { if (Notifs.popup) toast.last = Notifs.popup; }
    }

    // Important notifications get an inverted card inside the island.
    readonly property bool critical: current?.critical ?? false

    Rectangle {
        id: inner
        y: toast.topInset
        x: 12
        width: parent.width - 24
        height: col.implicitHeight + 28
        radius: 14
        color: toast.critical ? Config.palette.inverseSurface : "transparent"

        Column {
            id: col
            x: 14
            y: 14
            width: parent.width - 14 - 26
            spacing: 2

            Text {
                width: parent.width
                text: toast.current?.appName ?? ""
                color: toast.critical ? Config.palette.inverseMuted : Config.palette.muted
                font.family: "Roboto"
                font.pixelSize: 11
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: toast.current?.summary ?? ""
                color: toast.critical ? Config.palette.inverseText : Config.palette.foreground
                font.family: "Roboto"
                font.pixelSize: 15
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: toast.current?.body ?? ""
                color: toast.critical ? Config.palette.inverseSecondary : Config.palette.secondary
                font.family: "Roboto"
                font.pixelSize: 13
                maximumLineCount: 1
                elide: Text.ElideRight
            }
        }

        // More important notifications are waiting in the panel.
        Rectangle {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            width: 8
            height: 8
            radius: 4
            color: toast.critical ? Config.palette.inverseText : Config.palette.foreground
            visible: Notifs.unreadImportant
        }
    }

    HoverHandler {
        onHoveredChanged: Notifs.hovered = hovered
    }

    TapHandler {
        onTapped: {
            if (Notifs.popup) Notifs.activate(Notifs.popup);
            Notifs.closePopup();
        }
    }
}
