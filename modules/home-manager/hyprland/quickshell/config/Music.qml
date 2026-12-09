pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

// The player to show. It follows whatever plays. After a pause it stays
// (so one click can resume) until the player closes or it has been paused 10 minutes.
// Only players with a known track length count. Browsers report hover previews
// and leftover sessions without one, and a real video with one.
Singleton {
    id: root

    property var current: null
    property bool expired: false

    function real(p) { return p.lengthSupported && p.length > 0; }

    readonly property var playingPlayer: Mpris.players.values.find(p => p.isPlaying && real(p)) ?? null
    readonly property var player: !expired && current && Mpris.players.values.includes(current) && real(current) ? current : null
    readonly property bool playing: player?.isPlaying ?? false
    readonly property string text: {
        if (!player || !player.trackTitle) return "";
        return (player.trackArtist ? player.trackArtist + " - " : "") + player.trackTitle;
    }

    function toggle() {
        if (player?.canTogglePlaying) player.togglePlaying();
    }

    // Controls resolve the player at call time and check what it supports.
    function previous() {
        if (player?.canGoPrevious) player.previous();
    }

    function next() {
        if (player?.canGoNext) player.next();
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
