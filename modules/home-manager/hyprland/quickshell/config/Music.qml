pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

// The player to show. It follows whatever plays. After a pause it stays
// (so one click can resume) until the player closes or it has been paused 10 minutes.
Singleton {
    id: root

    property var current: null
    property bool expired: false

    readonly property var playingPlayer: Mpris.players.values.find(p => p.isPlaying) ?? null
    readonly property var player: !expired && current && Mpris.players.values.includes(current) ? current : null
    readonly property bool playing: player?.isPlaying ?? false
    readonly property string text: {
        if (!player || !player.trackTitle) return "";
        return (player.trackArtist ? player.trackArtist + " - " : "") + player.trackTitle;
    }

    function toggle() {
        if (player?.canTogglePlaying) player.togglePlaying();
    }

    function follow() {
        if (!playingPlayer) return;
        current = playingPlayer;
        expired = false;
    }

    onPlayingPlayerChanged: follow()
    Component.onCompleted: follow()

    Timer {
        interval: 10 * 60 * 1000
        running: root.player !== null && !root.playing
        onTriggered: root.expired = true
    }
}
