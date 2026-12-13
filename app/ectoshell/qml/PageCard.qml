import QtQuick

// A card over the Browser page that asks the person something and waits for the answer: a question the page itself
// asks (alert, confirm, prompt), a site's request for a permission, the color picker. It lies over the page (the owner
// anchors it there), takes the wheel and presses so the page under it is left alone, and has the page's own wording
// above its words: who asks, then what is asked, then whatever the owner puts in (a field, swatches), then the two
// buttons. Enter answers yes and Escape no (for a card with no "no" button, Escape says `rejected` all the same, and
// the owner decides what that means).
Rectangle {
    id: shade
    // The card is up.
    property bool open: false
    // Who asks, in small quiet words ("example.org says"), and what is asked.
    property string who: ""
    property string message: ""
    // The buttons' words; "" for no "no" button.
    property string yes: "OK"
    property string no: "Cancel"
    // The owner's own parts, between the words and the buttons, and whether they show (with none showing they take no room).
    default property alias content: extra.data
    property bool showsContent: false
    readonly property alias heading: heading
    readonly property alias card: card
    // The two buttons, for a check that presses them.
    readonly property alias yesButton: yesButton
    readonly property alias noButton: noButton
    signal accepted()
    signal rejected()
    // The keyboard goes to the card, so Enter and Escape reach it.
    function takeKeys() { card.forceActiveFocus() }

    visible: open
    color: Qt.rgba(0, 0, 0, 0.45)
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (wheel) => wheel.accepted = true }
    FocusScope {
        id: card
        x: Math.round((parent.width - width) / 2)
        y: 24
        width: Math.min(420, parent.width - 32)
        height: body.height + 40
        Keys.onReturnPressed: shade.accepted()
        Keys.onEnterPressed: shade.accepted()
        Keys.onEscapePressed: shade.rejected()
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusCard
            color: Theme.pop
            border { width: 1; color: Theme.popEdge }
        }
        Column {
            id: body
            x: 20
            y: 20
            width: parent.width - 40
            spacing: 12
            Text {
                id: heading
                width: parent.width
                text: shade.who
                elide: Text.ElideRight
                color: Theme.fgSubtle
                font { family: Theme.sans; pixelSize: Theme.textSmall }
            }
            Text {
                visible: shade.message !== ""
                width: parent.width
                text: shade.message
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 12
                elide: Text.ElideRight
                color: Theme.fg
                lineHeight: 20
                lineHeightMode: Text.FixedHeight
                font { family: Theme.sans; pixelSize: Theme.textUi }
            }
            Item {
                id: extra
                visible: shade.showsContent
                width: parent.width
                height: childrenRect.height
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Button { id: noButton; visible: shade.no !== ""; text: shade.no; onClicked: shade.rejected() }
                Button { id: yesButton; text: shade.yes; primary: true; onClicked: shade.accepted() }
            }
        }
    }
}
