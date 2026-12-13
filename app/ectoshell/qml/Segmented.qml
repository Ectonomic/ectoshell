import QtQuick

// A choice between a few views of the same thing (the mock's .seg inside the column): the picked one is lifted.
Rectangle {
    id: seg
    // A list of {key, name}, each with a `note` where it has a reading to show beside its name, set quieter.
    property var choices: []
    property string current: ""
    signal picked(string key)

    width: row.width + 4
    height: 26
    radius: 6
    color: Theme.bgSubtle
    // The middle of a choice's box, in the coordinates of the window it is in (for a check's real pointer).
    function placeOf(key) {
        for (var i = 0; i < seg.choices.length; i++) {
            if (seg.choices[i].key === key) {
                var box = items.itemAt(i)
                return box.mapToItem(null, box.width / 2, box.height / 2)
            }
        }
        return null
    }
    Row {
        id: row
        x: 2
        y: 2
        Repeater {
            id: items
            model: seg.choices
            Rectangle {
                id: pick
                required property var modelData
                readonly property bool on: seg.current === modelData.key
                width: word.implicitWidth + (note.visible ? 6 + note.implicitWidth : 0) + 18
                height: 22
                radius: 4
                color: on ? Theme.panelPick : "transparent"
                // Each choice is reached by Tab; Left and Right move along the choices and Space and Enter pick one.
                activeFocusOnTab: true
                Keys.onPressed: (event) => {
                    var all = []
                    for (var i = 0; i < seg.choices.length; i++)
                        all.push(items.itemAt(i))
                    if (!Keyboard.along(event, all, pick, false))
                        Keyboard.activate(event, pick, () => seg.picked(modelData.key))
                }
                FocusRing { }
                Text {
                    id: word
                    x: 9
                    anchors.verticalCenter: parent.verticalCenter
                    text: parent.modelData.name
                    color: parent.on ? Theme.fg : Theme.fgMuted
                    font { family: Theme.sans; pixelSize: 12 }
                }
                Text {
                    id: note
                    visible: text !== ""
                    anchors { left: word.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
                    text: parent.modelData.note || ""
                    color: parent.on ? Theme.fgMuted : Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: 12 }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: seg.picked(parent.modelData.key) }
            }
        }
    }
}
