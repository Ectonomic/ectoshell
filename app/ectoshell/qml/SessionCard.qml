import QtQuick
import QtQuick.Effects

// The shell's hover card (the mock's card()): what the shell is doing in full, shown beside its row in the
// Shells rail after the pointer has rested on the row, and gone when the pointer leaves. It draws the session's
// name, its state and for how long, what it waits for, its tasks by name with the subagents at work under the one in
// hand, and a list of facts about where it is. What it waits for comes with its answers, as on the mock: Allow and
// Deny for a yes or no, with "Allow, and don't ask again" when Claude Code offers a rule, and Review in the shell
// for a request too long to read here, a question or a plan. A card that can be answered waits a moment after the
// pointer leaves its row, so the pointer can cross to it, and stays while the pointer is on it. Only what the
// window knows is drawn: the facts about a session on another desktop and messages between sessions are not.
Item {
    id: card
    // Claude Code's state in the session (ClaudeSession) and the session's own folder and git (Session).
    required property var claude
    required property var session
    property string sessionName: ""
    // How Claude Code's Remote Control stands for the session ("" for off).
    property string remote: ""
    // The names of the panels open in the column.
    property var panelNames: []
    // The row the card stands beside, and whether the pointer is on it.
    property Item row: null
    property bool hovering: false
    // A check holds the pointer on the row (TestDriver.qml).
    property bool testHover: false
    // When the shell began, given by the window; the card's own start until it is.
    property double startedMs: Date.now()

    // The request was answered here: yes or no, and whether the rule Claude Code offered is kept.
    signal answered(bool allow, bool remember)
    // Review in the shell: show the shell, whose writing box asks in full.
    signal reviewed()

    readonly property bool overCard: cardHover.hovered && shown
    readonly property bool pointerOn: hovering || overCard || testHover
    property bool shown: false
    // Whether the card has something to press.
    readonly property bool answerable: request !== null
    // A short rest of the pointer before the card appears. It goes the moment the pointer leaves, unless it can be
    // answered: then it waits a little for the pointer to reach it.
    onPointerOnChanged: {
        if (pointerOn) {
            leave.stop()
            if (!shown)
                rest.restart()
        } else {
            rest.stop()
            if (shown && answerable)
                leave.restart()
            else
                shown = false
        }
    }
    Timer { id: rest; interval: 450; onTriggered: card.shown = card.pointerOn }
    Timer { id: leave; interval: 350; onTriggered: card.shown = card.pointerOn }

    property double now: Date.now()
    Timer { interval: 1000; running: card.shown; repeat: true; onTriggered: card.now = Date.now() }
    onShownChanged: {
        if (!shown)
            return
        now = Date.now()
        // Beside the row, level with its top, kept inside the window.
        var at = row ? row.mapToItem(parent, row.width, 0) : Qt.point(0, 0)
        frame.x = at.x + 12
        frame.y = Math.max(8, Math.min(at.y, parent.height - frame.height - 12))
    }

    readonly property var look: Status.look(claude.status)
    readonly property bool atWork: claude.status === "working" || claude.status === "waiting" || claude.status === "done" || claude.status === "failed"
    // "for 2 minutes", once Claude Code's state has a time.
    readonly property string forText: atWork && claude.since > 0 ? "for " + Status.long(now - claude.since) : ""

    // What it waits for: who asks, and the words (a command is set in the terminal's type).
    readonly property var request: {
        if (claude.requestId <= 0)
            return null
        if (claude.requestKind === "question") {
            var asked = JSON.parse(claude.requestQuestions || "[]")
            return { who: asked.length > 1 ? "Claude has questions" : "Claude has a question", what: asked.length > 0 ? asked[0].question : "", mono: false }
        }
        if (claude.requestKind === "plan")
            return { who: "Claude has a plan", what: "", mono: false }
        return { who: claude.requestTool === "Bash" ? "Bash command" : claude.requestTool, what: claude.requestWhat, mono: true }
    }
    // The tasks by name: done, the one in hand (the first not done), and those to come.
    readonly property var taskRows: {
        var tasks = JSON.parse(claude.tasks || "[]")
        var inHand = false
        return tasks.map(t => {
            var state = t.done ? "done" : (!inHand ? "now" : "todo")
            if (!t.done)
                inHand = true
            return { subject: t.subject, state: state }
        })
    }
    // The subagents at work, shown under the task in hand.
    readonly property var agentRows: JSON.parse(claude.agents || "[]").filter(a => a.running).map(a => ({ kind: a.kind, asked: a.asked || "" }))
    // The facts about where the session is: only those that are known.
    readonly property var factRows: {
        var out = []
        if (session.folder !== "")
            out.push(["Folder", session.folder + (session.branch !== "" ? ", on " + session.branch : "")])
        if (session.push > 0)
            out.push(["Commits", session.push + " waiting for push"])
        if (claude.model !== "" && claude.status !== "none")
            out.push(["Model", Status.model(claude)])
        if (claude.context >= 0 && claude.status !== "none")
            out.push(["Context", claude.context + "% full"])
        if (remote !== "")
            out.push(["Remote", remote === "active" ? "Remote Control is on: your phone can reach this session"
                      : remote === "failed" ? "Remote Control failed. Run /remote-control to retry"
                      : remote === "reconnecting" ? "Remote Control is reconnecting" : "Remote Control is connecting"])
        out.push(["Started", Status.long(now - startedMs) + " ago"])
        if (panelNames.length > 0)
            out.push(["Panels", panelNames.join(", ")])
        return out
    }

    // For the checks: what the card draws.
    function step(s) {
        if (s.hover !== undefined)
            testHover = s.hover
    }
    // The rule Claude Code offers to remember with a yes, in words ("" for none).
    readonly property string rule: claude.requestKind === "permission" ? claude.requestRule : ""
    // A yes or no is answered here unless the words are cut short; anything else is reviewed in its shell.
    readonly property bool reviewOnly: request !== null && (claude.requestKind !== "permission" || whatText.truncated)
    function facts() {
        return { shown: shown, name: sessionName, word: look.word, since: forText, request: request,
                 tasks: taskRows, agents: agentRows, facts: factRows,
                 answers: !shown || request === null ? [] : reviewOnly ? ["review"] : rule !== "" ? ["allow", "deny", "always"] : ["allow", "deny"],
                 rule: rule }
    }
    // For a check: the middle of one of the answers ("allow", "deny", "always", "review"), in the window's pixels.
    function answerPlace(which) {
        var item = which === "allow" ? allowButton : which === "deny" ? denyButton : which === "always" ? alwaysLine : reviewButton
        return item.mapToItem(null, item.width / 2, item.height / 2)
    }

    visible: shown
    z: 40

    Item {
        id: frame
        width: Theme.cardWidth
        height: box.height
        HoverHandler { id: cardHover }
        // A press on the card's own ground stays on the card.
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; enabled: card.shown }

        Rectangle {
            id: shadowShape
            anchors.fill: parent
            radius: Theme.radiusCard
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
            height: content.height + 22 + 20
            radius: Theme.radiusCard
            color: Theme.pop
            border { width: 1; color: Theme.popEdge }

            Column {
                id: content
                x: 22
                y: 22
                width: parent.width - 44

                Text {
                    width: parent.width
                    height: 22
                    verticalAlignment: Text.AlignVCenter
                    text: card.sessionName
                    elide: Text.ElideRight
                    color: Theme.fg
                    font { family: Theme.sans; pixelSize: 15; weight: Font.DemiBold; letterSpacing: -0.15 }
                }
                Item { width: 1; height: 4 }
                Row {
                    height: 20
                    spacing: 8
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: card.look.icon
                        size: 14
                        color: card.look.color
                        spin: card.look.spin && card.shown
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: card.look.word
                        color: card.look.color
                        font { family: Theme.sans; pixelSize: Theme.textUi }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: card.forText !== ""
                        text: card.forText
                        color: Theme.fgSubtle
                        font { family: Theme.sans; pixelSize: Theme.textUi }
                    }
                }

                // What it waits for.
                Column {
                    visible: card.request !== null
                    width: parent.width
                    Item { width: 1; height: 16 }
                    Rectangle { width: parent.width; height: 1; color: Theme.hair }
                    Item { width: 1; height: 16 }
                    Text {
                        width: parent.width
                        height: 16
                        verticalAlignment: Text.AlignVCenter
                        text: card.request ? card.request.who : ""
                        color: Theme.fgSubtle
                        font { family: Theme.sans; pixelSize: Theme.textSmall }
                    }
                    Item { width: 1; height: 5 }
                    Text {
                        id: whatText
                        width: parent.width
                        text: card.request ? card.request.what : ""
                        visible: text !== ""
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        maximumLineCount: 6
                        elide: Text.ElideRight
                        lineHeight: 20
                        lineHeightMode: Text.FixedHeight
                        color: Theme.fg
                        font { family: card.request && card.request.mono ? Theme.mono : Theme.sans; pixelSize: Theme.textUi }
                    }
                    // Its answers.
                    Item { width: 1; height: 14 }
                    Row {
                        visible: !card.reviewOnly
                        spacing: 8
                        Button { id: allowButton; width: (content.width - 8) / 2; text: "Allow"; primary: true; onClicked: card.answered(true, false) }
                        Button { id: denyButton; width: (content.width - 8) / 2; text: "Deny"; onClicked: card.answered(false, false) }
                    }
                    Item { width: 1; height: 10; visible: alwaysLine.visible }
                    Text {
                        id: alwaysLine
                        visible: !card.reviewOnly && card.rule !== ""
                        width: Math.min(implicitWidth, content.width)
                        textFormat: Text.StyledText
                        text: "Allow, and don't ask again for <font color='" + Theme.fg + "' face='" + Theme.mono + "'>"
                            + card.rule.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") + "</font>"
                        elide: Text.ElideRight
                        color: alwaysHover.hovered ? Theme.fg : Theme.fgMuted
                        font { family: Theme.sans; pixelSize: Theme.textUi; underline: alwaysHover.hovered }
                        HoverHandler { id: alwaysHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { property bool pointerOnly: true; onTapped: card.answered(true, true) }
                    }
                    Button {
                        id: reviewButton
                        visible: card.reviewOnly
                        width: content.width
                        text: "Review in the shell"
                        onClicked: card.reviewed()
                    }
                    Item { width: 1; height: 10; visible: card.reviewOnly && whatText.truncated }
                    Text {
                        visible: card.reviewOnly && whatText.truncated
                        height: 18
                        verticalAlignment: Text.AlignVCenter
                        text: "Too long to answer from here"
                        color: Theme.fgSubtle
                        font { family: Theme.sans; pixelSize: Theme.textSmall }
                    }
                }

                // The tasks by name.
                Column {
                    visible: card.taskRows.length > 0
                    width: parent.width
                    Item { width: 1; height: 16 }
                    Rectangle { width: parent.width; height: 1; color: Theme.hair }
                    Item { width: 1; height: 14 }
                    Column {
                        width: parent.width
                        spacing: 8
                        Repeater {
                            model: card.taskRows
                            Column {
                                id: task
                                required property var modelData
                                width: parent.width
                                spacing: 8
                                Item {
                                    width: parent.width
                                    height: words.height
                                    Icon {
                                        y: 3
                                        name: task.modelData.state === "done" ? "check" : (task.modelData.state === "now" ? "loader-circle" : "circle")
                                        size: 14
                                        color: task.modelData.state === "now" ? Theme.info : Theme.fgSubtle
                                        spin: task.modelData.state === "now" && card.claude.status === "working" && card.shown
                                    }
                                    Text {
                                        id: words
                                        x: 24
                                        width: parent.width - 24
                                        text: task.modelData.subject
                                        wrapMode: Text.Wrap
                                        lineHeight: 20
                                        lineHeightMode: Text.FixedHeight
                                        color: task.modelData.state === "now" ? Theme.fg : (task.modelData.state === "done" ? Theme.fgSubtle : Theme.fgMuted)
                                        font { family: Theme.sans; pixelSize: Theme.textUi }
                                    }
                                }
                                // The subagents at work, under the task in hand.
                                Repeater {
                                    model: task.modelData.state === "now" ? card.agentRows : []
                                    Item {
                                        required property var modelData
                                        width: task.width
                                        height: 20
                                        Icon { x: 24; y: 3; name: "bot"; size: 14; color: Theme.fgSubtle }
                                        Text {
                                            id: kind
                                            x: 48
                                            height: 20
                                            verticalAlignment: Text.AlignVCenter
                                            text: parent.modelData.kind
                                            color: Theme.fgMuted
                                            font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.Medium }
                                        }
                                        Text {
                                            x: kind.x + kind.width + 6
                                            width: parent.width - x
                                            height: 20
                                            verticalAlignment: Text.AlignVCenter
                                            text: parent.modelData.asked
                                            elide: Text.ElideRight
                                            color: Theme.fgSubtle
                                            font { family: Theme.sans; pixelSize: Theme.textUi }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Where it is.
                Item { width: 1; height: 18 }
                Rectangle { width: parent.width; height: 1; color: Theme.hair }
                Item { width: 1; height: 16 }
                FactList { width: parent.width; rows: card.factRows }
            }
        }
    }
}
