pragma Singleton
import Quickshell

Singleton {
    readonly property var palette: BarPalette.monochromeLight

    // Notification backend: "Native" (Quickshell is the daemon, draws the popups)
    // or "Dunst" (dunst stays the daemon and draws its own banners).
    // Each one is a NotifBackend<Name>.qml file with the same interface.
    readonly property string notifBackend: "Native"
}
