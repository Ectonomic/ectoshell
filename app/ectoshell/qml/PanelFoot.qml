import QtQuick

// A panel's foot (the mock's .pfoot): the newest thing that happened in the panel, and a short note at the far end.
Item {
    id: foot
    property string icon: ""
    // Styled text: who did what, how long ago. Empty when nothing has happened yet.
    property string news: ""
    property string note: ""

    height: 46
    Rectangle { width: parent.width; height: 1; color: Theme.panelRule }
    Row {
        visible: foot.news !== ""
        x: 16
        anchors.verticalCenter: parent.verticalCenter
        spacing: 9
        Icon { anchors.verticalCenter: parent.verticalCenter; name: foot.icon; size: 14; color: Theme.fgSubtle }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, foot.width - 16 - 23 - end.width - 32)
            elide: Text.ElideRight
            textFormat: Text.StyledText
            text: foot.news
            color: Theme.fgSubtle
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }
    }
    Text {
        id: end
        anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
        text: foot.note
        color: Theme.fgSubtle
        font { family: Theme.sans; pixelSize: Theme.textUi }
    }
}
