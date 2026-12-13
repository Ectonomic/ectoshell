import QtQuick

// The Browser panel's find bar, under the toolbar: a field for the words, how many places hold them ("3 of 12"), the
// next and the previous one, and a way to close it. Enter goes to the next, Shift+Enter to the previous, Escape closes
// it and clears the marks. It runs no search itself: it says what is asked (`find`) and is told what the browser found
// (`matches`, `active`).
Item {
    id: bar
    // The bar is shown.
    property bool open: false
    // How many places hold the words, and which of them is the one chosen (1 is the first); both 0 until the browser
    // has answered.
    property int matches: 0
    property int active: 0
    readonly property alias field: field
    // The three buttons, for a check that presses them.
    readonly property alias nextButton: nextButton
    readonly property alias previousButton: previousButton
    readonly property alias closeButton: closeButton
    readonly property string text: field.text
    // What the bar says of the search: nothing before there are words to look for.
    readonly property string count: field.text === "" ? "" : matches === 0 ? "No matches" : active + " of " + matches
    // Look for the words (`backward`: the previous place, else the next); with no words, put the marks away.
    signal find(string words, bool backward)
    signal closeAsked()
    signal menuAsked(Item asker, var asked)

    visible: open
    height: open ? Theme.barHeight : 0

    // The bar opens with the words last looked for chosen, so typing replaces them.
    function begin() {
        open = true
        field.takeKeys()
        Qt.callLater(field.input.selectAll)
        if (field.text !== "")
            bar.find(field.text, false)
    }
    // The bar closes and the marks go.
    function end() {
        open = false
        matches = 0
        active = 0
        bar.find("", false)
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1
        color: Theme.panelRule
    }
    IconButton {
        id: closeButton
        anchors { right: parent.right; rightMargin: 6; top: parent.top; topMargin: (Theme.barHeight - 1 - Theme.controlBox) / 2 }
        icon: "x"
        tip: "Close find"
        tipKeys: "Esc"
        onClicked: bar.closeAsked()
    }
    IconButton {
        id: nextButton
        anchors { right: closeButton.left; rightMargin: 2; top: closeButton.top }
        icon: "chevron-down"
        tip: "Next match"
        tipKeys: "Enter"
        enabled: bar.matches > 0
        onClicked: bar.find(field.text, false)
    }
    IconButton {
        id: previousButton
        anchors { right: nextButton.left; rightMargin: 2; top: closeButton.top }
        icon: "chevron-up"
        tip: "Previous match"
        tipKeys: "Shift Enter"
        enabled: bar.matches > 0
        onClicked: bar.find(field.text, true)
    }
    Text {
        id: tally
        anchors { right: previousButton.left; rightMargin: 8; verticalCenter: field.verticalCenter }
        text: bar.count
        color: bar.field.text !== "" && bar.matches === 0 ? Theme.error : Theme.fgSubtle
        font { family: Theme.sans; pixelSize: Theme.textUi }
    }
    LineField {
        id: field
        anchors { left: parent.left; leftMargin: 6 + 2; right: tally.left; rightMargin: 8; top: closeButton.top }
        height: Theme.controlBox
        ground: Theme.bg
        edge: Theme.border
        hint: "Find in page"
        onMenuAsked: (asker, asked) => bar.menuAsked(asker, asked)
        onEdited: bar.find(field.text, false)
        onEscaped: bar.closeAsked()
    }
    // Enter goes to the next place and Shift+Enter to the previous (the field's text does not take the key, so it
    // comes up to the bar).
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            bar.find(field.text, (event.modifiers & Qt.ShiftModifier) !== 0)
            event.accepted = true
        }
    }
}
