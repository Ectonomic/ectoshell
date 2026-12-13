import QtQuick

// The main window's title bar: the window's own bar (WindowBar.qml: the mark and the name, minimize, maximize and
// close, dragging to move) with what only this window has: the button that folds the Shells rail beside the name, the
// search box in the middle, and at the right the button that folds the shell's column (the mock's titlebar()).
WindowBar {
    id: bar
    title: "Ectoshell"
    signal toggleRail()
    signal toggleColumn()
    // Whether the rail and the column are open, so each button names what it will do.
    property bool railOpen: true
    property bool columnOpen: true
    // The session in view, named here with its status while the rail is folded (the mock's .tsess); null while the
    // rail is open. It is the session as the rail's row describes it (see SessionRow.qml).
    property var session: null
    // A press on the search box (the search opens; see SearchPalette.qml).
    signal openSearch()

    IconButton {
        id: railButton
        anchors { left: bar.nameItem.right; leftMargin: 8 + 4; verticalCenter: parent.verticalCenter }
        icon: "panel-left"
        tip: bar.railOpen ? "Fold the shells" : "Show the shells"
        glyph: 14
        stroke: Theme.strokeThin
        color: Theme.titleFgMuted
        hoverColor: Theme.titleFgMuted
        hoverBackground: Theme.titleHover
        onClicked: bar.toggleRail()
    }

    Row {
        id: here
        readonly property var look: Status.look(bar.session ? bar.session.status : "none")
        property double now: Date.now()
        visible: bar.session !== null
        anchors { left: railButton.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
        spacing: 7
        Timer { interval: 1000; running: here.visible; repeat: true; onTriggered: here.now = Date.now() }
        Icon { anchors.verticalCenter: parent.verticalCenter; name: here.look.icon; size: 14; color: here.look.color; spin: here.look.spin && here.visible }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            id: sessionName
            // The name gives way first: it is cut short where the search (the box, or the glyph a narrow bar has) begins.
            width: Math.min(implicitWidth, Math.max(40, (find.visible ? find.x : findGlyph.x) - here.x - 14 - 7 * 3 - word.width - since.width - 16))
            elide: Text.ElideRight
            text: bar.session ? bar.session.name : ""
            color: Theme.titleFg
            font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.Medium }
        }
        Text {
            id: word
            anchors.verticalCenter: parent.verticalCenter
            text: bar.session && bar.session.word ? bar.session.word : here.look.word
            color: here.look.color
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }
        Text {
            id: since
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: -3
            visible: bar.session !== null && bar.session.since > 0 && bar.session.status !== "none"
            text: "· " + Status.short(here.now - (bar.session ? bar.session.since : 0))
            color: Theme.titleFgSubtle
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }
    }

    // The search box (the mock's .find): centered in the bar, 440 pixels wide, and narrower where what stands on
    // either side leaves less room: the fold button, and after it the session's name while the rail is folded (up to
    // `nameRoom` of it). Where the bar is too narrow for a box that still reads (`boxLeast`), the search is a glyph
    // beside the column's button. A press on either opens the search; Ctrl Shift P does the same.
    readonly property int boxLeast: 280
    readonly property int nameRoom: 180
    readonly property real leftEnd: here.visible
        ? here.x + 14 + 7 * 3 + Math.min(sessionName.implicitWidth, nameRoom) + word.width + (since.visible ? since.width : 0)
        : railButton.x + railButton.width
    Rectangle {
        id: find
        readonly property real room: 2 * Math.min(parent.width / 2 - bar.leftEnd, columnButton.x - parent.width / 2) - 2 * Theme.gutter
        width: Math.min(440, Math.max(0, room))
        height: Theme.controlBox
        x: (parent.width - width) / 2
        y: 6
        visible: room >= bar.boxLeast
        radius: Theme.radiusControl
        // Tab reaches it; Space and Enter open the search.
        activeFocusOnTab: true
        readonly property string tip: "Search"
        Keys.onPressed: (event) => Keyboard.activate(event, find, () => bar.openSearch())
        FocusRing { }
        color: findPress.pressed ? Theme.titleBg : (findPress.containsMouse ? Theme.titleHover : Theme.titleField)
        border { width: 1; color: Theme.titleBorder }
        Icon {
            id: findIcon
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            name: "search"
            size: 14
            color: Theme.titleFgSubtle
        }
        Text {
            id: hint
            anchors { left: findIcon.right; leftMargin: 8; right: keys.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: "Search shells, commands and panels"
            elide: Text.ElideRight
            color: Theme.titleFgSubtle
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }
        Text {
            id: keys
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: "Ctrl Shift P"
            color: Theme.titleFgSubtle
            font { family: Theme.mono; pixelSize: Theme.textSmall; weight: Font.Medium }
        }
        MouseArea {
            id: findPress
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: bar.openSearch()
        }
    }

    IconButton {
        id: findGlyph
        visible: !find.visible
        anchors { right: columnButton.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
        icon: "search"
        tip: "Search"
        tipKeys: "Ctrl Shift P"
        glyph: 14
        stroke: Theme.strokeThin
        color: Theme.titleFgMuted
        hoverColor: Theme.titleFgMuted
        hoverBackground: Theme.titleHover
        onClicked: bar.openSearch()
    }
    // For a check: which form the search has and where it and the session's name stand, in the bar's pixels.
    function searchFacts() {
        return { width: width, box: find.visible, boxAt: [find.x, find.x + find.width], glyph: findGlyph.visible,
                 glyphAt: [findGlyph.x, findGlyph.x + findGlyph.width], columnAt: columnButton.x, foldEnd: railButton.x + railButton.width,
                 named: here.visible, nameAt: [here.x, here.x + here.width], nameShown: sessionName.width, nameWhole: sessionName.implicitWidth }
    }

    IconButton {
        id: columnButton
        anchors { right: parent.right; rightMargin: bar.controlsWidth + 4 + 6; verticalCenter: parent.verticalCenter }
        icon: "panel-right"
        tip: bar.columnOpen ? "Fold the side panels" : "Show the side panels"
        glyph: 14
        stroke: Theme.strokeThin
        color: Theme.titleFgMuted
        hoverColor: Theme.titleFgMuted
        hoverBackground: Theme.titleHover
        onClicked: bar.toggleColumn()
    }
}
