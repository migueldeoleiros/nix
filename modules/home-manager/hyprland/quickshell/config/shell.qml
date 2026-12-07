//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root

    // Same selection eww uses: "<target connector>\n<{connector: role}>".
    property string target: ""
    property var roles: ({})

    Process {
        running: true
        command: ["hyprctl", "repl", "return monitor_bar_state()"]
        stdout: StdioCollector {
            onStreamFinished: {
                const nl = text.indexOf("\n");
                if (nl < 0) return;
                root.roles = JSON.parse(text.slice(nl + 1));
                root.target = text.slice(0, nl);
            }
        }
    }

    Variants {
        model: Quickshell.screens.filter(s => s.name === root.target)

        Scope {
            id: scope
            required property var modelData

            PanelWindow {
                id: bar
                screen: scope.modelData

                anchors { top: true; left: true; right: true }
                implicitHeight: 40
                color: "black"

                Workspaces {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    roles: root.roles
                }

                Center {
                    anchors.centerIn: parent
                }

                Right {
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Panel {
                screen: scope.modelData
                extraWindows: [bar]
            }

            Toast {
                screen: scope.modelData
            }
        }
    }
}
