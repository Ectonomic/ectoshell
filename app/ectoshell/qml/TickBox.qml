import QtQuick

// The mark of a choice (the mock's .rd and .cb): a ring with a dot for one of several, a box with a tick for a
// yes or for any of several.
Rectangle {
    id: mark
    property bool on: false
    property bool round: false

    width: 16
    height: 16
    radius: round ? 8 : 4
    color: on && !round ? Theme.fg : "transparent"
    border { width: on && !round ? 0 : 1.5; color: on ? Theme.fg : Theme.borderStrong }
    Rectangle {
        visible: mark.on && mark.round
        anchors.centerIn: parent
        width: 7
        height: 7
        radius: 3.5
        color: Theme.fg
    }
    Icon {
        visible: mark.on && !mark.round
        anchors.centerIn: parent
        name: "check"
        size: 12
        stroke: 2
        color: Theme.bg
    }
}
