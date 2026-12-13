import QtQuick

// The session's column, its tab bar (the mock's ptabs): one tab for each panel the session has open, the open one
// marked by the brand color's line under it. Each tab closes from the small mark at its end, which shows while the
// pointer is over the tab and on the open one, and a middle press closes it too. A tab is dragged along the bar to
// put it elsewhere; the others make room as it passes. The plus at the bar's end adds a panel: its owner opens the
// menu of the panels there are.
Item {
    id: tabs
    // The open panels, in order: a list of {key, icon, name, news}. `news` marks a panel that has something the
    // person has not seen, with the lime dot a session's news gets.
    property var panels: []
    // The key of the panel showing.
    property string current: ""
    signal picked(string key)
    signal closed(string key)
    // The secondary button on a tab: its key and the place pressed in the bar's pixels.
    signal menuAsked(string key, real x, real y)
    // A tab was dropped at a new place: its key and the place (its number among the tabs showing).
    signal moved(string key, int to)
    // The plus was pressed: add a panel.
    signal add()
    readonly property alias addButton: plus

    height: Theme.barHeight

    // The close mark's box.
    readonly property int closeBox: 16
    readonly property int gap: 2
    // Labels keep their own width until the tabs together do not fit the bar; then every label shortens by the same
    // share, and one that would be left under about half its width is left out, so the tab keeps its glyph and its
    // close mark.
    property real fitScale: 1
    function refit() {
        var fixed = 0, labels = 0
        for (var i = 0; i < list.count; i++) {
            var tab = list.itemAt(i)
            if (!tab)
                return
            fixed += tab.fixedPart
            labels += tab.labelFull
        }
        // The plus keeps its place at the bar's end.
        var room = width - 6 - gap * (list.count - 1) - 2 - plus.width - 4
        fitScale = labels > 0 ? Math.max(0, Math.min(1, (room - fixed) / labels)) : 1
    }
    onWidthChanged: refit()

    // The drag in progress: which tab (its number), where it would land, how far the pointer has taken it, and the
    // room it leaves behind. `holding` is true while the pointer is down; after it, the tab settles into its place
    // before the order changes.
    property int dragFrom: -1
    property int dragTo: -1
    property real dragDx: 0
    property real dragSpan: 0
    property bool holding: false
    function displaced(i) {
        if (dragFrom < 0 || i === dragFrom)
            return 0
        if (dragTo > dragFrom && i > dragFrom && i <= dragTo)
            return -dragSpan
        if (dragTo < dragFrom && i < dragFrom && i >= dragTo)
            return dragSpan
        return 0
    }
    function beginDrag(i) {
        row.forceLayout()
        var tab = list.itemAt(i)
        dragFrom = i
        dragTo = i
        dragDx = 0
        dragSpan = tab.width + gap
        holding = true
    }
    // Follow the pointer: where the tab is now, kept inside the bar, and the place it would land in.
    function dragBy(dx) {
        var tab = list.itemAt(dragFrom)
        var first = list.itemAt(0)
        var last = list.itemAt(panels.length - 1)
        dragDx = Math.max(first.x - tab.x, Math.min(last.x + last.width - tab.x - tab.width, dx))
        // The tab passes a neighbor once its leading edge is over that neighbor's middle.
        var left = tab.x + dragDx
        var right = left + tab.width
        var to = dragFrom
        for (var j = dragFrom + 1; j < panels.length; j++) {
            var after = list.itemAt(j)
            if (right > after.x + after.width / 2) to = j; else break
        }
        for (var k = dragFrom - 1; k >= 0; k--) {
            var before = list.itemAt(k)
            if (left < before.x + before.width / 2) to = k; else break
        }
        dragTo = to
    }
    // Let go: the tab slides into the place it would land in, and then the order changes.
    function endDrag() {
        var tab = list.itemAt(dragFrom)
        var at = list.itemAt(dragTo)
        holding = false
        dragDx = dragTo > dragFrom ? at.x + at.width - tab.width - tab.x : dragTo < dragFrom ? at.x - tab.x : 0
        settle.restart()
    }
    // True while the order changes under the settled tab, so nothing slides back.
    property bool snapping: false
    onPanelsChanged: {
        // The panels changed under a drag (one arrived or went): drop the drag.
        if (dragFrom >= 0 && !snapping) {
            settle.stop()
            snapping = true
            dragFrom = -1
            dragTo = -1
            dragDx = 0
            holding = false
            snapping = false
        }
    }
    Timer {
        id: settle
        interval: 140
        onTriggered: {
            var key = tabs.panels[tabs.dragFrom].key
            var to = tabs.dragTo
            var from = tabs.dragFrom
            tabs.snapping = true
            tabs.dragFrom = -1
            tabs.dragTo = -1
            tabs.dragDx = 0
            if (to !== from)
                tabs.moved(key, to)
            tabs.snapping = false
        }
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1
        color: Theme.panelRule
    }

    Row {
        id: row
        x: 6
        height: parent.height - 1
        spacing: tabs.gap
        Repeater {
            id: list
            model: tabs.panels
            Item {
                id: tab
                required property var modelData
                required property int index
                readonly property bool on: modelData.key === tabs.current
                readonly property bool dragged: tabs.dragFrom === index
                readonly property bool hovered: hover.hovered || closeHover.hovered
                readonly property bool showLabel: tabs.fitScale >= 0.5
                readonly property bool closeShown: on || hovered || dragged || activeFocus || close.activeFocus
                // What the tab takes besides its label, and the label's own width: the bar shares out the room by them.
                readonly property real fixedPart: 10 + 14 + 7 + (modelData.news === true && !on ? 12 : 0) + 2 + tabs.closeBox + 6
                readonly property real labelFull: natural.advanceWidth
                onFixedPartChanged: Qt.callLater(tabs.refit)
                onLabelFullChanged: Qt.callLater(tabs.refit)
                Component.onCompleted: Qt.callLater(tabs.refit)
                width: 10 + glyph.width + (showLabel ? 7 + label.width : 0) + (dot.visible ? 6 + dot.width : 0) + 2 + tabs.closeBox + 6
                height: parent.height
                z: dragged ? 2 : 0
                // Tab reaches each tab and, after it, its close mark; Left and Right move along the tabs, and Space and Enter
                // bring one forward.
                activeFocusOnTab: true
                readonly property string tip: modelData.name
                Keys.onPressed: (event) => {
                    var all = []
                    for (var i = 0; i < tabs.panels.length; i++)
                        all.push(list.itemAt(i))
                    if (!Keyboard.along(event, all, tab, false))
                        Keyboard.activate(event, tab, () => tabs.picked(tab.modelData.key))
                }
                FocusRing { inset: 2; anchors { topMargin: 3; bottomMargin: 3 } }
                // The tab's own shift: where the pointer has taken it, or the room it makes for the one passing.
                property real shift: dragged ? tabs.dragDx : tabs.displaced(index)
                Behavior on shift { enabled: !(tab.dragged && tabs.holding) && !tabs.snapping; NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                transform: Translate { x: tab.shift }

                // A press shows as a fill behind the tab.
                Rectangle {
                    anchors { fill: parent; topMargin: 5; bottomMargin: 5 }
                    radius: Theme.radiusControl
                    color: area.pressed ? Theme.panelHover : "transparent"
                }
                Icon {
                    id: glyph
                    x: 10
                    anchors.verticalCenter: parent.verticalCenter
                    name: tab.modelData.icon
                    size: 14
                    color: tab.on ? Theme.fg : Theme.fgSubtle
                    opacity: tab.modelData.dim === true ? 0.45 : 1
                }
                // The label's own width, whatever it is cut to.
                TextMetrics {
                    id: natural
                    text: tab.modelData.name
                    font: label.font
                }
                Text {
                    id: label
                    visible: tab.showLabel
                    anchors { left: glyph.right; leftMargin: 7; verticalCenter: parent.verticalCenter }
                    width: natural.advanceWidth * tabs.fitScale
                    elide: Text.ElideRight
                    text: tab.modelData.name
                    color: tab.on ? Theme.fg : Theme.fgMuted
                    // A panel with nothing live behind it just now is grayed (`dim`); it still opens.
                    opacity: tab.modelData.dim === true ? 0.45 : 1
                    font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.Medium }
                }
                Rectangle {
                    id: dot
                    visible: tab.modelData.news === true && !tab.on
                    anchors { left: tab.showLabel ? label.right : glyph.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
                    width: 6
                    height: 6
                    radius: 3
                    color: Theme.brand
                }
                // The open panel's line: a signal in the brand color, over the bar's rule.
                Rectangle {
                    visible: tab.on
                    x: 10
                    width: parent.width - 20
                    y: parent.height - 1
                    height: 2
                    radius: 2
                    color: Theme.brand
                }
                HoverHandler { id: hover }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    cursorShape: tab.dragged && tabs.holding ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    property real pressedAt: 0
                    property bool moving: false
                    // A press brings the tab forward; moving the pointer a few pixels along the bar takes it up.
                    onPressed: (mouse) => {
                        if (mouse.button === Qt.MiddleButton) {
                            tabs.closed(tab.modelData.key)
                            return
                        }
                        if (mouse.button === Qt.RightButton) {
                            var at = tab.mapToItem(tabs, mouse.x, mouse.y)
                            tabs.menuAsked(tab.modelData.key, at.x, at.y)
                            return
                        }
                        tabs.picked(tab.modelData.key)
                        pressedAt = tab.mapToItem(tabs, mouse.x, 0).x
                        moving = false
                    }
                    onPositionChanged: (mouse) => {
                        if (!pressed || (mouse.buttons & Qt.LeftButton) === 0 || settle.running)
                            return
                        var dx = tab.mapToItem(tabs, mouse.x, 0).x - pressedAt
                        if (!moving && Math.abs(dx) > 4 && tabs.panels.length > 1) {
                            moving = true
                            tabs.beginDrag(tab.index)
                        }
                        if (moving)
                            tabs.dragBy(dx)
                    }
                    onReleased: {
                        if (moving) {
                            moving = false
                            tabs.endDrag()
                        }
                    }
                    onCanceled: {
                        if (moving) {
                            moving = false
                            tabs.endDrag()
                        }
                    }
                }
                // The close mark, quiet until the pointer is over the tab.
                Item {
                    id: close
                    visible: tab.closeShown
                    x: parent.width - 6 - tabs.closeBox
                    anchors.verticalCenter: parent.verticalCenter
                    width: tabs.closeBox
                    height: tabs.closeBox
                    // Reached by Tab after its tab; Space and Enter close the panel.
                    activeFocusOnTab: true
                    readonly property int radius: Theme.radiusControl
                    readonly property string tip: "Close " + tab.modelData.name
                    Keys.onPressed: (event) => Keyboard.activate(event, close, () => tabs.closed(tab.modelData.key))
                    FocusRing { }
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusControl
                        color: closeArea.pressed ? Theme.panelPick : closeHover.hovered ? Theme.panelHover : "transparent"
                    }
                    Icon {
                        anchors.centerIn: parent
                        name: "x"
                        size: 12
                        color: closeHover.hovered ? Theme.fg : Theme.fgSubtle
                    }
                    HoverHandler { id: closeHover; enabled: close.visible }
                    MouseArea {
                        id: closeArea
                        anchors { fill: parent; margins: -2 }
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: tabs.closed(tab.modelData.key)
                    }
                    Tooltip { text: "Close panel"; hovered: closeArea.containsMouse; pressed: closeArea.pressed }
                }
            }
        }
    }

    IconButton {
        id: plus
        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter; verticalCenterOffset: -0.5 }
        icon: "plus"
        tip: "Add a panel"
        onClicked: tabs.add()
    }

    // The tab of the panel showing, or null: where a region key brings the keyboard to the column.
    function currentTab() {
        for (var i = 0; i < panels.length; i++) {
            if (panels[i].key === current)
                return list.itemAt(i)
        }
        return list.count > 0 ? list.itemAt(0) : null
    }

    // For checks: where each tab and its close mark are, in the bar's pixels, and the drag in progress.
    function facts() {
        // A window that is not shown draws no frame, and a Row places its children when one is drawn.
        row.forceLayout()
        var out = []
        for (var i = 0; i < panels.length; i++) {
            var tab = list.itemAt(i)
            if (!tab)
                continue
            var at = tab.mapToItem(tabs, 0, 0)
            out.push({ key: panels[i].key, x: at.x, width: tab.width, closeX: at.x + tab.width - 6 - closeBox / 2,
                       closeShown: tab.closeShown, on: tab.on, label: tab.showLabel, news: tab.modelData.news === true, dim: tab.modelData.dim === true })
        }
        return { tabs: out, height: height, dragFrom: dragFrom, dragTo: dragTo, holding: holding, add: { x: plus.x + plus.width / 2, width: plus.width } }
    }
}
