import QtQuick
import QtCore
import Ectoshell

// One session: its terminal with the session bar and the writing box, and beside it the session's own column of
// panels. A window holds one of these for each of its sessions and shows one at a time; the others keep running.
// Everything a session owns lives here: what Claude Code says about it, its commands, its pictures and charts, the
// files Claude changed, its browser page, and the question it is waiting on.
Item {
    id: view
    // The window, for the two things every session shares: whether the column is open, and the window's size.
    required property var win
    required property var launch
    // What the terminal runs (empty for the person's shell), where it starts, and the page its browser opens with.
    property string program: ""
    property string directory: ""
    property string startBrowser: ""
    // The shell's place among this window's shells, given by the window and never reused. It is also how the
    // window tells which shell showing is this one.
    property string sid: ""
    readonly property bool showing: win.view === view
    visible: showing
    // The panel that is full screen, as in Chrome: "" for none, "browser" or "media". The panel is moved into the
    // window's `fullHost`, the stage of a full screen window of its own, while it is (see the slots in the column and
    // FullWindow.qml); this shell's window is not changed.
    property string fullPanel: ""
    // Leave full screen. The page of the Browser panel is asked to leave too, and the panel goes back at once.
    function leaveFull() {
        if (fullPanel === "browser" && browserLoader.item !== null)
            browserLoader.item.tell("leaveFull", null)
        fullPanel = ""
    }
    // The keyboard stays with the panel that was moved: a moved item may lose it. (A moment after, once it has settled.)
    // When the panel is no longer the one showing (something else chose another panel while this one was full), or a
    // card is asking for an answer, the keyboard goes to the shell's own places instead: nothing is left holding it.
    property string fullWas: ""
    onFullPanelChanged: {
        var moved = fullPanel !== "" ? fullPanel : fullWas
        fullWas = fullPanel
        Qt.callLater(() => {
            if (!showing)
                return
            if (fullPanel === "" && (panel !== moved || claude.requestId > 0)) {
                keyboardToShell()
                return
            }
            if (panel !== moved)
                return
            if (moved === "media")
                mediaPanel.forceActiveFocus()
            else if (moved === "browser" && browserLoader.item !== null)
                browserLoader.item.forceActiveFocus()
        })
    }
    // The Browser page went full screen or left it, by its own button or script. A page that is not in front is not given it.
    function pageFull(on) {
        if (!on) {
            if (fullPanel === "browser")
                fullPanel = ""
        } else if (showing && panel === "browser" && fullPanel === "") {
            fullPanel = "browser"
        } else if (browserLoader.item !== null) {
            browserLoader.item.tell("leaveFull", null)
        }
    }
    // Full screen ends when what is full is no longer showing: this shell goes behind another, the page is gone, another
    // panel is chosen, or the Media panel's item is not a video.
    onBrowserUrlChanged: {
        if (browserUrl === "") {
            if (fullPanel === "browser")
                leaveFull()
            // (The inspector goes with the page it inspects.)
            closeDevTools("browser")
        }
    }
    // When the shell began, for the hover card's "Started".
    readonly property double startedMs: Date.now()
    // The session's name: the one Claude Code has for it while a Claude Code is heard from in the session, else what
    // its program calls itself (the terminal's title), else the program's own name, else the name of the program in
    // front (a shell that sets no title, as zsh does not by itself, is named for itself).
    // (Claude Code leads its terminal title with a mark of its own, which is not part of the name.)
    readonly property string name: claude.status !== "none" && claude.name !== "" ? claude.name
        : ((claude.status !== "none" ? term.title.replace(/^[^A-Za-z0-9\s]+\s+/, "") : term.title) || program.split("/").pop() || session.program)
    // The messages other sessions sent this one, oldest first: a list of {from, text, at_ms}. And when the person
    // last had this session in front of them, which is when its messages count as seen.
    readonly property var inbox: win.inboxOf(sid, claude.name)
    readonly property var newest: inbox.length > 0 ? inbox[inbox.length - 1] : null
    property double seenAt: 0
    readonly property bool attended: win.attended
    function markSeen() { if (attended && showing && newest !== null) seenAt = Math.max(seenAt, newest.at_ms) }
    onAttendedChanged: markSeen()
    onShowingChanged: {
        markSeen()
        if (!showing)
            leaveFull()
    }
    onNewestChanged: markSeen()
    // What this window tells the others about its session: its name in Claude Code and the messages it sent, with
    // what its row says.
    readonly property var published: Object.assign({}, facts, {
        "id": sid, "claudeName": claude.name, "sent": JSON.parse(claude.sent || "[]")
    })
    // The session as the rail's row describes it (see SessionRow.qml): what the session itself knows, and then the
    // newest message another session sent it. The two are apart because the message comes from what every
    // session publishes, this one's facts among them.
    readonly property var row: Object.assign({}, facts, {
        "message": newest !== null ? { "from": newest.from, "text": newest.text, "fresh": newest.at_ms > seenAt } : null,
        // The yes or no Claude Code waits on, for the row to ask while another shell is in front.
        "request": claude.requestId > 0 && claude.requestKind === "permission"
            ? { "who": claude.requestTool === "Bash" ? "Bash command" : claude.requestTool, "what": claude.requestWhat } : null
    })
    readonly property var facts: ({
        "name": name, "program": session.program, "atPrompt": session.atPrompt, "status": claude.status, "since": claude.since, "doing": claude.doing,
        "task": claude.task, "tasksDone": claude.tasksDone, "tasksTotal": claude.tasksTotal,
        "agentsRunning": claude.agentsRunning, "context": claude.context,
        // What it waits on, when that is an answer in words and not a yes or no (the mock's "A question for you").
        "word": claude.requestId > 0 && (claude.requestKind === "question" || claude.requestKind === "form") ? "A question for you" : ""
    })
    // The session's program has ended.
    signal ended()
    // Shift Left and Right show the previous and the next shell, as they show Konsole's tabs: always while the
    // terminal has the keys, and in the writing box while it holds no words (with words in it they choose
    // letters, as in any text field). With one shell they are the program's or the box's own.
    function shellKey(event, inBox) {
        var mods = event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)
        if (mods !== Qt.ShiftModifier || (event.key !== Qt.Key_Left && event.key !== Qt.Key_Right) || win.views.length < 2)
            return false
        if (inBox && (writing.hasText || writing.asking))
            return false
        win.stepSession(event.key === Qt.Key_Left ? -1 : 1)
        return true
    }
    // The parts the window and the test driver reach.
    readonly property alias terminal: term
    readonly property alias hooks: claude
    readonly property alias shell: session
    readonly property alias commands: runs
    readonly property alias box: writing
    readonly property alias dropArea: drops
    readonly property alias dropMark: dropRing
    readonly property alias typingHelps: helps
    readonly property alias scrollBar: scrollThumb
    readonly property alias helpMenu: helpList
    readonly property var browser: browserLoader.item
    readonly property alias columnView: column
    readonly property alias tabBar: tabs
    readonly property alias mediaView: mediaPanel
    readonly property alias processesPanel: processes
    readonly property alias agentPane: agentView
    readonly property alias pictureRows: pictures
    readonly property alias formView: formCard
    readonly property alias menuView: menu
    readonly property var chartView: chartLoader.item
    // Run a finished command again. At the shell's own prompt it runs. With Claude Code in front it is set in the
    // writing box as a shell line for Claude Code (its "!" form) and left for the person to send.
    // A command to run once the shell is first at its prompt (a Claude Code started from the rail's plus).
    property string startWith: ""
    Connections {
        target: session
        function onAtPromptChanged() {
            if (session.atPrompt && view.startWith !== "")
                starting.start()
        }
    }
    // (A moment after the shell is seen at its prompt: its own setup has then been read.)
    Timer {
        id: starting
        interval: 500
        onTriggered: {
            var command = view.startWith
            view.startWith = ""
            if (command !== "" && !term.exited) {
                term.paste(command)
                term.sendKey(Qt.Key_Return, 0, "\r")
            }
        }
    }
    // How the shell's commands ended, newest last ({command, code, atMs}), and the blocks already noted.
    property var blockEnds: []
    property var blockEndsSeen: ({})
    // The panel in view when the person last sent a command; "-" before any was sent.
    property string panelWhenSent: "-"
    function runAgain(command) {
        if (!writing.live)
            return
        panelWhenSent = panel
        if (writing.toClaude) {
            writing.place("! " + command)
        } else {
            term.paste(command)
            term.sendKey(Qt.Key_Return, 0, "\r")
        }
    }
    // Put the keyboard where this session takes it: its writing box when that shows, else its terminal.
    function takeFocus() {
        if (form !== null)
            formCard.forceActiveFocus()
        else if (writing.live)
            writing.takeFocus()
        else
            term.forceActiveFocus()
    }

    // The panel showing in the column: "processes" or "browser".
    // The Browser panel's page; empty while no browser is open.
    property string browserUrl: startBrowser
    property string panel: startBrowser !== "" ? "browser" : "processes"
    // The session's pictures and videos (see MediaPanel.qml), and which one shows. A tab that gains something while
    // another panel is showing is marked and does not take the column.
    property var media: []
    property int mediaAt: -1
    property bool mediaNews: false
    function addMedia(path, kind, by, how, caption, atMs) {
        var list = media.filter(m => m.path !== path)
        list.push({ path: path, kind: kind, caption: caption, by: by, how: how, atMs: atMs })
        media = list
        mediaAt = list.length - 1
    }
    // The session's subagents, and the one whose work the main column shows ("" for the session's own terminal).
    readonly property var agents: JSON.parse(claude.agents || "[]")
    property string agentId: ""
    readonly property var pickedAgent: agents.find(a => a.id === agentId) || null
    // The chart showing in the Chart panel: {title, url, atMs}, or null. And the tool call waiting to hear how
    // its drawing went.
    property var chart: null
    property var chartCall: null
    function css(color) {
        return "rgba(" + Math.round(color.r * 255) + "," + Math.round(color.g * 255) + "," + Math.round(color.b * 255) + "," + color.a + ")"
    }
    // The window's colors for the chart's page, and the series colors in their fixed order. The series colors were
    // checked against both panel grounds with the chart guidance's validator on November 16, 2026.
    function chartTokens() {
        var names = ["panel", "pop", "fg", "fgMuted", "fgSubtle", "hair", "borderStrong", "bgLift", "error"]
        var colors = {}
        for (var i = 0; i < names.length; i++)
            colors[names[i]] = css(Theme[names[i]])
        return JSON.stringify({ colors: colors, series: Theme.light
            ? ["#2a78d6", "#eb6834", "#1baf7a", "#eda100", "#e87ba4", "#008300", "#6250d6", "#e34948"]
            : ["#3987e5", "#d95926", "#199e70", "#c98500", "#d55181", "#0ca30c", "#9085e9", "#e66767"] })
    }
    Timer {
        // Tell Claude how the chart's drawing went, once its page has said.
        interval: 100
        repeat: true
        running: view.chartCall !== null
        onTriggered: {
            var call = view.chartCall
            var outcome = chartLoader.item ? chartLoader.item.outcome : ""
            if (outcome.indexOf("ok:") === 0) {
                var rows = parseInt(outcome.slice(3))
                claude.finishCall(call.id, "The chart is showing in the Chart panel" + (rows > 0 ? ", with the chart's " + rows + " rows in a table under the chart." : "."), false)
            } else if (outcome.indexOf("error:") === 0) {
                claude.finishCall(call.id, "The chart could not be drawn: " + outcome.slice(6), true)
            } else if (Date.now() > call.until) {
                claude.finishCall(call.id, "The chart's page did not finish drawing in time.", true)
            } else {
                return
            }
            view.chartCall = null
        }
    }
    // What an MCP server asks the person for, while one waits: a form or an address to open (see FormCard.qml).
    readonly property var form: claude.requestId > 0 && claude.requestKind === "form" && claude.requestForm !== "" ? JSON.parse(claude.requestForm) : null
    // The last address the person chose to open from a form. A check reads it; a check opens nothing outside.
    property string openedOutside: ""
    // Open an address in the person's own browser (or a file in the program the desktop opens it with). A check
    // opens nothing on the person's desktop: the address is only kept.
    // The Browser page's own menu, asked for with the secondary button on the page: the window's menu at that place,
    // and what is chosen goes back to the page (a link opened in the person's own browser is opened here).
    // The menu is a window of its own whose parent is the window the page is in, which is the full screen window while the
    // page is full, so it opens there as it does in the column. However it closes, the page is told.
    function pageMenu(panel, asked) {
        // A drop-down list hangs from its select, whose box the menu is told so that it opens above the select where there is no room
        // below it (the page's menu names the box itself, or it is found from the list the page asked about).
        var control = asked.control || null
        var listAsked = !control && asked.choosing ? panel.pageProperty("selectAsk") : null
        if (listAsked && Number(listAsked.w) > 0) {
            var across = Number(asked.minWidth) / Number(listAsked.w)
            var tall = Number(listAsked.h) * across
            control = { "x": asked.x, "y": asked.y - tall, "width": Number(asked.minWidth), "height": tall }
        }
        menu.openAt(panel, asked.x, asked.y, asked.items, (key) => {
            if (key === "outside")
                view.openOutside(asked.link)
            else
                panel.tell("menu", key)
        }, null, () => panel.tell("menuClosed", asked.serial !== undefined ? asked.serial : null), { "minWidth": asked.minWidth, "start": asked.start, "choosing": asked.choosing, "control": control })
    }
    // Tabs of the Browser, beside its first one (the panel "browser", where `browser_open` opens a page): a link or a script
    // that asks for a new tab, a page's source, and a tab Claude opens. Each is a panel of its own in the column, keyed
    // "browser:<number>", with a page of its own that is let go with the tab. The model holds what the pages are made from
    // and never changes under them, so a new tab does not load the others again; `extraTabs` lists them for the tab bar.
    // Claude's browser tools see every one of them (see `handPages`).
    ListModel { id: extraModel }
    property var extraTabs: []
    property int extraSerial: 0
    // A tab's name: the page's title, or its host while it has none, shortened to what a tab holds.
    function tabName(title, address, source) {
        var text = String(title || "").trim()
        if (String(address) === "about:blank")
            text = "New tab"
        if (text === "") {
            var found = /^(?:view-source:)?[a-z][a-z0-9+.-]*:\/\/([^\/?#]*)/i.exec(String(address))
            text = found && found[1] !== "" ? found[1] : String(address)
        }
        text = text.length > 24 ? text.slice(0, 23) + "…" : text
        return source ? "Source: " + text : text
    }
    // Open a tab on `url` after the tab it was asked from (`from`, a panel's key). A tab asked for in the background does
    // not take the column or the keyboard; any other comes forward. The new tab's key is the answer.
    function openTab(url, background, source, from, label) {
        extraSerial += 1
        var key = "browser:" + extraSerial
        extraModel.append({ "key": key, "address": url, "isSource": source === true })
        // It stands right after the tabs already opened from the same page, or after the page itself.
        var order = tabOrder.slice()
        var at = order.indexOf(from)
        extraTabs.forEach(t => { if (t.from === from && order.indexOf(t.key) > at) at = order.indexOf(t.key) })
        order.splice(at >= 0 ? at + 1 : order.length, 0, key)
        tabOrder = order
        extraTabs = extraTabs.concat([{ "key": key, "icon": "globe", "name": tabName(label || "", url, source === true), "source": source === true, "from": from }])
        if (!background)
            showPanel(key)
        return key
    }
    // A page asked for a tab: `{url, background, source}`, from the panel `from`.
    function openTabFrom(from, asked) {
        openTab(String(asked.url), asked.background === true, asked.source === true, from, asked.label)
    }
    // The page of a tab, by its key (null when there is none).
    function extraItem(key) {
        for (var i = 0; i < extraPages.count; i++) {
            var item = extraPages.itemAt(i)
            if (item && item.key === key)
                return item
        }
        return null
    }
    // Claude's browser tools see this session's Browser tabs, each by its page's DevTools id, and no other page of the
    // browser (a chart, an inspector, another session's tab). A page has its id a moment after it is made; what is known
    // is kept here by the tab's key, because a page that goes to a new address has none for a moment, and is forgotten as
    // the tab goes. The relay tells Claude's tools of a tab that comes or goes while they are connected.
    property var pageIds: ({})
    readonly property var browserTabs: panelList.map(p => p.key).filter(k => k === "browser" || k.indexOf("browser:") === 0)
    function tabItem(key) { return key === "browser" ? browserLoader.item : extraItem(key) }
    function tabOfPage(id) { return Object.keys(pageIds).find(key => pageIds[key] === id) || "" }
    // Hand over the ids there are now. True when every open tab has one, and a tab Claude asked for has been answered.
    function handPages() {
        var before = JSON.stringify(Object.values(pageIds))
        var ids = {}
        var all = true
        browserTabs.forEach(key => {
            var item = tabItem(key)
            var id = pageIds[key] || (item ? String(item.pageProperty("devToolsId") || "") : "")
            if (id === "") {
                all = false
                return
            }
            ids[key] = id
            // A page there to be named is there to be told whether a Claude listens.
            if (!pageIds[key])
                item.tell("listener", claudeListens)
        })
        pageIds = ids
        if (JSON.stringify(Object.values(ids)) !== before)
            claude.showPages(JSON.stringify(Object.values(ids)))
        tabsAsked = tabsAsked.filter(asked => {
            if (ids[asked.key])
                claude.tabOpened(asked.ticket, ids[asked.key], "")
            else if (browserTabs.indexOf(asked.key) < 0)
                claude.tabOpened(asked.ticket, "", "The new tab was closed before the new tab's page opened")
            else if (Date.now() > asked.until)
                claude.tabOpened(asked.ticket, "", "The new tab's page did not open in time")
            else
                return true
            return false
        })
        return all && tabsAsked.length === 0
    }
    onBrowserTabsChanged: {
        handPages()
        pageTimer.restart()
    }
    Timer {
        id: pageTimer
        interval: 50
        repeat: true
        onTriggered: if (view.handPages()) stop()
    }
    // What Claude's browser tools asked of the tabs (see `tab_asked` in claude.rs): the tabs asked for whose page has no id yet,
    // as {ticket, key, until}.
    property var tabsAsked: []
    function tabAsked(asked) {
        if (asked.ask === "open") {
            if (!/^(https?|file):\/\/|^about:blank$/i.test(asked.url))
                return claude.tabOpened(asked.ticket, "", "A tab opens on an address that starts with http://, https:// or file://, or on about:blank")
            // With no page in the Browser's first tab, the first tab is the new one: `browser_open` opens its page there after.
            var key = "browser"
            if (browserUrl === "") {
                browserUrl = asked.url
                showPanel("browser")
            } else {
                key = openTab(asked.url, false, false, browserTabs.indexOf(panel) >= 0 ? panel : "browser", "")
            }
            tabsAsked = tabsAsked.concat([{ "ticket": asked.ticket, "key": key, "until": Date.now() + 10000 }])
            pageTimer.restart()
            return
        }
        var tab = tabOfPage(asked.page)
        if (tab === "")
            return
        if (asked.ask === "front")
            return showPanel(tab)
        // Closed while it is the one in front: the tab Claude's tools go on with comes forward, not whichever panel stands beside.
        var next = asked.next ? tabOfPage(asked.next) : ""
        if (panel === tab && next !== "")
            panel = next
        closePanel(tab)
    }
    function extraNamed(key, title) {
        var changed = false
        var list = extraTabs.map(t => {
            // (A page's source keeps the name of the page it shows.)
            if (t.key !== key || t.source)
                return t
            var item = extraItem(key)
            var name = tabName(title, item ? item.pageProperty("address") : "", t.source)
            if (name === t.name)
                return t
            changed = true
            return Object.assign({}, t, { "name": name })
        })
        if (changed)
            extraTabs = list
    }
    // The web inspector (see DevToolsWindow.qml): one window for each Browser page that has it open, by the page's panel key.
    // It goes when the page's tab does, and when the person closes it.
    Component { id: devtoolsMaker; DevToolsWindow { kept: view.launch.hidden } }
    property var devtoolsOpen: ({})
    // The page asked for the inspector (F12, Ctrl+Shift+I, or "Inspect" in its menu, which also asks it to look at the thing
    // that was pressed): open it, or bring it forward when it is open.
    function devtoolsAsk(key, panel, element) {
        var box = devtoolsOpen[key] || null
        var fresh = box === null
        if (fresh) {
            box = devtoolsMaker.createObject(view, { "inspected": panel.pageProperty("webView") })
            devtoolsOpen[key] = box
            box.dismissed.connect(() => view.closeDevTools(key))
        }
        box.bringForward()
        if (!element)
            return
        if (!fresh) {
            panel.tell("inspect", null)
            return
        }
        // (A new inspector is told what to look at once it has loaded and attached itself to the page.)
        inspectWhenReady.key = key
        inspectWhenReady.tries = 0
        inspectWhenReady.restart()
    }
    Timer {
        id: inspectWhenReady
        property string key: ""
        property int tries: 0
        interval: 200
        repeat: true
        onTriggered: {
            tries += 1
            var box = view.devtoolsOpen[key] || null
            var panel = key === "browser" ? browserLoader.item : view.extraItem(key)
            if (box === null || panel === null) {
                stop()
            } else if (box.tools.loadProgress >= 100 || tries > 50) {
                stop()
                panel.tell("inspect", null)
            }
        }
    }
    function closeDevTools(key) {
        var box = devtoolsOpen[key] || null
        if (box === null)
            return
        delete devtoolsOpen[key]
        box.release()
        box.wanted = false
        box.destroy(50)
    }
    // For checks: each inspector open, by the page's key.
    function devtoolsFacts() {
        var out = {}
        for (var key in devtoolsOpen)
            out[key] = devtoolsOpen[key].facts()
        return out
    }
    function closeExtra(key) {
        closeDevTools(key)
        for (var i = 0; i < extraModel.count; i++) {
            if (extraModel.get(i).key === key) {
                extraModel.remove(i)
                break
            }
        }
        extraTabs = extraTabs.filter(t => t.key !== key)
        tabOrder = tabOrder.filter(k => k !== key)
    }
    // A page asked to be printed: the desktop's own print dialog is shown (see cpp/print_service.h), the page writes a PDF
    // for the paper the person chose there, and the desktop sends that PDF to the printer. One print at a time: a second
    // ask while a dialog is open does nothing. On a desktop with no print service the page is saved as a PDF instead.
    property var printJob: null
    PrintService {
        id: printService
        onPrepared: (path, paper, landscape, file) => {
            if (view.printJob === null || !view.printJob.panel)
                return drop(path)
            view.printJob.file = file
            view.printJob.panel.tell("printFor", JSON.stringify({ "path": path, "paper": paper, "landscape": landscape }))
        }
        onCanceled: view.printJob = null
        onUnavailable: {
            var job = view.printJob
            view.printJob = null
            if (job !== null && job.panel)
                view.printTo(job.panel, job.asked)
        }
        onSent: (ok) => view.printSaid(ok)
    }
    function printAsk(panel, asked) {
        if (printService.busy)
            return
        printJob = { "panel": panel, "asked": asked, "file": "" }
        printService.prepare(view.Window.window, String(asked.title))
    }
    // The page's answer: the PDF is written (or could not be).
    function printMade(made) {
        if (made.success)
            return printService.send(made.path)
        printService.drop(made.path)
        printSaid(false)
    }
    // What the panel's foot says of a print: where it went, in the words a download's foot uses for a file.
    function printSaid(ok) {
        var job = printJob
        printJob = null
        if (job === null || !job.panel)
            return
        var title = String(job.asked.title)
        var said = "Could not print " + title
        if (ok && job.file !== "") {
            var parts = decodeURIComponent(String(job.file)).replace(/\/+$/, "").split("/")
            said = "Saved " + parts[parts.length - 1] + " to " + (parts.length > 1 ? parts[parts.length - 2] : "")
        } else if (ok) {
            said = "Sent " + title + " to the printer"
        }
        job.panel.tell("printSaid", said)
    }
    // "Save as PDF", and Print on a desktop with no print service: the page is saved as a PDF in the folder the browser
    // keeps its downloads in, under the page's title and a name no file there has ("Title.pdf", then "Title (1).pdf"), and
    // the page is told where to write it.
    function printTo(panel, asked) {
        var title = String(asked.title).replace(/[\/\\\u0000-\u001f]/g, " ").replace(/\s+/g, " ").trim().replace(/^\.+/, "").slice(0, 80).trim()
        if (title === "")
            title = "Page"
        var folder = String(asked.folder).replace(/\/+$/, "")
        // (The browser writes the file but does not make the folder it goes in.)
        if (!launch.makeFolder(folder))
            return panel.tell("printTo", folder + "/" + title + ".pdf")
        for (var n = 0; n < 1000; n++) {
            var path = folder + "/" + title + (n > 0 ? " (" + n + ")" : "") + ".pdf"
            if (launch.fileKind(path) === "missing")
                return panel.tell("printTo", path)
        }
    }
    // The Browser page's file input: the app's own chooser (FileChooser.qml, in the main window) is opened for what the page
    // asked, and the paths chosen, or nothing, go back to the page.
    function pageFiles(panel, asked) {
        // (A page that is full screen leaves it: the chooser is a window of the main window, which a full screen window covers.)
        leaveFull()
        win.fileChooser.ask(asked, (files) => panel.tell("files", files === null ? [] : files))
    }
    // The page went (a new page loads) while the chooser was open: it closes with nothing chosen, and tells nobody.
    function pageFilesCancel() {
        win.fileChooser.then = null
        win.fileChooser.cancel()
    }
    // A field's menu (Cut, Copy, Paste, Select all), asked for with the secondary button in a field of the shell's
    // window (the form's): the window's menu at that place; what is chosen goes back to the field, and so does the
    // keyboard. Those fields are under the full screen window while a panel is full (a form's arrival leaves full
    // screen, so none asks then), so there is no menu then and the field is let go. The Browser panel's own fields
    // ask through the page (`pageMenu`), which works in either window.
    function fieldMenu(field, asked) {
        if (fullPanel !== "") {
            field.menuOpen = false
            return
        }
        menu.openAt(field.input, asked.x - field.input.x, asked.y - field.input.y, asked.items, (key) => field.menuChosen(key),
                    null, () => { field.menuOpen = false })
    }
    // `then`, when given, is told whether the desktop took it (a check's desktop takes it unless `outsideRefused`).
    // `aPage` says the address is the Browser panel's own page (`openedAsPage` keeps that for a check).
    property bool outsideRefused: false
    property bool openedAsPage: false
    function openOutside(url, then, aPage) {
        openedOutside = url
        openedAsPage = aPage === true
        if (launch.script !== "") {
            if (then)
                then(!outsideRefused)
            return
        }
        // A web address opens in a new window of the person's own browser, which the desktop puts where they are.
        // (The desktop's usual way adds a tab to the browser's last used window, on whatever virtual desktop that
        // is.) Anything else, or a browser not known to take a new window, goes the usual way. The page shown in
        // the Browser panel is a web page even when it is a file, so its address goes to the browser as it is.
        if (aPage === true ? launch.openPageInBrowserWindow(url) : launch.openInBrowserWindow(url)) {
            if (then)
                then(true)
            return
        }
        // The desktop lets a program bring another one forward only when asked from the window the person is in.
        // Chosen from a menu, the menu's pop-up has just closed and the window does not have the keyboard back
        // yet: asked then, the browser opened the address behind everything, unseen. So the asking waits for the
        // window (and goes ahead anyway after a moment, if it never comes).
        if (win.active) {
            var ok = Qt.openUrlExternally(url)
            if (then)
                then(ok)
        } else {
            outsidePending = url
            outsideThen = then || null
            outsideWait.restart()
        }
    }
    property string outsidePending: ""
    property var outsideThen: null
    function outsideNow() {
        var url = outsidePending
        var then = outsideThen
        outsidePending = ""
        outsideThen = null
        outsideWait.stop()
        if (url !== "") {
            var ok = Qt.openUrlExternally(url)
            if (then)
                then(ok)
        }
    }
    Timer { id: outsideWait; interval: 700; onTriggered: view.outsideNow() }
    Connections { target: win; function onActiveChanged() { if (win.active) view.outsideNow() } }
    // The keyboard to where it belongs in the shell's window: the form's card while one asks, else the writing box
    // when it is live, else the terminal.
    function keyboardToShell() {
        if (form !== null)
            formCard.forceActiveFocus()
        else if (writing.live)
            writing.takeFocus()
        else
            term.forceActiveFocus()
    }
    onFormChanged: {
        if (form !== null)
            win.columnOpen = true
        keyboardToShell()
    }
    // The panels there are, for the menu of the button that adds one: each opens in this session's column whether or
    // not Claude has given it anything yet.
    readonly property var panelsOffered: {
        var list = [
            { "key": "browser", "icon": "globe", "name": "Browser", "note": "A live web page. Claude controls the page, and you can click in the page too." },
            { "key": "chart", "icon": "chart-column", "name": "Chart", "note": "A chart and the chart's table, drawn from rows you or Claude supply." },
            { "key": "changes", "icon": "file-diff", "name": "Changes", "note": "Every file this session edits, before and after." },
            { "key": "media", "icon": "image", "name": "Media", "note": "Pictures and video, with zoom and a film strip." },
            { "key": "processes", "icon": "activity", "name": "Processes", "note": "The commands this session is running, with each command's output." }
        ]
        if (usageOffered)
            list.push({ "key": "usage", "icon": "gauge", "name": "Usage", "note": "How much of your plan is used, by day and by model." })
        return list
    }
    // The notice on the desktop for what this shell waits on, sent when the wait begins while the window is not the
    // one in front (the mock's notice). It carries Allow and Deny for a yes or no short enough to read there, and
    // is taken back once the request is answered or the person is back at the shell.
    property string noticeKey: ""
    function dropNotice() {
        if (noticeKey !== "")
            win.desktopNotices.close(noticeKey)
        noticeKey = ""
    }
    function noticeNow() {
        var key = claude.requestId > 0 ? sid + ":" + claude.requestId : ""
        if (key === noticeKey)
            return
        dropNotice()
        if (key === "" || !win.noticesOn || (win.active && win.view === view))
            return
        var yesNo = claude.requestKind === "permission"
        var who = yesNo ? (claude.requestTool === "Bash" ? "Bash command" : claude.requestTool)
            : claude.requestKind === "plan" ? "A plan to approve" : "A question for you"
        var what = yesNo ? claude.requestWhat : ""
        var short_ = what.length <= 160 && what.split("\n").length <= 3
        noticeKey = key
        win.desktopNotices.send(key, name + " is waiting on you", what !== "" ? who + "\n" + what : who, yesNo && short_)
    }
    Connections {
        target: claude
        function onRequestIdChanged() {
            // A card that asks (a permission, a question, a form) is in the shell's window, under the full screen
            // window, so full screen is left as a browser leaves it for a permission prompt.
            if (claude.requestId > 0)
                view.leaveFull()
            view.noticeNow()
            view.wantPerson()
        }
        // Claude waits on the person in the terminal itself, has finished a turn, or has failed one.
        function onStatusChanged() { view.wantPerson() }
    }
    // While the person is elsewhere the desktop marks the window: this shell waits on an answer, or its turn is over.
    // (Not the popup's business: the settings' Notices tick leaves the mark as it is.)
    function wantPerson() {
        if (claude.requestId > 0 || ["waiting", "done", "failed"].indexOf(claude.status) >= 0)
            win.wantPerson()
    }
    // A shell starts with no Usage panel: the person adds it, or starting Claude Code in the shell does. The window counts the shells that have one, and
    // reads the plan's limits only while one does.
    property bool usageOpened: false
    onUsageOpenedChanged: win.usageOpen += usageOpened ? 1 : -1
    Component.onDestruction: {
        for (var inspected in devtoolsOpen)
            closeDevTools(inspected)
        dropNotice()
        if (usageOpened)
            win.usageOpen -= 1
    }
    // The person opened these from the plus: each stays, with nothing in it yet, until it is closed.
    property bool changesOpened: false
    property bool mediaOpened: false
    // Add a panel from the plus. A panel that is open is shown; one with nothing to show opens empty: the Browser on
    // a blank page with the keyboard in its address, and the Chart on a table of one row to fill in.
    function addPanel(key) {
        if (!panelsOffered.some(p => p.key === key))
            return
        if (key === "browser" && browserUrl === "") {
            browserUrl = "about:blank"
            askAddress.tab = "browser"
            askAddress.restart()
        } else if (key === "chart" && chart === null) {
            var spec = { "mark": "bar", "encoding": { "x": { "field": "Name", "type": "nominal", "sort": null }, "y": { "field": "Value", "type": "quantitative" } },
                         "data": { "values": [{ "Name": "", "Value": 0 }] } }
            var page = launch.writeChart(JSON.stringify(spec), chartTokens())
            if (page === "")
                return
            chart = { title: "Chart", url: page, atMs: Date.now(), by: "You" }
        } else if (key === "changes") {
            changesOpened = true
        } else if (key === "media") {
            mediaOpened = true
        }
        if (key === "changes")
            changesClosed = false
        showPanel(key)
    }
    // A web address from the terminal opens in this shell's Browser panel, on this desktop, and not in whichever
    // browser window was used last.
    function openLink(url) {
        if (!/^(https?|file):\/\/./i.test(url))
            return
        browserUrl = url
        showPanel("browser")
    }
    // Tell Claude something as the person (what was pointed at in a panel, with the note written beside it): the
    // words go to Claude Code as a prompt, the way the writing box sends one. While Claude is at work, Claude Code
    // holds them until it can take them.
    function tellClaude(text) {
        helps.send(text, [])
    }
    // The Browser's pages are told whether there is a Claude to point things out to.
    readonly property bool claudeListens: session.program === "claude" && !term.exited
    // Remote Control, as Claude Code's own mark under its prompt box says it stands: "active", "connecting",
    // "reconnecting", "failed", or "" when it is off. The mark is read only while the prompt box is on the screen
    // with no list under it; at other times (a question being asked, the view scrolled up) what was last read
    // holds. A mark that is gone is believed after three seconds, since Claude Code's foot line gives way to
    // other words for a moment now and then. With no Claude Code in the shell there is none.
    property string remote: ""
    // For checks: what the session bar says of Remote Control, in which color, and where on the bar.
    function barRemote() {
        var tone = Qt.colorEqual(remoteTag.iconColor, Theme.success) ? "success" : Qt.colorEqual(remoteTag.iconColor, Theme.error) ? "error"
                 : Qt.colorEqual(remoteTag.iconColor, Theme.warning) ? "warning" : "other"
        return { "words": remoteTag.visible ? remoteTag.text : "", "tone": remoteTag.visible ? tone : "",
                 "x": remoteTag.mapToItem(sessionBar, 0, 0).x, "width": remoteTag.width, "barWidth": sessionBar.width,
                 "contextX": contextTag.visible ? contextTag.mapToItem(sessionBar, 0, 0).x : -1,
                 "folderEnd": tags.children[0].visible ? tags.x + tags.children[0].width : 0 }
    }
    function readRemote() {
        if (!claudeListens) {
            remoteGone.stop()
            remote = ""
        } else if (term.tailKind === "claude" && term.tailFound && term.tailListHeight === 0) {
            if (term.tailRemote !== "") {
                remoteGone.stop()
                remote = term.tailRemote
            } else if (remote !== "" && !remoteGone.running) {
                remoteGone.start()
            }
        }
    }
    Timer {
        id: remoteGone
        interval: 3000
        onTriggered: if (term.tailKind === "claude" && term.tailFound && term.tailListHeight === 0 && term.tailRemote === "") view.remote = ""
    }
    Connections {
        target: term
        function onTailChanged() { Qt.callLater(view.readRemote) }
    }
    function tellPage() {
        browserTabs.forEach(key => {
            var item = tabItem(key)
            if (item !== null)
                item.tell("listener", claudeListens)
        })
    }
    onClaudeListensChanged: {
        readRemote()
        tellPage()
        // A Claude Code that starts in the shell brings the Usage panel into the column's tabs. It does not take
        // the column from the panel in view, and does not open a column that is folded. Closed, it stays closed
        // until Claude Code is started again.
        if (claudeListens && usageOffered)
            usageOpened = true
    }
    // Claude's own pointer on a Browser tab: where its browser tools last moved or pressed the mouse, and on which page
    // (from the relay they go through). That tab's page draws it, and one it left for another draws it no more.
    property string pointerTab: ""
    Connections {
        target: claude
        function onPagePointerChanged() {
            if (claude.pagePointer === "")
                return
            var at = JSON.parse(claude.pagePointer)
            var key = view.tabOfPage(at.page)
            var item = key !== "" ? view.tabItem(key) : null
            if (key !== view.pointerTab) {
                var left = view.pointerTab !== "" ? view.tabItem(view.pointerTab) : null
                if (left !== null)
                    left.tell("claudeLeft", null)
                view.pointerTab = key
            }
            if (item !== null)
                item.tell("claudePointer", at)
        }
        function onTabAsked(ask) { view.tabAsked(JSON.parse(ask)) }
    }
    function showPanel(key) {
        // A panel asked for by name comes back if the person had closed it.
        if (key === "processes")
            processesClosed = false
        else if (key === "changes" && sessionChanges.length > 0)
            changesClosed = false
        else if (key === "usage" && usageOffered)
            usageOpened = true
        panel = key
        win.columnOpen = true
    }
    // The pictures Claude read: each joins the Media panel once.
    property var picturesTaken: ({})
    Connections {
        target: claude
        function onPicturesChanged() {
            // A read is told from the next by its file and its time together: two files read in the same
            // millisecond are two reads.
            var read = JSON.parse(claude.pictures)
            var still = {}
            for (var i = 0; i < read.length; i++) {
                var key = read[i].path + "@" + read[i].at_ms
                still[key] = true
                if (view.picturesTaken[key] || launch.fileKind(read[i].path) !== "picture")
                    continue
                view.addMedia(read[i].path, "picture", "Claude", "read", "", read[i].at_ms)
                if (view.panel !== "media")
                    view.mediaNews = true
            }
            view.picturesTaken = still
        }
        // Ectoshell's own tools, called by Claude through MCP (the list is ecto_claude::mcp::TOOLS).
        function onToolCalled(id, tool, argumentsText) {
            var args = JSON.parse(argumentsText)
            var done = (text) => claude.finishCall(id, text, false)
            var failed = (text) => claude.finishCall(id, text, true)
            if (tool === "panel_show") {
                var has = { "processes": true, "changes": view.sessionChanges.length > 0, "browser": view.browserTabs.length > 0, "media": view.media.length > 0, "chart": view.chart !== null, "usage": view.usageOffered }
                if (has[args.panel] === undefined)
                    return failed("There is no panel named " + args.panel + ". The panels are: " + Object.keys(has).join(", ") + ".")
                if (!has[args.panel])
                    return failed("The " + args.panel + " panel has nothing to show yet.")
                // (With its first tab closed, the Browser is the tab in front, or the first one open.)
                if (args.panel === "browser" && view.browserUrl === "")
                    view.showPanel(view.browserTabs.indexOf(view.panel) >= 0 ? view.panel : view.browserTabs[0])
                else
                    view.showPanel(args.panel)
                return done("The " + args.panel + " panel is showing beside the terminal.")
            }
            if (tool === "media_show") {
                var kind = launch.fileKind(args.path || "")
                if (kind === "missing")
                    return failed("No file at " + args.path + ". Give the file's absolute path.")
                if (kind === "other")
                    return failed(args.path + " is not a picture or a video the Media panel can show.")
                view.addMedia(args.path, kind, "Claude", "opened", args.caption || "", Date.now())
                view.showPanel("media")
                return done("The " + kind + " is showing in the Media panel" + (kind === "video" ? ", paused at the first frame." : "."))
            }
            if (tool === "chart_show") {
                if (!args.spec || typeof args.spec !== "object" || Array.isArray(args.spec))
                    return failed("Give the chart as a Vega-Lite description in spec (an object with mark, encoding and data.values).")
                var page = launch.writeChart(JSON.stringify(args.spec), view.chartTokens())
                if (page === "")
                    return failed("Ectoshell could not write the chart's page.")
                if (view.chartCall !== null)
                    claude.finishCall(view.chartCall.id, "Another chart replaced this chart before this chart finished drawing.", true)
                view.chart = { title: args.title || "Chart", url: page, atMs: Date.now() }
                view.showPanel("chart")
                // The answer waits for the page to say how the drawing went (see the timer above).
                view.chartCall = { id: id, until: Date.now() + 10000 }
                return
            }
            if (tool === "browser_open") {
                if (!/^(https?|file):\/\//i.test(args.url || ""))
                    return failed("Give a full address that starts with http://, https:// or file://.")
                view.browserUrl = args.url
                view.showPanel("browser")
                return done("Opened " + args.url + " in the Browser panel's first tab. " + (view.extraTabs.length === 0
                    ? "The ectoshell-browser tools, when listed, act on this page."
                    : "Other Browser tabs are open, and the ectoshell-browser tools, when listed, may be acting on one of those tabs: list the tabs with browser_tabs and select this page before acting on this page."))
            }
            failed("Ectoshell's window does not know the tool " + tool + ".")
        }
    }
    // The files Claude changed, fetched again each time Claude Code reports an edit. The Changes tab appears with
    // the first one; while another panel is showing, the tab is marked and does not take the column.
    property var turnChanges: []
    property var sessionChanges: []
    property bool changesNews: false
    function fetchChanges() {
        var before = sessionChanges.length + ":" + sessionChanges.reduce((n, f) => n + f.changed_ms, 0)
        turnChanges = JSON.parse(claude.changes("turn"))
        sessionChanges = JSON.parse(claude.changes("session"))
        var after = sessionChanges.length + ":" + sessionChanges.reduce((n, f) => n + f.changed_ms, 0)
        if (after !== before && sessionChanges.length > 0) {
            // Another file changed: the tab comes back, if it was closed.
            if (changesClosed || panel !== "changes")
                changesNews = true
            changesClosed = false
        }
        if (sessionChanges.length === 0 && panel === "changes" && !changesOpened)
            panel = view.browserUrl !== "" ? "browser" : "processes"
    }
    // The panels open in the column, in the order the person has put them in: a list of {key, icon, name, news}. The
    // tab bar and the search list them. A panel shows when the session has something for it and the person has not
    // closed it; closing one lets go of what it held (see closePanel).
    property var tabOrder: ["processes", "browser", "changes", "media", "chart", "usage"]
    // The Usage panel is offered while the plan's limits are switched on in the settings.
    readonly property bool usageOffered: win.limitsOn
    property bool processesClosed: false
    property bool changesClosed: false
    property bool processesNews: false
    readonly property var panelList: {
        var have = {
            "processes": processesClosed ? null : { "key": "processes", "icon": "activity", "name": "Processes", "news": processesNews },
            "browser": browserUrl !== "" ? { "key": "browser", "icon": "globe", "name": "Browser" } : null,
            "changes": (sessionChanges.length > 0 || changesOpened) && !changesClosed ? { "key": "changes", "icon": "file-diff", "name": "Changes", "news": changesNews } : null,
            "media": media.length > 0 || mediaOpened ? { "key": "media", "icon": "image", "name": "Media", "news": mediaNews } : null,
            "chart": chart !== null ? { "key": "chart", "icon": "chart-column", "name": "Chart" } : null,
            // (Grayed while no Claude Code runs in the shell.)
            "usage": usageOffered && usageOpened ? { "key": "usage", "icon": "gauge", "name": "Usage", "dim": !claudeListens } : null
        }
        // (The Browser's other tabs: each is there while it is open.)
        extraTabs.forEach(t => { have[t.key] = { "key": t.key, "icon": t.icon, "name": t.name } })
        return tabOrder.filter(k => have[k]).map(k => have[k])
    }
    // The panels the person closed that still have something to show, and the Usage panel while it is not open:
    // the search lists them, so each has a second way in.
    readonly property var panelsClosed: {
        var closed = []
        if (processesClosed)
            closed.push({ "key": "processes", "icon": "activity", "name": "Processes" })
        if (changesClosed && sessionChanges.length > 0)
            closed.push({ "key": "changes", "icon": "file-diff", "name": "Changes" })
        if (!usageOpened && usageOffered)
            closed.push({ "key": "usage", "icon": "gauge", "name": "Usage" })
        return closed
    }
    // Close a panel: it lets go of what it held and its neighbor shows. Closing the last one leaves the column open
    // and empty, with the plus to add a panel; the column folds only from the title bar.
    // Browser lets go of its page, Media empties its list, Chart lets go of its chart, Changes stays hidden until
    // Claude changes another file, and Processes until a command starts or it is asked for.
    // The Browser's keys for its tabs, as Chrome and Firefox have them: from the window's own shortcuts for the keys a
    // browser keeps before the page (Main.qml: "close", "new", "reopen", "step"), and from the page for the keys it
    // leaves (BrowserPage.qml's `pageKey`: "pick", "move"). They act on the Browser tab that has the keyboard, and only
    // the Browser's tabs count: the column's other panels are passed over, so the keyboard stays in the Browser.
    // Ctrl+1 to Ctrl+8 pick that tab and Ctrl+9 the last, Ctrl+Tab and Ctrl+PgDown go round to the next and Ctrl+Shift+Tab
    // and Ctrl+PgUp to the previous, and Ctrl+Shift+PgUp and Ctrl+Shift+PgDown move the tab a place along the bar.
    function browserKey(action, n) {
        var tab = keyPanel()
        var list = browserTabs
        var at = list.indexOf(tab)
        if (at < 0)
            return
        if (action === "close") {
            closePanel(tab)
        } else if (action === "new") {
            newBrowserTab(tab)
        } else if (action === "reopen") {
            reopenTab(tab)
        } else if (action === "step") {
            showPanel(list[(at + n + list.length) % list.length])
        } else if (action === "pick") {
            if (n >= 9)
                showPanel(list[list.length - 1])
            else if (n >= 1 && n <= list.length)
                showPanel(list[n - 1])
        } else if (action === "move") {
            var places = panelList
            var from = places.findIndex(p => p.key === tab)
            moveTab(tab, from + n)
        }
    }
    // A new tab with no page, after the tab `from`, and the keyboard in its address field. With no first tab, the first
    // tab is the new one, as a Browser opened from the plus is.
    function newBrowserTab(from) {
        if (browserUrl === "") {
            browserUrl = "about:blank"
            showPanel("browser")
            askAddress.tab = "browser"
        } else {
            askAddress.tab = openTab("about:blank", false, false, from, "")
        }
        askAddress.restart()
    }
    // The Browser tabs closed in this run, the last last: each tab's address, whether it was the first tab, and whether it
    // showed a page's source. Ctrl+Shift+T opens the last again (`reopenTab`), as browsers do; nothing is kept across runs.
    property var closedTabs: []
    function keepClosed(key) {
        var item = tabItem(key)
        var address = key === "browser" ? browserUrl : item !== null ? String(item.pageProperty("address") || "") : ""
        var extra = extraTabs.find(t => t.key === key)
        if (address === "")
            return
        closedTabs = closedTabs.concat([{ "address": address, "first": key === "browser", "source": extra !== undefined && extra.source === true }]).slice(-25)
    }
    function reopenTab(from) {
        if (closedTabs.length === 0)
            return
        var last = closedTabs[closedTabs.length - 1]
        closedTabs = closedTabs.slice(0, -1)
        if (browserUrl === "" && last.first) {
            browserUrl = last.address
            showPanel("browser")
        } else {
            openTab(last.address, false, last.source, from, "")
        }
    }
    function closePanel(key) {
        var list = panelList
        var at = list.findIndex(p => p.key === key)
        if (at < 0)
            return
        if (panel === key) {
            var neighbor = list[at + 1] || list[at - 1] || null
            panel = neighbor !== null ? neighbor.key : ""
        }
        if (browserTabs.indexOf(key) >= 0)
            keepClosed(key)
        if (key === "processes") {
            processesClosed = true
            processesNews = false
        } else if (key === "browser") {
            closeDevTools("browser")
            browserUrl = ""
        } else if (key === "changes") {
            changesClosed = true
            changesOpened = false
            changesNews = false
        } else if (key === "media") {
            mediaOpened = false
            media = []
            mediaAt = -1
            mediaNews = false
        } else if (key === "usage") {
            usageOpened = false
        } else if (key.indexOf("browser:") === 0) {
            closeExtra(key)
        } else if (key === "chart") {
            if (chartCall !== null) {
                claude.finishCall(chartCall.id, "The Chart panel was closed before the chart finished drawing.", true)
                chartCall = null
            }
            chart = null
        }
    }
    // A dropped tab takes the place of the tab it was dropped on; panels the session has nothing for keep theirs.
    function moveTab(key, to) {
        var list = panelList
        var from = list.findIndex(p => p.key === key)
        if (from < 0 || to < 0 || to >= list.length || to === from)
            return
        var target = list[to].key
        var order = tabOrder.filter(k => k !== key)
        var at = order.indexOf(target)
        order.splice(to > from ? at + 1 : at, 0, key)
        tabOrder = order
    }
    // The panel showing is always one that is open.
    onPanelListChanged: {
        if (panelList.length > 0 && panelList.findIndex(p => p.key === panel) < 0)
            panel = panelList[0].key
    }
    // The keyboard is never in a panel that is not showing. The panel that has it, by its key ("" when none does: the
    // shell, a card, the tab bar), found from where the window's keyboard is.
    function holdsKeys(item) {
        var at = item !== null && item.Window.window ? item.Window.window.activeFocusItem : null
        while (at) {
            if (at === item)
                return true
            at = at.parent
        }
        return false
    }
    function keyPanel() {
        var places = { "media": mediaPanel, "browser": browserLoader.item, "chart": chartLoader.item, "changes": changesPanel, "usage": usage, "processes": processes }
        for (var key in places) {
            if (holdsKeys(places[key]))
                return key
        }
        for (var i = 0; i < extraPages.count; i++) {
            var page = extraPages.itemAt(i)
            if (page && holdsKeys(page))
                return page.key
        }
        return ""
    }
    // The column's showing panel changed from `left`. If the keyboard was in the panel that left, it goes to the panel that
    // came when that one takes keys (the Media panel's stage, the Browser page, the Chart's page), else to the shell.
    // A keyboard that was in the shell stays there. (A moment after, once the panel that left is hidden.)
    function keysFollow(left) {
        if (left === "" || left === panel || fullPanel !== "" || keyPanel() !== left)
            return
        Qt.callLater(() => {
            var holder = keyPanel()
            if (!showing || form !== null || (holder !== "" && holder !== left))
                return
            var came = panel === "media" ? mediaPanel : panel === "browser" ? browserLoader.item : panel === "chart" ? chartLoader.item : extraItem(panel)
            if (came !== null && panel === "chart")
                came.takeKeys()
            else if (came !== null)
                came.forceActiveFocus()
            else
                keyboardToShell()
        })
    }
    property string panelWas: ""
    onPanelChanged: {
        var left = panelWas
        panelWas = panel
        keysFollow(left)
        if (fullPanel !== "" && panel !== fullPanel)
            leaveFull()
        if (panel === "changes") changesNews = false
        if (panel === "media") mediaNews = false
        if (panel === "processes") processesNews = false
    }
    // A command that starts brings a closed Processes panel back, marked as news.
    property int runningBefore: 0
    Connections {
        target: runs
        function onRunningChanged() {
            if (runs.running > view.runningBefore && view.processesClosed) {
                view.processesClosed = false
                view.processesNews = view.panel !== "processes"
            }
            // A command the person runs at the shell shows the Processes panel: its tab becomes the active one
            // as the command starts. Not
            // when the command has brought a panel of its own forward since it was sent (a page, a chart), not
            // for Claude Code itself, and not for a command Claude runs. A folded column stays folded.
            if (runs.running > view.runningBefore && !view.claudeListens && view.panel === view.panelWhenSent) {
                var going = JSON.parse(runs.list || "[]").filter(r => r.endedMs === 0)
                var newest = going.length ? going.reduce((a, b) => (b.startedMs > a.startedMs ? b : a)) : null
                var named = newest ? newest.command.trim().split(/\s+/)[0].split("/").pop() : ""
                if (newest === null || (!newest.byClaude && named !== "claude"))
                    view.panel = "processes"
            }
            view.runningBefore = runs.running
        }
    }
    Connections { target: claude; function onEditsChanged() { view.fetchChanges() } }

    // What the session in the terminal is doing: its folder and that folder's git state, read from outside it.
    Session { id: session; pid: term.childPid }
    // What Claude Code in the terminal says about itself, through its hooks.
    ClaudeSession { id: claude }
    // What the session is running: the commands under its terminal.
    Runs { id: runs; pid: term.childPid; commands: claude.commands }

    Rectangle {
        id: termColumn
        anchors {
            left: parent.left
            right: column.left
            rightMargin: view.unfurl > 0 ? Theme.seamWidth : 0
            top: parent.top
            bottom: parent.bottom
        }
        color: Theme.termBg

        // The session bar, at the top of the terminal's column, in line with the rail's heading and the
        // column's tab bar.
        Item {
            id: sessionBar
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: Theme.barHeight
            clip: true
            // The mock's bar(): the folder, the branch, commits waiting for push, and changed lines. Each
            // shows only when it is known.
            Row {
                id: tags
                x: 12
                height: parent.height - 1
                spacing: 6
                // What the tags after the folder take, so the folder can give way to them and to the tags at the bar's far end.
                readonly property real rest: {
                    var taken = 0
                    for (var i = 1; i < children.length; i++)
                        if (children[i].visible)
                            taken += children[i].width + spacing
                    return taken
                }
                Tag {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: session.folder !== ""
                    icon: "folder"
                    limit: sessionBar.width - 12 - tags.rest - (ends.width > 0 ? ends.width + 12 + 12 : 12)
                    text: session.folder
                }
                Tag {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: session.branch !== ""
                    icon: "git-branch"
                    text: session.branch
                }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: session.push > 0
                    leftPadding: 4
                    rightPadding: 6
                    spacing: 5
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "arrow-up"; size: 12; color: Theme.fgMuted }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: session.push + (session.push === 1 ? " commit" : " commits") + " waiting for push"
                        color: Theme.fgMuted
                        font { family: Theme.sans; pixelSize: 12 }
                    }
                }
                // How many commands the session is running. A press opens the Processes panel.
                Tag {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: runs.running > 0
                    icon: "activity"
                    text: runs.running + " running"
                    pressable: true
                    onClicked: view.showPanel("processes")
                }
                Tag {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: session.added > 0 || session.removed > 0
                    // A press opens the Changes panel, once Claude has changed a file.
                    pressable: view.sessionChanges.length > 0
                    onClicked: view.showPanel("changes")
                    Text { text: "+" + session.added; color: Theme.success; font { family: Theme.sans; pixelSize: Theme.textUi } }
                    Text { text: "\u2212" + session.removed; color: Theme.error; font { family: Theme.sans; pixelSize: Theme.textUi } }
                }
            }
            // The bar's far end: how Claude Code's Remote Control stands, while it is on, and how full Claude Code's
            // context window is, once Claude Code has said. (Remote Control is said here, beside the context, and
            // not on the shell's row, where a phone once stood for it.)
            Row {
                id: ends
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter; verticalCenterOffset: -0.5 }
                spacing: 6
                Tag {
                    id: remoteTag
                    visible: view.remote !== ""
                    color: Theme.termBg
                    icon: "smartphone"
                    iconColor: view.remote === "failed" ? Theme.error : view.remote === "active" ? Theme.success : Theme.warning
                    text: view.remote === "active" ? "Remote Control" : "Remote Control " + view.remote
                }
                Rectangle {
                    id: contextTag
                    visible: claude.context >= 0 && claude.status !== "none"
                    height: Theme.controlBox
                    width: contextRow.implicitWidth + 2 * 10
                    radius: Theme.radiusControl
                    color: Theme.termBg
                    border { width: 1; color: Theme.borderStrong }
                    Row {
                        id: contextRow
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 7
                        Ring { anchors.verticalCenter: parent.verticalCenter; percent: claude.context }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Context " + claude.context + "%"
                            color: Theme.fgMuted
                            font { family: Theme.sans; pixelSize: Theme.textUi }
                        }
                    }
                }
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 1
                color: Theme.termLine
            }
        }

        TerminalView {
            id: term
            // Konsole's keys for its tabs: Shift Left and Right show the previous and the next shell.
            Keys.onPressed: (event) => { if (view.shellKey(event, false) || win.regionKey(event)) event.accepted = true }
            // While the writing box shows, the program's own prompt is not drawn (the box stands in for it), and the
            // terminal reaches down under the box by the prompt's height, so the last lines of the program's
            // output sit right above the box with no empty band where the prompt was.
            anchors {
                left: parent.left; right: parent.right; top: sessionBar.bottom
                bottom: writing.visible ? writing.top : parent.bottom
                bottomMargin: writing.live ? -tailHeight : 0
            }
            // Claude Code's own list (commands after a slash, files after an at sign) is not drawn here: the
            // window shows it as the writing box's menu (see HelpList.qml).
            // (While Claude Code has handed the terminal to an editor, what is on the screen is the editor's.)
            // Whose prompt to look for: Claude Code's own question while a card of ours answers it, Claude Code's
            // prompt box, or the shell's prompt line.
            tailKind: exited ? "" : writing.asking ? (writing.toClaude ? "asking" : "")
                : writing.toClaude ? (session.lent ? "" : "claude") : (session.atPrompt ? "shell" : "")
            // The box is the one place to type while it shows: a press on the terminal selects, and takes no keys.
            takesKeys: !writing.live
            onActiveFocusChanged: if (activeFocus && writing.live && view.form === null && !menu.open) writing.takeFocus()
            onPasteAsked: (words) => writing.insertWords(words)
            // A web address pressed with Ctrl held opens in this shell's Browser panel.
            onLinkAsked: (url) => view.openLink(url)
            // The secondary button: copy what is selected, or paste. A paste goes where the typing goes.
            onMenuAsked: (x, y) => {
                // On a web address the menu offers the address too.
                var link = term.linkAt(x, y)
                var items = link !== "" ? [{ "key": "open", "name": "Open in side pane", "keys": "Ctrl press" }, { "key": "outside", "name": "Open in your browser" },
                                           { "key": "copylink", "name": "Copy link" }] : []
                menu.openAt(term, x, y, items.concat([
                { "key": "copy", "name": "Copy", "keys": "Ctrl Shift C", "off": !term.hasSelection() },
                { "key": "paste", "name": "Paste", "keys": "Ctrl Shift V" }
            ]), (key) => {
                if (key === "open")
                    view.openLink(link)
                else if (key === "outside")
                    view.openOutside(link)
                else if (key === "copylink")
                    term.copyText(link)
                else if (key === "copy")
                    term.copySelection()
                else if (writing.live)
                    writing.paste()
                else
                    term.pasteClipboard()
                view.takeFocus()
            })
            }
            focus: true
            program: view.program
            directory: view.directory
            environment: claude.environment
            shellMarks: win.blocksOn
            shortcutProtection: win.guardOn
            clipboardKept: launch.script !== ""
            shellPrompt: !win.ownPromptOn
            fontFamily: Theme.mono
            fontPixelSize: 14
            lineHeight: 22
            padding: Theme.gutter
            paddingY: 12
            foreground: Theme.termFg
            background: Theme.termBg
            blockFailed: Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.09)
            blockLine: Theme.termLine
            namedColors: Theme.termColors
            // The scroll bar ends above the writing box, which lies over the terminal's foot.
            scrollFoot: writing.visible ? Math.max(0, term.y + term.height - writing.y + 6) : 0
            blockChosen: Theme.termSel
            // How each command ended, kept for the Processes panel: a block newly ended is noted once.
            onBlocksChanged: {
                var noted = view.blockEnds
                var added = false
                for (var i = 0; i < term.blocks.length; i++) {
                    var b = term.blocks[i]
                    if (b.running || b.code < 0 || !b.commandKnown || view.blockEndsSeen[b.id])
                        continue
                    view.blockEndsSeen[b.id] = true
                    noted = noted.concat([{ "command": term.blockCommand(b.id).trim(), "code": b.code, "atMs": Date.now() }])
                    added = true
                }
                if (added)
                    view.blockEnds = noted.slice(-60)
            }
            // A press on a block chooses it; a press on it again, or anywhere that is no block, lets it go.
            onPlainPress: (y) => {
                var hit = -1
                for (var i = 0; i < term.blocks.length; i++) {
                    var b = term.blocks[i]
                    if (y >= b.y && y < b.y + b.height && !b.running)
                        hit = b.id
                }
                term.chosenBlock = hit === term.chosenBlock ? -1 : hit
            }
            onExitedChanged: if (exited) view.ended()
        }

        // The shell's commands as blocks (the mock's block()): the terminal parts one command from the next and
        // tints one that failed; here each block's first row carries, at its right end, the exit code of a
        // command that failed or how long the command took, and, under the pointer, what can be done with the
        // block: copy what it printed, and run it again.
        Repeater {
            id: blockParts
            model: term.blocks
            Item {
                id: block
                required property var modelData
                x: term.x
                y: term.y + modelData.y
                z: 1
                width: term.width
                height: modelData.height
                // The pointer is on the block: the terminal says where the pointer is (nothing lies over the terminal
                // to watch it), and the buttons themselves keep the block while the pointer is on them.
                readonly property bool pointerOn: (term.pointerY >= modelData.y && term.pointerY < modelData.y + modelData.height) || overButtons.hovered
                readonly property bool chosen: term.chosenBlock === modelData.id
                readonly property bool acting: (pointerOn || chosen) && !modelData.running && modelData.headShown
                // The ground under what the row's right end says: the block's own, so a long command that reaches
                // that far is covered cleanly and not written over.
                Rectangle {
                    visible: stats.visible
                    anchors { right: parent.right; rightMargin: 8 }
                    y: 1
                    width: stats.width + 24
                    height: term.lineHeight - 1
                    readonly property color base: block.chosen ? Theme.termSel : Theme.termBg
                    color: block.modelData.failed ? Qt.tint(base, term.blockFailed) : base
                }
                Row {
                    id: stats
                    visible: block.modelData.headShown && !block.modelData.running
                    anchors { right: parent.right; rightMargin: 20 }
                    y: (term.lineHeight - height) / 2
                    height: 20
                    spacing: 8
                    // How the command ended, when it failed.
                    Rectangle {
                        visible: block.modelData.failed
                        anchors.verticalCenter: parent.verticalCenter
                        width: failedWords.implicitWidth + 12 + 6 + 14
                        height: 20
                        radius: 5
                        color: Theme.termBg
                        Rectangle { anchors.fill: parent; radius: 5; color: Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.14) }
                        Icon { x: 7; anchors.verticalCenter: parent.verticalCenter; name: "x"; size: 12; color: Theme.error }
                        Text {
                            id: failedWords
                            x: 7 + 12 + 4
                            anchors.verticalCenter: parent.verticalCenter
                            text: "exit " + block.modelData.code
                            color: Theme.error
                            font { family: Theme.sans; pixelSize: 12 }
                        }
                    }
                    // How long it took.
                    Text {
                        // Every command that has ended says how long it took, as the mock draws it ("0.00s"): for a
                        // command that prints nothing, it is the one sign that it ran. (A `mkdir` or a `cd`
                        // otherwise looks as if nothing was done.)
                        anchors.verticalCenter: parent.verticalCenter
                        text: block.modelData.ms < 1000 ? (block.modelData.ms / 1000).toFixed(2) + "s" : Words.took(block.modelData.ms)
                        color: Theme.termDim
                        font { family: Theme.sans; pixelSize: 12 }
                    }
                }
                // The block's buttons: at the row's right end, in the same place on every block, over what the row says
                // there: the buttons may cover those words, and do not move about to avoid them. They are there all
                // along and seen under the pointer, so the pointer coming onto them from the terminal does not make
                // them go.
                Rectangle {
                    id: acts
                    visible: stats.visible
                    opacity: block.acting ? 1 : 0
                    anchors { right: parent.right; rightMargin: 14 }
                    y: Math.round((term.lineHeight - height) / 2)
                    z: 1
                    width: blockButtons.width + 4
                    height: 28
                    radius: 7
                    color: Theme.pop
                    border { width: 1; color: Theme.popEdge }
                    HoverHandler { id: overButtons }
                    Row {
                        id: blockButtons
                        x: 2
                        y: 2
                        spacing: 1
                        IconButton { width: 24; height: 24; glyph: 14; icon: "copy"; tip: "Copy the output"; onClicked: term.copyText(term.blockOutput(block.modelData.id)) }
                        IconButton {
                            visible: block.modelData.commandKnown && writing.live
                            width: 24
                            height: 24
                            glyph: 14
                            icon: "rotate-cw"
                            tip: "Run again"
                            onClicked: view.runAgain(term.blockCommand(block.modelData.id))
                        }
                        IconButton {
                            id: blockMore
                            width: 24
                            height: 24
                            glyph: 14
                            icon: "ellipsis-vertical"
                            tip: "More"
                            onClicked: {
                                var id = block.modelData.id
                                menu.openAt(blockMore, 0, blockMore.height + 4, [
                                    { "key": "command", "name": "Copy the command", "off": !block.modelData.commandKnown },
                                    { "key": "both", "name": "Copy the command and the output", "off": !block.modelData.commandKnown }
                                ], (key) => term.copyText(key === "command" ? term.blockCommand(id) : term.blockCommand(id) + "\n" + term.blockOutput(id)))
                            }
                        }
                    }
                }
            }
        }

        // The terminal's scroll bar: its thumb, drawn here so it has round ends and one width, and changes its ink
        // smoothly under the pointer. The terminal says where it is and takes the presses (see terminal_view.cpp).
        Rectangle {
            id: scrollThumb
            visible: term.scrollThumb.height > 0
            x: term.x + term.scrollThumb.x
            y: term.y + term.scrollThumb.y
            z: 1
            width: term.scrollThumb.width
            height: term.scrollThumb.height
            radius: width / 2
            color: Theme.termFg
            opacity: term.scrollHeld ? 0.6 : term.scrollHover ? 0.42 : 0.22
            Behavior on opacity {
                enabled: view.motionFactor > 0
                NumberAnimation { duration: Math.round(Theme.fadeMs * view.motionFactor) }
            }
        }

        // Pictures and video Claude read or opened, drawn in the terminal under the line that told of them. A press
        // opens the picture in the Media panel.
        TerminalPictures {
            id: pictures
            anchors.fill: term
            terminal: term
            hooks: claude
            launch: view.launch
            current: view.panel === "media" && view.mediaAt >= 0 && view.mediaAt < view.media.length ? view.media[view.mediaAt].path : ""
            onOpened: (path, kind, caption, atMs) => {
                // (The Media panel may have been closed since, which empties it: the picture joins it again.)
                var at = view.media.findIndex(m => m.path === path)
                if (at >= 0)
                    view.mediaAt = at
                else
                    view.addMedia(path, kind, "Claude", "opened", caption, atMs > 0 ? atMs : Date.now())
                view.showPanel("media")
            }
        }

        // The writing box, where you write to the session. It shows when there is someone to write to:
        // Claude Code in front, or the session's shell waiting at its prompt. While any other program has
        // the terminal (an editor, a password prompt), there is no box and the terminal takes the keys.
        // A subagent's work, over the terminal while one is picked in the rail. The terminal runs on under it.
        AgentView {
            id: agentView
            anchors.fill: parent
            z: 5
            visible: view.pickedAgent !== null
            agent: view.pickedAgent
            read: (path) => claude.agentStory(path)
            sessionName: view.name
            onBack: { view.agentId = ""; term.forceActiveFocus() }
        }

        // The program's own typing helps: the shell's Tab, Claude Code's lists of commands and files.
        // Claude Code's own list for the words in the box, as the box's menu, above it.
        HelpList {
            id: helpList
            visible: helps.listShowing && items.length > 0
            rows: term.tailList
            // The list grows shorter as soon as a command's name no longer holds what is typed: for "/model",
            // /model alone is shown. What Claude Code's
            // own line holds after the slash is what the commands' names must hold. (A list of files is left as
            // Claude Code gives it: it shortens long paths, so a name on the screen need not hold what is typed.)
            needle: { var typed = /^\/(\S*)$/.exec(helps.held); return typed ? typed[1] : "" }
            x: writing.x
            width: writing.width
            most: Math.max(68, writing.y - 6 - sessionBar.height - 12)
            y: writing.y - 6 - height
            z: 6
            onPicked: (steps) => helps.pickFromList(steps)
        }
        // The wheel over the writing box moves the terminal's scrollback, as it does over the terminal, unless the
        // box's own words take it (a draft longer than the box). It lies over the box and takes nothing else:
        // presses and the pointer's shape pass through it.
        Item {
            x: writing.x
            y: writing.y
            z: 5
            width: writing.width
            height: parent.height - writing.y
            visible: writing.visible
            // A handler, not a MouseArea: a MouseArea gives the pointer an arrow of its own wherever it lies, which
            // took the text bar and the hand from everything in the box under it.
            WheelHandler {
                // (A draft longer than the box, or a card in it, takes the wheel itself.)
                enabled: !(writing.live && (writing.wordsScroll || writing.asking))
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                property real rest: 0
                onWheel: (wheel) => {
                    rest += wheel.angleDelta.y
                    var notches = rest > 0 ? Math.floor(rest / 120) : Math.ceil(rest / 120)
                    rest -= notches * 120
                    if (notches !== 0)
                        term.wheel(notches, 0, term.width / 2, term.height / 2)
                }
            }
        }
        TypingHelps {
            id: helps
            term: term
            box: writing
            menu: helpList
            frontNow: function () { return session.programNow() }
            claudeFront: writing.toClaude
            kind: !writing.live || writing.asking || term.exited ? ""
                : writing.toClaude ? (writing.claudePromptNow ? "claude" : "") : (session.atPrompt ? "shell" : "")
        }
        WritingBox {
            id: writing
            shellKey: (event) => view.shellKey(event, true)
            onTyped: term.scrollToBottom()
            readonly property bool toClaude: session.program === "claude"
            // With Claude Code in front, the box stands exactly where Claude Code's own prompt box is. When Claude
            // Code draws something else there (a menu of its own, its question about a new folder), there is no
            // box and the terminal takes the keys. A redraw can lose the prompt for a moment, so the box waits a
            // little before it goes.
            property bool claudePrompt: false
            readonly property bool claudePromptNow: toClaude && term.tailKind === "claude" && term.tailFound
            onClaudePromptNowChanged: claudePromptNow ? (promptGone.stop(), claudePrompt = true) : promptGone.restart()
            onToClaudeChanged: if (!toClaude) claudePrompt = false
            Timer { id: promptGone; interval: 450; onTriggered: if (!writing.claudePromptNow && !writing.asking) writing.claudePrompt = false }
            // The box is live while the program takes its words from it: a shell at its prompt, Claude Code with
            // its prompt box up, a question being answered. While the terminal takes the typing instead (a
            // command running, a screen of Claude Code's own) the box stays where it is, grayed out, and takes
            // nothing: it does not come and go, and the terminal keeps its size.
            readonly property bool live: !term.exited && (asking || (toClaude ? claudePrompt : session.atPrompt))
            visible: !term.exited
            enabled: live
            opacity: live ? 1 : Theme.boxAtRest
            // The box fades to its rest and back; it does not jump. (Not at all where the desktop has animations off.)
            Behavior on opacity {
                enabled: view.motionFactor > 0
                NumberAnimation { duration: Math.round(Theme.fadeMs * view.motionFactor); easing.type: Easing.OutCubic }
            }
            // The program's own prompt, carried by the box: the shell's prompt words (the last ones seen stay while
            // a command is being taken), or Claude Code's mark.
            property string shellPrompt: ""
            Connections {
                target: term
                // (Not while a Tab is being answered: the shell's line then holds the words typed into it.)
                function onTailChanged() { writing.carryPrompt() }
                function onTailKindChanged() { Qt.callLater(writing.carryPrompt) }
            }
            // The words are taken whenever they can be, not only at the moment they change: a prompt that arrived
            // while a Tab or a sent line was being answered used to be missed, and the box kept whatever line it
            // had last taken for a prompt (after Claude Code ended, a line of Claude Code's own).
            function carryPrompt() {
                if (term.tailKind === "shell" && term.tailFound && !helps.busy)
                    shellPrompt = term.tailText
            }
            Connections {
                target: helps
                // (Later, not now: this can be heard in the middle of the terminal telling what it found.)
                function onBusyChanged() { Qt.callLater(writing.carryPrompt) }
            }
            // What was sent before. At a shell's prompt: the shell's own history, read from its file when the shell is
            // first seen at its prompt, with what this box has sent since. With Claude Code in front: what this box
            // sent to Claude.
            property var shellHistory: []
            property var claudeHistory: []
            property string historyOf: ""
            readonly property string shellName: !toClaude && session.atPrompt ? session.program : ""
            onShellNameChanged: {
                if (shellName !== "" && shellName !== historyOf) {
                    historyOf = shellName
                    shellHistory = JSON.parse(launch.shellHistory(shellName) || "[]")
                }
            }
            history: toClaude ? claudeHistory : shellHistory
            onKept: (words) => {
                var list = toClaude ? claudeHistory : shellHistory
                if (list.length === 0 || list[list.length - 1] !== words)
                    list = list.concat([words]).slice(-5000)
                if (toClaude)
                    claudeHistory = list
                else
                    shellHistory = list
            }
            clip: term
            takesPictures: toClaude
            prefix: toClaude ? "\u276f" : shellPrompt
            model: toClaude && claude.status !== "none" ? Status.model(claude) : ""
            footer: toClaude && term.tailKind === "claude" ? term.tailText : ""
            onMenuAsked: (x, y) => { writing.menuOpen = true; menu.openAt(writing, x, y, [
                { "key": "cut", "name": "Cut", "keys": "Ctrl X", "off": !writing.hasSelection },
                { "key": "copy", "name": "Copy", "keys": "Ctrl C", "off": !writing.hasSelection },
                { "key": "paste", "name": "Paste", "keys": "Ctrl V", "off": !writing.canPaste },
                { "key": "all", "name": "Select all", "keys": "Ctrl A", "off": !writing.hasText }
            ], (key) => {
                if (key === "cut") writing.cut()
                else if (key === "copy") writing.copy()
                else if (key === "paste") writing.paste()
                else writing.selectAll()
                writing.takeFocus()
            }, null, () => {
                // (Closed with nothing chosen too: the keyboard goes back to the box's words, not to the box around them.)
                writing.menuOpen = false
                writing.takeFocus()
            }) }
            onCopyTerminal: term.copySelection()
            // Stop is Claude Code's own Escape.
            working: toClaude && claude.status === "working"
            onStop: term.sendKey(Qt.Key_Escape, 0, "")
            // Claude Code asks; the question is drawn here as a card, and the answer goes back through
            // its hook, so nothing has to be pressed in the terminal.
            // A form from an MCP server is not drawn here but over the column (see FormCard.qml).
            asking: claude.requestId > 0 && claude.requestKind !== "form"
            askKind: claude.requestKind || "permission"
            askQuestions: claude.requestKind === "question" ? JSON.parse(claude.requestQuestions || "[]") : []
            askPlan: claude.requestPlan
            askTool: claude.requestTool
            askWhat: claude.requestWhat
            askWhy: claude.requestWhy
            askLines: claude.requestKind === "permission" ? JSON.parse(claude.requestLines || "{\"lines\":[],\"more\":0}") : ({ "lines": [], "more": 0 })
            askRule: claude.requestRule
            askOptions: claude.requestKind === "permission" ? JSON.parse(claude.requestOptions || "[]") : []
            onAllowWith: (ticks) => claude.answerWith(JSON.stringify(ticks))
            onAllow: (remember) => claude.answer(true, remember, "")
            onDeny: (message) => claude.answer(false, false, message)
            onAnswers: (pairs) => claude.answerQuestions(JSON.stringify(pairs))
            command: !toClaude && !asking
            // The box stays where it is whatever shows: Claude Code's own list opens above it.
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 12; rightMargin: 12; bottomMargin: 12 }
            // The words go to the program: typed into Claude Code already, with Enter alone; otherwise as a
            // paste, then Enter, so a draft of many lines arrives whole.
            helps: helps
            guard: win.guardOn
            upDown: win.upDownMode
            onUpDownAsked: (mode) => win.setUpDown(mode)
            regionKey: (event) => win.regionKey(event)
            hasTermSelection: function () { return term.hasSelection() }
            onTextChanged: if (!sending) helps.sync()
            onSend: (text, pictures) => { term.chosenBlock = -1; view.panelWhenSent = view.panel; helps.send(text, pictures) }
            programScrolls: function () { return toClaude && term.fullScreenProgram() }
            onPassKey: (key, modifiers, text) => {
                term.sendKey(key, modifiers, text)
                // Escape can empty Claude Code's own line: see what it holds now.
                if (key === Qt.Key_Escape) {
                    term.chosenBlock = -1
                    helps.reconcile()
                }
            }
            // The box takes the keyboard when it appears, and hands it back to the terminal when it goes.
            // (Not while a form is up: the form keeps the keyboard until it is answered.)
            onLiveChanged: {
                if (view.form !== null)
                    return
                live ? writing.takeFocus() : term.forceActiveFocus()
            }
        }
        // Files dragged onto the shell (from a file manager, or any program that offers them as addresses), and words
        // dragged from anywhere. They go where the typing goes: into the writing box while it is live, into the
        // terminal otherwise. A drop is always taken as a copy, so the program it came from keeps its file.
        DropArea {
            id: drops
            anchors { left: parent.left; right: parent.right; top: sessionBar.bottom; bottom: parent.bottom }
            // Where a drop would go: "box", "terminal", or "" (a shell that has ended, a question being answered).
            readonly property string into: term.exited || writing.asking ? "" : writing.live ? "box" : "terminal"
            // A drag that would be taken is over the shell.
            property bool over: false
            onEntered: (drag) => {
                over = into !== "" && (drag.hasUrls || drag.hasText)
                if (over)
                    drag.accept(Qt.CopyAction)
                else
                    drag.accepted = false
            }
            onExited: over = false
            onDropped: (drop) => {
                over = false
                if (into === "" || !(drop.hasUrls || drop.hasText))
                    return
                drop.accept(Qt.CopyAction)
                view.takeDrop(drop.urls, drop.hasText ? drop.text : "")
            }
        }
        // While a drop would be taken, the place it would go is ringed as the keyboard's place is: the brand's line,
        // around the writing box, or inside the terminal's edge.
        Rectangle {
            id: dropRing
            readonly property bool onBox: drops.into === "box"
            visible: drops.over && drops.into !== ""
            x: onBox ? writing.x - 2 : 4
            y: onBox ? writing.y - 2 : sessionBar.height + 4
            width: onBox ? writing.width + 4 : parent.width - 8
            height: onBox ? writing.height + 4 : (writing.visible ? writing.y - 12 : parent.height - 4) - y
            radius: onBox ? writing.radius + 2 : Theme.radiusRow
            color: "transparent"
            border { width: 2; color: Theme.accent }
        }
    }

    // What a drop puts in. Files: into the writing box as the box names them (see WritingBox's `takeFiles`), or into
    // the terminal as Konsole pastes them, each followed by a space and in single quotes where the shell would read a
    // character of the name as its own. Words, or addresses of anything but files: as a paste of them.
    function takeDrop(urls, words) {
        var files = term.localFiles(urls)
        if (files.length === 0) {
            if (words === "")
                words = urls.map(u => String(u)).join(" ")
            if (words === "")
                return
            if (writing.live)
                writing.insertWords(words)
            else
                term.paste(words)
            return
        }
        if (writing.live)
            writing.takeFiles(files)
        else
            term.paste(files.map(f => /[\x00-\x20!"#$&'()*;<>?\[\\\]`{|}~]/.test(f) ? "'" + f.replace(/'/g, "'\\''") + "'" : f).join(" ") + " ")
    }

    // The column's width. The person drags the seam; `columnWanted` is where they left it. The width shown keeps
    // that inside what the panels still work at and the room the terminal always keeps, so a narrower window
    // squeezes the column and a wider one gives it back.
    property real columnWanted: Theme.columnWidth
    function clampColumn(wanted) {
        var most = Math.max(Theme.columnMinWidth, width - Theme.terminalMinWidth - Theme.seamWidth)
        return Math.max(Theme.columnMinWidth, Math.min(wanted, most))
    }
    readonly property real columnWidth: clampColumn(columnWanted)
    // The window made wider or narrower scales the column: the terminal keeps the width it had (`termKept`), so
    // what is on it is not laid out again, and the column takes the change. A window too narrow for that brings
    // the column to its least width and then the terminal in, and a wider one gives the terminal its width back
    // before the column grows. The terminal's width to keep is the one it was last left at by anything else: the
    // seam, the rail folding, the column opening.
    property real termKept: 0
    // The view's width at the last look, and what the window had beside it (the rail and its seam): a width that
    // changes while that stays the same is the window's own doing.
    property real widthBefore: 0
    property real sideBefore: 0
    property bool fitting: false
    // Worked out from `columnWanted` itself: a handler of its change can run before `columnWidth` has followed it.
    function terminalNow() { return width - clampColumn(columnWanted) - Theme.seamWidth }
    // A window made maximized is another matter: the terminal and the column each keep their share of the width
    // (a terminal left at its windowed width beside a column grown to the rest of a screen looked thin), and a
    // window back from maximized gets both back exactly as they were, unless the person moved the seam meanwhile.
    property bool bigBefore: false
    property real columnUnmaximized: 0
    property real termUnmaximized: 0
    // The view's width, the column's and the terminal's before the plain rule last changed them.
    property real plainWidth: 0
    property real plainColumn: 0
    property real plainTerm: 0
    // The plain rule was the last thing to run, so a state that arrives now belongs to that change of width.
    property bool plainFresh: false
    function settle() {
        if (width <= 0)
            return
        var side = win.width - width
        var open = win.columnOpen && unfurl === 1
        var fresh = false
        var big = win.visibility === Window.Maximized
        // (The window's new width can arrive before its new state: then the plain rule below has already
        // stretched the column, and what it was before that stretch is what counts.)
        var late = width === widthBefore && plainFresh && plainWidth > 0 && plainWidth < width
        var fromWidth = late ? plainWidth : widthBefore
        var fromColumn = late ? plainColumn : columnWanted
        var fromTerm = late ? plainTerm : termKept
        if (big && !bigBefore && open && fromTerm > 0 && fromWidth > 0 && fromWidth !== width) {
            var column = Math.min(fromColumn, Math.max(Theme.columnMinWidth, fromWidth - Theme.terminalMinWidth - Theme.seamWidth))
            columnUnmaximized = fromColumn
            termUnmaximized = fromTerm
            fitting = true
            columnWanted = Math.max(Theme.columnMinWidth, Math.round(column / fromWidth * width))
            fitting = false
            termKept = terminalNow()
        } else if (big && !bigBefore && open) {
            // The state has arrived and the width has not: wait for it.
            return
        } else if (!big && bigBefore && open && columnUnmaximized > 0) {
            fitting = true
            columnWanted = columnUnmaximized
            fitting = false
            termKept = termUnmaximized
            columnUnmaximized = 0
        } else if (open && termKept > 0 && widthBefore > 0 && width !== widthBefore && Math.abs(side - sideBefore) < 0.5) {
            plainWidth = widthBefore
            plainColumn = columnWanted
            plainTerm = termKept
            fresh = true
            fitting = true
            columnWanted = Math.max(Theme.columnMinWidth, width - termKept - Theme.seamWidth)
            fitting = false
        } else if (open) {
            termKept = terminalNow()
        }
        plainFresh = fresh
        bigBefore = big
        widthBefore = width
        sideBefore = side
    }
    // (Looked at once the window's new width and its new state have both arrived: the desktop sends them together,
    // and the window takes them one after the other.)
    onWidthChanged: Qt.callLater(settle)
    Connections { target: win; function onVisibilityChanged() { Qt.callLater(view.settle) } }
    // The column's width as the person last left it (the seam, or its first width): a window made wider stretches
    // the column past this, and the window's least width counts this and not the stretch.
    property real columnChosen: Theme.columnWidth
    onColumnWantedChanged: {
        if (fitting)
            return
        columnChosen = clampColumn(columnWanted)
        // The seam moved by hand while maximized: the window going back keeps that, by the plain rule.
        columnUnmaximized = 0
        if (width > 0 && win.columnOpen && unfurl === 1)
            termKept = terminalNow()
    }
    onUnfurlChanged: if (unfurl === 1) settle()
    Component.onCompleted: {
        panelWas = panel
        Qt.callLater(settle)
    }
    // How far the column is unfurled: 1 open, 0 folded, and between while it moves. It moves in about 180
    // milliseconds, scaled by the desktop's own animation speed, and not at all where the person has turned the
    // animations off (KDE's AnimationDurationFactor of 0).
    property real unfurl: win.columnOpen ? 1 : 0
    readonly property real motionFactor: {
        var factor = Number(desktop.value("AnimationDurationFactor", 1))
        return isNaN(factor) || factor < 0 ? 1 : factor
    }
    Settings {
        id: desktop
        category: "KDE"
        location: StandardPaths.writableLocation(StandardPaths.ConfigLocation) + "/kdeglobals"
    }
    Behavior on unfurl {
        enabled: view.motionFactor > 0
        NumberAnimation { duration: Math.round(Theme.furlMs * view.motionFactor); easing.type: Easing.OutCubic }
    }

    Rectangle {
        id: column
        visible: view.unfurl > 0
        x: view.width - view.columnWidth * view.unfurl
        anchors { top: parent.top; bottom: parent.bottom }
        width: view.columnWidth
        color: Theme.panel

        PanelTabs {
            id: tabs
            anchors { left: parent.left; right: parent.right; top: parent.top }
            panels: view.panelList
            current: view.panel
            onPicked: (key) => view.panel = key
            onClosed: (key) => view.closePanel(key)
            onMenuAsked: (key, x, y) => {
                var others = view.panelList.filter(p => p.key !== key)
                menu.openAt(tabs, x, y, [{ "key": "close", "name": "Close" }, { "key": "others", "name": "Close other panels", "off": others.length === 0 }],
                            (choice) => { if (choice === "close") view.closePanel(key); else others.forEach(p => view.closePanel(p.key)) })
            }
            onMoved: (key, to) => view.moveTab(key, to)
            // The menu opens under the plus, its right edge on the button's. Closed with nothing chosen, it gives
            // the keyboard back to where the person types.
            onAdd: {
                var typing = writing.live ? writing : term
                var at = tabs.addButton.mapToItem(typing, tabs.addButton.width - 300, tabs.addButton.height + 4)
                var top = tabs.addButton.mapToItem(typing, tabs.addButton.width - 300, 0)
                menu.openAt(typing, at.x, at.y, view.panelsOffered, (key) => view.addPanel(key), { "title": "Add a panel", "note": "The panel opens beside this session's terminal" }, null,
                            { "control": { "x": at.x, "y": top.y, "width": tabs.addButton.width, "height": tabs.addButton.height } })
            }
        }
        // Every tab is closed: the column stays, and says how to fill it.
        Text {
            id: emptyNote
            visible: view.panelList.length === 0
            x: 18
            y: tabs.height + 18
            width: parent.width - 36
            wrapMode: Text.WordWrap
            text: "No panels open. Press the plus above to add one."
            color: Theme.fgSubtle
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }
        // A Browser opened from the plus has no page yet, nor has a new tab (Ctrl+T): the keyboard goes to its address once
        // the page is there. `tab` is the Browser tab's key.
        Timer {
            id: askAddress
            interval: 50
            repeat: true
            property int tries: 0
            property string tab: "browser"
            onRunningChanged: if (running) tries = 0
            onTriggered: {
                tries += 1
                var asked = view.tabItem(tab)
                if (asked !== null && view.panel === tab) {
                    asked.forceActiveFocus()
                    if (asked.tell("address", "") === true || tries > 100)
                        stop()
                } else if (tries > 100) {
                    stop()
                }
            }
        }
        // The Chart panel, and the page behind it, live only while the session has a chart: closing the panel lets go.
        Loader {
            id: chartLoader
            anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: parent.bottom }
            active: view.chart !== null
            visible: view.panel === "chart"
            sourceComponent: ChartPanel {
                id: chartPanel
                chart: view.chart
                // The chart goes into the person's downloads folder as a picture file, under its title.
                onSave: (svg) => chartPanel.savedAs = launch.saveDownload((view.chart ? view.chart.title : "Chart") + ".svg", svg)
                // The person pointed at something in the chart: the panel gives the words, Claude gets them.
                listener: view.claudeListens
                opener: (url, then) => view.openOutside(url, then)
                onSaid: (what, text) => { if (what === "pointed") view.tellClaude(text) }
            }
        }
        // The Media panel has a slot in the column. Full screen moves the panel out of the slot into the full screen
        // window's `fullHost` and back (a moved item no longer follows the shell's visibility, so it is hidden with it).
        Item {
            id: mediaSlot
            anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: parent.bottom }
            MediaPanel {
                id: mediaPanel
                parent: view.fullPanel === "media" ? win.fullHost : mediaSlot
                anchors.fill: parent
                visible: view.showing && view.panel === "media"
                items: view.media
                at: view.mediaAt
                full: view.fullPanel === "media"
                contextMenu: menu
                opener: (url, then) => view.openOutside(url, then)
                onCopyAsked: (text) => term.copyText(text)
                onPick: (index) => view.mediaAt = index
                onFullAsked: (on) => { if (on) { if (isVideo) view.fullPanel = "media" } else if (view.fullPanel === "media") view.fullPanel = "" }
                // A video is full screen only while the one showing is a video.
                onIsVideoChanged: if (!isVideo && view.fullPanel === "media") view.fullPanel = ""
                listener: view.claudeListens
                onSaid: (what, text) => { if (what === "pointed") view.tellClaude(text) }
            }
        }
        ChangesPanel {
            id: changesPanel
            anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: parent.bottom }
            visible: view.panel === "changes"
            turn: view.turnChanges
            session: view.sessionChanges
            folder: claude.folder
        }
        UsagePanel {
            id: usage
            anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: parent.bottom }
            visible: view.panel === "usage"
            limits: win.limitsShown
            spent: win.usageSpent
            readMs: win.limitsReadMs
        }
        ProcessesPanel {
            id: processes
            anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: parent.bottom }
            visible: view.panel === "processes"
            runs: JSON.parse(runs.list || "[]")
            ends: view.blockEnds
            onStop: (id) => runs.stop(id)
            canRun: writing.live
            onAgain: (command) => view.runAgain(command)
        }
        // The Browser panel's page lives only while the panel is open: closing the panel lets the page go.
        // The Browser panel has a slot in the column too, for the same reason as the Media panel's.
        Item {
            id: browserSlot
            anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: parent.bottom }
            Loader {
                id: browserLoader
                parent: view.fullPanel === "browser" ? win.fullHost : browserSlot
                anchors.fill: parent
                active: view.browserUrl !== ""
                visible: view.showing && view.panel === "browser"
                sourceComponent: OffscreenPanel {
                    source: Qt.resolvedUrl("BrowserPage.qml")
                    url: view.browserUrl
                    running: true
                    // While the page is full screen, Escape leaves it: Qt's browser does not do that by itself.
                    takesEscape: view.fullPanel === "browser"
                    // (A menu open over the page takes the Escape first: it closes, and the page stays full.)
                    onEscapePressed: { if (menu.open) menu.close(); else view.leaveFull() }
                    // The page went somewhere (a link, a redirect, the address field): the window notes it, so the
                    // address Claude opens next is judged against the page as it is.
                    // And the person pointed at something on the page: the page gives the words, Claude gets them.
                    // And the page went full screen (or left it) by its own button or script.
                    onSaid: (what, text) => {
                        if (what === "url" && view.browserUrl !== "")
                            view.browserUrl = text
                        else if (what === "pointed")
                            view.tellClaude(text)
                        else if (what === "menu")
                            view.pageMenu(this, JSON.parse(text))
                        else if (what === "tab")
                            view.openTabFrom("browser", JSON.parse(text))
                        else if (what === "print")
                            view.printAsk(this, JSON.parse(text))
                        else if (what === "pdf")
                            view.printTo(this, JSON.parse(text))
                        else if (what === "printed")
                            view.printMade(JSON.parse(text))
                        else if (what === "devtools")
                            view.devtoolsAsk("browser", this, text === "element")
                        else if (what === "outside")
                            view.openOutside(text, null, true)
                        else if (what === "full")
                            view.pageFull(text === "on")
                        else if (what === "files")
                            view.pageFiles(this, JSON.parse(text))
                        else if (what === "filesCancel")
                            view.pageFilesCancel()
                        else if (what === "region")
                            win.regionKey({ "key": Qt.Key_F6, "modifiers": parseInt(text), "isAutoRepeat": false, "accepted": false })
                        else if (what === "tabKey")
                            view.browserKey(JSON.parse(text).action, JSON.parse(text).n)
                    }
                }
            }
        }
        // The Browser's other tabs (see `openTab`): a page each, kept while its tab is open. Each is a panel that does not
        // go full screen.
        Repeater {
            id: extraPages
            model: extraModel
            delegate: OffscreenPanel {
                id: extraPanel
                required property string key
                required property string address
                required property bool isSource
                anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: parent.bottom }
                source: Qt.resolvedUrl("BrowserPage.qml")
                url: address
                running: true
                visible: view.showing && view.panel === key
                // The page is told it is a tab as soon as it is there to be told.
                property bool known: false
                Timer {
                    interval: 50
                    repeat: true
                    running: !extraPanel.known
                    onTriggered: extraPanel.known = extraPanel.tell("tab", true) === true
                }
                onSaid: (what, text) => {
                    if (what === "title")
                        view.extraNamed(key, text)
                    else if (what === "tab")
                        view.openTabFrom(key, JSON.parse(text))
                    else if (what === "menu")
                        view.pageMenu(this, JSON.parse(text))
                    else if (what === "print")
                        view.printAsk(this, JSON.parse(text))
                    else if (what === "pdf")
                        view.printTo(this, JSON.parse(text))
                    else if (what === "printed")
                        view.printMade(JSON.parse(text))
                    else if (what === "devtools")
                        view.devtoolsAsk(key, this, text === "element")
                    else if (what === "outside")
                        view.openOutside(text, null, true)
                    else if (what === "files")
                        view.pageFiles(this, JSON.parse(text))
                    else if (what === "filesCancel")
                        view.pageFilesCancel()
                    else if (what === "pointed")
                        view.tellClaude(text)
                    else if (what === "region")
                        win.regionKey({ "key": Qt.Key_F6, "modifiers": parseInt(text), "isAutoRepeat": false, "accepted": false })
                    else if (what === "tabKey")
                        view.browserKey(JSON.parse(text).action, JSON.parse(text).n)
                }
            }
        }
        // The first tab's page is let go with the tab, and the next page there is another one (see `handPages`).
        Connections {
            target: browserLoader
            function onItemChanged() {
                var ids = Object.assign({}, view.pageIds)
                delete ids["browser"]
                view.pageIds = ids
                claude.showPages(JSON.stringify(Object.values(ids)))
                pageTimer.restart()
            }
        }

        // A form an MCP server asks the person to fill in, over whatever panel is showing (the mock's
        // .shade and .form). A press outside the card, or Escape, closes it without an answer.
        Item {
            anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: parent.bottom }
            z: 10
            visible: view.form !== null
            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.6)
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: claude.cancel()
                    onWheel: (wheel) => wheel.accepted = true
                }
            }
            FormCard {
                id: formCard
                onFieldMenu: (field, asked) => view.fieldMenu(field, asked)
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                room: parent.height - 32
                form: view.form
                onSend: (values) => formCard.showProblems(JSON.parse(claude.answerForm(JSON.stringify(values))))
                onOpen: (url) => {
                    view.openOutside(url)
                    claude.answer(true, false, "")
                }
                onDecline: claude.answer(false, false, "")
                onCancel: claude.cancel()
            }
        }
    }

    // The seam between the terminal and the column takes a drag: a grip wider than the one pixel it covers, with the
    // east-west resize cursor. A double press puts the column back to its first width.
    MouseArea {
        id: grip
        // (The seam is dragged to set the column's width; it has no key.)
        property bool pointerOnly: true
        visible: win.columnOpen && view.unfurl >= 1
        x: column.x - 5
        width: 9
        anchors { top: parent.top; bottom: parent.bottom }
        z: 20
        hoverEnabled: true
        cursorShape: Qt.SizeHorCursor
        property real startX: 0
        property real startWidth: 0
        onPressed: (mouse) => {
            startX = mapToItem(view, mouse.x, 0).x
            startWidth = view.columnWidth
        }
        onPositionChanged: (mouse) => {
            if (pressed)
                view.columnWanted = view.clampColumn(startWidth - (mapToItem(view, mouse.x, 0).x - startX))
        }
        TapHandler {
            property bool pointerOnly: true
            acceptedButtons: Qt.LeftButton
            onDoubleTapped: view.columnWanted = Theme.columnWidth
        }
    }

    // For checks: the Browser's tabs. Which panel shows, the tabs in the bar with their names, where the keyboard is, and each
    // tab's page (its address, title and what it says of itself).
    function tabFacts() {
        var pages = []
        for (var i = 0; i < extraPages.count; i++) {
            var item = extraPages.itemAt(i)
            pages.push({ "key": item.key, "source": item.isSource, "address": String(item.pageProperty("address")), "title": String(item.pageProperty("title")),
                         "shown": item.visible, "page": item.tell("facts", null) })
        }
        var primary = browserLoader.item
        return { "panel": panel, "tabs": panelList.map(p => ({ "key": p.key, "name": p.name })), "keysIn": keyPanel(), "pages": pages,
                 "primary": primary === null ? null : { "address": String(primary.pageProperty("address")), "title": String(primary.pageProperty("title")), "page": primary.tell("facts", null) } }
    }
    // For checks: where each tab's middle and close mark and the seam are, in the window's pixels.
    function columnSnapshot() {
        var origin = tabs.mapToItem(null, 0, 0)
        var spots = {}
        var bar = tabs.facts().tabs
        for (var i = 0; i < bar.length; i++)
            spots[bar[i].key] = { center: origin.x + bar[i].x + bar[i].width / 2, close: origin.x + bar[i].closeX }
        return { tabs: spots, seam: grip.mapToItem(null, grip.width / 2, 0).x, add: origin.x + tabs.facts().add.x }
    }
    property alias usagePanel: usage
    // For checks: which of the shell's own places holds the keyboard in the shell's window.
    function keyHolder() {
        for (var at = win.activeFocusItem; at; at = at.parent) {
            if (at === writing)
                return "writing"
            if (at === term)
                return "terminal"
            if (at === formCard)
                return "form"
            if (at === browserLoader)
                return "browser"
            if (at === mediaPanel)
                return "media"
        }
        return win.activeFocusItem ? "other" : "none"
    }
    // For checks: what is full screen, and where the panels that can be are.
    function fullFacts() {
        var page = browserLoader.item
        return { fullPanel: fullPanel, keyboard: keyHolder(), panel: panel, fullWanted: win.fullWanted, visibility: win.visibility, window: [win.width, win.height], column: [column.width, column.height],
                 shellShown: win.visible, shellFrameless: (win.flags & Qt.FramelessWindowHint) !== 0, full: win.fullWindow.facts(),
                 browserSlot: [browserSlot.width, browserSlot.height], mediaSlot: [mediaSlot.width, mediaSlot.height],
                 browser: page === null ? null : { size: [page.width, page.height], inHost: browserLoader.parent === win.fullHost, shown: browserLoader.visible, takesEscape: page.takesEscape },
                 media: { size: [mediaPanel.width, mediaPanel.height], inHost: mediaPanel.parent === win.fullHost, shown: mediaPanel.visible } }
    }
    // For checks: where the column and its tabs are.
    function columnFacts() {
        var seam = grip.mapToItem(null, grip.width / 2, 0)
        return { columnOpen: win.columnOpen, unfurl: unfurl, width: column.width, columnWidth: columnWidth, wanted: columnWanted,
                 least: Theme.columnMinWidth, most: Math.max(Theme.columnMinWidth, width - Theme.terminalMinWidth - Theme.seamWidth),
                 x: column.x, viewWidth: width, termWidth: termColumn.width, motionFactor: motionFactor, seamX: seam.x,
                 panel: panel, keysIn: keyPanel() !== "" ? keyPanel() : (holdsKeys(term) || holdsKeys(writing) ? "shell" : "nowhere"), panels: panelList.map(p => p.key), emptyNote: emptyNote.visible, tabs: tabs.facts(), browserUrl: browserUrl,
                 processesClosed: processesClosed, changesClosed: changesClosed, media: media.length, chart: chart !== null,
                 browserLive: browserLoader.item !== null, chartLive: chartLoader.item !== null, shown: column.visible, gripCursor: grip.cursorShape,
                 windowMinimum: win.minimumWidth, visibility: win.visibility, termKept: termKept, windowWidth: win.width }
    }

    // The menu the secondary button opens, over the whole session.
    ContextMenu {
        id: menu
        kept: launch.hidden
        // The terminal gives the keyboard on to the writing box while that shows (see the terminal's `onActiveFocusChanged`).
        passesTo: (item) => item === term && writing.live && view.form === null ? writing : item
    }
}
