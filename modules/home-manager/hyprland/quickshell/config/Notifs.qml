pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Wayland

// What the UI talks to. Daemon specifics live in NotifBackend<Name>.qml, picked
// in Config.qml. This file owns the popup rules and shared UI state.
Singleton {
    id: root

    property var backend: null

    readonly property var entries: backend?.entries ?? []
    readonly property int count: entries.length
    readonly property bool hasImportant: entries.some(e => e.critical)
    readonly property bool dnd: backend?.dnd ?? false
    readonly property bool supportsPopups: backend?.supportsPopups ?? false

    // Entry shown in the toast, or null.
    property var popup: null
    property bool popupCritical: false
    // A newer important notification replaced one that was never dismissed.
    property bool unreadImportant: false
    property bool hovered: false

    // Normal popups only count down while you are active and not hovering.
    readonly property bool ticking: popup !== null && !popupCritical && !idle.isIdle && !hovered

    function toggleDnd() { backend?.setDnd(!dnd); }
    function dismiss(entry) { backend?.dismiss(entry); }
    function clearAll() { backend?.clearAll(); }
    function activate(entry) { backend?.invokeDefault(entry); }

    function closePopup() {
        popup = null;
        popupCritical = false;
        hovered = false;
    }

    Component.onCompleted: {
        const comp = Qt.createComponent(Qt.resolvedUrl("NotifBackend" + Config.notifBackend + ".qml"));
        if (comp.status === Component.Ready) backend = comp.createObject(root);
        else console.warn("Notification backend failed to load:", comp.errorString());
    }

    onPopupChanged: if (ticking) expire.restart()
    onTickingChanged: if (ticking) expire.restart(); else expire.stop()

    Connections {
        target: root.backend
        ignoreUnknownSignals: true

        function onArrived(entry) {
            if (!root.supportsPopups || Ui.panelOpen) return;
            if (entry.critical) {
                if (root.popup && root.popupCritical) root.unreadImportant = true;
                root.popup = entry;
                root.popupCritical = true;
            } else if (!root.dnd && !root.popupCritical) {
                root.popup = entry;
            }
        }

        function onClosed(id) {
            if (root.popup && root.popup.id === id) root.closePopup();
        }
    }

    Connections {
        target: Ui
        function onPanelOpenChanged() {
            if (Ui.panelOpen) {
                root.closePopup();
                root.unreadImportant = false;
            }
        }
    }

    Timer {
        id: expire
        interval: 5000
        onTriggered: root.closePopup()
    }

    IdleMonitor {
        id: idle
        timeout: 20
        respectInhibitors: false
    }
}
