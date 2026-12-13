import QtQuick
import QtQuick.Effects
import QtQuick.Window
import Ectoshell

// The frame a window that draws its own wears: its content cut to a rounded rectangle on the graphics card (the
// mock's `.win`: 10 pixels), the seam as its ground, edges and corners that resize the window through the desktop
// (WindowEdges.qml), and the shadow the desktop draws outside it. A window that fills the screen has square corners
// and no shadow, as every window on the desktop does. What the window holds goes in this item as its children. It is
// sized from the window's own numbers: a window that is never shown (a run of checks) gives its content no size, and
// the checks must lay out like the real thing.
Item {
    id: frame
    required property var window
    default property alias content: ground.data
    readonly property bool roundCorners: window.visibility !== Window.Maximized && window.visibility !== Window.FullScreen
    readonly property alias edges: edges

    width: window.width
    height: window.height

    Rectangle {
        id: ground
        anchors.fill: parent
        color: Theme.seam
        layer.enabled: frame.roundCorners
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: cornerMask
            // A soft edge one pixel wide, so the curve is smooth rather than stepped.
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
    }
    WindowEdges { id: edges; window: frame.window; visible: frame.roundCorners }
    WindowShadow { window: frame.window; radius: Theme.radiusWindow; enabled: frame.roundCorners }

    // The shape the window is cut to. Drawn only into the mask, never on screen.
    Item {
        id: cornerMask
        width: frame.width
        height: frame.height
        visible: false
        layer.enabled: true
        layer.smooth: true
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusWindow
            color: "black"
            antialiasing: true
        }
    }
}
