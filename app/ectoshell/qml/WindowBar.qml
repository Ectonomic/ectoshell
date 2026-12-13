import QtQuick
import QtQuick.Window

// The bar every window of the app wears in place of the desktop's own (the mock's titlebar()): the mark and the
// window's name at the left, its buttons (minimize, maximize and close, or fewer) at the right, and between them
// whatever the window puts in (the main window's fold buttons and search; see TitleBar.qml). It stays dark in
// daylight. The bar moves the window when dragged, through the desktop (startSystemMove), and maximizes it when
// double-pressed. A window that wears it is frameless (AppWindow.qml, or the main window around its own bar).
Rectangle {
    id: bar
    required property var window
    // The window's name, as the bar writes it.
    property string title: ""
    // Which of the window's own buttons the bar carries, left to right: "minimize", "maximize" and "close".
    property var buttons: ["minimize", "maximize", "close"]
    // What the window puts in the bar, above its rule and between the name and the buttons.
    default property alias content: inner.data
    // Where the name and the buttons are, for what the window puts beside them.
    readonly property alias nameItem: name
    readonly property alias controls: controls
    // The close button was pressed. The bar closes its window, unless the window says it answers the press itself
    // (`closes` false, as AppWindow.qml does, since a window that is not shown, in a run of checks, only hears of it).
    property bool closes: true
    signal closeAsked()
    onCloseAsked: if (closes) window.close()
    // How many times a drag of the bar has asked the desktop to move the window (a check reads it).
    property int moves: 0

    height: Theme.barHeight
    color: Theme.titleBg

    function toggleMaximized() {
        window.visibility = window.visibility === Window.Maximized ? Window.Windowed : Window.Maximized
    }
    // For a check: what the bar is and carries.
    function facts() {
        return { title: name.text, height: height, color: String(color), buttons: buttons.slice(), moves: moves, width: width,
                 close: closeAt() }
    }
    // The middle of the close button, in the bar's pixels, or null where the bar has none.
    function closeAt() {
        for (var i = 0; i < buttonRow.count; i++) {
            var one = buttonRow.itemAt(i)
            if (one.modelData === "close") {
                var at = one.mapToItem(bar, one.width / 2, one.height / 2)
                return [at.x, at.y]
            }
        }
        return null
    }

    // The bar's drag surface sits behind the buttons, so pressing a button never starts a move.
    Item {
        anchors.fill: parent
        DragHandler {
            target: null
            onActiveChanged: if (active) { bar.moves += 1; bar.window.startSystemMove() }
        }
        TapHandler {
            // (A double press on the bar is the pointer's way to the maximize button, which Tab reaches.)
            property bool pointerOnly: true
            enabled: bar.buttons.indexOf("maximize") >= 0
            onDoubleTapped: bar.toggleMaximized()
        }
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1
        color: Theme.titleBorder
    }

    // The bar's content, above its bottom rule: the mock's flex row, 4 pixels between parts.
    Item {
        id: inner
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; bottomMargin: 1 }

        Mark {
            id: mark
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            size: 18
        }
        Text {
            id: name
            anchors { left: mark.right; leftMargin: 4 + 5; verticalCenter: parent.verticalCenter }
            // The name gives way to the buttons where the bar is short.
            width: Math.min(implicitWidth, Math.max(0, controls.x - x - 12))
            elide: Text.ElideRight
            text: bar.title
            color: Theme.titleFg
            font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.DemiBold; letterSpacing: -0.13 }
        }
    }
    // The window's own buttons, last among the bar's parts so that Tab reaches them last, after what the window puts in the bar
    // (the order they stand in, left to right). They are as wide as their number makes them (`controlsWidth`), which is
    // what the window's own parts keep clear of.
    Row {
        id: controls
        anchors { right: parent.right; top: parent.top }
        Repeater {
            id: buttonRow
            model: bar.buttons
            delegate: IconButton {
                required property var modelData
                width: Theme.windowControlWidth
                height: Theme.barHeight
                radius: 0
                icon: modelData === "minimize" ? "minus" : modelData === "maximize" ? "square" : "x"
                tip: modelData === "minimize" ? "Minimize" : modelData === "maximize" ? (bar.window.visibility === Window.Maximized ? "Restore" : "Maximize") : "Close"
                glyph: 14
                stroke: Theme.strokeThin
                color: Theme.titleFgMuted
                hoverColor: Theme.titleFgMuted
                hoverBackground: Theme.titleHover
                onClicked: {
                    if (modelData === "minimize")
                        bar.window.showMinimized()
                    else if (modelData === "maximize")
                        bar.toggleMaximized()
                    else
                        bar.closeAsked()
                }
            }
        }
    }
    readonly property real controlsWidth: buttons.length * Theme.windowControlWidth
}
