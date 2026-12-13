import QtQuick

// Settings: PC resources (the machine's readings at the rail's foot) and session limits (the plan's usage limits,
// as Claude Code reports them, in the column's Usage panel) can each be switched off, and each reading in them
// chosen. It opens from the gear in the rail's heading, in a window of its own on the desktop (`windowed`;
// SettingsWindow.qml), where it fills the window under the app's own title bar, and what it holds scrolls
// when the window is too short. Escape closes it. Set apart from a window (as it was first built: a modal in the
// middle of the app's window), the window behind it is dimmed, its heading and its close button stay put, and a
// press outside it closes it.
// Every change takes effect at once and is kept for the next time the app opens.
FocusScope {
    id: card
    // The settings themselves (a QtCore Settings object): resources, cpu, gpu, ram, vram, limits, limitsHidden,
    // limitsEvery.
    required property var prefs
    // Whether this machine has a graphics card whose readings can be shown.
    property bool hasCard: false
    // The limits Claude Code reports, by name, hidden ones too.
    property var limitNames: []
    // What the five-hour limit goes by. Not every account has one, so it is offered whether or not Claude Code
    // reports it, with a line saying so when it does not.
    property string fiveHourName: ""
    readonly property bool fiveHourReported: limitNames.indexOf(fiveHourName) >= 0
    readonly property var offered: fiveHourName === "" || fiveHourReported ? limitNames : [fiveHourName].concat(limitNames)
    // In a window of its own: it fills the window, with no heading of its own (the window's bar has it).
    property bool windowed: false
    // How tall it would be with everything showing.
    readonly property real natural: body.height + 20
    property bool shown: false
    readonly property bool open: visible
    // Closed from inside (Escape, its close button): a window of its own closes.
    signal closed()

    visible: windowed || shown
    z: 60
    function show() { shown = true; forceActiveFocus() }
    function close() {
        shown = false
        closed()
    }
    // What plain Up and Down can do in the writing box (see WritingBox.qml's `upDown`).
    readonly property var upDownChoices: [ { "key": "cursor", "name": "Move the cursor" }, { "key": "history", "name": "Walk command history" } ]
    // Where a choice of "Up and Down in the writing box" is, in the window's pixels (for a check's real pointer).
    function upDownPlace(key) { return upDownChoice.placeOf(key) }
    function hidden(name) { return (prefs.limitsHidden || "").split("\n").indexOf(name) >= 0 }
    function setHidden(name, hide) {
        var list = (prefs.limitsHidden || "").split("\n").filter(n => n !== "" && n !== name)
        if (hide)
            list.push(name)
        prefs.limitsHidden = list.join("\n")
    }
    // What the card offers, for a check.
    function facts() {
        return { open: visible, resources: prefs.resources, cpu: prefs.cpu, gpu: prefs.gpu, ram: prefs.ram, vram: prefs.vram,
                 limits: prefs.limits, limitsHidden: (prefs.limitsHidden || "").split("\n").filter(n => n !== ""), limitsEvery: prefs.limitsEvery,
                 blocks: prefs.blocks, notices: prefs.notices, guard: prefs.guard, upDown: prefs.upDown, upDownChoices: upDownChoices.map(c => c.key), limitNames: offered, fiveHourReported: fiveHourReported, hasCard: hasCard,
                 sheet: [sheet.x, sheet.y, sheet.width, sheet.height], window: [width, height], inside: body.height + 20, room: pane.height,
                 scrolls: pane.contentHeight > pane.height + 1 }
    }

    Keys.onEscapePressed: close()
    // The window behind is dimmed, and a press on it closes the settings.
    Rectangle { visible: !card.windowed; anchors.fill: parent; color: "black"; opacity: 0.45 }
    MouseArea {
        property bool pointerOnly: true
        visible: !card.windowed
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: card.close()
        onWheel: (wheel) => wheel.accepted = true
    }
    Rectangle {
        visible: !card.windowed
        anchors { fill: sheet; topMargin: 10; leftMargin: 6; rightMargin: 6; bottomMargin: -14 }
        radius: Theme.radiusCard + 4
        color: Theme.shadow
        opacity: 0.6
    }
    Rectangle {
        id: sheet
        // In the middle of the window, no taller than the window leaves room for.
        width: card.windowed ? card.width : Math.min(520, card.width - 32)
        height: card.windowed ? card.height : Math.min(head.height + body.height + 20, card.height - 64)
        x: card.windowed ? 0 : Math.round((card.width - width) / 2)
        y: card.windowed ? 0 : Math.round((card.height - height) / 2)
        radius: card.windowed ? 0 : Theme.radiusCard
        color: Theme.pop
        border { width: card.windowed ? 0 : 1; color: Theme.popEdge }
        clip: true
        MouseArea { property bool pointerOnly: true; anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        // The heading and the close button, which stay put.
        Item {
            id: head
            visible: !card.windowed
            width: parent.width
            height: card.windowed ? 0 : 52
            z: 2
            Rectangle { anchors.fill: parent; radius: Theme.radiusCard; color: Theme.pop }
            Text {
                x: 20
                anchors.verticalCenter: parent.verticalCenter
                text: "Settings"
                color: Theme.fg
                font { family: Theme.sans; pixelSize: Theme.textRow; weight: Font.DemiBold }
            }
            IconButton {
                id: shut
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                icon: "x"
                tip: "Close"
                onClicked: card.close()
            }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hair }
        }

        // One thing to switch: a tick and its words. A reading inside a switched-off group is dimmed and waits.
        component Tick: Item {
            id: tick
            property string words
            property string note: ""
            property bool on: false
            property bool dim: false
            signal toggled()
            width: parent ? parent.width : 0
            height: Math.max(28, lines.height + 8)
            opacity: dim ? 0.45 : (press.pressed ? 0.8 : 1)
            // Tab reaches each tick (a dimmed one too, so the way through the list does not change); Space and Enter turn it.
            activeFocusOnTab: true
            readonly property string tip: tick.words
            Keys.onPressed: (event) => Keyboard.activate(event, tick, () => { if (!tick.dim) tick.toggled() })
            FocusRing { inset: 1; anchors.leftMargin: -4 }
            TickBox { id: box; y: 6; on: tick.on }
            Column {
                id: lines
                anchors { left: box.right; leftMargin: 10; right: parent.right }
                y: 4
                Text {
                    width: parent.width
                    text: tick.words
                    wrapMode: Text.Wrap
                    color: Theme.fg
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
                Text {
                    visible: tick.note !== ""
                    width: parent.width
                    text: tick.note
                    wrapMode: Text.Wrap
                    color: Theme.fgSubtle
                    lineHeight: 18
                    lineHeightMode: Text.FixedHeight
                    font { family: Theme.sans; pixelSize: Theme.textSmall }
                }
            }
            MouseArea {
                id: press
                anchors.fill: parent
                cursorShape: tick.dim ? Qt.ArrowCursor : Qt.PointingHandCursor
                onClicked: if (!tick.dim) tick.toggled()
            }
        }
        component Heading: Text {
            topPadding: 14
            bottomPadding: 4
            color: Theme.fgSubtle
            font { family: Theme.sans; pixelSize: Theme.textCaps; weight: Font.DemiBold; letterSpacing: 0.9; capitalization: Font.AllUppercase }
        }

        Flickable {
            id: pane
            anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom }
            contentHeight: body.height + 20
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            // The control the keyboard comes to is brought into view (Tab goes down a list longer than the window).
            Connections {
                target: card.Window.window
                function onActiveFocusItemChanged() {
                    var at = card.Window.window.activeFocusItem
                    if (!at || !pane.contentItem.contains(pane.contentItem.mapFromItem(at, 0, 0)))
                        return
                    var top = at.mapToItem(pane.contentItem, 0, 0).y
                    if (top < pane.contentY)
                        pane.contentY = Math.max(0, top - 8)
                    else if (top + at.height > pane.contentY + pane.height)
                        pane.contentY = Math.min(pane.contentHeight - pane.height, top + at.height - pane.height + 8)
                }
            }
        Column {
            id: body
            x: 20
            width: parent.width - 40

            Heading { text: "PC resources" }
            Tick {
                words: "Show in the Shells list"
                on: card.prefs.resources
                onToggled: card.prefs.resources = !card.prefs.resources
            }
            Row {
                width: parent.width
                Repeater {
                    model: card.hasCard ? [ "cpu", "gpu", "ram", "vram" ] : [ "cpu", "ram" ]
                    Tick {
                        required property string modelData
                        width: body.width / (card.hasCard ? 4 : 2)
                        words: modelData.toUpperCase()
                        on: card.prefs[modelData]
                        dim: !card.prefs.resources
                        onToggled: card.prefs[modelData] = !card.prefs[modelData]
                    }
                }
            }

            Heading { text: "Notices" }
            Tick {
                words: "Tell the desktop when a shell waits on you"
                note: "Sent only while this window is not the one in front. The notice carries Allow and Deny."
                on: card.prefs.notices
                onToggled: card.prefs.notices = !card.prefs.notices
            }

            Heading { text: "Keys" }
            Tick {
                words: "Shortcut protection"
                note: "Ctrl C copies what is selected, in the box or in the shell, and never throws a draft away. In the writing box, Ctrl C and Ctrl D reach the program only when pressed twice. Ctrl Z stays undo."
                on: card.prefs.guard
                onToggled: card.prefs.guard = !card.prefs.guard
            }

            Item {
                width: parent.width
                height: 28
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Up and Down in the writing box"
                    color: Theme.fg
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
                Segmented {
                    id: upDownChoice
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    choices: card.upDownChoices
                    current: card.prefs.upDown
                    onPicked: (key) => card.prefs.upDown = key
                }
            }
            Text {
                width: parent.width
                text: "Up and Down move the cursor between a command's lines, and go to the command's start or end from the first or last line. With the other choice, Up and Down step through the shell's command history from the first or last line, as a shell does. Ctrl Up and Ctrl Down step through the history with either choice."
                wrapMode: Text.Wrap
                color: Theme.fgSubtle
                lineHeight: 18
                lineHeightMode: Text.FixedHeight
                bottomPadding: 6
                font { family: Theme.sans; pixelSize: Theme.textSmall }
            }

            Heading { text: "Shell" }
            Tick {
                words: "Show commands as blocks"
                note: "A line over each command, a tint on a failed command, and buttons to copy the command's output or run the command again. Bash, zsh, and fish from version 4. Applies to shells opened from now on."
                on: card.prefs.blocks
                onToggled: card.prefs.blocks = !card.prefs.blocks
            }
            Tick {
                words: "Keep my own prompt"
                note: "Otherwise each prompt shows the folder and the branch, followed by the command in bold."
                on: card.prefs.ownPrompt
                dim: !card.prefs.blocks
                onToggled: card.prefs.ownPrompt = !card.prefs.ownPrompt
            }

            Heading { text: "Session limits" }
            Tick {
                words: "Offer the Usage panel"
                note: "Add the Usage panel from the plus button at the end of the panel tabs. While a Usage panel is open, each reading starts a short Claude Code run."
                on: card.prefs.limits
                onToggled: card.prefs.limits = !card.prefs.limits
            }
            Repeater {
                model: card.offered
                Tick {
                    required property string modelData
                    words: modelData
                    note: modelData === card.fiveHourName && !card.fiveHourReported ? "Claude Code reports none for this account right now." : ""
                    on: !card.hidden(modelData)
                    dim: !card.prefs.limits
                    onToggled: card.setHidden(modelData, !card.hidden(modelData))
                }
            }
            Item { width: 1; height: 8 }
            Item {
                width: parent.width
                height: 28
                opacity: card.prefs.limits ? 1 : 0.45
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Read every"
                    color: Theme.fg
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
                Segmented {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    choices: [ { "key": "5", "name": "5 min" }, { "key": "15", "name": "15 min" }, { "key": "30", "name": "30 min" } ]
                    current: String(card.prefs.limitsEvery)
                    onPicked: (key) => { if (card.prefs.limits) card.prefs.limitsEvery = parseInt(key) }
                }
            }
        }
        }
        // The thumb of what scrolls, shown only when there is more than fits.
        Rectangle {
            visible: pane.contentHeight > pane.height + 1
            anchors { right: parent.right; rightMargin: 4 }
            y: head.height + 4 + (pane.height - 8 - height) * (pane.contentY / Math.max(1, pane.contentHeight - pane.height))
            width: 6
            height: Math.max(24, (pane.height - 8) * pane.height / pane.contentHeight)
            radius: 3
            color: Theme.fg
            opacity: 0.22
        }
    }
}
