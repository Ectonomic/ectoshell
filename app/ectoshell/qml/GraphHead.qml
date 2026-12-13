import QtQuick

// A graph's heading with what its marks stand for (the mock's .gh inside the Usage panel): small capitals at the
// left and the legend at the right while there is room for both, the legend under the heading when there is not.
Item {
    id: head
    property string title: ""
    // The marks: a list of {name, kind, color}. `kind` is "box" (a series' color), "line" or "dash".
    property var marks: []
    readonly property bool beside: legend.natural + heading.implicitWidth + 16 <= width
    // Where the legend is, for a check.
    readonly property real legendRight: legend.x + legend.width

    height: beside ? 18 : 14 + 8 + legend.height
    Text {
        id: heading
        y: 2
        text: head.title
        color: Theme.fgSubtle
        font { family: Theme.sans; pixelSize: Theme.textCaps; weight: Font.DemiBold; letterSpacing: 0.9; capitalization: Font.AllUppercase }
    }
    Flow {
        id: legend
        // Its own width when everything is on one line.
        property real natural: 0
        function measure() {
            var sum = 0
            for (var i = 0; i < each.count; i++) {
                var item = each.itemAt(i)
                if (item)
                    sum += item.width + (i > 0 ? spacing : 0)
            }
            natural = sum
        }
        x: head.beside ? parent.width - width : 0
        y: head.beside ? 0 : 14 + 8
        width: head.beside ? natural : parent.width
        spacing: 12
        Repeater {
            id: each
            model: head.marks
            onModelChanged: Qt.callLater(legend.measure)
            Row {
                id: mark
                required property var modelData
                spacing: 6
                height: 18
                onWidthChanged: Qt.callLater(legend.measure)
                Rectangle {
                    visible: mark.modelData.kind === "box"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 8
                    height: 8
                    radius: 2
                    color: mark.modelData.color || Theme.fgSubtle
                }
                Rectangle {
                    visible: mark.modelData.kind === "line"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 14
                    height: 2
                    radius: 1
                    color: Theme.fg
                }
                Row {
                    visible: mark.modelData.kind === "dash"
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Repeater { model: 3; Rectangle { width: 3; height: 1; color: Theme.fgSubtle } }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: mark.modelData.name
                    color: Theme.fgMuted
                    font { family: Theme.sans; pixelSize: 12 }
                }
            }
        }
    }
}
