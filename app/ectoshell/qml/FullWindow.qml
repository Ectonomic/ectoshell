import QtQuick
import QtQuick.Window

// What a panel shows when it goes full screen, as in Chrome: a window of its own on black, over everything, on the
// screen the shell's window is on. The shell's window stays as it is, in size, place and state; the panel is
// moved into this window's `stage` (see SessionView.qml's slots) and back into its column when it leaves. The
// shell's window is its transient parent, so the desktop keeps this window in front of it and gives the keyboard
// back to it when this one goes. A window the desktop closes (or takes out of full screen) says `left`, and the
// shell takes the panel back. A run of checks (`kept`) never shows it: what a person would see is laid out all the
// same, at the screen's own size.
Window {
    id: full
    required property var host
    // A panel is full.
    property bool wanted: false
    // A run of checks: kept, never shown.
    property bool kept: false
    // The desktop closed the window while a panel was full.
    signal left()
    // What this window asks the desktop for, whether or not a check lets it be shown.
    readonly property int askedVisibility: wanted ? Window.FullScreen : Window.Hidden
    readonly property alias stage: stage
    // What a menu asks of its parent window to say it is this one (see ContextMenu.qml's facts).
    readonly property bool isFullScreenWindow: true

    transientParent: host
    screen: host.screen
    flags: Qt.Window | Qt.FramelessWindowHint
    title: host.title
    color: Theme.fullGround
    // The screen's own size, so a window that is not shown is laid out as the shown one is.
    width: screen ? screen.width : host.width
    height: screen ? screen.height : host.height
    visibility: kept ? Window.Hidden : askedVisibility
    // The window has been full screen since it was last shown.
    property bool reached: false
    onVisibilityChanged: {
        if (visibility === Window.FullScreen)
            reached = true
        else if (visibility === Window.Hidden)
            reached = false
        else if (reached && wanted)
            // The desktop took a shown window out of full screen: the panel is no longer full.
            left()
    }
    onClosing: (close) => {
        if (wanted)
            left()
    }
    onVisibleChanged: {
        if (visible) {
            raise()
            requestActivate()
        }
    }

    // (Sized from the window's own numbers, as the shell's window does: a window that is never shown gives its
    // content no size.)
    Item {
        id: stage
        width: full.width
        height: full.height
    }

    // For a check: what was asked, and how the window stands.
    function facts() {
        return { asked: askedVisibility, visibility: visibility, size: [width, height], stage: [stage.width, stage.height],
                 screen: screen ? [screen.width, screen.height] : null, sameScreen: screen !== null && host.screen !== null && screen.name === host.screen.name, screenName: screen ? screen.name : "",
                 transientIsHost: transientParent === host, frameless: (flags & Qt.FramelessWindowHint) !== 0,
                 ground: String(color), kept: kept }
    }
}
