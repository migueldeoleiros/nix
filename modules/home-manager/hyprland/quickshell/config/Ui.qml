pragma Singleton
import QtQuick
import Quickshell

Singleton {
    property bool panelOpen: false

    // The panel stays open while the pointer is over the clock, the bell or the
    // panel itself. The short delay bridges the gaps between them.
    property bool triggerHovered: false
    property bool panelHovered: false
    readonly property bool wantOpen: triggerHovered || panelHovered

    onWantOpenChanged: {
        if (wantOpen) {
            closeDelay.stop();
            panelOpen = true;
        } else {
            closeDelay.restart();
        }
    }

    Timer {
        id: closeDelay
        interval: 200
        onTriggered: if (!Ui.wantOpen) Ui.panelOpen = false
    }
}
