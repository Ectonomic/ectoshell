import QtQuick

// The mark that shows what was pointed at (the mock's .pin): a line of the brand's lime around the thing and a soft
// ring outside it. This item is the line's own rectangle, which sits 2 pixels outside the thing, so the caller gives
// it the thing's rectangle grown by 2 on every side, and `radius` the thing's corner plus 2.
Rectangle {
    color: "transparent"
    border { width: 2; color: Theme.brand }
    Rectangle {
        anchors { fill: parent; margins: -4 }
        radius: parent.radius + 4
        color: "transparent"
        border { width: 4; color: Qt.rgba(Theme.brand.r, Theme.brand.g, Theme.brand.b, 0.2) }
    }
}
