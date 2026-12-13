import QtQuick

// A button (the mock's .btn): primary is the one answer the moment expects, secondary sits beside it. `keys`
// names the key that presses it, set after the words in the terminal's type.
Rectangle {
    id: button
    property string text
    property string keys: ""
    property bool primary: false
    // The mock's .btn-quiet: words alone, for the answer that turns the moment down.
    property bool quiet: false
    // A button that cannot act yet: quieter words, and no press.
    property bool off: false
    signal clicked()

    height: Theme.controlBox
    width: row.implicitWidth + 2 * 10
    radius: Theme.radiusControl
    color: primary ? Theme.fg : quiet ? (press.containsMouse ? Theme.tint : "transparent") : Theme.tint
    border { width: primary || quiet ? 0 : 1; color: Theme.hair }
    opacity: press.pressed && !off ? 0.8 : 1
    // Tab reaches it, a button that cannot act yet included (it says why by its words); Space and Enter press it.
    activeFocusOnTab: true
    Keys.onPressed: (event) => Keyboard.activate(event, button, () => { if (!button.off) button.clicked() })
    FocusRing { }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: button.text
            color: button.primary ? Theme.bg : (button.off || button.quiet ? Theme.fgSubtle : Theme.fg)
            font { family: Theme.sans; pixelSize: 12; weight: Font.Medium }
        }
        Text {
            visible: button.keys !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: button.keys
            color: button.primary ? Theme.bg : (button.off ? Theme.fgSubtle : Theme.fg)
            opacity: 0.6
            font { family: Theme.mono; pixelSize: 12; weight: Font.Medium }
        }
    }
    MouseArea {
        id: press
        anchors.fill: parent
        hoverEnabled: button.quiet
        cursorShape: button.off ? Qt.ArrowCursor : Qt.PointingHandCursor
        onClicked: if (!button.off) button.clicked()
    }
}
