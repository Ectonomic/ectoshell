import QtQuick

// The note that goes with something you pointed at (the mock's .pnote): who points, a line to write, and, once it
// has gone, the words as sent. Enter sends; Escape lets go of what was pointed at.
FocusScope {
    id: note
    // The words as sent; empty while the note is still being written.
    property string sentText: ""
    property bool sent: false
    // Who is told, for the mark that it went: "Claude".
    property string to: "Claude"
    signal send(string text)
    signal letGo()

    function begin() {
        input.text = ""
        input.forceActiveFocus()
    }

    width: 264
    height: body.height + 18

    Rectangle {
        anchors { fill: parent; topMargin: 6; bottomMargin: -8; leftMargin: 4; rightMargin: 4 }
        radius: 12
        color: Qt.rgba(0, 0, 0, 0.3)
    }
    Rectangle {
        anchors.fill: parent
        radius: 8
        color: Theme.noteBg
        border { width: 1; color: Theme.noteEdge }
        MouseArea { property bool pointerOnly: true; anchors.fill: parent; onPressed: if (!note.sent) input.forceActiveFocus() }
    }
    Column {
        id: body
        x: 11
        y: 8
        width: parent.width - 22
        spacing: 3
        Item {
            width: parent.width
            height: 17
            Icon { id: hand; anchors.verticalCenter: parent.verticalCenter; name: "mouse-pointer-click"; size: 12; color: Theme.noteMuted }
            Text {
                anchors { left: hand.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
                text: "You"
                color: Theme.noteFg
                font { family: Theme.sans; pixelSize: Theme.textSmall; weight: Font.Medium }
            }
            Row {
                visible: note.sent
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 4
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "check"; size: 12; color: Theme.noteMuted }
                Text {
                    text: "Sent to " + note.to
                    color: Theme.noteMuted
                    font { family: Theme.sans; pixelSize: Theme.textSmall }
                }
            }
            Text {
                visible: !note.sent
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: "↵ send · Esc let go"
                color: Theme.noteMuted
                font { family: Theme.sans; pixelSize: Theme.textSmall }
            }
        }
        Text {
            visible: note.sent && text !== ""
            width: parent.width
            text: note.sentText
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Theme.noteFg
            lineHeight: 1.45
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }
        Item {
            visible: !note.sent
            width: parent.width
            height: Math.max(19, input.contentHeight)
            TextEdit {
                id: input
                width: parent.width
                focus: true
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                color: Theme.noteFg
                font { family: Theme.sans; pixelSize: Theme.textUi }
                selectByMouse: true
                selectionColor: Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.36)
                selectedTextColor: Theme.noteFg
                cursorDelegate: Caret { owner: input; color: Theme.brand }
                Keys.onPressed: (event) => {
                    var enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                    if (enter && !(event.modifiers & Qt.ShiftModifier)) {
                        note.send(input.text.trim())
                        event.accepted = true
                    } else if (event.key === Qt.Key_Escape) {
                        note.letGo()
                        event.accepted = true
                    }
                }
            }
            Text {
                visible: input.text === "" && input.preeditText === ""
                text: "A note for " + note.to
                color: Theme.noteMuted
                font: input.font
            }
        }
    }
}
