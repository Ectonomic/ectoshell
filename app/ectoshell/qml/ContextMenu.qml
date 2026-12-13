import QtQuick
import Ectoshell

// A small menu at the pointer (the mock's .menu): what can be done with what was pressed, such as Copy and Paste.
// It is a pop-up of the desktop, a window of its own (Qt.Popup, with the window it was asked from as its transient
// parent: on Wayland an xdg_popup, on X11 an override-redirect pop-up), so it is not clipped to that window and
// may pass its edge. The desktop's pop-up grab closes it on a press outside it; Escape and a choice close it too.
// A menu can carry a heading, and its rows a glyph and a line about each (the menu of the button that adds a panel).
// A menu is no taller than 60 percent of the screen it opens on and scrolls past that (the wheel, the arrow keys, and
// for a list to choose from Page Up, Page Down, Home, End and typing the first letters of a name), so it also serves
// a long list, such as the options of a page's drop-down list.
// A menu hangs from a place: the pointer, or the control it opens from (`openAt`'s `control`). Where there is no room
// below that place on the screen it opens above it instead, as a menu does at the foot of the screen, so a list that
// drops from a control never covers its own control. On Wayland the desktop does this (see `PopupPlacement`); elsewhere
// the program does (`onScreen`).
// This is the one menu part of the app: every menu is asked for with `openAt`.
Item {
    id: menu
    // What it offers: a list of {key, name, keys, off, icon, note}. `keys` names the shortcut; `off` is a thing that
    // cannot be done just now; `icon` and `note` are a glyph and a line about the thing. A row that is only {heading:
    // words} names the group of rows under it and cannot be chosen; `inset` pushes a row in under such a heading. A row with `tick` (true or
    // false) is a choice that is switched on or off: choosing it tells the caller and leaves the menu open, and the
    // caller hands over the rows anew (`setItems`). A row that is only {rule: words} is a line across the menu
    // with those words under it, to part one group of rows from the next; with no words ({rule: ""}) it is the line
    // alone, with a few pixels about it.
    property var items: []
    // Its heading, {title, note}, or null for none.
    property var head: null
    // Rows with a line about each are taller, and the menu wider.
    readonly property bool told: items.some(i => !!i.note)
    // The width the widest row needs: its name, the gap, its shortcut and the margins (see `rowNeeds`).
    FontMetrics { id: nameMetrics; font { family: Theme.sans; pixelSize: Theme.textUi } }
    FontMetrics { id: richMetrics; font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.Medium } }
    FontMetrics { id: smallMetrics; font { family: Theme.sans; pixelSize: Theme.textSmall; weight: Font.Medium } }
    FontMetrics { id: keysMetrics; font { family: Theme.mono; pixelSize: Theme.textSmall } }
    FontMetrics { id: headMetrics; font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.DemiBold } }
    function rowNeeds(row) {
        if (row.rule !== undefined)
            return 10 + smallMetrics.advanceWidth(String(row.rule)) + 10
        if (row.heading !== undefined)
            return 10 + smallMetrics.advanceWidth(String(row.heading)) + 10
        if (row.note)
            return 34 + richMetrics.advanceWidth(String(row.name || "")) + 8
        var keys = row.keys ? keysMetrics.advanceWidth(String(row.keys)) + 12 : 0
        return (row.tick !== undefined ? 36 : 10) + (row.inset ? 14 : 0) + nameMetrics.advanceWidth(String(row.name || "")) + 10 + keys
    }
    // The card's width: no less than its least (and 208, or 300 with notes), as wide as the widest row needs, and no
    // wider than 520 (then a long name is cut short) or the screen's room. A least asked for wider than that stays.
    readonly property real wanted: {
        var need = head ? 6 + headMetrics.advanceWidth(String(head.title || "")) + 6 : 0
        for (var i = 0; i < items.length; i++)
            need = Math.max(need, rowNeeds(items[i]))
        // (The rows stand 4 pixels in from the card on each side, inside its 1 pixel line.)
        need += 8
        var base = Math.max(told ? 300 : 208, least)
        var most = Math.max(Math.min(widest, 520), Math.min(least, widest), told ? 300 : 208)
        return Math.min(Math.max(base, need), most)
    }
    // A least width, the row the keys start on and whether it is a list to choose from (see `openAt`).
    property real least: 0
    property int start: -1
    property bool choosing: false
    // The tallest and widest it may be, taken from the screen it opens on, and that screen's height (for a check).
    property real cap: 600
    property real widest: 600
    property real screenHeight: 0
    // What was typed to find a row by its name, until a moment passes.
    property string typedText: ""
    // Called with the key of the thing chosen.
    property var chosen: null
    // Called each time the menu closes, whether something was chosen (then after `chosen`) or not (Escape, a press
    // outside, the desktop refusing or taking the pop-up away), so its asker can put right what it set up for the menu.
    property var closed: null
    // Where the keyboard goes back to when the menu closes (see also `passesTo`).
    property Item back: null
    // A run of checks: the menu is laid out and answers, but its window is never shown on the desktop.
    property bool kept: false
    // Whether the program places the menu itself (it does where the desktop does not turn menus over for it), and, for a
    // check, the screen's room to place it in instead of the screen's own: a check on the desktop that does the placing
    // turns this on to see the program's own rule.
    property bool placeSelf: Qt.platform.pluginName.indexOf("wayland") !== 0
    property var roomOverride: null
    // Whether it is open (shown, or kept open by a check).
    property bool opened: false
    readonly property bool open: opened
    // Where it was asked for, in the pixels of the window it was asked from (that window's own corner is 0, 0).
    property point asked: Qt.point(0, 0)
    // The row the arrow keys are on, or -1: Down and Up move over the things that can be done, Enter does the one
    // they are on.
    property int at: -1
    function selectable(i) {
        var row = items[i]
        return !!row && !row.off && row.rule === undefined && row.heading === undefined
    }
    function step(by) {
        var n = items.length
        var from = at < 0 ? (by > 0 ? -1 : 0) : at
        for (var i = 1; i <= n; i++) {
            var next = (from + by * i + n * 2) % n
            if (selectable(next)) {
                at = next
                return
            }
        }
    }
    // The first (by 1) or the last (by -1) row that can be chosen.
    function edge(by) {
        for (var i = 0; i < items.length; i++) {
            var row = by > 0 ? i : items.length - 1 - i
            if (selectable(row)) {
                at = row
                return
            }
        }
    }
    // A page's worth of rows on from the one the keys are on, or back (by 1 or -1); stops at the first and the last.
    function page(by) {
        var here = at >= 0 && rows.itemAt(at) ? rows.itemAt(at).y : flick.contentY
        var goal = here + by * Math.max(flick.height - 40, 30)
        var found = -1
        for (var i = 0; i < items.length; i++) {
            var row = by > 0 ? i : items.length - 1 - i
            var line = rows.itemAt(row)
            if (!selectable(row) || !line)
                continue
            if (by > 0 ? line.y <= goal : line.y >= goal)
                found = row
            else if (found >= 0)
                break
        }
        if (found < 0 || found === at || (by > 0 ? found < at : found > at && at >= 0))
            step(by)
        else
            at = found
    }
    // Letters typed to find a row: the next whose name starts with them (the same letter again goes on to the next
    // row with that letter), and what was typed is forgotten after a moment.
    function typeAhead(letter) {
        typedText += letter.toLowerCase()
        typeReset.restart()
        var again = typedText.split("").every(c => c === typedText[0])
        var word = again ? typedText[0] : typedText
        var n = items.length
        var from = at < 0 ? 0 : again ? at + 1 : at
        for (var i = 0; i < n; i++) {
            var row = (from + i) % n
            if (selectable(row) && String(items[row].name || "").trim().toLowerCase().indexOf(word) === 0) {
                at = row
                return
            }
        }
    }
    Timer { id: typeReset; interval: 1000; onTriggered: menu.typedText = "" }
    // A key, as the keyboard gives it (with the words it types and its modifiers). True when the menu took it.
    function key(k, text, mods) {
        var typing = choosing && text !== undefined && text.length === 1 && text >= " " && text !== "\x7f"
            && !(mods & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
        if (k === Qt.Key_Down)
            step(1)
        else if (k === Qt.Key_Up)
            step(-1)
        else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && selectable(at))
            choose(items[at].key)
        else if (k === Qt.Key_Escape)
            close()
        else if (choosing && k === Qt.Key_Home)
            edge(1)
        else if (choosing && k === Qt.Key_End)
            edge(-1)
        else if (choosing && k === Qt.Key_PageDown)
            page(1)
        else if (choosing && k === Qt.Key_PageUp)
            page(-1)
        else if (choosing && k === Qt.Key_Space && typedText === "" && !(mods & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            if (selectable(at))
                choose(items[at].key)
        } else if (typing)
            typeAhead(text)
        else
            return false
        return true
    }
    // Scroll so the row the keys are on shows whole (`centered`: in the middle of the view, as when it opens).
    function reveal(centered) {
        var line = at >= 0 ? rows.itemAt(at) : null
        if (!line)
            return
        // (The headings just over the row come into view with it.)
        var first = at
        while (first > 0 && items[first - 1].heading !== undefined)
            first--
        var top = list.y + rows.itemAt(first).y
        var bottom = list.y + line.y + line.height
        var most = Math.max(0, flick.contentHeight - flick.height)
        var goal = flick.contentY
        if (centered)
            goal = (bottom + list.y + line.y) / 2 - flick.height / 2
        else if (top - 4 < goal)
            goal = top - 4
        else if (bottom + 4 > goal + flick.height)
            goal = bottom + 4 - flick.height
        flick.contentY = Math.max(0, Math.min(most, goal))
    }
    onAtChanged: reveal(false)

    // The pop-up's own window, for a check that sends it keys.
    readonly property alias popupWindow: popup
    // Open at a place in `item`'s own pixels. The menu's window is put where that place is, in its own size, and
    // keeps its whole size wherever that is: past the edge of the window it was asked from too. Where the desktop
    // gives a program the places of its windows (X11) the menu is kept on the screen here; on Wayland a program
    // cannot know where its window is, so the pop-up is placed relative to its parent and the compositor slides it
    // back onto the screen (Qt asks for that when it makes the pop-up).
    // `then` is told what is chosen and `after` that the menu closed (see `chosen` and `closed`). A menu already open
    // is closed first, and tells its own asker. `options`: {minWidth} a least width in pixels, {start} the row the
    // arrow keys start on (shown in view), {choosing: true} for a list to choose from, which also takes Page Up, Page
    // Down, Home, End, typing the first letters of a name, and Space to choose. {control: {x, y, width, height}} the control
    // it hangs from, in `item`'s pixels: its top is `y` and the menu's left edge is `x`, and the menu opens under it
    // (the caller's `y` for the menu is the control's foot, and a gap if it wants one); without it the menu hangs
    // from the point (x, y).
    function openAt(item, x, y, rows, then, heading, after, options) {
        if (opened)
            close()
        var wants = options || {}
        head = heading || null
        items = rows
        at = -1
        least = wants.minWidth || 0
        choosing = !!wants.choosing
        typedText = ""
        // The screen the window it is asked from is on (the tallest it may be is 60 percent of that screen's room).
        screenHeight = item.Screen.desktopAvailableHeight
        cap = screenHeight > 0 ? Math.floor(screenHeight * 0.6) : 600
        widest = item.Screen.desktopAvailableWidth > 0 ? Math.floor(item.Screen.desktopAvailableWidth * 0.9) : 800
        chosen = then
        closed = after || null
        back = item
        var owner = item.Window.window
        var spot = item.mapToItem(null, x, y)
        asked = Qt.point(spot.x, spot.y)
        // (Laid out now: a window never shown, in a run of checks, is never laid out otherwise, and a window about
        // to be shown has its size before the desktop is asked for it.)
        list.forceLayout()
        flick.contentY = 0
        if (wants.start !== undefined && wants.start >= 0 && wants.start < items.length) {
            at = wants.start
            reveal(true)
        }
        popup.transientParent = owner
        // The place it hangs from, in the pixels of the window it was asked from: the control's rectangle (the menu opens under
        // its foot), or the pointer's point.
        var ctl = wants.control || null
        var top = ctl ? item.mapToItem(null, ctl.x, ctl.y) : spot
        hangs = Qt.rect(top.x, top.y, ctl ? ctl.width : 0, ctl ? ctl.height : 0)
        var place = Qt.point(asked.x, asked.y)
        if (owner && placeSelf && (roomOverride || owner.screen))
            place = menu.onScreen(owner, place, hangs)
        popup.x = (owner ? owner.x : 0) + place.x
        popup.y = (owner ? owner.y : 0) + place.y
        // The desktop is asked to turn the menu over where it has no room (it reads this when the pop-up is shown).
        placing.place(popup, ctl ? hangs : Qt.rect(spot.x, spot.y, 1, 1), ctl !== null)
        opened = true
        // (The pop-up has the keyboard before it is shown, so it is there when the desktop shows it.)
        sheet.forceActiveFocus()
        if (!kept) {
            popup.visible = true
            // The desktop refused the pop-up: the menu is closed, and tells its asker, with nothing more to do.
            if (!popup.visible)
                close()
        }
    }
    // The control (or the point) the menu hangs from, in the pixels of the window it was asked from.
    property rect hangs: Qt.rect(0, 0, 0, 0)
    // A place in `owner`'s pixels moved so the menu's window is whole on the screen the window is on, 4 pixels from its
    // edge at the least. Under the control (or the point) it hangs from; where that leaves no room below and there is
    // room above, over it instead, with the gap the caller left kept.
    function onScreen(owner, place, anchor) {
        var area = roomOverride ? Qt.rect(roomOverride[0], roomOverride[1], roomOverride[2], roomOverride[3]) : owner.screen.availableGeometry
        var wide = card.width
        var tall = card.height
        var left = Math.max(area.x + 4, Math.min(owner.x + place.x, area.x + area.width - wide - 4))
        var top = owner.y + place.y
        var gap = place.y - (anchor.y + anchor.height)
        var over = owner.y + anchor.y - gap - tall
        if (top + tall + 4 > area.y + area.height && over >= area.y + 4)
            top = over
        top = Math.max(area.y + 4, Math.min(top, area.y + area.height - tall - 4))
        return Qt.point(left - owner.x, top - owner.y)
    }
    // Shut the pop-up and give the keyboard back to where it was.
    function shut() {
        opened = false
        popup.visible = false
        sheet.focus = false
        if (back !== null)
            back.forceActiveFocus()
    }
    // Closed without a choice (Escape, a press outside, the desktop took the pop-up away).
    function close() {
        if (!opened)
            return
        shut()
        if (closed)
            closed()
    }
    function choose(key) {
        var then = chosen
        var after = closed
        var row = items.find(i => i.key === key)
        // A choice that is switched on or off stays to be seen, with the menu still open.
        var stays = row && row.tick !== undefined
        if (!stays)
            shut()
        if (then)
            then(key)
        if (!stays && after)
            after()
    }
    // The rows anew, while the menu is open (after a choice was switched).
    function setItems(rows) {
        items = rows
        list.forceLayout()
    }
    // For a check: where the middle of row `i` is, in the pop-up's own pixels.
    function rowCenter(i) {
        var line = rows.itemAt(i)
        return line ? line.mapToItem(null, line.width / 2, line.height / 2) : Qt.point(-1, -1)
    }
    // Whether the row the keys are on is wholly in view.
    function atShows() {
        var line = at >= 0 ? rows.itemAt(at) : null
        if (!line)
            return false
        var top = list.y + line.y
        return top >= flick.contentY && top + line.height <= flick.contentY + flick.height
    }
    // Where the keyboard goes on to from a place that does not keep it (the terminal gives it to the writing box while
    // that shows): a function of the item the menu was asked from that answers the item to look in. Null for none.
    property var passesTo: null
    // Whether the keyboard is with the place it should have gone back to: `back`, or what `back` passes it on to, or
    // something inside either (the Browser panel hands it to its page).
    function backHasKeyboard() {
        var owner = back !== null ? back.Window.window : null
        var target = back !== null && passesTo ? passesTo(back) : back
        for (var at = owner ? owner.activeFocusItem : null; at && target; at = at.parent) {
            if (at === target)
                return true
        }
        return false
    }
    // What it shows, for a check: `place` is where its window's corner is in the pixels of the window it was asked
    // from and `room` that window's size, so a menu asked for near an edge is seen to pass it.
    function facts() {
        var owner = popup.transientParent
        return { open: opened, items: items.filter(i => i.rule === undefined).map(i => i.heading !== undefined ? ({ heading: i.heading }) : i.tick === undefined ? ({ key: i.key, name: i.name, keys: i.keys || "", off: !!i.off }) : ({ key: i.key, name: i.name, off: !!i.off, tick: i.tick })),
                 place: [popup.x - (owner ? owner.x : 0), popup.y - (owner ? owner.y : 0)], asked: [asked.x, asked.y], height: card.height, room: owner ? [owner.width, owner.height] : [0, 0], at: at,
                 width: card.width, head: head ? head.title : "",
                 scroll: flick.contentY, scrolls: flick.contentHeight > flick.height, content: flick.contentHeight, view: flick.height, atShows: atShows(), rows: items.length, cap: cap, screenHeight: screenHeight, least: least, typed: typedText,
                 needed: wanted, cut: items.map((r, i) => !!rows.itemAt(i) && rows.itemAt(i).nameCut),
                 rowTops: items.map((r, i) => rows.itemAt(i) ? list.y + rows.itemAt(i).y : -1),
                 ownWindow: true, popup: (popup.flags & 0xff) === Qt.Popup, parented: !!owner, window: [popup.width, popup.height],
                 keyboardIn: sheet.activeFocus, keyboardOut: backHasKeyboard(), shownOnDesktop: popup.visible,
                 parentFull: !!owner && owner.isFullScreenWindow === true,
                 hangs: [hangs.x, hangs.y, hangs.width, hangs.height], placement: placing.asked(popup), placeSelf: placeSelf }
    }

    // What the desktop is asked about where the pop-up stands against its parent window (see popup_placement.h).
    PopupPlacement { id: placing }
    // A press anywhere else in the app closes the menu, and so does the person going to another program. (The
    // desktop closes a pop-up it has given the pointer to; one it has not stays up unless the app does this.)
    PressOutside { window: popup; watching: menu.opened; onPressed: menu.close() }
    Connections {
        target: Qt.application
        enabled: menu.opened && !menu.kept
        function onStateChanged() { if (Qt.application.state !== Qt.ApplicationActive) menu.close() }
    }
    Window {
        id: popup
        flags: Qt.Popup
        // Clear, so nothing is drawn in the card's round corners.
        color: "transparent"
        // (Sized from the card's own numbers, not by filling the window: a window that is never shown, in a run of
        // checks, gives its content no size.) The window is the card and nothing more: the shadow is the desktop's.
        width: card.width
        height: card.height
        visible: false
        // The desktop took the pop-up away (a press outside it, or it was refused): the menu is closed.
        onVisibleChanged: if (!visible && menu.opened && !menu.kept) menu.close()

        FocusScope {
            id: sheet
            width: popup.width
            height: popup.height
            // (A key held down since before the menu opened, such as the Space that opened a drop-down list, repeats into it: that
            // must not choose.)
            Keys.onPressed: (event) => {
                if (event.isAutoRepeat && (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter))
                    event.accepted = true
                // Tab stays inside an open menu: its rows are moved over with the arrow keys, and Tab goes nowhere.
                else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
                    event.accepted = true
                else if (menu.key(event.key, event.text, event.modifiers))
                    event.accepted = true
            }
            // The menu's shadow is drawn by the desktop, outside the pop-up, as the window's own is (a dark box
            // drawn inside a clear pop-up showed as a hard strip under the card).
            WindowShadow { window: popup; radius: card.radius; enabled: true }
            Rectangle {
                id: card
                width: menu.wanted
                // As tall as its rows, and no taller than the screen allows: past that the rows scroll.
                height: Math.min(list.height + 8, Math.max(menu.cap, 120))
                radius: 8
                color: Theme.pop
                border { width: 1; color: Theme.popEdge }
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
                Flickable {
                    id: flick
                    // (Inside the card's own line, which stays whole.)
                    x: 1
                    y: 1
                    width: parent.width - 2
                    height: parent.height - 2
                    contentWidth: width
                    contentHeight: list.height + 6
                    // (Clipped only while it scrolls: a menu that fits is drawn as it always was, its lines across the card.)
                    clip: contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height
                    Column {
                        id: list
                        x: 3
                        y: 3
                        width: flick.width - 6
                        Item {
                            visible: menu.head !== null
                            width: list.width
                            height: 52
                            Text {
                                x: 6
                                y: 6
                                text: menu.head ? menu.head.title : ""
                                color: Theme.fg
                                font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.DemiBold }
                            }
                            Text {
                                x: 6
                                y: 25
                                text: menu.head ? menu.head.note : ""
                                color: Theme.fgSubtle
                                font { family: Theme.sans; pixelSize: Theme.textSmall }
                            }
                            Rectangle { x: -4; y: 47; width: parent.width + 8; height: 1; color: Theme.hair }
                        }
                        Repeater {
                            id: rows
                            model: menu.items
                            Rectangle {
                                id: line
                                required property var modelData
                                required property int index
                                readonly property bool off: !!modelData.off
                                readonly property bool rich: !!modelData.note
                                readonly property bool rule: modelData.rule !== undefined
                                // A rule with no words is only a line between two groups, with a few pixels around it.
                                readonly property bool bare: rule && String(modelData.rule) === ""
                                readonly property bool heading: modelData.heading !== undefined
                                readonly property bool ticks: modelData.tick !== undefined
                                // Whether the row's name is cut short to fit.
                                readonly property bool nameCut: plainName.visible && plainName.truncated
                                width: list.width
                                height: rule ? (bare ? 9 : 34) : heading ? 28 : rich ? 7 + 19 + about.height + 7 : 30
                                radius: 5
                                color: !off && !rule && !heading && (press.containsMouse || index === menu.at) ? Theme.tint : "transparent"
                                opacity: off ? 0.45 : (press.pressed ? 0.8 : 1)
                                Icon {
                                    visible: line.rich
                                    x: 8
                                    y: 9
                                    name: line.modelData.icon || ""
                                    size: 16
                                    color: Theme.fgSubtle
                                }
                                Text {
                                    visible: line.rich
                                    x: 34
                                    y: 7
                                    text: line.modelData.name || ""
                                    color: Theme.fg
                                    font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.Medium }
                                }
                                Text {
                                    id: about
                                    visible: line.rich
                                    x: 34
                                    y: 26
                                    width: parent.width - 34 - 8
                                    wrapMode: Text.WordWrap
                                    lineHeight: 17
                                    lineHeightMode: Text.FixedHeight
                                    text: line.modelData.note || ""
                                    color: Theme.fgSubtle
                                    font { family: Theme.sans; pixelSize: Theme.textSmall }
                                }
                                // A line across, and the words for the rows under it.
                                Rectangle { visible: line.rule; x: -4; y: line.bare ? 4 : 5; width: parent.width + 8; height: 1; color: Theme.hair }
                                Text {
                                    visible: line.rule && !line.bare
                                    x: 10
                                    y: 14
                                    text: line.rule ? line.modelData.rule : ""
                                    color: Theme.fgSubtle
                                    font { family: Theme.sans; pixelSize: Theme.textSmall }
                                }
                                TickBox {
                                    visible: line.ticks
                                    x: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    on: line.modelData.tick === true
                                }
                                // The name of a group of rows, over them.
                                Text {
                                    visible: line.heading
                                    x: 10
                                    width: parent.width - 20
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideRight
                                    text: line.heading ? String(line.modelData.heading) : ""
                                    color: Theme.fgSubtle
                                    font { family: Theme.sans; pixelSize: Theme.textSmall; weight: Font.Medium }
                                }
                                Text {
                                    visible: !line.rich && !line.rule && !line.heading
                                    x: (line.ticks ? 36 : 10) + (line.modelData.inset ? 14 : 0)
                                    anchors.verticalCenter: parent.verticalCenter
                                    // (A long name is cut short before the shortcut's words, or the edge.)
                                    width: Math.min(implicitWidth, parent.width - x - 10 - (keysText.text !== "" ? keysText.implicitWidth + 12 : 0))
                                    elide: Text.ElideRight
                                    id: plainName
                                    text: line.modelData.name || ""
                                    color: Theme.fg
                                    font { family: Theme.sans; pixelSize: Theme.textUi }
                                }
                                Text {
                                    id: keysText
                                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                    text: line.modelData.keys || ""
                                    color: Theme.fgSubtle
                                    font { family: Theme.mono; pixelSize: Theme.textSmall }
                                }
                                MouseArea {
                                    id: press
                                    property bool pointerOnly: true
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: !line.rule && !line.heading
                                    cursorShape: line.off ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onClicked: if (!line.off) menu.choose(line.modelData.key)
                                }
                            }
                        }
                    }
                }
                // Where the view is in a menu that scrolls: a thin bar at the right, which takes no presses.
                Rectangle {
                    visible: flick.contentHeight > flick.height
                    x: card.width - 7
                    y: 4 + (flick.contentY / flick.contentHeight) * (card.height - 8)
                    width: 3
                    height: Math.max(20, (flick.height / flick.contentHeight) * (card.height - 8))
                    radius: 1.5
                    color: Theme.fgSubtle
                    opacity: 0.55
                }
            }
        }
    }
}

