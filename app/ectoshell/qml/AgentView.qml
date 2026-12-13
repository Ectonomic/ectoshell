import QtQuick

// A subagent's work, in the session's main column (the mock's agent_term): what Claude asked it, what it wrote, the
// tools it used with the first lines each gave back, and its report. It is Ectoshell's own drawing, in the
// terminal's type: from the transcript Claude Code keeps for the subagent where there is one to read (`story`), and
// otherwise from what the hooks say (the tools alone). Watching only: nothing typed here reaches the subagent.
Rectangle {
    id: view
    // The subagent: {id, kind, asked, prompt, running, started_ms, ended_ms, steps: [{tool, what, done}], report,
    // transcript}.
    property var agent: null
    // Reads a transcript's story: a function from the file's path to JSON (see ClaudeSession.agentStory). The
    // story is a list of {kind ("said" or "tool"), text, tool, what, done, result, more_lines, failed}; it is read
    // again each second while the view shows, which costs a look at the file's size unless the file has grown.
    property var read: null
    property var story: []
    readonly property bool told: story.length > 0
    function reread() {
        var next = agent && agent.transcript && read ? JSON.parse(read(agent.transcript) || "[]") : []
        if (next.length !== story.length || JSON.stringify(next) !== JSON.stringify(story))
            story = next
    }
    onAgentChanged: reread()
    // Its report is its last words; where the story already ends with them they are not shown twice.
    readonly property bool reportTold: told && agent !== null && story[story.length - 1].kind === "said" && story[story.length - 1].text.trim() === agent.report.trim()
    readonly property int toolUses: told ? story.filter(p => p.kind === "tool").length : (agent ? agent.steps.length : 0)
    function facts() {
        return { told: told, parts: story.length, toolUses: toolUses, reportShown: report.visible, shown: story.map(p => p.kind === "said" ? ["said", p.text] : ["tool", p.tool, p.what, p.done, p.failed, p.result, p.more_lines]) }
    }
    // The session's name, for the head.
    property string sessionName: ""
    signal back()

    color: Theme.termBg
    property double now: Date.now()
    Timer { interval: 1000; running: view.visible; repeat: true; triggeredOnStart: true; onTriggered: { view.now = Date.now(); view.reread() } }

    Keys.onEscapePressed: view.back()
    onVisibleChanged: if (visible) forceActiveFocus()

    // The head: where this is, how long it has run, and the task's few words.
    Item {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 14 + 20 + 4 + 24 + 14
        Row {
            x: 20
            y: 14
            height: 20
            spacing: 8
            Text { anchors.verticalCenter: parent.verticalCenter; text: view.sessionName; color: Theme.termDim; font { family: Theme.sans; pixelSize: Theme.textUi } }
            Icon { anchors.verticalCenter: parent.verticalCenter; name: "chevron-right"; size: 12; color: Theme.fgSubtle }
            Text { anchors.verticalCenter: parent.verticalCenter; text: view.agent ? view.agent.kind : ""; color: Theme.termDim; font { family: Theme.sans; pixelSize: Theme.textUi } }
        }
        Text {
            anchors { right: parent.right; rightMargin: 20 }
            y: 14
            height: 20
            verticalAlignment: Text.AlignVCenter
            text: !view.agent ? "" : view.agent.running ? "Running for " + Words.span(view.now - view.agent.started_ms)
                : "Took " + Words.span(view.agent.ended_ms - view.agent.started_ms)
            color: Theme.termDim
            font { family: Theme.sans; pixelSize: 12 }
        }
        Text {
            x: 20
            y: 14 + 20 + 4
            width: parent.width - 40
            elide: Text.ElideRight
            text: view.agent ? (view.agent.asked || view.agent.kind) : ""
            color: Theme.fg
            font { family: Theme.mono; pixelSize: 14; weight: Font.Medium }
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.termLine }
    }

    Flickable {
        id: scroll
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: foot.top }
        contentHeight: body.height + 28
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // New steps keep the end in sight while the subagent runs.
        onContentHeightChanged: if (view.agent && view.agent.running) contentY = Math.max(0, contentHeight - height)

        Column {
            id: body
            x: 20
            y: 14
            width: parent.width - 40
            spacing: 0
            Text {
                visible: view.agent !== null && view.agent.prompt !== ""
                text: "Claude asked"
                color: Theme.termDim
                lineHeight: 22
                lineHeightMode: Text.FixedHeight
                font { family: Theme.mono; pixelSize: 14 }
            }
            Text {
                visible: view.agent !== null && view.agent.prompt !== ""
                width: parent.width
                text: view.agent ? view.agent.prompt : ""
                wrapMode: Text.Wrap
                color: Theme.termFg
                lineHeight: 22
                lineHeightMode: Text.FixedHeight
                bottomPadding: 22
                font { family: Theme.mono; pixelSize: 14 }
            }
            // The story from the subagent's transcript: its words, and each tool with what it gave back.
            Repeater {
                model: view.story
                Column {
                    id: part
                    required property var modelData
                    readonly property bool tool: modelData.kind === "tool"
                    readonly property string what: !tool ? "" : modelData.what.indexOf(modelData.tool + " ") === 0 ? modelData.what.slice(modelData.tool.length + 1)
                        : (modelData.what === modelData.tool ? "" : modelData.what)
                    // A tool that has not answered is in hand while the subagent runs; once it has stopped, nothing is.
                    readonly property bool inHand: tool && !modelData.done && view.agent !== null && view.agent.running
                    width: body.width
                    Text {
                        visible: !part.tool
                        width: parent.width
                        text: part.tool ? "" : part.modelData.text
                        textFormat: Text.MarkdownText
                        wrapMode: Text.Wrap
                        color: Theme.termFg
                        lineHeight: 22
                        lineHeightMode: Text.FixedHeight
                        topPadding: 11
                        bottomPadding: 11
                        font { family: Theme.mono; pixelSize: 14 }
                    }
                    Item {
                        visible: part.tool
                        width: parent.width
                        height: toolWords.height
                        Rectangle {
                            visible: !part.inHand && !part.modelData.failed
                            x: 1
                            y: 8
                            width: 7
                            height: 7
                            radius: 3.5
                            color: Theme.success
                        }
                        Icon { visible: !part.inHand && part.modelData.failed; x: -2; y: 4; name: "x"; size: 14; color: Theme.error }
                        Icon { visible: part.inHand; x: -2; y: 4; name: "loader-circle"; size: 14; spin: visible && view.visible; color: Theme.info }
                        Text {
                            id: toolWords
                            x: 20
                            width: parent.width - 20
                            textFormat: Text.StyledText
                            text: "<b>" + Words.plain(part.modelData.tool) + "</b>" + (part.what !== "" ? " <font color='" + Theme.termDim + "'>" + Words.plain(part.what) + "</font>" : "")
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            color: Theme.termFg
                            lineHeight: 22
                            lineHeightMode: Text.FixedHeight
                            font { family: Theme.mono; pixelSize: 14 }
                        }
                    }
                    // The first lines of what the tool gave back.
                    Text {
                        visible: part.tool && part.modelData.result !== ""
                        x: 20
                        width: parent.width - 20
                        text: part.tool ? part.modelData.result : ""
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAnywhere
                        maximumLineCount: 12
                        elide: Text.ElideRight
                        color: part.modelData.failed ? Theme.error : Theme.termDim
                        lineHeight: 22
                        lineHeightMode: Text.FixedHeight
                        font { family: Theme.mono; pixelSize: 14 }
                    }
                    Text {
                        visible: part.tool && part.modelData.more_lines > 0
                        x: 20
                        text: part.tool ? Words.count(part.modelData.more_lines, "more line") : ""
                        color: Theme.fgSubtle
                        lineHeight: 22
                        lineHeightMode: Text.FixedHeight
                        font { family: Theme.sans; pixelSize: 12 }
                    }
                }
            }
            // Without a transcript to read: the tools the hooks named.
            Repeater {
                model: view.agent && !view.told ? view.agent.steps : []
                Item {
                    id: step
                    required property var modelData
                    // What the step does, without the tool's own name said twice ("Read site.css", not "Read Read site.css").
                    readonly property string what: modelData.what.indexOf(modelData.tool + " ") === 0 ? modelData.what.slice(modelData.tool.length + 1)
                        : (modelData.what === modelData.tool ? "" : modelData.what)
                    width: body.width
                    height: words.height
                    // A dot for a finished step, a turning mark for the one in hand.
                    Rectangle {
                        visible: step.modelData.done
                        x: 1
                        y: 8
                        width: 7
                        height: 7
                        radius: 3.5
                        color: Theme.success
                    }
                    Icon { visible: !step.modelData.done; x: -2; y: 4; name: "loader-circle"; size: 14; spin: visible && view.visible; color: Theme.info }
                    Text {
                        id: words
                        x: 20
                        width: parent.width - 20
                        textFormat: Text.StyledText
                        text: "<b>" + Words.plain(step.modelData.tool) + "</b>" + (step.what !== "" ? " <font color='" + Theme.termDim + "'>" + Words.plain(step.what) + "</font>" : "")
                        wrapMode: Text.WrapAnywhere
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        color: Theme.termFg
                        lineHeight: 22
                        lineHeightMode: Text.FixedHeight
                        font { family: Theme.mono; pixelSize: 14 }
                    }
                }
            }
            Text {
                visible: view.agent !== null && view.agent.steps.length === 0 && !view.told && view.agent.running
                text: "Nothing yet."
                color: Theme.termDim
                lineHeight: 22
                lineHeightMode: Text.FixedHeight
                font { family: Theme.mono; pixelSize: 14 }
            }
            // Its report to Claude, once it has stopped.
            Text {
                id: report
                visible: view.agent !== null && view.agent.report !== "" && !view.reportTold
                width: parent.width
                topPadding: 22
                text: view.agent ? view.agent.report : ""
                textFormat: Text.MarkdownText
                wrapMode: Text.Wrap
                color: Theme.termFg
                lineHeight: 22
                lineHeightMode: Text.FixedHeight
                font { family: Theme.mono; pixelSize: 14 }
            }
        }
    }

    // The foot: what kind it is, how much it has done, and the way back.
    Item {
        id: foot
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.barHeight + 8
        Rectangle { width: parent.width; height: 1; color: Theme.termLine }
        Row {
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Tag { icon: "bot"; text: view.agent ? view.agent.kind : "" }
            Tag { icon: "wrench"; text: view.agent ? Words.count(view.toolUses, "tool use") : "" }
        }
        Row {
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 12
            Text { anchors.verticalCenter: parent.verticalCenter; text: "Watching only"; color: Theme.fgSubtle; font { family: Theme.sans; pixelSize: 12 } }
            Button { text: "Back to the shell"; keys: "Esc"; onClicked: view.back() }
        }
    }
}
