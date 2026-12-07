import QtQuick
import Quickshell

Item {
    id: root

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // First day of the month being shown.
    property date month: new Date(clock.date.getFullYear(), clock.date.getMonth(), 1)

    function shift(by) {
        month = new Date(month.getFullYear(), month.getMonth() + by, 1);
    }

    Connections {
        target: Ui
        function onPanelOpenChanged() {
            if (Ui.panelOpen) root.month = new Date(clock.date.getFullYear(), clock.date.getMonth(), 1);
        }
    }

    implicitHeight: col.implicitHeight

    Column {
        id: col
        width: parent.width
        spacing: 10

        Item {
            width: parent.width
            height: 28

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Qt.formatDate(root.month, "MMMM yyyy")
                color: "white"
                font.family: "Roboto"
                font.pixelSize: 17
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Repeater {
                    model: [{ label: "‹", by: -1 }, { label: "›", by: 1 }]

                    Rectangle {
                        required property var modelData
                        width: 28
                        height: 28
                        radius: 14
                        color: hover.hovered ? "#262626" : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: parent.modelData.label
                            color: "white"
                            font.pixelSize: 18
                        }
                        HoverHandler { id: hover }
                        TapHandler { onTapped: root.shift(parent.modelData.by) }
                    }
                }
            }
        }

        Grid {
            columns: 7
            columnSpacing: 2
            rowSpacing: 2

            Repeater {
                model: ["M", "T", "W", "T", "F", "S", "S"]

                Text {
                    required property string modelData
                    width: 36
                    height: 22
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    color: "#808080"
                    font.family: "Roboto"
                    font.pixelSize: 12
                }
            }

            Repeater {
                model: 42

                Item {
                    id: cell
                    required property int index
                    // Monday first.
                    readonly property int offset: (root.month.getDay() + 6) % 7
                    readonly property date day: new Date(root.month.getFullYear(), root.month.getMonth(), 1 - offset + index)
                    readonly property bool inMonth: day.getMonth() === root.month.getMonth()
                    readonly property bool today: day.toDateString() === clock.date.toDateString()

                    width: 36
                    height: 32

                    Rectangle {
                        anchors.centerIn: parent
                        width: 30
                        height: 30
                        radius: 15
                        color: "white"
                        visible: cell.today
                    }

                    Text {
                        anchors.centerIn: parent
                        text: cell.day.getDate()
                        color: cell.today ? "black" : cell.inMonth ? "white" : "#555555"
                        font.family: "Roboto"
                        font.pixelSize: 14
                    }
                }
            }
        }
    }
}
