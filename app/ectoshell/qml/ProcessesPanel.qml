import QtQuick

// The Processes panel (the mock's procs): what the session is running, and what it ran. Each run is a card: its
// command, who started it and when, what runs under it, the last lines of its output, and Stop.
Item {
    id: panel
    // The session's runs, oldest first: a list of {id, command, what, byClaude, startedMs, endedMs, under, tail}.
    property var runs: []
    signal stop(string id)
    // Run a finished command again. Offered only while the session can take a command (`canRun`).
    signal again(string command)
    property bool canRun: false
    // How the shell's own commands ended, newest last: a list of {command, code, atMs}, from the shell's blocks.
    property var ends: []

    // The exit code of a finished run, or -1 where it is not known. Known for a command the person ran at the
    // shell that is a block by itself: the block's command is the run's, and the two ended within three seconds.
    function codeOf(run) {
        if (run.endedMs === 0 || run.byClaude)
            return -1
        for (var i = ends.length - 1; i >= 0; i--) {
            if (ends[i].command === run.command.trim() && Math.abs(ends[i].atMs - run.endedMs) < 3000)
                return ends[i].code
        }
        return -1
    }
    // The runs the panel's Stop button ended, by id: they were stopped, whatever code the shell then reports.
    property var stoppedHere: ({})
    function stopRun(id) {
        var kept = Object.assign({}, stoppedHere)
        kept[id] = true
        stoppedHere = kept
        stop(id)
    }
    // How a finished run ended: its key, its icon and color, and the word that says so, which is never the color
    // alone. A command that ended with a status of 1 to 127 failed; one ended by a signal (Ctrl C, or Stop) has a
    // status of 128 and over and was stopped, and so has one this panel's Stop ended; one with no status known (a
    // command Claude ran) is told as ended, with no mark of success.
    function stateOf(run) {
        if (run.endedMs === 0)
            return { key: "running", icon: "loader-circle", color: Theme.info, word: "" }
        var code = codeOf(run)
        if (code === 130 && !stoppedHere[run.id])
            return { key: "stopped", icon: "square", color: Theme.fgMuted, word: "Interrupted" }
        if (stoppedHere[run.id] || code >= 128)
            return { key: "stopped", icon: "square", color: Theme.fgMuted, word: "Stopped" }
        if (code > 0)
            return { key: "failed", icon: "x", color: Theme.error, word: "Failed (exit " + code + ")" }
        if (code === 0)
            return { key: "done", icon: "check", color: Theme.fgSubtle, word: "" }
        return { key: "ended", icon: "circle", color: Theme.fgSubtle, word: "Ended" }
    }
    function facts() {
        return { finished: finished.map(r => ({ command: r.command, code: codeOf(r), words: meta(r), tookMs: r.endedMs - r.startedMs, state: stateOf(r).key, icon: stateOf(r).icon, word: stateOf(r).word })),
                 running: running.map(r => r.command) }
    }

    // "all" or "running".
    property string show: "all"
    property double now: Date.now()
    Timer { interval: 1000; running: panel.visible; repeat: true; triggeredOnStart: true; onTriggered: panel.now = Date.now() }

    // Newest first within each group.
    readonly property var running: runs.filter(r => r.endedMs === 0).reverse()
    readonly property var finished: runs.filter(r => r.endedMs !== 0).sort((a, b) => b.endedMs - a.endedMs)
    readonly property var newest: runs.length ? runs.reduce((a, b) => (b.startedMs > a.startedMs ? b : a)) : null

    // The program a command starts with, without its folders.
    function program(command) { return command.trim().split(/\s+/)[0].split("/").pop() }
    function meta(run) {
        if (run.endedMs !== 0) {
            var word = stateOf(run).word
            return (word !== "" ? word + " · took " : "Took ") + Words.span(run.endedMs - run.startedMs) + " · " + Words.span(now - run.endedMs) + " ago"
        }
        var text = "Started by " + (run.byClaude ? "Claude" : "you") + " " + Words.span(now - run.startedMs) + " ago"
        if (run.under.length === 1)
            text += " · " + Words.capital(run.under[0]) + " under this command"
        else if (run.under.length > 1)
            text += " · " + Words.capital(run.under[0]) + " and " + (run.under.length - 1) + " more under this command"
        return text
    }

    // The tool row: which runs to show, and how many there are.
    Item {
        id: tool
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.barHeight
        Segmented {
            x: 6
            anchors.verticalCenter: parent.verticalCenter
            choices: [ { "key": "running", "name": "Running" }, { "key": "all", "name": "All" } ]
            current: panel.show
            onPicked: (key) => panel.show = key
        }
        Text {
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            text: panel.running.length + " running, " + panel.finished.length + " finished"
            color: Theme.fgSubtle
            font { family: Theme.sans; pixelSize: 12 }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 1
            color: Theme.panelRule
        }
    }

    Flickable {
        id: view
        anchors { left: parent.left; right: parent.right; top: tool.bottom; bottom: foot.top }
        contentHeight: groups.height + 16
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Text {
            visible: panel.runs.length === 0 || (panel.show === "running" && panel.running.length === 0)
            x: 18
            y: 18
            text: "Nothing is running in this shell."
            color: Theme.fgSubtle
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }

        Column {
            id: groups
            x: 16
            width: parent.width - 32
            Repeater {
                model: [ { "name": "Running", "runs": panel.running, "shown": true },
                         { "name": "Finished", "runs": panel.finished, "shown": panel.show === "all" } ]
                Column {
                    id: group
                    required property var modelData
                    visible: modelData.shown && modelData.runs.length > 0
                    width: groups.width
                    Item {
                        width: parent.width
                        height: 18 + 14 + 10
                        Text {
                            x: 2
                            y: 18
                            text: group.modelData.name
                            color: Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: Theme.textCaps; weight: Font.DemiBold; letterSpacing: 0.9; capitalization: Font.AllUppercase }
                        }
                    }
                    Repeater {
                        model: group.modelData.runs
                        Item {
                            id: row
                            required property var modelData
                            readonly property bool live: modelData.endedMs === 0
                            width: group.width
                            height: card.height + 10
                            Rectangle {
                                id: card
                                width: parent.width
                                height: head.height + (log.visible ? log.height : 0)
                                radius: Theme.radiusRow
                                color: Theme.pop
                                Item {
                                    id: head
                                    width: parent.width
                                    height: Math.max(words.height, Theme.controlBox) + 26
                                    Icon {
                                        x: 14
                                        y: 13 + 3
                                        readonly property var look: panel.stateOf(row.modelData)
                                        name: look.icon
                                        size: 14
                                        spin: row.live
                                        color: look.color
                                    }
                                    Column {
                                        id: words
                                        x: 14 + 14 + 11
                                        y: 13
                                        width: parent.width - x - 11 - action.width - 12
                                        Text {
                                            width: parent.width
                                            text: row.modelData.command
                                            wrapMode: Text.WrapAnywhere
                                            maximumLineCount: 4
                                            elide: Text.ElideRight
                                            color: Theme.fg
                                            lineHeight: 20
                                            lineHeightMode: Text.FixedHeight
                                            font { family: Theme.mono; pixelSize: Theme.textUi; weight: Font.Medium }
                                        }
                                        // Claude's own words for what the command does.
                                        Text {
                                            visible: row.modelData.what !== ""
                                            width: parent.width
                                            topPadding: 3
                                            text: row.modelData.what
                                            wrapMode: Text.Wrap
                                            color: Theme.fgMuted
                                            lineHeight: 18
                                            lineHeightMode: Text.FixedHeight
                                            font { family: Theme.sans; pixelSize: Theme.textUi }
                                        }
                                        Text {
                                            width: parent.width
                                            topPadding: 3
                                            text: panel.meta(row.modelData)
                                            wrapMode: Text.Wrap
                                            color: Theme.fgSubtle
                                            lineHeight: 18
                                            lineHeightMode: Text.FixedHeight
                                            font { family: Theme.sans; pixelSize: Theme.textUi }
                                        }
                                    }
                                    Button {
                                        id: action
                                        visible: row.live || panel.canRun
                                        anchors { right: parent.right; rightMargin: 12 }
                                        y: 13
                                        text: row.live ? "Stop" : "Run again"
                                        onClicked: row.live ? panel.stopRun(row.modelData.id) : panel.again(row.modelData.command)
                                    }
                                }
                                // The last lines of its output.
                                Item {
                                    id: log
                                    visible: row.modelData.tail.length > 0
                                    anchors.top: head.bottom
                                    width: parent.width
                                    height: lines.height + 22
                                    Rectangle { width: parent.width; height: 1; color: Theme.hair }
                                    Text {
                                        id: lines
                                        x: 39
                                        y: 10
                                        width: parent.width - 39 - 14
                                        text: row.modelData.tail.join("\n")
                                        wrapMode: Text.WrapAnywhere
                                        color: Theme.fgMuted
                                        lineHeight: 20
                                        lineHeightMode: Text.FixedHeight
                                        font { family: Theme.mono; pixelSize: Theme.textUi }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // The foot: the newest thing that happened here.
    PanelFoot {
        id: foot
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        icon: "activity"
        news: panel.newest
            ? "<font color='" + Theme.fgMuted + "'><b>" + (panel.newest.byClaude ? "Claude" : "You") + "</b></font> started "
              + Words.plain(panel.program(panel.newest.command)) + " " + Words.span(panel.now - panel.newest.startedMs) + " ago"
            : ""
        note: "This shell only"
    }
}
