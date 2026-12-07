import QtQuick
import Quickshell
import Quickshell.Io

// Dunst stays the daemon and draws its own banners. This backend only reads its
// history and pause state, so there are no popups from Quickshell.
// Dunst only records a notification in its history once it is closed.
QtObject {
    id: root

    readonly property bool supportsPopups: false
    property bool dnd: false
    property var entries: []

    signal arrived(var entry)
    signal closed(int id)

    function setDnd(value) {
        dnd = value;
        run.command = ["dunstctl", "set-paused", value ? "true" : "false"];
        run.running = true;
    }
    function dismiss(entry) {
        run.command = ["dunstctl", "history-rm", String(entry.id)];
        run.running = true;
    }
    function clearAll() {
        run.command = ["dunstctl", "history-clear"];
        run.running = true;
    }
    function invokeDefault(entry) {}

    function val(o, key, fallback) { return o[key] ? o[key].data : fallback; }

    property Process run: Process {
        onRunningChanged: if (!running) poll.restart()
    }

    property Process history: Process {
        command: ["dunstctl", "history"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const items = JSON.parse(text).data[0];
                    root.entries = items.map(o => ({
                        id: root.val(o, "id", 0),
                        appName: root.val(o, "appname", ""),
                        summary: root.val(o, "summary", ""),
                        body: root.val(o, "body", ""),
                        critical: root.val(o, "urgency", "") === "CRITICAL"
                    }));
                } catch (e) {}
            }
        }
    }

    property Process paused: Process {
        command: ["dunstctl", "is-paused"]
        stdout: StdioCollector {
            onStreamFinished: root.dnd = text.trim() === "true"
        }
    }

    property Timer poll: Timer {
        interval: 2000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: {
            if (!root.history.running) root.history.running = true;
            if (!root.paused.running) root.paused.running = true;
        }
    }
}
