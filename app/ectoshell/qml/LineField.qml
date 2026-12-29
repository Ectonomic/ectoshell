import QtQuick

// A field for one line of text: click to place the cursor, drag to select, as in the writing box. A field can wear
// its owner's look (the ground, the edge and where the text starts), take the whole text on a press as an address
// bar does, and leave the drawing of its text to its owner while it is not being edited (the browser's address shows
// its host in brighter ink): whatever the owner puts inside the field is drawn over it.
FocusScope {
    id: field
    property alias text: input.text
    property string hint: ""
    // Something is wrong with what it holds.
    property bool wrong: false
    property color ground: Theme.bgMuted
    property color edge: Theme.hair
    // Where the text starts and stops, from the field's edges.
    property int startInset: 10
    property int endInset: 10
    // A press that brings the keyboard to the field selects all its text.
    property bool selectAllOnPress: false
    // The owner draws the text while the field is not being edited.
    property bool covered: false
    // The keyboard is in the field.
    readonly property bool editing: input.activeFocus
    readonly property alias input: input
    // How many times the cursor has turned between lit and not; for a check.
    property int caretTurns: 0
    // Whether the field's cursor is drawn just now (a check reads it).
    property bool caretShown: false
    default property alias content: inner.data
    signal edited()
    signal entered()
    // The keys held with Enter at the last `entered` (Qt's flags): the Browser's address field opens an address in a new
    // tab with Alt, and completes a bare name with Ctrl.
    property int enterModifiers: 0
    // Escape was pressed in the field.
    signal escaped()
    // The secondary button was pressed in the field: its owner opens the window's menu at that place (in the field's
    // own measure) with these rows, and gives what is chosen to `menuChosen`.
    signal menuAsked(Item field, var asked)
    // While the menu is open the keyboard is in the menu: what is selected stays selected, to be cut or copied.
    property bool menuOpen: false
    function askMenu(x, y) {
        input.forceActiveFocus()
        menuOpen = true
        var some = input.selectedText !== ""
        menuAsked(field, { "x": x, "y": y, "items": [
            { "key": "cut", "name": "Cut", "keys": "Ctrl X", "off": !some },
            { "key": "copy", "name": "Copy", "keys": "Ctrl C", "off": !some },
            { "key": "paste", "name": "Paste", "keys": "Ctrl V", "off": !input.canPaste },
            { "key": "all", "name": "Select all", "keys": "Ctrl A", "off": input.text === "" }] })
    }
    function menuChosen(key) {
        if (key === "cut") input.cut()
        else if (key === "copy") input.copy()
        else if (key === "paste") input.paste()
        else if (key === "all") input.selectAll()
        if (key === "cut" || key === "paste")
            field.edited()
    }
    // For a check: what is selected.
    readonly property string selected: input.selectedText

    height: 32

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusControl
        color: field.ground
        border { width: 1; color: field.wrong ? Theme.error : input.activeFocus ? Theme.fgSubtle : field.edge }
    }
    MouseArea {
        property bool pointerOnly: true
        // The whole box is the field: a press on its edge still puts the cursor in it.
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        onPressed: field.takeKeys()
    }
    // The secondary button opens the window's menu for the field. (It lies over the text: the text's own presses
    // are the primary button's, taken below.)
    MouseArea {
        anchors.fill: parent
        z: 2
        acceptedButtons: Qt.RightButton
        cursorShape: Qt.IBeamCursor
        onPressed: (mouse) => field.askMenu(mouse.x, mouse.y)
    }
    function takeKeys() {
        var had = input.activeFocus
        input.forceActiveFocus()
        // The press that brings the keyboard also puts the cursor where it landed, so the selection is made once
        // that has happened.
        if (!had && selectAllOnPress)
            Qt.callLater(input.selectAll)
    }
    TextInput {
        id: input
        anchors { fill: parent; leftMargin: field.startInset; rightMargin: field.endInset }
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        focus: true
        color: field.covered && !activeFocus ? "transparent" : Theme.fg
        font { family: Theme.sans; pixelSize: Theme.textUi }
        selectByMouse: true
        // The field lets go of its selection itself when the keyboard leaves it (below), except while its menu is open,
        // so Qt's own clearing on a loss of focus (the page taking the keyboard as the menu closes) is not wanted.
        persistentSelection: true
        activeFocusOnTab: true
        selectionColor: Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.36)
        selectedTextColor: Theme.fg
        cursorDelegate: Caret {
            owner: input
            held: field.menuOpen
            onVisibleChanged: field.caretShown = visible
            Component.onCompleted: field.caretShown = visible
            onLitChanged: field.caretTurns += 1
        }
        onTextEdited: field.edited()
        onAccepted: field.entered()
        Keys.onEscapePressed: field.escaped()
        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                field.enterModifiers = event.modifiers
            event.accepted = false
        }
        // A press on the text itself brings the keyboard here too, and a field that takes all its text on a press
        // does so once, not on each press.
        onActiveFocusChanged: {
            if (activeFocus)
                field.menuOpen = false
            else if (!field.menuOpen)
                deselect()
        }
        TapHandler {
            acceptedButtons: Qt.LeftButton
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onPressedChanged: if (pressed && !input.activeFocus) field.takeKeys()
        }
    }
    Text {
        visible: input.text === "" && input.preeditText === ""
        anchors { left: input.left; right: input.right; verticalCenter: parent.verticalCenter }
        text: field.hint
        elide: Text.ElideRight
        color: Theme.fgSubtle
        font: input.font
    }
    // What the owner draws over the text.
    Item {
        id: inner
        anchors.fill: parent
    }
}
