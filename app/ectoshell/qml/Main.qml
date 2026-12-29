import QtQuick
import QtQuick.Window
import QtCore
import Ectoshell

// The window the design mock draws in its section 01: a title bar, then three columns parted by a seam: the
// Shells rail, the terminal with its session bar, and the shell's own column with its tab bar and browser.
// The rail and the column fold away from the title bar's two buttons; the terminal takes whatever width is left.
// A window holds one or more shells, as a terminal's window holds tabs: the rail lists them, the window shows one
// at a time and the rest keep running. Other windows' shells are not listed.
Window {
    id: win
    width: 1440
    height: 900
    // A room for the terminal that the folded columns never take away. The column counts at the width the person
    // gave it, not the width a larger window stretched it to: a window back from being maximized can then be as
    // narrow as it was.
    // The least width is set when what it counts changes, never bound to it: the column's width (`columnWidth`) comes
    // from the view's width, which comes from this window's, and a desktop widens a window to its least width at once,
    // so a bound least width went round in a circle ("Binding loop detected for property width" on WindowFrame).
    function fitMinimum() {
        minimumWidth = Theme.terminalMinWidth + (railOpen ? Theme.railWidth + Theme.seamWidth : 0) + (columnOpen && view ? Math.min(view.columnChosen, view.columnWidth) + Theme.seamWidth : 0)
    }
    Connections {
        target: win.view
        function onColumnChosenChanged() { Qt.callLater(win.fitMinimum) }
        function onColumnWidthChanged() { Qt.callLater(win.fitMinimum) }
    }
    minimumHeight: 360
    visible: !launch.hidden
    // The window itself is clear, so its corners can be round (the mock's `.win`: 10 pixels). The seam is the
    // ground of `root` below.
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint
    title: "Ectoshell" + (view && view.terminal.title ? ": " + view.terminal.title : "")

    // Closing this window ends the app: every other window the app opened goes with it (the settings, a panel's full
    // screen window) and the app quits, so no lone window is left holding the shells running.
    onClosing: {
        settings.hideSettings()
        chooser.cancel()
        for (var i = 0; i < views.length; i++)
            views[i].leaveFull()
        Qt.quit()
    }

    // Which sides are open. A check sets these.
    property bool railOpen: true
    property bool columnOpen: true
    // How far the rail is open while it folds and unfolds, from 0 (folded) to 1. The rail slides by it and the
    // terminal's column takes the room it leaves.
    property real railGrow: 1
    // How long a fold takes, in milliseconds, read again at each fold (see `motionMs`). Zero is no animation.
    property int foldMs: 180
    // Every shell this window holds, in the order of the rail, and the place of the one showing. `first` is the shell
    // the window opened with; the others are made by `newSession`.
    property var views: [first]
    property int at: 0
    // The shell showing, or null: a window can have none (the last one was closed), and then the shells' place is
    // blank until one is added from the rail's plus.
    readonly property var view: at >= 0 && at < views.length ? views[at] : null
    property int sessionsMade: 1
    // The note and the button the shells' place shows while the window holds none, for a check.
    readonly property alias emptyState: noShell
    // The person has this window in front of them, which is when a message to its shell counts as seen. (A
    // check, whose window is never in front, sets `pretendActive`.)
    property bool pretendActive: false
    readonly property bool attended: active || pretendActive || fullWin.active

    // How long a fold takes for this person, in milliseconds. Qt 6.11 has no reduced-motion setting of its own (its
    // `QAccessibilityHints` gets `motionPreference` in 6.12), so this reads KDE's own "Animation speed": the
    // `AnimationDurationFactor` in the `KDE` group of `kdeglobals`, where 1 is normal, less is faster and 0 is
    // instant. It is read from the file at each fold, so a change in the system settings shows at the next fold.
    function motionMs() {
        var factor = 1
        var reader = kdeConfig.createObject(win, { location: StandardPaths.writableLocation(StandardPaths.ConfigLocation) + "/kdeglobals" })
        if (reader !== null) {
            var said = parseFloat(reader.value("AnimationDurationFactor", 1))
            if (!isNaN(said) && said >= 0)
                factor = said
            reader.destroy()
        }
        var ms = Math.round(180 * factor)
        return ms < 1 ? 0 : ms
    }
    Component { id: kdeConfig; Settings { category: "KDE" } }

    // Light or dark, as the desktop is, and changed with it while the window is open. Qt says which the desktop
    // uses (1 is light, 2 is dark, 0 is not known, which stays dark); a check holds the window to one with
    // ECTO_SCHEME.
    readonly property int desktopScheme: Application.styleHints.colorScheme
    Binding { target: Theme; property: "light"; value: launch.scheme === "light" || (launch.scheme !== "dark" && win.desktopScheme === 1) }
    onRailOpenChanged: {
        foldMs = motionMs()
        railGrow = railOpen ? 1 : 0
        Qt.callLater(fitMinimum)
    }
    onColumnOpenChanged: { foldMs = motionMs(); Qt.callLater(fitMinimum) }
    Behavior on railGrow {
        enabled: win.foldMs > 0
        NumberAnimation { duration: win.foldMs; easing.type: Easing.OutCubic }
    }

    // What the shells of the other Ectoshell windows tell of themselves (see SessionView.qml's `published`). The
    // window lists none of them; it reads only the messages their Claude sent, to find the ones for its own shells.
    readonly property var theirs: {
        var list = []
        var others = JSON.parse(windows.others || "[]")
        for (var i = 0; i < others.length; i++) {
            var held = others[i].value && others[i].value.sessions ? others[i].value.sessions : []
            for (var k = 0; k < held.length; k++)
                list.push(held[k])
        }
        return list
    }
    // What each of this window's shells tells of itself.
    readonly property var mine: views.map(v => v.published)
    // The messages other shells sent the shell `sid`, oldest first: those of this window's other shells and those of
    // other windows'. A message is for a shell when it is addressed to its name in Claude Code (Claude adds a short
    // mark in brackets after the name when two shells share it).
    function inboxOf(sid, claudeName) {
        if (claudeName === "")
            return []
        var found = []
        var all = mine.filter(m => m.id !== sid).concat(theirs)
        for (var i = 0; i < all.length; i++) {
            var sent = all[i].sent || []
            for (var k = 0; k < sent.length; k++) {
                if (sent[k].to === claudeName || sent[k].to.indexOf(claudeName + " [") === 0)
                    found.push({ "from": all[i].claudeName || all[i].name, "text": sent[k].text, "at_ms": sent[k].at_ms })
            }
        }
        found.sort((a, b) => a.at_ms - b.at_ms)
        return found
    }
    // Tell the other windows, a moment after the last change so a burst goes out once.
    onMineChanged: tellWindows.restart()
    Timer { id: tellWindows; interval: 150; onTriggered: windows.publish(JSON.stringify({ "sessions": win.mine })) }

    // Start another shell in this window: the person's shell, in the folder of the one showing. It is the one showing.
    // With a command, the shell runs it once it is at its prompt (Claude Code, as the plus's menu starts it).
    function newSession(command) {
        sessionsMade += 1
        var made = shellComponent.createObject(sessions, { win: win, launch: launch, directory: view ? view.shell.path : "", sid: String(sessionsMade), startWith: command || "" })
        if (made === null)
            return
        made.ended.connect(() => win.closeSession(made))
        views = views.concat([made])
        at = views.length - 1
    }
    // What the rail's plus offers: a menu of new shells that start a kind of session at once, such as Claude Code,
    // with a tick for each of Claude Code's modes. The modes are Claude Code's own (`claude --help`), and what is
    // ticked is kept for the next time.
    readonly property var claudeModes: [
        { "key": "skip", "name": "Skip permissions", "flag": "--dangerously-skip-permissions" },
        { "key": "auto", "name": "Auto mode", "flag": "--permission-mode auto" },
        { "key": "acceptEdits", "name": "Accept edits", "flag": "--permission-mode acceptEdits" },
        { "key": "plan", "name": "Plan mode", "flag": "--permission-mode plan" },
        { "key": "dontAsk", "name": "Don't ask", "flag": "--permission-mode dontAsk" }]
    readonly property var claudeOlds: [
        { "key": "resume", "name": "Resume an old session", "flag": "--resume" },
        { "key": "continue", "name": "Continue the last session", "flag": "--continue" }]
    // The command a Claude Code session starts with, as ticked.
    function claudeCommand() {
        var words = ["claude"]
        var mode = claudeModes.find(m => m.key === prefs.claudeMode)
        var old = claudeOlds.find(o => o.key === prefs.claudeOld)
        if (mode) words.push(mode.flag)
        if (old) words.push(old.flag)
        // Remote Control is Claude Code's own (`claude --help`): the session can be carried on from a phone or
        // a browser. A tick here starts Claude Code with it; the session bar says how it stands.
        if (prefs.claudeRemote) words.push("--remote-control")
        return words.join(" ")
    }
    function startItems() {
        var rows = [{ "key": "shell", "name": "New shell", "keys": "Ctrl Shift T" }, { "key": "claude", "name": "New Claude Code session" },
                    { "rule": "Claude Code starts with" }]
        claudeModes.forEach(m => rows.push({ "key": "mode:" + m.key, "name": m.name, "tick": prefs.claudeMode === m.key }))
        rows.push({ "rule": "And takes up" })
        claudeOlds.forEach(o => rows.push({ "key": "old:" + o.key, "name": o.name, "tick": prefs.claudeOld === o.key }))
        rows.push({ "rule": "And can be reached from your phone" })
        rows.push({ "key": "remote", "name": "Remote Control", "tick": prefs.claudeRemote })
        return rows
    }
    function startChosen(key) {
        if (key === "shell") {
            newSession()
        } else if (key === "claude") {
            newSession(claudeCommand())
        } else {
            // One of each group at most: a tick on the one that is on takes it off.
            var part = key.split(":")
            if (key === "remote")
                prefs.claudeRemote = !prefs.claudeRemote
            else if (part[0] === "mode")
                prefs.claudeMode = prefs.claudeMode === part[1] ? "" : part[1]
            else
                prefs.claudeOld = prefs.claudeOld === part[1] ? "" : part[1]
            startMenu.setItems(startItems())
        }
    }
    readonly property alias startChoices: startMenu
    // The menu of a shell's row in the rail. Closing a shell with a program running in it ends the program, and the
    // row says so, since the menu is the only asking.
    function openRowMenu(index, item, x, y) {
        var shut = views[index]
        if (!shut)
            return
        var running = shut.row.atPrompt !== true && (shut.row.program || "") !== ""
        var words = running ? "Close shell and end " + shut.row.program : "Close shell"
        startMenu.openAt(item, x, y, [{ "key": "close", "name": words, "keys": index === at ? "Ctrl Shift W" : "" }], (key) => { if (key === "close") closeAsked(shut) })
    }
    function startFacts() {
        var menu = startMenu.facts()
        return { open: menu.open, items: menu.items, shells: views.length, mode: prefs.claudeMode, old: prefs.claudeOld, remote: prefs.claudeRemote, command: claudeCommand(), place: menu.place, asked: menu.asked, popup: menu.popup, height: menu.height, room: menu.room, hangs: menu.hangs, placement: menu.placement }
    }
    function showSession(index) {
        if (index >= 0 && index < views.length)
            at = index
    }
    // Show the next or the previous shell, going round from the last to the first as a terminal's tabs do.
    function stepSession(by) {
        showSession((at + by + views.length) % views.length)
    }
    // The person closes a row, and the shell is gone: from the rail and from the shells' place, with whatever ran in
    // it. The app stays. The program in the shell is hung up on, as closing a terminal's tab does; a row with a
    // program running asks first (SessionRow.qml).
    function closeAsked(shut) {
        closeSession(shut)
    }
    // A shell leaves the window: its program has ended, or the person closed it. The window does not go with its
    // last shell: with the last one gone the shells' place is blank until a shell is added, and the window closes
    // only by its own close button.
    function closeSession(gone) {
        var index = views.indexOf(gone)
        if (index < 0)
            return
        var left = views.filter(v => v !== gone)
        var showing = view === gone ? (left.length > 0 ? left[Math.min(index, left.length - 1)] : null) : view
        // The list and the place change together, so nothing in between reads a place past the list's end.
        at = 0
        views = left
        at = Math.max(0, left.indexOf(showing))
        gone.visible = false
        gone.destroy()
    }
    // The keyboard goes to the shell that comes to the front, a moment after, once every shell has settled.
    onViewChanged: { Qt.callLater(fitMinimum); Qt.callLater(() => { if (view) view.takeFocus() }) }
    Component {
        id: shellComponent
        SessionView { anchors.fill: parent }
    }
    // The shortcuts Konsole has for its tabs. While the keyboard is in a Browser tab, Ctrl+Shift+T and Ctrl+PgUp and
    // Ctrl+PgDown are the Browser's own (below), as they are in every browser.
    Shortcut { sequence: "Ctrl+Shift+T"; enabled: !win.browserKeys; onActivated: win.newSession() }
    Shortcut { sequence: "Ctrl+Shift+W"; onActivated: if (win.view) win.closeAsked(win.view) }
    Shortcut { sequence: "Ctrl+PgDown"; enabled: !win.browserKeys; onActivated: win.stepSession(1) }
    Shortcut { sequence: "Ctrl+PgUp"; enabled: !win.browserKeys; onActivated: win.stepSession(-1) }
    // The keys a browser keeps for its tabs before the page sees them (Chrome's reserved keys, and Firefox's): close the
    // tab, a new tab, the last closed tab again, and the next and the previous tab. Only while the keyboard is in one of
    // the Browser's tabs (the page, its address field, its find bar), in this window or its full screen one; anywhere
    // else these keys go where they always did (Ctrl+W to the shell). The Browser's other keys are the page's first, as
    // in Chrome, and the Browser takes those the page leaves (BrowserPage.qml's `pageKey`).
    readonly property bool browserKeys: view !== null && (win.active || fullWin.active) && view.browserTabs.indexOf(view.keyPanel()) >= 0
    Shortcut { sequences: ["Ctrl+W", "Ctrl+F4"]; context: Qt.ApplicationShortcut; enabled: win.browserKeys; onActivated: win.view.browserKey("close", 0) }
    Shortcut { sequence: "Ctrl+T"; context: Qt.ApplicationShortcut; enabled: win.browserKeys; onActivated: win.view.browserKey("new", 0) }
    Shortcut { sequence: "Ctrl+Shift+T"; context: Qt.ApplicationShortcut; enabled: win.browserKeys; onActivated: win.view.browserKey("reopen", 0) }
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; context: Qt.ApplicationShortcut; enabled: win.browserKeys; onActivated: win.view.browserKey("step", 1) }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]; context: Qt.ApplicationShortcut; enabled: win.browserKeys; onActivated: win.view.browserKey("step", -1) }

    // The keyboard's regions. Tab goes through the buttons and controls one after the other, but in the terminal and in the
    // writing box Tab belongs to the shell (completion, a tab character), and in a Browser page to the page, so Tab cannot
    // leave them. F6 does, as in a browser and in Windows' own programs (Chrome's "F6 and Shift+F6 switch to the next
    // pane"): it goes to the next region in reading order, Shift+F6 to the one before, and past the last it starts again:
    // the title bar, the Shells rail, the shell (its writing box, or its terminal while a program has it) and the shell's
    // column (on the tab of the panel showing). Escape from a control the keyboard has reached goes back to the shell.
    // Where a program running in the terminal has the keys (there is no writing box to write in), F6 is the program's own
    // (an editor, a file manager and a process viewer use it) and Ctrl+F6 (Ctrl+Shift+F6 backwards) is the region key.
    readonly property var regionNames: ["titlebar", "rail", "shell", "column"]
    function within(ancestor, item) {
        for (var at = item; at; at = at.parent) {
            if (at === ancestor)
                return true
        }
        return false
    }
    function regionShown(name) {
        if (name === "titlebar")
            return true
        if (name === "rail")
            return railOpen && railGrow >= 1 && rail.visible
        if (name === "shell")
            return view !== null
        return view !== null && columnOpen && view.unfurl >= 1
    }
    // The region the keyboard is in ("" for none: another window's, or nothing).
    function regionOf(item) {
        if (!item)
            return ""
        if (within(titleBar, item))
            return "titlebar"
        if (within(rail, item))
            return "rail"
        if (view !== null && within(view.columnView, item))
            return "column"
        if (view !== null && within(view, item))
            return "shell"
        return ""
    }
    function firstTabbable(root) {
        var one = root.nextItemInFocusChain(true)
        return one && within(root, one) ? one : null
    }
    function enterRegion(name) {
        var to = null
        if (name === "titlebar") {
            to = firstTabbable(titleBar)
        } else if (name === "rail") {
            to = rail.rowItems[at] && rail.rowItems[at].visible ? rail.rowItems[at] : firstTabbable(rail)
        } else if (name === "shell") {
            view.takeFocus()
            return true
        } else if (view !== null) {
            to = view.tabBar.currentTab() || firstTabbable(view.columnView)
        }
        if (to === null)
            return false
        to.forceActiveFocus(Qt.TabFocusReason)
        return true
    }
    // F6, Shift+F6 (and Ctrl+F6, Ctrl+Shift+F6): true when the key was the region key and was taken.
    function regionKey(event) {
        if (event.key !== Qt.Key_F6 || event.isAutoRepeat || (event.modifiers & (Qt.AltModifier | Qt.MetaModifier)))
            return false
        var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
        var programHasKeys = view !== null && !view.box.live && view.terminal.activeFocus
        if (programHasKeys && !ctrl)
            return false
        var shown = regionNames.filter(n => regionShown(n))
        var here = shown.indexOf(regionOf(activeFocusItem))
        var forward = (event.modifiers & Qt.ShiftModifier) === 0
        // From nowhere in these regions, the keyboard goes to the shell.
        var to = here < 0 ? shown.indexOf("shell") : (here + (forward ? 1 : shown.length - 1)) % shown.length
        for (var tries = 0; tries < shown.length; tries++) {
            if (enterRegion(shown[to]))
                break
            to = (to + (forward ? 1 : shown.length - 1)) % shown.length
        }
        event.accepted = true
        return true
    }
    // Escape from a control the keyboard has reached by Tab or a region key goes back to the shell.
    function leaveToShell() {
        var at = activeFocusItem
        if (!at || KeyboardFocus.item !== at || view === null)
            return false
        view.takeFocus()
        return true
    }
    // For a check: how this window is dressed (its bar, its edges, its corners), as a window of the app's own is
    // (AppWindow.qml's `dress`).
    function dress() {
        return { frameless: (flags & Qt.FramelessWindowHint) !== 0, clear: String(color), title: title, bar: titleBar.facts(), search: titleBar.searchFacts(),
                 edges: root.edges.facts(), rounded: root.roundCorners, size: [width, height] }
    }
    // Where the rail and the main column are, for a check that reads a fold in the middle.
    function foldFacts() {
        return { railOpen: railOpen, railGrow: railGrow, foldMs: foldMs, railX: rail.x, railWidth: rail.width, railVisible: rail.visible,
                 mainX: sessions.x, mainWidth: sessions.width }
    }
    // Full screen, as in Chrome: while the shell showing has a panel full (its `fullPanel`), the panel is moved into a
    // window of its own on black, over everything (FullWindow.qml). This window is not touched: it keeps its size,
    // its place and its state, and the panel is back in its column when it leaves.
    readonly property alias fullHost: fullWin.stage
    readonly property alias fullWindow: fullWin
    readonly property bool fullWanted: view !== null && view.fullPanel !== ""
    FullWindow {
        id: fullWin
        host: win
        wanted: win.fullWanted
        kept: launch.hidden
        onLeft: if (win.view) win.view.leaveFull()
    }

    Launch { id: launch }
    // The app's own file chooser (FileChooser.qml), for a page's file input: modal to this window and centered on it.
    readonly property alias fileChooser: chooser
    FileChooser {
        id: chooser
        launch: launch
        kept: launch.hidden
        host: win
    }
    Machine { id: machine }
    // Notices on the desktop: a shell that starts waiting while this window is not the one in front says so there,
    // with the request's own answers (see SessionView.qml's `noticeNow`).
    Notices {
        id: notices
        onChosen: (key, action) => {
            var index = win.views.findIndex(v => v.noticeKey === key)
            if (index < 0)
                return
            var shell = win.views[index]
            shell.noticeKey = ""
            if (action === "allow" || action === "deny") {
                shell.hooks.answer(action === "allow", false, "")
            } else {
                // The way to the shell: a card that waits is in the shell's window, under a full screen window.
                shell.leaveFull()
                win.showSession(index)
                win.raise()
                win.requestActivate()
            }
        }
    }
    readonly property alias desktopNotices: notices
    // The desktop marks this window when a shell in it wants the person (see SessionView.qml's `wantPerson`).
    WindowAttention { id: attention; window: win }
    function wantPerson() {
        if (!attended)
            attention.ask()
    }
    readonly property bool noticesOn: prefs.notices
    readonly property bool blocksOn: prefs.blocks
    readonly property bool ownPromptOn: prefs.ownPrompt
    readonly property bool guardOn: prefs.guard
    // What plain Up and Down do in a writing box: "cursor" (move between lines) or "history" (walk the commands).
    readonly property string upDownMode: prefs.upDown
    // The writing box's own switch sets it too.
    function setUpDown(mode) { prefs.upDown = mode }
    // Back in front, the person sees the shell showing: its notice is taken back.
    onActiveChanged: if (active && view) view.dropNotice()
    // The plan's usage limits, read by Ectoshell itself from Claude Code.
    PlanLimits { id: planLimits }
    // How many of the window's shells have a Usage panel open. The app starts with none: the person adds one from
    // the plus at the end of a column's tabs.
    property int usageOpen: 0
    // The Usage panel can be added while the limits are switched on in the settings.
    readonly property bool limitsOn: prefs.limits
    // What Claude Code's own records on this machine say was used, for the Usage panel's graph. They are read
    // only while a Usage panel is showing.
    PlanUsage { id: planUsage }
    readonly property var usageSpent: planUsage.spent === "" ? null : JSON.parse(planUsage.spent)
    readonly property double limitsReadMs: planLimits.readMs
    readonly property bool usageWatched: columnOpen && view !== null && view.panel === "usage" && limitsShown.length > 0
    onUsageWatchedChanged: planUsage.watch(usageWatched)
    // The settings, in a window of their own (SettingsWindow.qml), opened from the gear in the rail's heading.
    SettingsWindow {
        id: settings
        prefs: prefs
        kept: launch.hidden
        hasCard: machine.hasCard
        limitNames: win.limitsRead.map(l => l.name)
        fiveHourName: planLimits.fiveHourName
    }
    // What the person has set (see SettingsCard.qml), kept in a file of their config folder. Each has the word it
    // is kept under and what it is before anything is set.
    Settings {
        id: prefs
        location: launch.settingsFile
        category: "Rail"
        property bool resources: true
        property bool cpu: true
        property bool gpu: true
        property bool ram: true
        property bool vram: true
        property bool limits: true
        // The limits not to show, by the names Claude Code gives them, one a line.
        property string limitsHidden: ""
        // Minutes between readings of the limits.
        property int limitsEvery: 5
        // Tell the desktop when a shell starts waiting while this window is not in front.
        property bool notices: true
        // Show a shell's commands as blocks. Read when a shell opens.
        property bool blocks: true
        // Leave the shell's prompt as the person set it, in place of Ectoshell's own. Read when a shell opens.
        property bool ownPrompt: false
        // Shortcut protection: Ctrl+C copies what is selected, and Ctrl+C and Ctrl+D reach a program only at a
        // second press. Off until the person ticks it: the keys act as in any terminal.
        property bool guard: false
        // What plain Up and Down do in the writing box: "cursor" moves the cursor between the lines of the words
        // (and to their start or end from the first or last line); "history" walks the shell's commands from the
        // first or last line, as a shell does. Ctrl Up and Ctrl Down walk the history in both.
        property string upDown: "cursor"
        // How a Claude Code started from the plus starts: its permission mode ("" for its own; "skip" for
        // --dangerously-skip-permissions; otherwise the mode's own name), and whether it takes up an old
        // session ("" for a new one; "resume" for a choice of old ones; "continue" for the last).
        property string claudeMode: ""
        property string claudeOld: ""
        property bool claudeRemote: false
        // The size the person left the settings window at (0 until it has been resized), kept for the next time.
        property int settingsWidth: 0
        property int settingsHeight: 0
    }
    readonly property var limitsRead: JSON.parse(planLimits.readings || "[]")
    // The limits the Usage panel shows: those read, without the ones the settings leave out; none while the
    // limits are switched off.
    readonly property var limitsShown: prefs.limits ? limitsRead.filter(l => (prefs.limitsHidden || "").split("\n").indexOf(l.name) < 0) : []
    // The limits are read only while something shows them: a shell's Usage panel, or the settings, which list
    // them by name. Otherwise, and with the limits switched off, nothing reads them, so no Claude Code run is
    // started for them; with every PC resource off nothing reads the machine.
    readonly property int limitsPace: prefs.limits && (usageOpen > 0 || settings.open) ? prefs.limitsEvery * 60 : 0
    onLimitsPaceChanged: planLimits.pace(limitsPace)
    readonly property var resourcesShown: prefs.resources ? ["cpu", "gpu", "ram", "vram"].filter(k => prefs[k]) : []
    onResourcesShownChanged: machine.watch(resourcesShown.length > 0)
    Component.onCompleted: { fitMinimum(); Tips.kept = launch.hidden; planLimits.pace(limitsPace); machine.watch(resourcesShown.length > 0); planUsage.watch(usageWatched) }
    // The other Ectoshell windows of this person on this machine.
    Windows { id: windows }
    TestDriver {
        launch: launch; win: win; target: win; view: win.view; search: search; card: sessionCardLoader.item; machineCard: machineCard; rail: rail; settingsCard: settings; prefs: prefs
        term: win.view ? win.view.terminal : null; panel: win.view ? win.view.tabItem(onTab) : null; writing: win.view ? win.view.box : null
        claude: win.view ? win.view.hooks : null; runs: win.view ? win.view.commands : null
        media: win.view ? win.view.mediaView : null; form: win.view ? win.view.formView : null; chartPanel: win.view ? win.view.chartView : null
    }

    // Everything sits in the window's frame (WindowFrame.qml: round corners, edges to resize by, the desktop's shadow),
    // sized from the window's own numbers.
    WindowFrame {
        id: root
        window: win
        // What no control took: the region key, and Escape back to the shell (see `regionKey`).
        Keys.onPressed: (event) => win.regionKey(event)
        Keys.onEscapePressed: (event) => { if (win.leaveToShell()) event.accepted = true; else event.accepted = false }

        TitleBar {
            id: titleBar
            window: win
            railOpen: win.railOpen
            columnOpen: win.columnOpen
            session: win.railOpen || !win.view ? null : win.view.row
            anchors { left: parent.left; right: parent.right; top: parent.top }
            onToggleRail: win.railOpen = !win.railOpen
            onToggleColumn: win.columnOpen = !win.columnOpen
            onOpenSearch: search.open()
        }

        // The body's ground is the seam; each column sits a pixel from the next, so the seam shows between them.
        Item {
            id: body
            anchors { left: parent.left; right: parent.right; top: titleBar.bottom; bottom: parent.bottom }

            SessionsRail {
                id: rail
                visible: win.railGrow > 0
                // The rail slides out to the left as it folds, and the main column follows its edge.
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; leftMargin: -(1 - win.railGrow) * Theme.railWidth }
                width: Theme.railWidth
                shells: win.views
                at: win.at
                onPick: (index) => win.showSession(index)
                onNewShell: win.newSession()
                onPlusPressed: (button) => startMenu.openAt(button, 0, button.height + 4, win.startItems(), (key) => win.startChosen(key), null, null,
                                                            { "control": { "x": 0, "y": 0, "width": button.width, "height": button.height } })
                onCloseShell: (index) => win.closeAsked(win.views[index])
                onRowMenu: (index, item, x, y) => win.openRowMenu(index, item, x, y)
                // A yes or no given on a shell's row goes to that shell's Claude Code.
                onAnswerShell: (index, allow) => win.views[index].hooks.answer(allow, false, "")
                agents: win.view ? win.view.agents : []
                pickedAgent: win.view ? win.view.agentId : ""
                onPickAgent: (id) => { if (win.view) { win.view.agentId = id; if (id === "") win.view.takeFocus() } }
                cpu: machine.cpu
                ram: machine.ram
                gpu: machine.gpu
                vram: machine.vram
                hasCard: machine.hasCard
                resourcesShown: win.resourcesShown
                onOpenSettings: settings.showSettings()
            }

            // The window's shells, one on top of the others. With none, their place is the terminal's own ground
            // with a note and a button that starts one: a window is never an empty shell.
            Item {
                id: sessions
                anchors {
                    left: rail.right
                    leftMargin: Theme.seamWidth * win.railGrow
                    right: parent.right
                    top: parent.top
                    bottom: parent.bottom
                }
                Rectangle {
                    id: noShell
                    anchors.fill: parent
                    visible: win.view === null
                    color: Theme.termBg
                    readonly property alias note: noShellNote
                    readonly property alias button: noShellButton
                    Column {
                        anchors.centerIn: parent
                        spacing: 12
                        Text {
                            id: noShellNote
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "No shell is open. Start one to work in this window."
                            color: Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: Theme.textUi }
                        }
                        Button {
                            id: noShellButton
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "New shell"
                            keys: "Ctrl Shift T"
                            onClicked: win.newSession()
                        }
                    }
                }
                SessionView {
                    id: first
                    anchors.fill: parent
                    win: win
                    launch: launch
                    sid: "1"
                    program: launch.program
                    startBrowser: launch.browser
                    onEnded: win.closeSession(first)
                }
            }
        }

        // The hover card of the shell whose row the pointer is on, beside its row in the rail. (There is none while
        // the window has no shell.)
        Loader {
            id: sessionCardLoader
            anchors.fill: parent
            active: win.view !== null
            sourceComponent: SessionCard {
            id: sessionCard
            // The shell whose row the pointer last rested on, kept while the card shows, so the card stays that
            // shell's while the pointer crosses to it. (A check holds the pointer on the row of the shell showing.)
            property int heldAt: -1
            Connections { target: rail; function onHoverAtChanged() { if (rail.hoverAt >= 0) sessionCard.heldAt = rail.hoverAt } }
            readonly property int lookAt: rail.hoverAt >= 0 ? rail.hoverAt
                : sessionCard.shown && sessionCard.heldAt >= 0 && sessionCard.heldAt < win.views.length ? sessionCard.heldAt : -1
            readonly property var of: lookAt >= 0 && lookAt < win.views.length ? win.views[lookAt] : win.view
            claude: of.hooks
            session: of.shell
            sessionName: of.name
            remote: of.remote
            startedMs: of.startedMs
            panelNames: of.panelList.map(p => p.name)
            row: rail.hoverAt >= 0 ? rail.hoverRow : lookAt >= 0 && rail.rowItems[lookAt] ? rail.rowItems[lookAt] : rail.shownRow
            hovering: win.railOpen && rail.hoverAt >= 0
            onAnswered: (allow, remember) => of.hooks.answer(allow, remember, "")
            onReviewed: {
                var index = win.views.indexOf(of)
                if (index >= 0)
                    win.showSession(index)
            }
            }
        }

        // The machine's hover card, beside its readings at the rail's foot.
        MachineCard {
            id: machineCard
            anchors.fill: parent
            details: machine.details === "" ? null : JSON.parse(machine.details)
            cpu: machine.cpu
            gpu: machine.gpu
            hasCard: machine.hasCard
            strip: rail.machineReadings
            hovering: win.railOpen && rail.machineHover
            onWanted: (on) => machine.detail(on)
        }
        // The search, over everything but the window's edges.
        // What the rail's plus starts: a pop-up menu (a window of its own, see ContextMenu.qml).
        ContextMenu { id: startMenu; kept: launch.hidden }

        SearchPalette {
            id: search
            anchors.fill: parent
            z: 50
            shells: win.views.map(v => ({ "sid": v.sid, "name": v.name, "status": v.hooks.status }))
            shownShell: win.view ? win.view.sid : ""
            runList: JSON.parse((win.view && win.view.commands.list) || "[]")
            claudeCommands: JSON.parse((win.view && win.view.hooks.commands) || "[]")
            panels: win.view ? win.view.panelList.concat(win.view.panelsClosed) : []
            onPickedShell: (sid) => {
                var index = win.views.findIndex(v => v.sid === sid)
                if (index >= 0 && index !== win.at)
                    win.showSession(index)
                else
                    // The keyboard goes where this shell takes it: its writing box when that shows, else its terminal.
                    if (win.view)
                        win.view.takeFocus()
            }
            // The command is set in the writing box and not run, when the box is there to take it.
            onPickedCommand: (text) => { if (win.view && win.view.box.live) win.view.box.place(text) }
            onPickedPanel: (key) => { if (win.view) win.view.showPanel(key) }
        }
    }
}
