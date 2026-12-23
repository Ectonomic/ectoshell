// Stands in for a file manager in file_drop.sh: a window whose whole face can be dragged, offering what is named on
// its command line, after "--": "uris" and the addresses (one per line, as text/uri-list holds them), or "text" and
// words. It offers copying and moving, as Dolphin does, and says on its error output which the drop took
// ("FINISHED 1" for a copy, "FINISHED 2" for a move).
import QtQuick

Window {
    readonly property var given: Qt.application.arguments.slice(Qt.application.arguments.indexOf("--") + 1)
    width: 200; height: 200; visible: true; title: "drag source"; color: "#445"
    Item {
        anchors.fill: parent
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
        Drag.proposedAction: Qt.MoveAction
        Drag.mimeData: given[0] === "uris" ? { "text/uri-list": given[1] } : { "text/plain": given[1] }
        Drag.active: handler.active
        Drag.onDragFinished: (action) => console.warn("FINISHED " + action)
        DragHandler { id: handler; target: null }
    }
}
