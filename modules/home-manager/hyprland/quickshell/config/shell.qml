//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

ShellRoot {
    id: root

    // Which display gets the bar and each display's role, from Hyprland's Lua
    // config (monitor_bar_state): "<target connector>\n<{connector: role}>".
    property string target: ""
    property var roles: ({})
    // Super+B hides the bar and gives its space back.
    property bool hidden: false

    Process {
        id: state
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

    // Follow monitor changes. The short wait lets Hyprland's Lua config settle first.
    Timer {
        id: refresh
        interval: 300
        onTriggered: if (!state.running) state.running = true; else refresh.restart()
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name.startsWith("monitor") || event.name === "configreloaded") refresh.restart();
        }
    }

    // Driven by Hyprland keybinds: quickshell ipc -c bar call <target> <function>
    IpcHandler {
        target: "bar"
        function toggle(): void { root.hidden = !root.hidden; }
        function reload(): void { Quickshell.reload(true); }
    }

    IpcHandler {
        target: "notifications"
        function toggleMute(): void { Notifs.toggleDnd(); }
    }

    Variants {
        model: root.hidden ? [] : Quickshell.screens.filter(s => s.name === root.target)

        Scope {
            id: scope
            required property var modelData

            Component.onDestruction: Ui.reset()

            PanelWindow {
                id: bar
                screen: scope.modelData

                anchors { top: true; left: true; right: true }
                implicitHeight: 40
                color: Config.palette.background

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

            Osd {
                screen: scope.modelData
            }
        }
    }
}
