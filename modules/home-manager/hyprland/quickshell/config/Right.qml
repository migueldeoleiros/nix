import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray

Row {
    id: root
    spacing: 18

    readonly property string iconFont: "SauceCodePro Nerd Font"

    // Tray
    Row {
        spacing: 8
        anchors.verticalCenter: parent.verticalCenter

        Repeater {
            model: SystemTray.items

            Image {
                id: trayIcon
                required property var modelData
                source: modelData.icon
                width: 20
                height: 20
                // Request a larger icon, then filter it down to the tray size.
                sourceSize: Qt.size(width * 2, height * 2)
                smooth: true
                mipmap: true

                layer.enabled: true
                layer.effect: MultiEffect {
                    saturation: -1.0
                }

                QsMenuAnchor {
                    id: menu
                    menu: trayIcon.modelData.menu
                    anchor.item: trayIcon
                    anchor.edges: Edges.Bottom
                    anchor.gravity: Edges.Bottom
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    onClicked: mouse => {
                        const item = trayIcon.modelData;
                        if (mouse.button === Qt.MiddleButton) item.secondaryActivate();
                        else if (mouse.button === Qt.RightButton || item.onlyMenu) {
                            if (item.hasMenu) menu.open();
                        } else item.activate();
                    }
                }
            }
        }
    }

    // Network (polled, same script as eww)
    Text {
        id: net
        anchors.verticalCenter: parent.verticalCenter
        property var info: null
        color: Config.palette.foreground
        font.family: root.iconFont
        font.pixelSize: 18
        text: {
            if (!info) return "󰤭";
            if (info.network === "eth") return "󰈀";
            const c = info.conn ?? 0;
            return c > 0.75 ? "󰤨" : c > 0.5 ? "󰤥" : c > 0.25 ? "󰤢" : "󰤟";
        }

        MouseArea {
            anchors.fill: parent
            onClicked: launcher.running = true
        }

        Process {
            id: launcher
            command: ["networkmanager_dmenu"]
        }

        Process {
            id: netProc
            command: ["sh", Quickshell.shellPath("scripts/network")]
            stdout: StdioCollector {
                onStreamFinished: {
                    try { net.info = JSON.parse(text); } catch (e) { net.info = null; }
                }
            }
        }

        Timer {
            interval: 2000
            repeat: true
            running: true
            triggeredOnStart: true
            onTriggered: if (!netProc.running) netProc.running = true
        }
    }

    // Volume
    PwObjectTracker { objects: [Pipewire.defaultAudioSink] }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        readonly property var audio: Pipewire.defaultAudioSink?.audio ?? null
        // Cube root of PipeWire's linear amplitude, the scale wpctl uses.
        readonly property real vol: audio ? Math.cbrt(audio.volume) : 0
        color: Config.palette.foreground
        font.family: root.iconFont
        font.pixelSize: 18
        text: !audio || audio.muted || vol <= 0 ? "󰖁" : vol < 0.34 ? "󰕿" : vol < 0.67 ? "󰖀" : "󰕾"

        MouseArea {
            anchors.fill: parent
            onWheel: wheel => {
                const a = parent.audio;
                if (a) a.volume = Math.pow(Math.max(0, Math.min(1, Math.cbrt(a.volume) + (wheel.angleDelta.y > 0 ? 0.05 : -0.05))), 3);
            }
            onClicked: {
                const a = parent.audio;
                if (a) a.muted = !a.muted;
            }
        }
    }

    // Battery (sysfs, no UPower daemon needed)
    Text {
        id: battery
        anchors.verticalCenter: parent.verticalCenter
        property int capacity: -1
        property string status: ""
        visible: capacity >= 0
        color: Config.palette.foreground
        font.family: root.iconFont
        font.pixelSize: 18
        text: {
            if (status === "Charging") return "󰂄";
            const levels = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"];
            return levels[Math.max(0, Math.min(9, Math.floor(capacity / 10)))];
        }

        Process {
            id: batProc
            command: ["sh", "-c", "cat /sys/class/power_supply/@batteryId@/capacity /sys/class/power_supply/@batteryId@/status 2>/dev/null"]
            stdout: StdioCollector {
                onStreamFinished: {
                    const lines = text.trim().split("\n");
                    battery.capacity = lines.length >= 2 ? parseInt(lines[0]) : -1;
                    battery.status = lines[1] ?? "";
                }
            }
        }

        Timer {
            interval: 10000
            repeat: true
            running: true
            triggeredOnStart: true
            onTriggered: if (!batProc.running) batProc.running = true
        }
    }
}
