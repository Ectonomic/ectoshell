import QtQuick

// One shell's row in the Shells rail (the mock's sess()). A shell that needs nothing from you takes one line; one
// that Claude Code is working in adds its status, what it is on, and how far along its tasks are. The row showing in
// the window is a fill, never an outline. While the pointer is on a row, a close button stands at its right end. At
// the shell's own prompt a press on it closes the shell at once. With a program running in the shell, the first press
// turns the button into a plain "End <program>?" and a second press ends the program and closes the shell; moving the
// pointer off the row lets go.
//
// `s` is the shell as its window describes it: {name, program, atPrompt, status, since, doing, task, tasksDone,
// tasksTotal, agentsRunning, context, word, message}, with `status` one of none, idle, working, waiting, done,
// failed.
// `message` is the newest message another shell's Claude sent this one, {from, text, fresh}. `request` is the yes or
// no Claude Code waits on, {who, what}: a row that is not the shell showing carries it with its answers (the mock's
// request()), so it is answered without leaving the shell in front. One too long to read here is answered in its
// shell.
Rectangle {
    id: row
    property var s: ({})
    // This is the shell the window shows.
    property bool on: false
    // The clock the rail keeps, so every row counts time together.
    property double now: 0
    // A check holds the pointer on the row (see TestDriver.qml).
    property bool testHover: false
    readonly property bool hovered: hover.hovered
    // The pointer is on the row, a person's or a check's.
    readonly property bool pointerOn: hover.hovered || testHover
    signal picked()
    signal closeRequested()
    // The secondary button was pressed on the row, at a place in the row's own pixels.
    signal menuAsked(real x, real y)
    // The request on the row was answered here.
    signal answered(bool allow)
    // What the row asks: the shell's request, while the shell is not the one showing (its writing box asks there).
    readonly property var asks: !on && s.request ? s.request : null
    // A command the row cannot show whole is reviewed in its shell, never answered unseen from here (as on the hover
    // card): the row's three lines are cut short, or the command is long enough that the cut is likely.
    readonly property bool asksLong: asks !== null && (askWhat.truncated || String(asks.what).length > 160 || String(asks.what).split("\n").length > 3)

    readonly property string status: s.status || "none"
    // A row with nothing to say takes one line.
    readonly property bool quiet: (status === "none" || status === "idle") && !s.message
    readonly property var look: Status.look(status)

    // A program is running in the shell, so ending it needs a second press. (The shell's own prompt is not one.)
    readonly property bool busy: s.atPrompt !== true
    // The first press has been made and the row asks for the second.
    property bool confirming: false
    readonly property string closeWord: "End " + ((s.program || "") !== "" ? s.program : "this shell") + "?"
    // What the row's right end shows: the close button while the pointer is on the row, and the question after a press.
    readonly property bool closeShows: (pointerOn || keyboardOn) && !confirming
    // The keyboard is on the row or on a button of its right end (Tab reaches the row, and then its close button): that end
    // shows what the pointer's being there shows.
    readonly property bool keyboardOn: row.activeFocus || closeButton.activeFocus || ask.activeFocus
    function pressClose() {
        if (!pointerOn && !keyboardOn)
            return
        if (busy && !confirming) {
            // From the keyboard the question takes the keyboard from the button it replaces (which goes), and the row does
            // not read that as the keyboard having left.
            var byKey = closeButton.activeFocus
            handing = true
            confirming = true
            if (byKey)
                ask.forceActiveFocus(Keyboard.byKey)
            handing = false
        } else {
            closeRequested()
        }
    }
    property bool handing: false
    onPointerOnChanged: if (!pointerOn && !keyboardOn) confirming = false
    onKeyboardOnChanged: if (!pointerOn && !keyboardOn && !handing) confirming = false

    // For a check: the middle of one of the request's buttons ("allow", "deny", "review"), in the row's pixels.
    function answerPlace(which) {
        var button = which === "allow" ? allowButton : which === "deny" ? denyButton : reviewButton
        return button.mapToItem(row, button.width / 2, button.height / 2)
    }

    height: lines.height + (quiet ? 24 : 23)
    radius: Theme.radiusRow
    color: on || rowPress.pressed ? Theme.panelPick : (pointerOn ? Theme.panelHover : "transparent")
    HoverHandler { id: hover; cursorShape: row.on ? Qt.ArrowCursor : Qt.PointingHandCursor }
    // Tab reaches the row and, after it, its close button; Space and Enter show the shell.
    activeFocusOnTab: true
    readonly property string tip: s.name || ""
    Keys.onPressed: (event) => Keyboard.activate(event, row, () => row.picked())
    FocusRing { inset: 1 }
    MouseArea {
        id: rowPress
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: (mouse) => { if (mouse.button === Qt.RightButton) row.menuAsked(mouse.x, mouse.y); else row.picked() }
    }

    Column {
        id: lines
        x: 12
        y: row.quiet ? 12 : 11
        width: parent.width - 24

        Item {
            id: nameLine
            width: parent.width
            height: 20
            Text {
                anchors { left: parent.left; right: trail.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                text: row.s.name || ""
                elide: Text.ElideRight
                color: row.on || !row.quiet ? Theme.fg : Theme.fgMuted
                font { family: Theme.sans; pixelSize: Theme.textRow; weight: Font.Medium }
            }
            // The right end: the program in front (or how long it has worked), then, as the pointer comes, the close
            // button, and after a press on it the question. The end keeps one width, so the name does not shift.
            Item {
                id: trail
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: row.confirming ? ask.width : Math.max(side.implicitWidth, closeButton.width)
                height: parent.height
                Text {
                    id: side
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    visible: !row.pointerOn && !row.keyboardOn
                    // A quiet row names the program in front; a row at work says how long.
                    text: !statusLine.visible ? (row.s.program || "") : (row.s.since > 0 ? Status.short(row.now - row.s.since) : "")
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: 12 }
                }
                Rectangle {
                    id: closeButton
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    visible: row.closeShows
                    width: 24
                    height: 24
                    radius: Theme.radiusControl
                    color: closePress.pressed ? Theme.borderStrong : (closePress.containsMouse ? Theme.tint : "transparent")
                    activeFocusOnTab: true
                    Keys.onPressed: (event) => Keyboard.activate(event, closeButton, () => row.pressClose())
                    FocusRing { }
                    Icon {
                        anchors.centerIn: parent
                        name: "x"
                        size: 14
                        color: closePress.containsMouse ? Theme.fg : Theme.fgSubtle
                    }
                    MouseArea {
                        id: closePress
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: row.pressClose()
                    }
                    Tooltip { text: "Close shell"; keys: row.on ? "Ctrl Shift W" : ""; hovered: closePress.containsMouse; pressed: closePress.pressed }
                }
                // The question, in the error's color, as plain words on the row: pressing it again ends the program.
                Rectangle {
                    id: ask
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    visible: row.confirming
                    width: askWords.implicitWidth + 16
                    height: 24
                    radius: Theme.radiusControl
                    color: askPress.pressed ? Theme.borderStrong : (askPress.containsMouse ? Theme.tint : "transparent")
                    activeFocusOnTab: true
                    Keys.onPressed: (event) => Keyboard.activate(event, ask, () => row.pressClose())
                    FocusRing { }
                    Text {
                        id: askWords
                        anchors.centerIn: parent
                        text: row.closeWord
                        color: Theme.error
                        font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.Medium }
                    }
                    MouseArea {
                        id: askPress
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: row.pressClose()
                    }
                }
            }
        }
        Item { width: 1; height: 2; visible: statusLine.visible }
        Item {
            id: statusLine
            visible: row.status !== "none" && row.status !== "idle"
            width: parent.width
            height: 20
            Row {
                height: parent.height
                spacing: 7
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: row.look.icon
                    size: 14
                    color: row.look.color
                    spin: row.look.spin
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    // A session waiting on a question says so; one waiting on a yes or no keeps the plain words.
                    text: row.s.word || row.look.word
                    color: row.look.color
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
            }
        }
        // What it is on: the task in hand, or with no task list, what Claude is doing this moment.
        Item { width: 1; height: 10; visible: onLine.visible }
        Text {
            id: onLine
            visible: row.status === "working" && text !== ""
            width: parent.width
            height: 20
            verticalAlignment: Text.AlignVCenter
            text: (row.s.task || "") !== "" ? row.s.task : (row.s.doing || "")
            elide: Text.ElideRight
            color: Theme.fgMuted
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }
        Item { width: 1; height: 3; visible: progress.visible }
        Item {
            id: progress
            visible: row.status === "working" && (row.s.tasksTotal || 0) > 0
            width: parent.width
            height: 20
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 9
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Repeater {
                        model: row.s.tasksTotal || 0
                        Rectangle {
                            required property int index
                            width: 10
                            height: 4
                            radius: 2
                            // Done ones first, then the one in hand, then the ones to come.
                            color: index < row.s.tasksDone ? Theme.fgMuted : (index === row.s.tasksDone ? Theme.info : Theme.borderStrong)
                        }
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.s.tasksDone + " of " + row.s.tasksTotal + " tasks"
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: 12 }
                }
            }
            Row {
                visible: (row.s.agentsRunning || 0) > 0
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 5
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "bot"; size: 14; color: Theme.fgSubtle }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.s.agentsRunning || 0
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: 12 }
                }
            }
        }
        // The newest message another session sent this one (the mock's message()), with the lime dot until seen.
        Column {
            visible: !!row.s.message
            width: parent.width
            topPadding: 12
            Rectangle { width: parent.width; height: 1; color: Theme.hair }
            Item { width: 1; height: 12 }
            Row {
                height: 16
                spacing: 7
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "message-square"; size: 14; color: Theme.fgSubtle }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "From " + (row.s.message ? row.s.message.from : "")
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: 12 }
                }
                Rectangle {
                    visible: !!row.s.message && row.s.message.fresh
                    anchors.verticalCenter: parent.verticalCenter
                    width: 6
                    height: 6
                    radius: 3
                    color: Theme.brand
                }
            }
            Item { width: 1; height: 5 }
            Text {
                width: parent.width
                text: row.s.message ? row.s.message.text : ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: Theme.fgMuted
                lineHeight: 20
                lineHeightMode: Text.FixedHeight
                font { family: Theme.sans; pixelSize: Theme.textUi }
            }
        }
        Column {
            id: request
            visible: row.asks !== null
            width: parent.width
            topPadding: 12
            Rectangle { width: parent.width; height: 1; color: Theme.hair }
            Item { width: 1; height: 12 }
            Text {
                height: 16
                verticalAlignment: Text.AlignVCenter
                text: row.asks ? row.asks.who : ""
                color: Theme.fgSubtle
                font { family: Theme.sans; pixelSize: 12 }
            }
            Item { width: 1; height: 5 }
            Text {
                id: askWhat
                width: parent.width
                text: row.asks ? row.asks.what : ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: Theme.fg
                lineHeight: 20
                lineHeightMode: Text.FixedHeight
                font { family: Theme.mono; pixelSize: 12 }
            }
            Item { width: 1; height: 14 }
            Row {
                visible: !row.asksLong
                spacing: 8
                Button { id: allowButton; width: (request.width - 8) / 2; text: "Allow"; primary: true; onClicked: row.answered(true) }
                Button { id: denyButton; width: (request.width - 8) / 2; text: "Deny"; onClicked: row.answered(false) }
            }
            Button { id: reviewButton; visible: row.asksLong; width: parent.width; text: "Review in the shell"; onClicked: row.picked() }
            Item { width: 1; height: 10; visible: row.asksLong }
            Text {
                visible: row.asksLong
                height: 18
                verticalAlignment: Text.AlignVCenter
                text: "Too long to answer from here"
                color: Theme.fgSubtle
                font { family: Theme.sans; pixelSize: 12 }
            }
            Item { width: 1; height: 2 }
        }
        Item { width: 1; height: 6; visible: full.visible }
        Row {
            id: full
            visible: (row.s.context || 0) >= 80 && row.status !== "none"
            height: 20
            spacing: 7
            Ring { anchors.verticalCenter: parent.verticalCenter; percent: row.s.context || 0 }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Context " + row.s.context + "% full"
                color: Theme.warning
                font { family: Theme.sans; pixelSize: Theme.textUi }
            }
        }
    }
}
