import QtQuick

// One choice in a list (the mock's .opt): a mark, a name, and a line about it. The mark is a ring where one of the
// list may be picked and a box where any of them may be.
Item {
    id: choice
    property string title
    property string detail: ""
    property bool on: false
    property bool multi: false
    // The row's ground and its edge while not picked: a form's by default, the writing box sets the terminal's.
    property color ground: Theme.bgMuted
    property color line: Theme.hair
    signal tapped()

    height: body.height + 6
    // Tab reaches each choice; Space and Enter take it.
    activeFocusOnTab: true
    Keys.onPressed: (event) => Keyboard.activate(event, choice, () => choice.tapped())

    Rectangle {
        id: body
        y: 6
        width: parent.width
        height: words.height + 21
        radius: 8
        color: choice.ground
        border { width: 1; color: choice.on ? Theme.fgSubtle : choice.line }
        opacity: press.pressed ? 0.8 : 1
        FocusRing { control: choice; radius: 10 }
        TickBox {
            x: 12
            y: 12
            on: choice.on
            round: !choice.multi
        }
        Column {
            id: words
            x: 12 + 16 + 11
            y: 10
            width: parent.width - x - 12
            Text {
                width: parent.width
                text: choice.title
                wrapMode: Text.Wrap
                color: Theme.fg
                font { family: Theme.sans; pixelSize: 13; weight: Font.Medium }
            }
            Text {
                visible: text !== ""
                width: parent.width
                text: choice.detail
                wrapMode: Text.Wrap
                color: Theme.fgSubtle
                lineHeight: 1.45
                font { family: Theme.sans; pixelSize: Theme.textUi }
            }
        }
        MouseArea {
            id: press
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: choice.tapped()
        }
    }
}
