pragma Singleton
import QtQuick
import Quickshell

Singleton {
    component Colors: QtObject {
        required property color background
        required property color foreground
        required property color notificationSurface
        required property color artworkSurface
        required property color hoverSurface
        required property color separator
        required property color track
        required property color secondary
        required property color artist
        required property color muted
        required property color faint
        required property color disabled
        required property color inverseSecondary
        required property color inverseMuted
        required property color inverseDismiss
        property color dismiss: "#666666"
        property color inverseSurface: foreground
        property color inverseText: background
    }

    readonly property Colors monochromeLight: Colors {
        background: "#ffffff"
        foreground: "#0f0f0f"
        notificationSurface: "#eaeaea"
        artworkSurface: "#e5e5e5"
        hoverSurface: "#d9d9d9"
        separator: "#dddddd"
        track: "#cccccc"
        secondary: "#3f3f3f"
        artist: "#5f5f5f"
        muted: "#626262"
        faint: "#767676"
        disabled: "#bbbbbb"
        inverseSecondary: "#dddddd"
        inverseMuted: "#aaaaaa"
        inverseDismiss: "#999999"
    }

    readonly property Colors monochromeDark: Colors {
        background: "#0f0f0f"
        foreground: "#ffffff"
        notificationSurface: "#151515"
        artworkSurface: "#1a1a1a"
        hoverSurface: "#262626"
        separator: "#222222"
        track: "#333333"
        secondary: "#c0c0c0"
        artist: "#a0a0a0"
        muted: "#808080"
        faint: "#555555"
        disabled: "#444444"
        inverseSecondary: "#222222"
        inverseMuted: "#555555"
        inverseDismiss: "#777777"
    }
}
