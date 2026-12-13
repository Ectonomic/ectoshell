import QtQuick

// Claude Code's own list for the words in the writing box (commands after a slash, files after an at sign), shown
// as the box's menu (the mock's .wmenu): a card that opens above the box, which stays where it is. The rows are
// Claude Code's own, read from its screen: the chosen row carries its mark; a row that starts as far in as the
// description above it goes on with that description; and a row that counts what is not shown ("↓ 39 more") is
// said under or over the rest. No more than nine rows show at once, the chosen one among them, with the count of
// the rest. A press on a row takes it, as Tab does.
//
// Claude Code lists commands loosely: for "/model" it also lists commands whose description holds the word, or
// whose name holds its letters in order (seen with Claude Code 2.1.328, November 19, 2026). The menu shows only the
// commands whose name holds what is typed (`needle`), so the list grows shorter with every letter. Claude Code's
// own list stays as it is: a row's place in it (`at`) says how many arrows reach it.
Item {
    id: menu
    // The list's rows as Claude Code drew them, top to bottom.
    property var rows: []
    // The most height the menu may take.
    property real most: 400
    // How many rows show at once, at most, and the first of them.
    readonly property int showMost: Math.max(1, Math.min(9, Math.floor((most - 8 - 48) / rowHeight)))
    property int from: 0
    readonly property var shown: items.slice(from, from + showMost)
    // Rows Claude Code says it has past the ones on its screen. They are counted only past a row that shows here:
    // Claude Code lists the names that hold the word first, so past a row that does not, none will.
    readonly property bool startShown: items.length > 0 && items[0].at === 0
    readonly property bool endShown: items.length > 0 && items[items.length - 1].at === all.length - 1
    readonly property int moreAbove: from + (startShown ? parsed.aboveCount : 0)
    readonly property int moreBelow: items.length - from - shown.length + (endShown ? parsed.belowCount : 0)
    // What is typed after the slash, when the list is of commands: only rows whose name holds it show.
    property string needle: ""
    function holding(list) {
        var word = needle.toLowerCase()
        return word === "" ? list : list.filter(item => item.name.toLowerCase().indexOf(word) >= 0)
    }
    function refit() {
        // (From the list as just read: what is worked out from it may not have followed yet.)
        if (!parsed)
            return
        var list = holding(parsed.items)
        var at = Math.max(0, list.findIndex(item => item.at === parsed.chosen)), first = from
        if (at < first)
            first = at
        if (at >= first + showMost)
            first = at - showMost + 1
        from = Math.max(0, Math.min(first, list.length - showMost))
    }
    onParsedChanged: refit()
    onNeedleChanged: refit()
    // How many arrows take Claude Code's own choice to the next row that shows here, down (1) or up (-1). With
    // none that way: one arrow when the list's own end shows (Claude Code moves or goes round as it does), and
    // none when the rows past it are ones that do not show.
    function stepFor(by) {
        var c = parsed.chosen
        if (c < 0)
            return by
        var next = by > 0 ? items.find(item => item.at > c) : items.slice().reverse().find(item => item.at < c)
        if (next)
            return next.at - c
        return (by > 0 ? endShown : startShown) ? by : 0
    }
    // How many arrows take Claude Code's own choice onto a row that shows here, when it is on one that does not.
    function stepsToShown() {
        return items.length === 0 || parsed.chosen < 0 || chosen >= 0 ? 0 : items[0].at - parsed.chosen
    }
    onShowMostChanged: refit()
    // A row was pressed: how many rows down from the chosen one it is (up is below zero).
    signal picked(int steps)

    readonly property var parsed: parse(rows)
    // Every row of Claude Code's list, the ones that show here, and its chosen row: among its own, and among these.
    readonly property var all: parsed.items
    readonly property var items: holding(all)
    readonly property int claudeChosen: parsed.chosen
    readonly property int chosen: items.findIndex(item => item.at === parsed.chosen)
    readonly property int rowHeight: 30
    readonly property real nameWidth: Math.min(Math.ceil(items.reduce((most, item) => Math.max(most, item.name.length), 0) * cell.advanceWidth) + 2, Math.floor((width - 28) * 0.45))
    height: 8 + shown.length * rowHeight + (moreAbove > 0 ? 24 : 0) + (moreBelow > 0 ? 24 : 0)

    TextMetrics { id: cell; font: Qt.font({ family: Theme.mono, pixelSize: Theme.textUi }); text: "m" }

    function parse(rows) {
        var items = [], above = 0, below = 0, chosen = -1
        for (var i = 0; i < rows.length; i++) {
            var row = String(rows[i])
            if (row.trim() === "")
                continue
            var more = /^\s*([↑↓])\s*(.*\S)\s*$/.exec(row)
            if (more) {
                var count = parseInt((/\d+/.exec(more[2]) || ["0"])[0])
                if (more[1] === "↑")
                    above = count
                else
                    below = count
                continue
            }
            var parts = /^(\s*)(❯\s)?(.*)$/.exec(row)
            var indent = parts[1].length + (parts[2] ? parts[2].length : 0)
            var last = items.length > 0 ? items[items.length - 1] : null
            if (!parts[2] && last !== null && last.aboutAt > 0 && indent >= last.aboutAt) {
                last.about += " " + parts[3].trim()
                continue
            }
            // (Claude Code marks a file with a plus before its name.)
            var words = parts[3].replace(/^\+\s/, "")
            indent += parts[3].length - words.length
            var split = /^(\S(?:.*?\S)?)(\s{2,})(\S.*)$/.exec(words)
            if (parts[2])
                chosen = items.length
            items.push({ "at": items.length, "name": split ? split[1] : words.trim(), "about": split ? split[3].trim() : "",
                         "aboutAt": split ? indent + split[1].length + split[2].length : 0 })
        }
        return { "items": items, "aboveCount": above, "belowCount": below, "chosen": chosen }
    }

    Rectangle {
        // The menu's shadow, soft and low.
        anchors { fill: card; topMargin: 8; leftMargin: 4; rightMargin: 4; bottomMargin: -10 }
        radius: 12
        color: Theme.shadow
        opacity: 0.6
    }
    Rectangle {
        id: card
        anchors.fill: parent
        radius: 8
        color: Theme.pop
        border { width: 1; color: Theme.popEdge }
        // A press on the card's own ground does nothing, and does not reach the terminal under it.
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (wheel) => wheel.accepted = true }
        Item {
            anchors { fill: parent; margins: 4 }
            clip: true
            Column {
                id: list
                width: parent.width
                Text {
                    visible: menu.moreAbove > 0
                    x: 10
                    height: 24
                    verticalAlignment: Text.AlignVCenter
                    text: "↑ " + menu.moreAbove + " more"
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: Theme.textSmall }
                }
                Repeater {
                    id: lines
                    model: menu.shown
                    Rectangle {
                        id: line
                        required property var modelData
                        required property int index
                        readonly property bool on: index + menu.from === menu.chosen
                        width: list.width
                        height: menu.rowHeight
                        radius: 5
                        color: on ? Theme.panelPick : press.containsMouse ? Theme.tint : "transparent"
                        Text {
                            x: 10
                            width: line.modelData.about === "" ? parent.width - 20 : menu.nameWidth
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            text: line.modelData.name
                            color: Theme.fg
                            font { family: Theme.mono; pixelSize: Theme.textUi }
                        }
                        Text {
                            x: 10 + menu.nameWidth + 16
                            width: parent.width - x - 10
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            text: line.modelData.about
                            color: line.on ? Theme.fgMuted : Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: Theme.textUi }
                        }
                        MouseArea {
                            id: press
                            property bool pointerOnly: true
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: menu.picked(line.modelData.at - menu.claudeChosen)
                        }
                    }
                }
                Text {
                    visible: menu.moreBelow > 0
                    x: 10
                    height: 24
                    verticalAlignment: Text.AlignVCenter
                    text: "↓ " + menu.moreBelow + " more"
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: Theme.textSmall }
                }
            }
        }
    }

    // For checks: what it lists and where it is, in its parent's pixels; and where a row is, in its own.
    function facts() {
        return { shown: visible, items: items.map(i => ({ name: i.name, about: i.about })), chosen: chosen, from: from, rows: shown.length,
                 needle: needle, all: all.map(i => i.name), claudeChosen: claudeChosen,
                 moreAbove: moreAbove, moreBelow: moreBelow, x: x, y: y, width: width, height: height, nameWidth: nameWidth }
    }
    function rowCenter(index) {
        return Qt.point(width / 2, 4 + (moreAbove > 0 ? 24 : 0) + (index - from) * rowHeight + rowHeight / 2)
    }
}
