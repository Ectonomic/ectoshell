import QtQuick

// A button that holds one icon: the mock's .iconbtn, a 28 pixel box with a 6 pixel corner. It has no ground until
// the pointer is over it, and then a box. Everything it wears comes from the caller's tokens, so the title bar's
// buttons wear the title bar's and the column's wear the column's.
Item {
    id: button
    property string icon
    property int glyph: 16
    property real stroke: Theme.strokeIcon
    property color color: Theme.fgSubtle
    property color hoverColor: Theme.fg
    property color hoverBackground: Theme.panelHover
    property int radius: Theme.radiusControl
    readonly property bool hovered: area.containsMouse && enabled
    // Switched on (the mock's .iconbtn.on): it keeps its ground and gains an edge.
    property bool on: false
    // The button's name, shown as a tooltip while the pointer rests on it, and its shortcut if it has one.
    property string tip: ""
    property string tipKeys: ""
    readonly property alias tooltip: tooltip
    signal clicked()

    width: Theme.controlBox
    height: Theme.controlBox
    opacity: enabled ? 1 : 0.4
    // Tab reaches it; Space and Enter press it (see Keyboard.qml); the ring shows only for the keyboard.
    activeFocusOnTab: true
    Keys.onPressed: (event) => Keyboard.activate(event, button, () => button.clicked())
    FocusRing { }

    Rectangle {
        anchors.fill: parent
        radius: button.radius
        color: button.hovered || button.on ? button.hoverBackground : "transparent"
        border { width: button.on ? 1 : 0; color: Theme.borderStrong }
    }
    Icon {
        anchors.centerIn: parent
        name: button.icon
        size: button.glyph
        stroke: button.stroke
        color: button.hovered || button.on ? button.hoverColor : button.color
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: if (button.enabled) button.clicked()
    }
    Tooltip { id: tooltip; text: button.tip; keys: button.tipKeys; hovered: area.containsMouse; pressed: area.pressed }
}
