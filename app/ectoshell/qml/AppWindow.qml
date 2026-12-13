import QtQuick
import QtQuick.Window

// A window of the app that is not the main one: frameless, in the app's own frame (WindowFrame.qml: rounded corners,
// edges that resize, the shadow) with the app's own title bar (WindowBar.qml) over what the window holds, which goes
// in as this item's children and fills the room under the bar (`body`). Any window the app opens wears it by being
// an AppWindow: it sets its `title` (the bar writes it, and the desktop's task list reads it) and says which
// buttons the bar carries (`buttons`, by default only close).
Window {
    id: win
    // Which of the window's own buttons the bar carries: "minimize", "maximize" and "close".
    property var buttons: ["close"]
    default property alias content: body.data
    readonly property alias body: body
    readonly property alias bar: bar

    // The person closed the window: the desktop closed it, or the bar's close button was pressed. Told once each time.
    // (A window that is not shown, in a run of checks, has no desktop to close it and is told by the button itself.)
    signal dismissed()
    // How many times it was told, for a check.
    property int dismissals: 0
    onDismissed: dismissals += 1
    onClosing: dismissed()
    Connections {
        target: bar
        function onCloseAsked() {
            // The window is closed, and a shown one says so through `closing`. One that is not shown says nothing,
            // and is told here. Whichever it is, it is told once.
            var told = win.dismissals
            win.close()
            if (win.dismissals === told)
                win.dismissed()
        }
    }

    flags: Qt.Window | Qt.FramelessWindowHint
    // The window itself is clear, so the frame's corners can be round.
    color: "transparent"

    // For a check: how the window is dressed.
    function dress() {
        return { frameless: (flags & Qt.FramelessWindowHint) !== 0, clear: String(color), title: title, bar: bar.facts(), dismissals: dismissals,
                 tokens: { barHeight: Theme.barHeight, barGround: String(Theme.titleBg), controlWidth: Theme.windowControlWidth },
                 edges: frame.edges.facts(), rounded: frame.roundCorners, body: [body.width, body.height], size: [width, height] }
    }

    WindowFrame {
        id: frame
        window: win
        WindowBar {
            id: bar
            window: win
            closes: false
            title: win.title
            buttons: win.buttons
            anchors { left: parent.left; right: parent.right; top: parent.top }
        }
        Item {
            id: body
            anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom }
        }
    }
}
