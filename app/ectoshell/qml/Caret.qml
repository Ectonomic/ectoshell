import QtQuick

// The text cursor of every field the window draws itself: a thin bar that blinks at the desktop's own rate, as the
// cursor of any text field on the desktop does, and not at all where the desktop has blinking switched off. It is
// solid while the person types or moves it, and starts again from solid when they pause. The cursor stays, blinking,
// while the field's own menu is open (`held`). A field uses it as its cursorDelegate and names itself as `owner`.
Rectangle {
    id: caret
    // The TextInput or TextEdit whose cursor this is.
    property Item owner: null
    // The desktop's time for one whole blink in milliseconds (none where blinking is off), and whether the cursor
    // is lit just now.
    readonly property int flash: Application.styleHints.cursorFlashTime
    property bool lit: true
    // The owner's own menu is open: the keyboard is in the menu, and the cursor stays where the person left it.
    property bool held: false

    width: 2
    color: Theme.cursor
    visible: owner !== null && (owner.activeFocus || held)
    opacity: lit ? 1 : 0
    onVisibleChanged: lit = true
    Timer {
        id: blink
        interval: Math.max(100, caret.flash / 2)
        repeat: true
        running: caret.visible && caret.flash > 0
        onTriggered: caret.lit = !caret.lit
    }
    Connections {
        target: caret.owner
        function onCursorPositionChanged() { caret.lit = true; blink.restart() }
        function onTextChanged() { caret.lit = true; blink.restart() }
    }
}
