import QtQuick

// The Shells rail (the mock's rail()): the heading with the button that starts a shell, the window's shells as rows
// (the one showing is a fill) with the showing one's subagents under its row, and at the bottom the machine's
// readings. Other windows' shells are not listed here. The plan's limits have a panel of their own in the column
// (UsagePanel.qml).
Rectangle {
    id: rail
    // The window's shells (each a SessionView) in the order they are listed, and the place of the one showing. A row
    // reads its shell's description as it changes (see SessionRow.qml).
    property var shells: []
    property int at: 0
    signal pick(int index)
    signal newShell()
    // The plus was pressed: the window shows what can be started. (The button itself, for the menu's place.)
    signal plusPressed(Item button)
    signal closeShell(int index)
    // The secondary button on a shell's row: the row's item and the place pressed in its pixels.
    signal rowMenu(int index, Item row, real x, real y)
    // The request on a shell's row was answered there.
    signal answerShell(int index, bool allow)
    // The showing shell's subagents, oldest first: a list of {id, kind, asked, running, started_ms, ended_ms}. And the
    // id of the one whose work the main column shows ("" for none).
    property var agents: []
    property string pickedAgent: ""
    // A press on a subagent: show its work, or go back to the shell when it is the one showing.
    signal pickAgent(string id)
    property real cpu: 0
    property real ram: 0
    // The graphics card's readings, drawn only on a machine that offers them.
    property real gpu: 0
    property real vram: 0
    property bool hasCard: false

    // For the shell's hover card (SessionCard.qml): the row the pointer is on, and which shell it is (-1 for none). A
    // check holds the pointer on the row of the shell showing, `shownRow`.
    property Item hoverRow: null
    property int hoverAt: -1
    property Item shownRow: null
    // The rows, by place in the list, for a check.
    property var rowItems: ({})

    color: Theme.panel
    // One clock for every row and the subagents, so they count time together.
    property double now: Date.now()
    Timer { interval: 1000; running: rail.visible; repeat: true; onTriggered: rail.now = Date.now() }
    // What the rail lists, for a check: the showing shell's name, status and message, and each row as drawn.
    // Which of the machine's readings to show (cpu, gpu, ram, vram), as the settings say.
    property var resourcesShown: ["cpu", "gpu", "ram", "vram"]
    signal openSettings()
    // The readings at the rail's foot, by name, for a check.
    function strips() {
        return { resources: machineStrip.readings.map(r => r.name) }
    }
    function facts() {
        var showing = shells.length > 0 && at < shells.length ? shells[at].row : {}
        var drawn = []
        for (var i = 0; i < shells.length; i++) {
            var row = rowItems[i]
            drawn.push({ name: shells[i].row.name || "", status: shells[i].row.status || "", message: shells[i].row.message || null,
                         on: i === at, asks: row ? row.asks : null, asksLong: row ? row.asksLong : false, y: row ? row.parent.y : 0, height: row ? row.height : 0, confirming: row ? row.confirming : false, closeWord: row ? row.closeWord : "", closeShows: row ? row.closeShows : false })
        }
        return { name: showing.name || "", status: showing.status || "", message: showing.message || null, rows: shells.length,
                 at: at, shells: drawn, x: x, width: width }
    }
    // For a check: the middle of a button of the request on a shell's row, in the window's pixels.
    function answerPlace(index, which) {
        var row = rowItems[index]
        return row ? row.mapToItem(null, row.answerPlace(which).x, row.answerPlace(which).y) : Qt.point(-1, -1)
    }
    // What a person's pointer does to a row, for a check: rest on it (or leave it), and press its close button.
    function hoverShell(index) {
        for (var i in rowItems)
            rowItems[i].testHover = parseInt(i) === index
    }
    // For a check: a press on the plus.
    function pressPlus() { plusPressed(plus) }
    function pressClose(index) {
        if (rowItems[index])
            rowItems[index].pressClose()
    }

    Text {
        id: head
        x: Theme.gutter
        height: Theme.barHeight
        verticalAlignment: Text.AlignVCenter
        text: "Shells"
        color: Theme.fg
        font { family: Theme.sans; pixelSize: Theme.textRow; weight: Font.DemiBold }
    }
    // The mock's .rail-head .end: the gear that opens the settings, and the button that starts a shell, in the
    // folder of the one showing.
    // (The gear is first here so that Tab goes through them in the order they stand in: gear, then plus.)
    IconButton {
        id: gear
        anchors { right: plus.left; rightMargin: 2; verticalCenter: head.verticalCenter }
        icon: "settings"
        tip: "Settings"
        onClicked: rail.openSettings()
    }
    IconButton {
        id: plus
        anchors { right: parent.right; rightMargin: 8; verticalCenter: head.verticalCenter }
        icon: "plus"
        tip: "New shell"
        tipKeys: "Ctrl Shift T"
        onClicked: rail.plusPressed(plus)
    }

    Flickable {
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: machineStrip.top; leftMargin: 8; rightMargin: 8 }
        contentHeight: rows.height + 14
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: rows
            width: parent.width

            Repeater {
                model: rail.shells
                Column {
                    id: shell
                    required property var modelData
                    required property int index
                    width: rows.width
                    bottomPadding: 4
                    SessionRow {
                        id: row
                        width: parent.width
                        s: shell.modelData.row
                        on: shell.index === rail.at
                        now: rail.now
                        onPicked: rail.pick(shell.index)
                        onCloseRequested: rail.closeShell(shell.index)
                        onMenuAsked: (x, y) => rail.rowMenu(shell.index, row, x, y)
                        onAnswered: (allow) => rail.answerShell(shell.index, allow)
                        onPointerOnChanged: {
                            if (pointerOn) {
                                rail.hoverRow = row
                                rail.hoverAt = shell.index
                            } else if (rail.hoverRow === row) {
                                rail.hoverAt = -1
                            }
                        }
                        onOnChanged: if (on) rail.shownRow = row
                        Component.onCompleted: {
                            rail.rowItems[shell.index] = row
                            if (on)
                                rail.shownRow = row
                        }
                        Component.onDestruction: {
                            if (rail.rowItems[shell.index] === row)
                                delete rail.rowItems[shell.index]
                            if (rail.hoverRow === row)
                                rail.hoverAt = -1
                        }
                    }
                    // The showing shell's subagents sit under its row.
                    Loader {
                        width: parent.width
                        // A loader that lets go of its item keeps the height it had, so the height follows the item.
                        height: item ? item.implicitHeight : 0
                        active: shell.index === rail.at && rail.agents.length > 0
                        sourceComponent: subagents
                    }
                }
            }
        }
    }

    Component {
        id: subagents
            // The session's subagents, under its row (the mock's subagents()): what each was asked to do, over its type
            // and how long it has run. A press shows its work in the main column.
            Column {
                id: subs
                visible: rail.agents.length > 0
                width: parent.width
                Item {
                    width: parent.width
                    height: 14 + 14 + 8
                    Text {
                        x: 12
                        y: 14
                        text: "Subagents"
                        color: Theme.fgSubtle
                        font { family: Theme.sans; pixelSize: Theme.textCaps; weight: Font.DemiBold; letterSpacing: 0.9; capitalization: Font.AllUppercase }
                    }
                }
                Repeater {
                    // The newest eight; a long run of them would push the readings off the rail.
                    model: rail.agents.slice(-8)
                    Rectangle {
                        id: sub
                        required property var modelData
                        readonly property bool on: modelData.id === rail.pickedAgent
                        width: subs.width
                        height: subWords.height + 19
                        radius: 8
                        color: on ? Theme.panelPick : (subPress.containsMouse ? Theme.panelHover : "transparent")
                        // A subagent's row: Tab reaches it, Space and Enter show its work (or put it away again).
                        activeFocusOnTab: true
                        Keys.onPressed: (event) => Keyboard.activate(event, sub, () => rail.pickAgent(sub.on ? "" : sub.modelData.id))
                        FocusRing { inset: 1 }
                        Icon {
                            x: 12
                            y: 9 + 3
                            name: sub.modelData.running ? "loader-circle" : "check"
                            size: 14
                            spin: sub.modelData.running
                            color: sub.modelData.running ? Theme.info : Theme.success
                        }
                        Column {
                            id: subWords
                            x: 12 + 14 + 10
                            y: 9
                            width: parent.width - x - 12
                            Text {
                                width: parent.width
                                text: sub.modelData.asked || sub.modelData.kind
                                elide: Text.ElideRight
                                maximumLineCount: 2
                                wrapMode: Text.Wrap
                                color: sub.on ? Theme.fg : Theme.fgMuted
                                lineHeight: 20
                                lineHeightMode: Text.FixedHeight
                                font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.Medium }
                            }
                            Text {
                                topPadding: 1
                                text: sub.modelData.kind + " \u00b7 " + Status.short((sub.modelData.running ? rail.now : sub.modelData.ended_ms) - sub.modelData.started_ms)
                                color: Theme.fgSubtle
                                lineHeight: 16
                                lineHeightMode: Text.FixedHeight
                                font { family: Theme.sans; pixelSize: 12 }
                            }
                        }
                        MouseArea {
                            id: subPress
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: rail.pickAgent(sub.on ? "" : sub.modelData.id)
                        }
                    }
                }
            }
    }

    // At the bottom: the machine's readings (the mock's order: CPU, GPU, RAM, VRAM).
    ReadingStrip {
        id: machineStrip
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        last: true
        // The readings the settings ask for, of those this machine has.
        readings: (rail.hasCard
            ? [ { "key": "cpu", "name": "CPU", "value": rail.cpu }, { "key": "gpu", "name": "GPU", "value": rail.gpu },
                { "key": "ram", "name": "RAM", "value": rail.ram }, { "key": "vram", "name": "VRAM", "value": rail.vram } ]
            : [ { "key": "cpu", "name": "CPU", "value": rail.cpu }, { "key": "ram", "name": "RAM", "value": rail.ram } ]
            ).filter(r => rail.resourcesShown.indexOf(r.key) >= 0)
        // The pointer resting on the readings shows the machine's card (see MachineCard.qml).
        HoverHandler { id: machineHover_ }
    }
    readonly property bool machineHover: machineHover_.hovered && machineStrip.visible
    readonly property alias machineReadings: machineStrip
}
