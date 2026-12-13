import QtQuick

// A row of readings at the bottom of the rail (the mock's strip()): each a small-capital name, a percent and a
// bar, sharing the row's width evenly. A reading turns to Warning from 80 percent. The plan's limits and the
// machine's readings are both drawn with it.
Item {
    id: strip
    // A list of {name, value}, value in percent.
    property var readings: []
    // The last strip in the rail has a little more room under it.
    property bool last: false

    visible: readings.length > 0
    height: visible ? 14 + 14 + 1 + 20 + 2 + 3 + (last ? 16 : 12) : 0

    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 1
        color: Theme.panelRule
    }
    Row {
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: Theme.gutter; rightMargin: Theme.gutter; topMargin: 14 }
        spacing: 12
        Repeater {
            id: each
            model: strip.readings
            delegate: Item {
                id: reading
                required property var modelData
                readonly property int percent: Math.max(0, Math.min(100, Math.round(modelData.value)))
                readonly property bool hot: percent >= 80
                width: (strip.width - 2 * Theme.gutter - 12 * (each.count - 1)) / each.count
                height: 14 + 1 + 20 + 2 + 3
                Text {
                    y: 0
                    width: parent.width
                    text: reading.modelData.name
                    elide: Text.ElideRight
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: Theme.textCaps; weight: Font.DemiBold; letterSpacing: 0.9; capitalization: Font.AllUppercase }
                }
                Text {
                    y: 14 + 1
                    text: reading.percent + "%"
                    lineHeight: 20
                    lineHeightMode: Text.FixedHeight
                    color: reading.hot ? Theme.warning : Theme.fgMuted
                    font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.Medium }
                }
                Rectangle {
                    y: 14 + 1 + 20 + 2
                    width: parent.width
                    height: 3
                    radius: 2
                    color: Theme.borderStrong
                    Rectangle {
                        width: parent.width * reading.percent / 100
                        height: parent.height
                        radius: 2
                        color: reading.hot ? Theme.warning : Theme.fgMuted
                    }
                }
            }
        }
    }
}
