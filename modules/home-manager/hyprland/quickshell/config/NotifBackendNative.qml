import QtQuick
import Quickshell
import Quickshell.Services.Notifications

// Backend interface (see Notifs.qml):
//   entries: list of {id, appName, summary, body, critical}
//   dnd (bool), supportsPopups (bool)
//   signals: arrived(entry), closed(id)
//   functions: setDnd(v), dismiss(entry), clearAll(), invokeDefault(entry)
//
// Quickshell is the notification daemon here. Dunst must not be running,
// both claim the same D-Bus name.
QtObject {
    id: root

    readonly property bool supportsPopups: true
    property bool dnd: false
    readonly property var entries: server.trackedNotifications.values.map(n => root.normalize(n))

    signal arrived(var entry)
    signal closed(int id)

    function normalize(n) {
        return {
            id: n.id,
            appName: n.appName,
            summary: n.summary,
            body: n.body,
            critical: n.urgency === NotificationUrgency.Critical,
            ref: n
        };
    }

    function setDnd(value) { dnd = value; }
    function dismiss(entry) { entry.ref.dismiss(); }
    function clearAll() { for (const n of [...server.trackedNotifications.values]) n.dismiss(); }
    function invokeDefault(entry) {
        entry.ref.actions.find(a => a.identifier === "default")?.invoke();
    }

    property NotificationServer server: NotificationServer {
        keepOnReload: true
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: false
        imageSupported: false

        onNotification: n => {
            n.tracked = true;
            n.closed.connect(() => root.closed(n.id));
            root.arrived(root.normalize(n));
        }
    }
}
