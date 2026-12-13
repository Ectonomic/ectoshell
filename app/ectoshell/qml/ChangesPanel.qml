import QtQuick

// The Changes panel (the mock's chg): each file Claude edits, with the lines before and after. A file is a card:
// its path, how many lines went in and out, when, then the changed lines with their neighbors.
Item {
    id: panel
    // The changed files of this turn and of the whole session: lists of {path, added, removed, created, deleted,
    // changed_ms, unreadable, more, lines: [{kind, old, new, text, mark_from, mark_to}]}.
    property var turn: []
    property var session: []
    // The session's folder; paths inside it are shown from there.
    property string folder: ""
    // "turn" or "session".
    property string scope: "turn"
    readonly property var files: scope === "turn" ? turn : session

    property double now: Date.now()
    Timer { interval: 1000; running: panel.visible; repeat: true; triggeredOnStart: true; onTriggered: panel.now = Date.now() }

    readonly property int added: files.reduce((n, f) => n + f.added, 0)
    readonly property int removed: files.reduce((n, f) => n + f.removed, 0)
    readonly property var newest: files.length ? files.reduce((a, b) => (b.changed_ms > a.changed_ms ? b : a)) : null

    // A path as shown: from the session's folder when it is inside it.
    function shown(path) {
        if (folder !== "" && path.indexOf(folder + "/") === 0)
            return path.slice(folder.length + 1)
        return path
    }
    function folderOf(path) { var p = shown(path); var at = p.lastIndexOf("/"); return at < 0 ? "" : p.slice(0, at + 1) }
    function nameOf(path) { var p = shown(path); return p.slice(p.lastIndexOf("/") + 1) }
    Item {
        id: tool
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.barHeight
        Segmented {
            x: 6
            anchors.verticalCenter: parent.verticalCenter
            choices: [ { "key": "turn", "name": "This turn" }, { "key": "session", "name": "Whole session" } ]
            current: panel.scope
            onPicked: (key) => panel.scope = key
        }
        Row {
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 8
            Text { text: Words.count(panel.files.length, "file"); color: Theme.fgSubtle; font { family: Theme.sans; pixelSize: 12 } }
            Text { visible: panel.files.length > 0; text: "+" + panel.added; color: Theme.success; font { family: Theme.sans; pixelSize: 12 } }
            Text { visible: panel.files.length > 0; text: "−" + panel.removed; color: Theme.error; font { family: Theme.sans; pixelSize: 12 } }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 1
            color: Theme.panelRule
        }
    }

    Flickable {
        anchors { left: parent.left; right: parent.right; top: tool.bottom; bottom: foot.top }
        contentHeight: cards.height + 32
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Text {
            visible: panel.files.length === 0
            x: 18
            y: 18
            text: panel.scope === "turn" ? "Claude has changed no files this turn." : "Claude has changed no files in this session."
            color: Theme.fgSubtle
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }

        Column {
            id: cards
            x: 16
            y: 16
            width: parent.width - 32
            spacing: 12
            Repeater {
                model: panel.files
                Rectangle {
                    id: file
                    required property var modelData
                    width: cards.width
                    height: head.height + body.height
                    radius: Theme.radiusRow
                    color: Theme.pop
                    clip: true

                    Item {
                        id: head
                        width: parent.width
                        height: 40
                        Icon { id: glyph; x: 14; anchors.verticalCenter: parent.verticalCenter; name: "file-diff"; size: 14; color: Theme.fgSubtle }
                        Text {
                            id: when
                            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                            text: Words.span(panel.now - file.modelData.changed_ms) + " ago"
                            color: Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: 12 }
                        }
                        Row {
                            anchors { left: glyph.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            spacing: 8
                            Text {
                                width: Math.min(implicitWidth, head.width - 14 - 14 - 8 - counts.width - 8 - when.width - 14 - 16)
                                elide: Text.ElideLeft
                                textFormat: Text.StyledText
                                text: Words.plain(panel.folderOf(file.modelData.path)) + "<font color='" + Theme.fg + "'>" + Words.plain(panel.nameOf(file.modelData.path)) + "</font>"
                                color: Theme.fgSubtle
                                font { family: Theme.mono; pixelSize: Theme.textUi }
                            }
                            Row {
                                id: counts
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8
                                Text { text: "+" + file.modelData.added; color: Theme.success; font { family: Theme.sans; pixelSize: 12 } }
                                Text { text: "−" + file.modelData.removed; color: Theme.error; font { family: Theme.sans; pixelSize: 12 } }
                            }
                        }
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hair }
                    }

                    Column {
                        id: body
                        anchors.top: head.bottom
                        width: parent.width
                        topPadding: 8
                        bottomPadding: 10
                        // A file whose text could not be compared.
                        Text {
                            visible: file.modelData.unreadable
                            x: 14
                            height: 20
                            verticalAlignment: Text.AlignVCenter
                            text: "Too large to compare, or not text."
                            color: Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: Theme.textUi }
                        }
                        DiffLines { width: body.width; lines: file.modelData.lines }
                        Text {
                            visible: file.modelData.more > 0
                            x: 90
                            height: 24
                            verticalAlignment: Text.AlignBottom
                            text: Words.count(file.modelData.more, "more line") + " not shown"
                            color: Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: 12 }
                        }
                    }
                }
            }
        }
    }

    PanelFoot {
        id: foot
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        icon: "file-diff"
        news: panel.newest
            ? "<font color='" + Theme.fgMuted + "'><b>Claude</b></font> changed " + Words.plain(panel.nameOf(panel.newest.path)) + " "
              + Words.span(panel.now - panel.newest.changed_ms) + " ago"
            : ""
        note: Words.count(panel.files.length, "file") + (panel.scope === "turn" ? " this turn" : " this session")
    }
}
