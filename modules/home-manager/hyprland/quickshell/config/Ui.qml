pragma Singleton
import QtQuick
import Quickshell

Singleton {
    // Which card is open: "" (none), "panel" (calendar + notifications) or "music".
    property string card: ""
    readonly property bool panelOpen: card === "panel"

    // A card stays open while the pointer is over its trigger or the card.
    // The short delay bridges the gaps between them. Entering a trigger
    // switches the card straight away.
    property bool clockHovered: false
    property bool musicHovered: false
    property bool cardHovered: false

    // Clicking the clock or bell pins the panel open until the next click on
    // them, or a click outside.
    property bool pinned: false

    // Read the flags directly. A binding on them can still be stale when the
    // change handlers below run.
    function hovering() {
        return clockHovered || musicHovered || cardHovered;
    }

    function open(name) {
        closeDelay.stop();
        card = name;
    }

    function settle() {
        if (!pinned && !hovering()) closeDelay.restart();
    }

    function togglePin() {
        if (pinned) {
            unpin();
        } else {
            open("panel");
            pinned = true;
        }
    }

    function unpin() {
        pinned = false;
        closeDelay.stop();
        card = "";
    }

    // Clears everything when the bar goes away, since this outlives it.
    function reset() {
        closeDelay.stop();
        clockHovered = false;
        musicHovered = false;
        cardHovered = false;
        pinned = false;
        card = "";
    }

    onClockHoveredChanged: clockHovered ? open("panel") : settle()
    onMusicHoveredChanged: {
        if (musicHovered) {
            if (!pinned) open("music");
        } else {
            settle();
        }
    }
    onCardHoveredChanged: cardHovered ? closeDelay.stop() : settle()

    Timer {
        id: closeDelay
        interval: 200
        onTriggered: if (!Ui.pinned && !Ui.hovering()) Ui.card = ""
    }
}
