import QtQuick

Item {
    id: root

    Item {
        id: header
        width: parent.width
        height: 28

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "Notifications"
            color: "white"
            font.family: "Roboto"
            font.pixelSize: 17
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 16

            // Mute toggle: silences normal popups, important ones still show.
            Row {
                spacing: 8
                anchors.verticalCenter: parent.verticalCenter

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Mute"
                    color: Notifs.dnd ? "white" : "#808080"
                    font.family: "Roboto"
                    font.pixelSize: 13
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 32
                    height: 18
                    radius: 9
                    color: Notifs.dnd ? "white" : "#333333"

                    Behavior on color { ColorAnimation { duration: 150 } }

                    Rectangle {
                        y: 2
                        x: Notifs.dnd ? parent.width - width - 2 : 2
                        width: 14
                        height: 14
                        radius: 7
                        color: Notifs.dnd ? "black" : "white"

                        Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }

                    TapHandler { onTapped: Notifs.toggleDnd() }
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: Notifs.count > 0
                text: "Clear"
                color: clearHover.hovered ? "white" : "#808080"
                font.family: "Roboto"
                font.pixelSize: 13

                HoverHandler { id: clearHover }
                TapHandler { onTapped: Notifs.clearAll() }
            }
        }
    }

    Text {
        anchors.centerIn: parent
        visible: Notifs.count === 0
        text: "Nothing new"
        color: "#555555"
        font.family: "Roboto"
        font.pixelSize: 14
    }

    ListView {
        anchors.top: header.bottom
        anchors.topMargin: 10
        anchors.bottom: parent.bottom
        width: parent.width
        clip: true
        spacing: 8
        // Newest first.
        model: [...Notifs.entries].reverse()

        delegate: Rectangle {
            id: item
            required property var modelData
            readonly property bool critical: modelData.critical

            width: ListView.view.width
            height: col.implicitHeight + 20
            radius: 12
            color: critical ? "white" : "#151515"

            Column {
                id: col
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                anchors.rightMargin: 30
                spacing: 2

                Text {
                    width: parent.width
                    text: item.modelData.appName
                    color: item.critical ? "#555555" : "#808080"
                    font.family: "Roboto"
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    text: item.modelData.summary
                    color: item.critical ? "black" : "white"
                    font.family: "Roboto"
                    font.pixelSize: 14
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    visible: text !== ""
                    text: item.modelData.body
                    color: item.critical ? "#222222" : "#c0c0c0"
                    font.family: "Roboto"
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
            }

            Text {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 8
                text: "✕"
                color: item.critical ? (closeHover.hovered ? "black" : "#777777") : (closeHover.hovered ? "white" : "#666666")
                font.pixelSize: 12

                HoverHandler { id: closeHover }
                TapHandler { onTapped: Notifs.dismiss(item.modelData) }
            }
        }
    }
}
