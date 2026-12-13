import QtQuick

// A list of facts on a hover card (the mock's dl): each fact's name in the quiet ink, and what it is beside it.
Column {
    id: list
    // The facts: a list of [name, words].
    property var rows: []
    spacing: 9
    Repeater {
        model: list.rows
        Item {
            required property var modelData
            width: list.width
            height: value.height
            Text {
                width: 84
                height: 20
                verticalAlignment: Text.AlignVCenter
                text: parent.modelData[0]
                color: Theme.fgSubtle
                font { family: Theme.sans; pixelSize: Theme.textUi }
            }
            Text {
                id: value
                x: 84 + 12
                width: parent.width - x
                text: parent.modelData[1]
                wrapMode: Text.Wrap
                lineHeight: 20
                lineHeightMode: Text.FixedHeight
                color: Theme.fg
                font { family: Theme.sans; pixelSize: Theme.textUi }
            }
        }
    }
}
