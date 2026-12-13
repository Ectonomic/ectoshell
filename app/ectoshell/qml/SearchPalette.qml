import QtQuick
import QtQuick.Window
import QtQuick.Effects

// The search (the mock's palette): one field over the window's shells, the commands that have been run in the one
// showing and the column's panels. Ctrl Shift P or a press on the title bar's box opens it; typing narrows the list to what holds
// the letters, with those letters marked; Up and Down move; Enter goes; Escape, or a press outside, closes it.
//
// Only what the window knows is listed: this window's shells, the commands run in the one showing (the Processes
// panel's runs, and the commands Claude Code's hooks reported), and the panels in the column. A group with nothing
// in it is not drawn. Other windows' shells, and opening one beside this one (Ctrl Enter), are not built.
Item {
    id: finder
    // The window's shells, in the rail's order: a list of {sid, name, status}, with Claude Code's state as the rail
    // shows it (none, idle, working, waiting, done, failed). And the sid of the one showing.
    property var shells: []
    property string shownShell: ""
    // The showing shell's runs, as ProcessesPanel has them: a list of {command, startedMs, ...}.
    property var runList: []
    // The shell commands Claude Code reported, oldest first: a list of {command, description}.
    property var claudeCommands: []
    // The panels in the column: a list of {key, icon, name}.
    property var panels: []

    property bool shown: false
    readonly property string query: field.text
    // What was chosen. The search closes first, so a handler may put the keyboard where it wants it.
    signal pickedShell(string sid)
    signal pickedCommand(string text)
    signal pickedPanel(string key)

    visible: shown
    // The time the list's "ago" is counted from, kept current while the search is open.
    property double now: Date.now()
    Timer { interval: 1000; running: finder.shown; repeat: true; onTriggered: finder.now = Date.now() }

    // The item that had the keyboard before the search opened, so Escape puts it back.
    property Item returnTo: null
    function open() {
        if (shown)
            return
        returnTo = Window.window ? Window.window.activeFocusItem : null
        now = Date.now()
        field.text = ""
        hotKey = ""
        shown = true
        field.forceActiveFocus()
    }
    function close() {
        if (!shown)
            return
        shown = false
        field.text = ""
        if (returnTo)
            returnTo.forceActiveFocus()
        returnTo = null
    }
    Shortcut {
        sequence: "Ctrl+Shift+P"
        onActivated: finder.shown ? finder.close() : finder.open()
    }

    // Every thing that can be listed, in the order of its group: {group, key, kind, label, ...}.
    readonly property var entries: {
        var out = []
        for (var n = 0; n < shells.length; n++) {
            if (shells[n].name !== "")
                out.push({ group: "Shells", key: "shell:" + shells[n].sid, kind: "shell", sid: shells[n].sid, label: shells[n].name, status: shells[n].status })
        }
        var seen = {}
        var commands = []
        var runs = runList.slice().sort((a, b) => b.startedMs - a.startedMs)
        for (var i = 0; i < runs.length; i++) {
            var text = (runs[i].command || "").trim()
            if (text !== "" && !seen[text]) {
                seen[text] = true
                commands.push({ text: text, atMs: runs[i].startedMs })
            }
        }
        // Commands Claude ran that were over before the runs were last read have no time.
        for (var j = claudeCommands.length - 1; j >= 0; j--) {
            var said = (claudeCommands[j].command || "").trim()
            if (said !== "" && !seen[said]) {
                seen[said] = true
                commands.push({ text: said, atMs: 0 })
            }
        }
        for (var k = 0; k < Math.min(commands.length, 40); k++)
            out.push({ group: "Commands you have run", key: "command:" + commands[k].text, kind: "command", label: commands[k].text.replace(/\s*\n\s*/g, " "),
                       text: commands[k].text, atMs: commands[k].atMs })
        var shownKeys = []
        for (var p = 0; p < panels.length; p++) {
            shownKeys.push(panels[p].key)
            out.push({ group: "Panels", key: "panel:" + panels[p].key, kind: "panel", label: panels[p].name, icon: panels[p].icon, panel: panels[p].key })
        }
        // Processes can always be asked for by name, so it is listed even when the person has closed its tab.
        if (shownKeys.indexOf("processes") < 0)
            out.push({ group: "Panels", key: "panel:processes", kind: "panel", label: "Processes", icon: "activity", panel: "processes" })
        return out
    }

    function escaped(text) {
        return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }
    // The rows to draw: a heading for each group that has anything, then its entries. An entry that holds the
    // typed letters (in any case) carries the label in three parts, the middle one being the match.
    readonly property var rows: {
        var q = query.trim().toLowerCase()
        var out = []
        var group = ""
        for (var i = 0; i < entries.length; i++) {
            var e = entries[i]
            var at = q === "" ? -1 : e.label.toLowerCase().indexOf(q)
            if (q !== "" && at < 0)
                continue
            if (e.group !== group) {
                group = e.group
                out.push({ head: true, text: group, key: "" })
            }
            var row = Object.assign({ head: false }, e)
            row.styled = at < 0 ? escaped(e.label)
                : escaped(e.label.slice(0, at)) + "<b>" + escaped(e.label.slice(at, at + q.length)) + "</b>" + escaped(e.label.slice(at + q.length))
            row.hit = at < 0 ? "" : e.label.slice(at, at + q.length)
            out.push(row)
        }
        return out
    }

    // The chosen row is kept by its key, so a list that changes while open (a command finishes) leaves it where it
    // was; when it is gone, the first row is chosen.
    property string hotKey: ""
    readonly property int hot: {
        var first = -1
        for (var i = 0; i < rows.length; i++) {
            if (rows[i].head)
                continue
            if (first < 0)
                first = i
            if (rows[i].key === hotKey)
                return i
        }
        return first
    }
    function move(delta) {
        var items = []
        for (var i = 0; i < rows.length; i++)
            if (!rows[i].head)
                items.push(i)
        if (items.length === 0)
            return
        var at = items.indexOf(hot)
        var to = items[(at + delta + items.length) % items.length]
        hotKey = rows[to].key
        // The first row is shown with its heading above it.
        if (to === items[0])
            list.positionViewAtBeginning()
        else
            list.positionViewAtIndex(to, ListView.Contain)
    }
    function go() {
        if (hot < 0 || rows.length === 0)
            return
        var row = rows[hot]
        close()
        if (row.kind === "shell")
            pickedShell(row.sid)
        else if (row.kind === "command")
            pickedCommand(row.text)
        else if (row.kind === "panel")
            pickedPanel(row.panel)
    }
    // A key pressed in the field. Returns whether the search used it.
    function handleKey(key, modifiers) {
        if (key === Qt.Key_Escape) {
            close()
            return true
        }
        if (key === Qt.Key_Up || key === Qt.Key_Down) {
            move(key === Qt.Key_Up ? -1 : 1)
            return true
        }
        // Tab stays inside the search while it is open: the window's controls behind it are not reached.
        if (key === Qt.Key_Tab || key === Qt.Key_Backtab)
            return true
        if (key === Qt.Key_Return || key === Qt.Key_Enter) {
            // Control with Enter would open the shell beside this one: not built, so it does nothing.
            if (!(modifiers & Qt.ControlModifier))
                go()
            return true
        }
        return false
    }

    // For the checks (TestDriver.qml): one step of what a person does, and what the search shows.
    function step(s) {
        if (s.open)
            open()
        if (s.type !== undefined)
            field.text = s.type
        if (s.key !== undefined)
            handleKey(s.key, s.mods || 0)
        if (s.go)
            go()
        if (s.close)
            close()
    }
    function facts() {
        return {
            shown: shown, query: query, hot: hot >= 0 && hot < rows.length ? rows[hot].key : "",
            rows: rows.map(r => r.head ? { head: r.text } : {
                key: r.key, label: r.label, hit: r.hit, word: r.kind === "shell" ? Status.look(r.status).word : "",
                right: rightText(r), hot: r.key === (hot >= 0 && hot < rows.length ? rows[hot].key : "") })
        }
    }
    // The words at a row's right end: where a shell is, when a command was run.
    function rightText(row) {
        if (row.kind === "shell")
            return "This desktop"
        if (row.kind === "command" && row.atMs > 0)
            return Status.ago(now - row.atMs)
        return ""
    }

    // A press anywhere else closes the search.
    MouseArea {
        property bool pointerOnly: true
        anchors.fill: parent
        enabled: finder.shown
        onPressed: finder.close()
    }

    Item {
        id: frame
        width: Math.min(Theme.paletteWidth, finder.width - 32)
        height: box.height
        x: (finder.width - width) / 2
        y: Theme.barHeight + 8

        // The shadow, drawn under the box: a copy of its shape, lifted and blurred.
        Rectangle {
            id: shadowShape
            anchors.fill: parent
            radius: Theme.radiusRow
            color: "black"
            layer.enabled: true
            visible: false
        }
        MultiEffect {
            anchors.fill: shadowShape
            source: shadowShape
            shadowEnabled: true
            shadowColor: Theme.shadow
            shadowBlur: 1.0
            shadowVerticalOffset: 12
            shadowScale: 0.96
        }

        Rectangle {
            id: box
            width: parent.width
            height: fieldRow.height + list.height + foot.height
            radius: Theme.radiusRow
            color: Theme.pop
            border { width: 1; color: Theme.popEdge }

            // A press on the box that no row or field takes does nothing, and does not reach the backdrop.
            MouseArea { anchors.fill: parent }

            // The field.
            Item {
                id: fieldRow
                width: parent.width
                height: 44
                Icon {
                    id: searchIcon
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    name: "search"
                    size: 16
                    color: Theme.fgSubtle
                }
                TextInput {
                    id: field
                    anchors { left: searchIcon.right; leftMargin: 10; right: esc.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    color: Theme.fg
                    font { family: Theme.sans; pixelSize: Theme.textRow }
                    selectByMouse: true
                    clip: true
                    cursorDelegate: Caret { owner: field }
                    Keys.onPressed: (event) => { event.accepted = finder.handleKey(event.key, event.modifiers) }
                    Text {
                        visible: field.text === "" && field.preeditText === ""
                        text: "Search shells, commands and panels"
                        color: Theme.fgSubtle
                        font: field.font
                    }
                }
                Text {
                    id: esc
                    anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    text: "Esc"
                    color: Theme.fgSubtle
                    font { family: Theme.mono; pixelSize: Theme.textSmall; weight: Font.Medium }
                }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 1
                    color: Theme.hair
                }
            }

            // The rows.
            ListView {
                id: list
                anchors { top: fieldRow.bottom; left: parent.left; right: parent.right }
                readonly property int most: Math.max(120, finder.height - frame.y - fieldRow.height - foot.height - 24)
                height: Math.min(contentHeight, most)
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                model: finder.rows
                delegate: Item {
                    id: line
                    required property var modelData
                    readonly property bool head: modelData.head
                    readonly property bool on: !head && modelData.key === (finder.hot >= 0 && finder.hot < finder.rows.length ? finder.rows[finder.hot].key : "")
                    readonly property bool shell: modelData.kind === "shell"
                    readonly property bool command: modelData.kind === "command"
                    readonly property var look: shell ? Status.look(modelData.status) : null
                    width: list.width
                    height: head ? 32 : 34

                    Text {
                        visible: line.head
                        x: 14
                        y: 10
                        height: 18
                        verticalAlignment: Text.AlignVCenter
                        text: line.modelData.text || ""
                        color: Theme.fgSubtle
                        font { family: Theme.sans; pixelSize: Theme.textSmall }
                    }

                    Rectangle {
                        visible: !line.head
                        x: 6
                        width: parent.width - 12
                        height: 34
                        radius: Theme.radiusControl
                        color: line.on ? Theme.panelPick : "transparent"
                        opacity: rowPress.pressed ? 0.8 : 1

                        Icon {
                            id: lead
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            name: line.shell ? line.look.icon : (line.command ? "terminal" : (line.modelData.icon || ""))
                            size: 14
                            color: line.shell ? line.look.color : Theme.fgSubtle
                            spin: line.shell && line.look.spin
                        }
                        // The words at the right end: where a shell is or when a command ran, and the key that
                        // goes on the chosen row.
                        Row {
                            id: tail
                            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            spacing: 6
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: finder.rightText(line.modelData)
                                visible: text !== ""
                                color: Theme.fgSubtle
                                font { family: Theme.sans; pixelSize: Theme.textSmall }
                            }
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: line.on
                                name: "corner-down-left"
                                size: 12
                                stroke: 2
                                color: Theme.fgSubtle
                            }
                        }
                        // The label, then for a shell its state's word right after it (the mock's .m).
                        Text {
                            id: label
                            anchors { left: lead.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                            readonly property real room: tail.x - 10 - x - (line.shell ? word.implicitWidth + 10 : 0)
                            width: Math.min(implicitWidth, room)
                            textFormat: Text.StyledText
                            text: line.modelData.styled || ""
                            elide: Text.ElideRight
                            color: Theme.fg
                            font { family: line.command ? Theme.mono : Theme.sans; pixelSize: Theme.textUi }
                        }
                        Text {
                            id: word
                            visible: line.shell
                            anchors { left: label.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                            text: line.look ? line.look.word : ""
                            color: line.look ? line.look.color : Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: Theme.textSmall }
                        }
                        MouseArea {
                            id: rowPress
                            property bool pointerOnly: true
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            // The pointer chooses a row by moving, never by a list sliding under it.
                            onPositionChanged: finder.hotKey = line.modelData.key
                            onClicked: { finder.hotKey = line.modelData.key; finder.go() }
                        }
                    }
                }
            }

            // The foot: the keys that work here.
            Item {
                id: foot
                anchors { top: list.bottom; left: parent.left; right: parent.right }
                height: 40
                Rectangle {
                    y: 6
                    width: parent.width
                    height: 1
                    color: Theme.hair
                }
                Row {
                    x: 14
                    y: 6
                    height: 34
                    spacing: 14
                    Repeater {
                        model: [ { "keys": "↑ ↓", "does": "move" }, { "keys": "↵", "does": "go" } ]
                        Row {
                            required property var modelData
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: parent.modelData.keys
                                color: Theme.fgSubtle
                                font { family: Theme.mono; pixelSize: Theme.textSmall; weight: Font.Medium }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: parent.modelData.does
                                color: Theme.fgSubtle
                                font { family: Theme.sans; pixelSize: Theme.textSmall }
                            }
                        }
                    }
                }
            }
        }
    }
}
