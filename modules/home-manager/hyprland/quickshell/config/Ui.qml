pragma Singleton
import QtQuick
import Quickshell

Singleton {
    // Which hover card is open: "" (none), "panel" (calendar + notifications) or "music".
    property string card: ""
    readonly property bool panelOpen: card === "panel"

    // A card stays open while the pointer is over its trigger or the card.
    // The short delay bridges the gaps between them. Entering a trigger
    // switches the card straight away.
    property bool clockHovered: false
    property bool musicHovered: false
    property bool cardHovered: false
    readonly property bool wantOpen: clockHovered || musicHovered || cardHovered

    function open(name) {
        closeDelay.stop();
        card = name;
    }

    function settle() {
        if (!wantOpen) closeDelay.restart();
    }

    // Clears everything when the bar goes away, since this outlives it.
    function reset() {
        closeDelay.stop();
        clockHovered = false;
        musicHovered = false;
        cardHovered = false;
        card = "";
    }

    onClockHoveredChanged: clockHovered ? open("panel") : settle()
    onMusicHoveredChanged: musicHovered ? open("music") : settle()
    onCardHoveredChanged: cardHovered ? closeDelay.stop() : settle()

    Timer {
        id: closeDelay
        interval: 200
        onTriggered: if (!Ui.wantOpen) Ui.card = ""
    }
}
