import QtQuick

// The window's edges, for a window that draws its own frame: dragging an edge or a corner resizes it, through the
// compositor (startSystemResize), and the pointer shows which way. They sit over the window's content, a few pixels
// wide. Whoever places them says when they step aside (`visible`: WindowFrame.qml does while the window fills the screen).
Item {
    id: edges
    required property var window
    property int thickness: 5
    property int corner: 10

    readonly property var parts: [
        { "edge": Qt.LeftEdge, "cursor": Qt.SizeHorCursor, "x": 0, "y": corner, "w": thickness, "h": -1 },
        { "edge": Qt.RightEdge, "cursor": Qt.SizeHorCursor, "x": -1, "y": corner, "w": thickness, "h": -1 },
        { "edge": Qt.TopEdge, "cursor": Qt.SizeVerCursor, "x": corner, "y": 0, "w": -1, "h": thickness },
        { "edge": Qt.BottomEdge, "cursor": Qt.SizeVerCursor, "x": corner, "y": -1, "w": -1, "h": thickness },
        { "edge": Qt.LeftEdge | Qt.TopEdge, "cursor": Qt.SizeFDiagCursor, "x": 0, "y": 0, "w": corner, "h": corner },
        { "edge": Qt.RightEdge | Qt.BottomEdge, "cursor": Qt.SizeFDiagCursor, "x": -1, "y": -1, "w": corner, "h": corner },
        { "edge": Qt.RightEdge | Qt.TopEdge, "cursor": Qt.SizeBDiagCursor, "x": -1, "y": 0, "w": corner, "h": corner },
        { "edge": Qt.LeftEdge | Qt.BottomEdge, "cursor": Qt.SizeBDiagCursor, "x": 0, "y": -1, "w": corner, "h": corner }
    ]

    // How many presses on an edge have asked the desktop to resize the window, and which edge the last one was (a
    // check reads them).
    property int started: 0
    property int lastEdge: 0
    function facts() {
        return { started: started, lastEdge: lastEdge, shown: visible, count: parts.length, thickness: thickness, corner: corner }
    }

    anchors.fill: parent

    Repeater {
        model: edges.parts
        delegate: MouseArea {
            required property var modelData
            // (The window's edges are dragged to resize it: the desktop's own keys do that for the keyboard.)
            property bool pointerOnly: true
            // -1 for a position means "against the far side", and for a size means "the whole span between corners"
            x: modelData.x < 0 ? edges.width - modelData.w : modelData.x
            y: modelData.y < 0 ? edges.height - modelData.h : modelData.y
            width: modelData.w < 0 ? edges.width - 2 * edges.corner : modelData.w
            height: modelData.h < 0 ? edges.height - 2 * edges.corner : modelData.h
            cursorShape: modelData.cursor
            acceptedButtons: Qt.LeftButton
            onPressed: {
                edges.started += 1
                edges.lastEdge = modelData.edge
                edges.window.startSystemResize(modelData.edge)
            }
        }
    }
}
