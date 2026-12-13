import QtQuick

// A tag on the session bar (the mock's .tag): an icon and a few words in a thin outlined box.
Rectangle {
    id: tag
    property string icon: ""
    // The icon's color, for a tag whose icon says how something stands.
    property color iconColor: Theme.fgSubtle
    property alias text: label.text
    // Extra parts after the words, such as the added and removed line counts.
    default property alias extra: more.data
    // The most room the whole tag may take; 0 for as much as its words need. Words that do not fit are cut in the
    // middle, so a long folder keeps both its start and its last part.
    property real limit: 0
    // A tag that opens something when pressed.
    property bool pressable: false
    signal clicked()

    height: Theme.controlBox
    width: row.implicitWidth + 2 * 10
    radius: Theme.radiusControl
    color: "transparent"
    border { width: 1; color: Theme.borderStrong }

    Row {
        id: row
        x: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 7
        Icon {
            visible: tag.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: tag.icon
            size: 14
            color: tag.iconColor
        }
        Text {
            id: label
            visible: text !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: tag.limit > 0 ? Math.min(implicitWidth, Math.max(48, tag.limit - 2 * 10 - (tag.icon !== "" ? 14 + 7 : 0))) : implicitWidth
            elide: Text.ElideMiddle
            color: Theme.fgMuted
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }
        Row {
            id: more
            anchors.verticalCenter: parent.verticalCenter
            spacing: 7
        }
    }
    // A tag that opens something is reached by Tab, and Space and Enter press it; one that only says something is not.
    activeFocusOnTab: tag.pressable
    Keys.onPressed: (event) => { if (tag.pressable) Keyboard.activate(event, tag, () => tag.clicked()) }
    FocusRing { }
    MouseArea {
        anchors.fill: parent
        enabled: tag.pressable
        cursorShape: tag.pressable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: tag.clicked()
    }
}
