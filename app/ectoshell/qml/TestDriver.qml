import QtQuick
import QtQuick.Window
import Ectoshell

// The scripted test driver. ECTO_SCRIPT names a JSON list of steps; each runs in turn. It lets a check type into
// the terminal, wait for text, and save the window's own picture, with no person and no shown window needed
// (run with QT_QPA_PLATFORM=offscreen).
//
// Steps: {"wait": ms} alone, or with any step as the pause after it. {"text": raw bytes}, {"type": keys},
// {"key": qtKey, "mods": flags, "t": text, "scan": nativeScanCode} (a scan code is the key's place: the kernel's
// code plus 8; without one the key goes by its character), {"paste": text}, {"scroll": rows}, {"resize": [w, h]}, {"clampWindow": true} (a window never shown is made as wide as its least width, as a desktop does),
// {"waitFor": text, "timeout": ms}, {"dump": file}, {"appId": file}, {"stats": file}, {"grab": file},
// {"panelClick": [x, y]}, {"panelDrag": [x1, y1, x2, y2]}, {"panelWheel": [notches, x, y]}, {"panelType": text}, {"hostPointer": [kind, x, y, button]} (0 move, 1 press, 2 release; through the real window; button 1 the
// first, 2 the secondary), {"pageWheel": [notches, x, y, modifiers]} (the wheel the same way, with keys held),
// {"panelCompose": [composing, chosen]} (an input method's words), {"panelDrop": [x, y,
// text, [urls]]} (dragged in from outside),
// {"panelMode": "auto" | "window" | "offscreen"}, {"minimize": true}, {"hide": true}, {"show": true} (in the browser
// panel's pixels), {"wheel": [notches, x, y]}, {"pointer": [kind, x, y]} (0 press, 1 drag, 2 release, in the terminal's pixels), {"hostTerm": [kind, x, y, fromBottom, modifiers]}
// (the same through the window as real mouse events, so hover and the held drag's scroll timer run: kind 0 moves,
// 1 presses, 2 lets go; with fromBottom, y counts from the terminal's bottom edge), {"selection": file},
// {"set": {"name": value}} (sets properties on `target`), {"quit": true}.
// A form from an MCP server: {"formSet": {"field": value}}, {"formSend": true} (the main button), {"formDecline": true},
// {"formCancel": true}, {"formFacts": file}, {"formMenu": true} (the secondary button in the form's first field).
// {"windowIcon": file, "size": pixels} saves the icon the app's windows carry, as the desktop is handed it.
// {"settingsClose": true} has the desktop close the settings window, {"mainClose": file} has the desktop close the main window and saves what the app then asks of its other windows.
// Windows' dress: {"dress": file} saves how the main and the settings windows are dressed (frameless, the app's own bar
// with its name, buttons and the drags that asked the desktop to move the window, the edges and the presses on them
// that asked it to resize), {"stranger": [title, file, buttons]} dresses a made-up window the app never had and saves how, and {"pointerIn": [window, kind, x, y]} sends a real pointer event to the window.
// Settings: {"settings": "open" | "close"}, {"pref": {"name": value}} (sets one, as a press on its tick does),
// {"settingsChoose": "cursor" | "history"} (a real press on a choice of "Up and Down in the writing box"),
// {"limitShown": [name, bool]} (shows or hides one session limit), {"settingsFacts": file} (what is set, what the
// card offers, the machine's readings at the rail's foot and the limits in the Usage panel).
// The Usage panel: {"usage": {"clock": ms, "pick": name, "hover": bar, "close": true, "width": pixels}} (holds its
// clock at a moment, picks a limit, rests the pointer on a bar, closes its tab, sets the column's width),
// The terminal's scrollback: {"hostWheel": [notches, x share, y share]} (a real wheel event over the terminal),
// {"barPointer": [kind, "thumb" | "foot" | y]} (a real pointer event on its scroll bar) and {"scrollFacts": file}.
// {"usageFacts": file} (what it says and draws). {"addPanel": key} adds a panel as the plus's menu does.
// {"answerUntilDone": ms, "save": path} answers whatever Claude Code asks until its turn is done (for a run against
// the real Claude Code).
// The writing box and the program's own prompt: {"boxFacts": file} saves what the box carries (its mark, its foot
// line, its words), whether it is live (`shows`), whether it is there at all and how dim, and what the terminal
// found and left undrawn; {"recall": step} goes through
// what was sent, as the Up (-1) and Down (1) arrows do; {"boxKey": [qtKey, mods]} presses a key in the box (with a
// third item: the text the key types); {"boxCursor": n} puts the box's cursor after n characters;
// {"boxPicture": [file, asFile]} does what a paste does with that picture on the clipboard (as its pixels, or as
// the file itself), without the person's clipboard; {"boxDropPicture": n} takes the nth attached picture off;
// {"helpsFacts": file} saves what the typing helps know (what the program's own line holds, what was typed into
// the program, whether Claude Code's list shows), the box's words and cursor, and where the rows are painted;
// {"menuAt": "box" | "terminal"} opens the menu the secondary button opens there, {"menuFacts": file} saves what it
// offers, and {"menuChoose": key} chooses from it. {"menuNear": [right, bottom]} opens the terminal's menu that far
// from the window's right and bottom edges (so it has to pass them), {"menuKey": qtKey} gives the menu a key, and
// {"menuPress": row} presses a row of it with the pointer, {"menuRows": [rows, options]} opens a menu of those rows, {"menuLong": row} opens a menu of 200 rows to choose from with its keys on that row, {"menuWheel": notches} sends the menu's pop-up the wheel, and {"menuKey"} also takes [key, modifiers, typed words],
// {"chartOpenPress": true} (a press on the Chart panel's button that opens it in another program), {"menuControl": [x, y, width, height]} (or [x, distance of its top from the window's foot, width, height, "foot"]) opens a menu hanging from a control of the terminal (its rectangle), {"menuRule": {"own": bool, "room": [x, y, w, h]}} makes the program place menus itself in a screen's room of the check's choice ("window" for the window's own), {"menuProbe": name} opens a menu whose callbacks write down what they are told (read with {"probeFacts": file}), {"menuFocusAway": true}
// takes the keyboard from the place the menu was asked from while the menu is open, and {"menuPanels": true} opens the menu of the button that adds a panel (a heading, rows with glyphs and notes).
// Shells: {"newSession": true}, {"showSession": index}, {"stepSession": 1 or -1} (what Ctrl Page Down and Up do),
// {"railRow": [row, kind, button]} (a real pointer event on a shell's row), {"startRowPress": row} (a press on a row of the window's own menu),
// {"pressButton": words} (a real press on the first button with those words).
// The keyboard's way through the windows (real key events to the real window): {"winKey": [key, modifiers, text]} and {"settingsKey": [...]}
// press a key in the main or the settings window, {"tabWalk": {"file": f, "window": "main" | "settings", "key": "Tab" | "Backtab"}} presses
// Tab until the keyboard is back where it began and saves each control it came to (its path, type, words, region, whether its ring shows)
// and every clickable thing seen on the way with the control Tab reaches for it, {"tabUntil": {"file": f, "label": words}} presses Tab
// until the control with those words has the keyboard, {"focusFacts": {"file": f, "window": ...}} says who has the keyboard,
// {"panelClose": key} closes a panel's tab, {"thumb": n} presses a thumbnail in the terminal (-1 the last),
// {"keysLeaveBox": true} takes the keyboard out of the writing box's words (as a shown pop-up does),
// {"focusAs": {"reason": "mouse" | "tab"}} gives the control that has it the keyboard again for that reason, and {"stateFacts": file}
// saves what the window shows (sides open, panel, region of the keyboard).
// Tooltips: {"tipOn": [words, "main" | "settings", "press"]} (a real move of the pointer onto the control whose tooltip says
// those words, and with "press" a press on it), {"tipAway": true}, {"tipFacts": file} (the tooltip open, those that have opened and
// the pointer's shape) and {"controlFacts": file} (each window's tooltips, and the controls that are only an icon and have none).
// {"emptyFacts": file} and {"emptyPress": true} (what the place of the shells shows while the window holds none, and a real press on its button),
// {"hoverShell": index} (the pointer rests on that row; -1 takes it off), {"closeShell": index} (a press on that row's close
// button, which needs the pointer on it), {"railFacts": file} (the Shells rail: the showing shell's name, status and
// message, how many rows, and each shell's row with the question it asks and the shell's name, program and folder),
// {"foldColumn": true or false} (what the title bar's button for the column does),
// {"foldRail": true or false} (what the title bar's button does, with every move of the rail's place noted from then
// on) and {"foldFacts": file} (the notes, and where the rail and the main column are now).
// The Chart panel: {"chart": {"mark": "bar" | "line", "cell": [row, column, text], "addRow": true, "save": true,
// "readRows": true, "listMarks": true}} (what a person does to it) and {"chartFacts": file}.
// The Browser panel's page: {"tell": [what, value]} says something to it (see BrowserPage.qml's `told`), and
// {"pageFacts": file} saves what it answers to "facts". {"pageButton": name} presses one of its toolbar buttons
// ("back", "forward", "reload", "pointer", "outside", "address", "findNext", "findPrevious", "findClose", "permissionAllow",
// "permissionBlock", "questionYes", "questionNo", "colorOk", "colorCancel") with the real pointer, {"pageButtons": file} saves where each is
// and whether it can be pressed, and {"outsideFacts": file} saves the last
// address handed to the person's own browser and whether it was the panel's own page. {"tabFacts": file} saves the Browser's
// other tabs (the panel showing, the tab bar, where the keyboard is, each tab's address, title and facts) and {"tabEval":
// [panel key or "browser", script]} runs script in a tab's page (its answer is `evaluated` in that page's facts); a press
// with a button and keys held is {"hostPointer": [kind, x, y, button, modifiers]} (button 4 is the middle one).
// {"onTab": "browser:1"} has the steps that press on the page, tell it things or save what it answers act on that tab ({"onTab": "browser"}: the first again).
// {"devtoolsFacts": file} saves each web inspector open (by its page's panel key) and {"devtoolsClose": key} presses its close button.
// The Media panel's pointing: {"media": {"at": n, "zoom": z, "turns": k, "drag": [x, y], "seek": ms, "pointing": bool,
// "note": text, "escape": true}}, {"mediaPress": [u, v]} (a press where that share of the picture's or video's own
// frame is drawn) or {"mediaMenu": true | [x, y]} (the secondary button on the stage; then {"menuFacts"} and {"menuPress": row} as for any menu) or {"outsideRefused": bool} or {"mediaGrab": file} (the picture of the window the panel is in) or {"mediaPress": [x, y, "at"]} (a press at a place in the panel) or {"mediaPress": ["fullButton"]} or {"mediaPress": ["outsideButton"]} (a press
// on the video's full screen button, wherever it is), {"mediaPointFacts": file}. The
// Chart panel's: {"chart": {"pointing": bool, "press": [x, y], "note": text, "escape": true}} (a place in the
// page's pixels).
// The search and the session's hover card: {"search": {"open": true, "type": text, "key": qtKey, "mods": flags, "go": true,
// "close": true}} (what a person does; see SearchPalette.qml), {"searchFacts": file} (what it lists, and the window's
// panel, the writing box's text and where the keyboard is), {"card": {"hover": true}} (holds the pointer on the
// session's row), {"cardFacts": file}, {"cardAnswer": [which, "press" | "move"]} (the real pointer on one of its answers).
// A video's still picture: {"videoStill": [video, file]} asks VideoStills for it and saves its answer when it comes
// (go on with a pause).
// Pictures in the terminal: {"pictureFacts": file} saves the terminal's rows (where each is, as laid out and as last
// painted), the gaps made and the thumbnails showing, with the Media panel's state; {"thumb": n} presses and lets go
// of the nth thumbnail in the middle of it, through the window; {"rowTriple": row} presses a terminal row three
// times as a person would to select its line (go on with {"selection": file}), {"rowPress": row} presses it once,
// {"rowDrag": [row, row]} drags from one to the other, and {"gapPress": n} presses in the middle of the nth gap, away
// from its thumbnails. A row is its number, or ["gap", n]: n rows from the lowest gap's row.
// {"wordClicks": {"line": text, "at": word, "into": n, "clicks": n}} clicks a word of the screen line that starts with
// `line` (n letters into `at`) as Qt delivers the clicks of a double or triple click; go on with {"selection": file}.
// {"signal": file} writes a file a stand-in is waiting for.
// {"heartbeat": file} writes the time and the step under way into a file every 200 milliseconds from then on, from the
// window's own thread: a check's watch outside the app reads it to tell a window that stopped answering.
// The column: {"colPointer": [kind, x, y]} sends a pointer event to the real window at a place in the column (kind 0
// moves, 1 presses, 2 lets go; x is a number of the column's pixels, or "tab:key", "close:key" or "seam", each with
// a "+n" or "-n" after it, in the place the tab bar and the seam were when the press was made; y counts from the
// column's top), {"columnFacts": file}, {"panelProps": [file, [names]]} (properties of the browser's page),
// {"panelKey": [key, modifiers, text]} and {"panelHostType": text} (keys sent to the real window for the browser's
// page to take) and {"mediaZoom": number}.
// {"waitTitle": text, "timeout": ms} waits until the browser page's title is that text.
// {"tool": [name, arguments]} has Claude call one of Ectoshell's own tools (media_show, panel_show), carried out by the window as a real call is.
// Full screen: {"winKey": [key, modifiers, text]} sends a key to the real window as the desktop would, whichever panel
// has the keyboard (a Browser panel need not be open), {"fullKey": [key, modifiers, text]} sends one to the full screen
// window, which has the keyboard while a panel is full, {"fullClose": true} has the desktop close that window, {"mediaFocus": true} gives the keyboard to the Media panel, and
// {"fullFacts": file} saves what the shell's window, the full screen window and the shell say of it: `fullPanel`, the
// window's `fullWanted`, its and the column's sizes, `full` (the full screen window's own: what it asks of the desktop,
// its size and screen, its transient parent) and where the browser's page and the Media panel are (`browser` and
// `media`: size, parent's place, whether shown).
Item {
    id: driver
    Component { id: madeUp; AppWindow { width: 400; height: 300 } }
    // Real pointer events for a window with no terminal to send them (see HostInput).
    HostInput { id: hostInput }
    required property var term
    required property var launch
    required property var win
    // The session showing, for steps that read or set what belongs to a session (its panel, its changes).
    property var view: null
    // An object whose properties {"set": ...} may change, for driving the window's own state in a test.
    property var target: null
    // The Browser tab that steps press, drag and read, and its key: the first one unless {"onTab": key} says another.
    property var panel: null
    property string onTab: "browser"
    // The session's runs, for steps that read the list and stop one.
    property var runs: null
    // The Media panel, for steps that read what it shows.
    property var media: null
    // The Shells rail, for steps that read what it lists.
    property var rail: null
    // The Chart panel, for steps that point at a mark and read what it holds.
    property var chartPanel: null
    // The settings card and the settings themselves.
    property var settingsCard: null
    property var prefs: null
    // The form card, for steps that fill in and answer an MCP server's form.
    property var form: null
    // The writing box, for steps that write a draft and send it.
    property var writing: null
    // The terminal's Claude Code state, for steps that read it and answer its requests.
    property var claude: null
    // The search and the session's hover card.
    property var search: null
    property var card: null
    property var machineCard: null
    // Where the column's tabs and seam were when a press was made, until the pointer is let go.
    property var colSnap: null

    // Every move of the rail's place after a {"foldRail"} step: {t (ms since the step), railX, mainX, mainWidth}.
    // Every strength the writing box passed through after a {"watchBox": true} step.
    // What a menu opened by {"menuProbe": name} was told, in order.
    property var probeLog: []
    property var fadeLog: []
    property bool fadeWatched: false
    Connections {
        target: driver.fadeWatched ? driver.writing : null
        function onOpacityChanged() { driver.fadeLog.push(driver.writing.opacity) }
    }
    // Every turn of the box's cursor between lit and not, after a {"watchCaret": true} step: [ms since the step, lit].
    property var caretLog: []
    property double caretFrom: 0
    Connections {
        target: driver.caretFrom > 0 ? driver.writing : null
        function onCaretLitChanged() { driver.caretLog.push([Date.now() - driver.caretFrom, driver.writing.caretLit]) }
    }
    property var foldLog: []
    property double foldNoted: 0
    Connections {
        target: driver.rail
        function onXChanged() {
            if (driver.foldNoted === 0)
                return
            var at = win.foldFacts()
            driver.foldLog = driver.foldLog.concat([{ t: Date.now() - driver.foldNoted, railX: at.railX, mainX: at.mainX, mainWidth: at.mainWidth }])
        }
    }

    // A desktop never gives a window less than its least width: when that grows past the window's width, the window
    // is widened to it at once ({"clampWindow": true} makes a window that is never shown do the same).
    property bool clampWindow: false
    Connections {
        target: driver.clampWindow ? driver.win : null
        function onMinimumWidthChanged() { if (driver.win.width < driver.win.minimumWidth) driver.win.width = driver.win.minimumWidth }
    }

    property var steps: launch.script ? JSON.parse(launch.script) : []
    property int stepIndex: 0
    property int waited: 0
    // For {"answerUntilDone": ...}: the last request answered, and how many so far.
    property int lastAnswered: 0
    property int answeredCount: 0

    // Pictures of the window for the README: {"record": {"dir": folder, "everyMs": n}} saves the window's own picture
    // every n milliseconds (00001.png, 00002.png, ...) while the steps go on, and {"record": false} stops and writes
    // `frames.json` beside them: for each picture, when it was taken (milliseconds from the start) and where the
    // pointer that `pointerIn` moves stood, and whether its button was down, so the pointer can be drawn in.
    property string recordDir: ""
    property var recordFrames: []
    property var recordPointer: [-1, -1, false]
    property double recordFrom: 0
    Timer { id: recorder; repeat: true; onTriggered: driver.recordFrame() }
    // The terminal's words go with a picture when they changed since the last one, so that what a recording shows
    // can be read back without reading pixels (tools/readme/record.sh refuses a recording that names its machine).
    property string recordText: ""
    function recordFrame() {
        var n = recordFrames.length + 1
        if (term !== null && term.grabWindowTo(recordDir + "/" + String(n).padStart(5, "0") + ".png")) {
            var frame = { ms: Date.now() - recordFrom, x: recordPointer[0], y: recordPointer[1], down: recordPointer[2] }
            var words = term.screenText()
            if (words !== recordText) { frame.text = words; recordText = words }
            recordFrames.push(frame)
        }
    }

    property string heartbeatFile: ""
    Timer {
        interval: 200
        repeat: true
        running: driver.heartbeatFile !== ""
        onTriggered: launch.writeFile(driver.heartbeatFile, JSON.stringify({ t: Date.now(), step: driver.stepIndex }))
    }

    Timer {
        id: stepper
        interval: 400
        running: driver.steps.length > 0
        onTriggered: driver.runStep()
    }

    // The gaps in view, from the top. A row is a number (from 0) or ["gap", n]: n rows from the lowest gap's row.
    function shownGaps() { return term.gapPlaces.filter(p => p.state === "shown") }
    // Every item under `root`, through the visual children only.
    function itemsUnder(root) {
        var found = []
        var pending = [root]
        while (pending.length > 0) {
            var one = pending.pop()
            found.push(one)
            for (var i = 0; i < one.children.length; i++)
                pending.push(one.children[i])
        }
        return found
    }
    function isTooltip(item) { return item.delay !== undefined && item.pressedAway !== undefined && typeof item.facts === "function" }
    function isIconItem(item) { return typeof item.name === "string" && item.spin !== undefined && item.stroke !== undefined }
    function isWordsItem(item) { return typeof item.text === "string" && item.text !== "" && item.elide !== undefined && item.font !== undefined }
    function isMouseItem(item) { return typeof item.containsMouse === "boolean" && item.hoverEnabled !== undefined }
    function isPictureItem(item) { return /Image|VideoOutput/.test(String(item)) }
    // The window a tooltip check looks in: "main" or "settings".
    function windowNamed(name) { return name === "settings" ? settingsCard : win }
    // The visible control whose tooltip says `text`, in the window named.
    function tipControl(text, where) {
        var all = itemsUnder(windowNamed(where).contentItem)
        for (var i = 0; i < all.length; i++) {
            if (isTooltip(all[i]) && all[i].text === text && all[i].parent.visible)
                return all[i].parent
        }
        return null
    }
    // Every control of a window that is only an icon (an icon, a press area, no words and no picture), and whether it
    // has a tooltip; and every tooltip there, with its words and key.
    function controlsIn(where) {
        var all = itemsUnder(windowNamed(where).contentItem)
        var tips = []
        var bare = []
        for (var i = 0; i < all.length; i++) {
            var one = all[i]
            // (A tooltip is itself never visible: it is as shown as the control it names.)
            if (isTooltip(one)) {
                if (one.parent.visible && one.text !== "")
                    tips.push({ text: one.text, keys: one.keys })
                continue
            }
            if (!one.visible || !one.children.some(isMouseItem))
                continue
            var inside = itemsUnder(one).filter(x => x !== one && x.visible)
            if (inside.some(isIconItem) && !inside.some(isWordsItem) && !inside.some(isPictureItem) && !one.children.some(c => isTooltip(c) && c.text !== ""))
                bare.push({ type: String(one).replace(/\(0x[0-9a-f]+\)/, ""), parent: String(one.parent).replace(/\(0x[0-9a-f]+\)/, ""), icons: inside.filter(isIconItem).map(x => x.name), size: [one.width, one.height] })
        }
        return { tips: tips, bare: bare }
    }

    // The keyboard's way through a window (the steps {"tabWalk"}, {"tabUntil"}, {"focusFacts"} and {"stateFacts"}).
    // A path of child numbers from the window's root names an item the same way each time it is asked.
    function pathOf(item) {
        var path = []
        for (var at = item; at && at.parent; at = at.parent)
            path.unshift(at.parent.children.indexOf(at))
        return path.join("/")
    }
    function typeOf(item) { return String(item).replace(/\(0x[0-9a-f]+\)/, "") }
    // What a control says it is: its tooltip, else its first words.
    function labelOf(item) {
        if (typeof item.tip === "string" && item.tip !== "")
            return item.tip
        if (typeof item.text === "string" && item.text !== "")
            return item.text
        var all = itemsUnder(item)
        for (var i = 0; i < all.length; i++) {
            if (isTooltip(all[i]) && all[i].text !== "")
                return all[i].text
        }
        for (var j = 0; j < all.length; j++) {
            if (isWordsItem(all[j]))
                return all[j].text
        }
        return ""
    }
    // The ring drawn for a control, when it shows (a FocusRing names its control).
    function ringShown(item) {
        var all = itemsUnder(item).concat(item.parent ? itemsUnder(item.parent) : [])
        for (var i = 0; i < all.length; i++) {
            if (all[i].thickness !== undefined && all[i].grow !== undefined && all[i].control === item && all[i].visible)
                return true
        }
        return false
    }
    function describeFocus(item, where) {
        // (A window that is not shown lays its rows out only when asked, and the tabs are in one.)
        if (where === "main" && view)
            view.tabBar.facts()
        // (One frame is drawn first, too: the rows of buttons at the writing box's foot are placed only then, and a
        // place read before it is the one from before the last change of what the row holds.)
        if (where === "main" && term)
            term.renderOnce()
        var at = item.mapToItem(null, 0, 0)
        return { id: pathOf(item), type: typeOf(item), parent: item.parent ? typeOf(item.parent) : "", label: labelOf(item), region: where === "main" ? win.regionOf(item) : "settings",
                 ring: ringShown(item), byKeyboard: KeyboardFocus.item === item, box: [Math.round(at.x), Math.round(at.y), Math.round(item.width), Math.round(item.height)] }
    }
    // Whether the item and everything it is in is switched on (an item's own `enabled` does not say its parent's).
    function enabledAll(item) {
        for (var at = item; at; at = at.parent) {
            if (at.enabled === false)
                return false
        }
        return true
    }
    function tabbableOf(item) {
        for (var at = item; at; at = at.parent) {
            if (at.activeFocusOnTab === true)
                return at
        }
        return null
    }
    // Every control of a window that something can press (a press area or a tap handler that is shown, takes the main button
    // and is not marked `pointerOnly: true`), with the control Tab reaches for it, if any. `into` collects them by path.
    function clickablesIn(where, into) {
        var all = itemsUnder(windowNamed(where).contentItem)
        for (var i = 0; i < all.length; i++) {
            var one = all[i]
            if (!one.visible || !enabledAll(one))
                continue
            var owners = []
            if (isMouseItem(one) && one.enabled && (one.acceptedButtons & Qt.LeftButton) && one.pointerOnly !== true)
                owners.push(one)
            for (var d = 0; d < one.data.length; d++) {
                var h = one.data[d]
                if (h && typeof h.tapCount === "number" && h.enabled && (h.acceptedButtons & Qt.LeftButton) && h.pointerOnly !== true)
                    owners.push(one)
            }
            for (var o = 0; o < owners.length; o++) {
                var item = owners[o]
                var tabbable = tabbableOf(item)
                var key = pathOf(item)
                if (into[key] === undefined)
                    into[key] = { id: key, type: typeOf(item), parent: typeOf(item.parent), label: labelOf(tabbable || item.parent || item), tabbable: tabbable ? pathOf(tabbable) : null,
                                  box: [Math.round(item.mapToItem(null, 0, 0).x), Math.round(item.mapToItem(null, 0, 0).y), Math.round(item.width), Math.round(item.height)] }
            }
        }
    }
    function pressTab(where, forward) {
        term.hostKeyTo(windowNamed(where), forward ? Qt.Key_Tab : Qt.Key_Backtab, forward ? 0 : Qt.ShiftModifier, "")
    }
    // Press Tab (or Shift+Tab) through a window until the keyboard is back at the control it began on: each control it came to,
    // and the clickable things seen on the way (a close mark shows only once its tab has the keyboard).
    function tabWalk(spec) {
        var where = spec.window || "main"
        var w = windowNamed(where)
        var forward = spec.key !== "Backtab"
        var seen = []
        var clickables = {}
        var cycled = false
        var stuck = false
        var been = {}
        for (var i = 0; i <= (spec.max || 150); i++) {
            clickablesIn(where, clickables)
            var at = w.activeFocusItem
            // Back at a control it has been to: the keyboard has been all the way round.
            if (at && been[pathOf(at)] === true) {
                cycled = true
                break
            }
            if (at)
                been[pathOf(at)] = true
            seen.push(at ? describeFocus(at, where) : null)
            pressTab(where, forward)
            var after = w.activeFocusItem
            if (after === at) {
                stuck = true
                break
            }
        }
        clickablesIn(where, clickables)
        var list = []
        for (var k in clickables)
            list.push(clickables[k])
        return { seen: seen, clickables: list, cycled: cycled, stuck: stuck }
    }
    // Press Tab until the control whose words are `label` has the keyboard; how many presses it took (-1 for never).
    function tabUntil(spec) {
        var where = spec.window || "main"
        var w = windowNamed(where)
        for (var i = 0; i <= (spec.max || 150); i++) {
            var at = w.activeFocusItem
            if (at && labelOf(at) === spec.label)
                return { found: true, presses: i, at: describeFocus(at, where) }
            pressTab(where, spec.key !== "Backtab")
        }
        return { found: false, presses: -1 }
    }
    function rowPoint(row) {
        var laid = term.layoutFacts()
        var at = row
        if (Array.isArray(row)) {
            var gaps = shownGaps()
            at = gaps[gaps.length - 1].row + row[1]
        }
        return { x: laid.padding + 3 * laid.cellWidth, y: laid.rowTops[at] + laid.lineHeight / 2 }
    }

    // {"videoStill": [video, file]}: what VideoStills answers for the video, saved into the file when it answers.
    property var stillSaves: ({})
    Connections {
        target: VideoStills
        function onReady(path, image, duration, aspect, from) {
            if (driver.stillSaves[path])
                launch.writeFile(driver.stillSaves[path], JSON.stringify({ ok: true, image: image, duration: duration, aspect: aspect, from: from, folder: VideoStills.folder() }))
        }
        function onFailed(path) {
            if (driver.stillSaves[path])
                launch.writeFile(driver.stillSaves[path], JSON.stringify({ ok: false, folder: VideoStills.folder() }))
        }
    }

    function runStep() {
        if (stepIndex >= steps.length)
            return
        var s = steps[stepIndex]
        var next = s.wait || 60
        if (s.waitFor !== undefined) {
            if (term.screenText().indexOf(s.waitFor) < 0 && waited < (s.timeout || 15000)) {
                waited += 100
                stepper.interval = 100
                stepper.start()
                return
            }
            if (waited >= (s.timeout || 15000))
                console.warn("step " + stepIndex + ": timed out waiting for " + JSON.stringify(s.waitFor))
            waited = 0
        } else if (s.waitFile !== undefined) {
            // Wait until a file is there: a check's program outside the window (one that drags files onto it) says so.
            if (launch.fileKind(s.waitFile) === "missing" && waited < (s.timeout || 15000)) {
                waited += 100
                stepper.interval = 100
                stepper.start()
                return
            }
            if (waited >= (s.timeout || 15000))
                console.warn("step " + stepIndex + ": timed out waiting for the file " + s.waitFile)
            waited = 0
        } else if (s.text !== undefined) {
            term.sendText(s.text)
        } else if (s.type !== undefined) {
            for (var c = 0; c < s.type.length; c++) {
                var ch = s.type[c]
                var shifted = (ch !== ch.toLowerCase()) || "~!@#$%^&*()_+{}|:\"<>?".indexOf(ch) >= 0
                term.sendKey(ch.toUpperCase().charCodeAt(0), shifted ? 0x02000000 : 0, ch)
            }
        } else if (s.key !== undefined) {
            term.sendKey(s.key, s.mods || 0, s.t || "", s.scan || 0)
        } else if (s.paste !== undefined) {
            term.paste(s.paste)
        } else if (s.scroll !== undefined) {
            term.scrollLines(s.scroll)
        } else if (s.clampWindow !== undefined) {
            driver.clampWindow = s.clampWindow
        } else if (s.resize !== undefined) {
            win.width = s.resize[0]
            win.height = s.resize[1]
        } else if (s.set !== undefined) {
            for (var name in s.set)
                target[name] = s.set[name]
        } else if (s.pointer !== undefined) {
            term.pointer(s.pointer[0], s.pointer[1], s.pointer[2])
        } else if (s.hostTerm !== undefined) {
            term.hostPointer(s.hostTerm[0], s.hostTerm[1], s.hostTerm[2], s.hostTerm[3] === true || s.hostTerm[3] === 1, s.hostTerm[4] || 0)
        } else if (s.panelClick !== undefined) {
            panel.click(s.panelClick[0], s.panelClick[1])
        } else if (s.panelDrag !== undefined) {
            panel.drag(s.panelDrag[0], s.panelDrag[1], s.panelDrag[2], s.panelDrag[3])
        } else if (s.hostPointer !== undefined) {
            panel.hostPointer(s.hostPointer[0], s.hostPointer[1], s.hostPointer[2], s.hostPointer[3] || 1, s.hostPointer[4] || 0)
        } else if (s.pageWheel !== undefined) {
            panel.hostWheel(s.pageWheel[0], s.pageWheel[1], s.pageWheel[2], s.pageWheel[3] || 0)
        } else if (s.panelCompose !== undefined) {
            panel.hostCompose(s.panelCompose[0], s.panelCompose[1])
        } else if (s.panelDrop !== undefined) {
            panel.hostDrop(s.panelDrop[0], s.panelDrop[1], s.panelDrop[2] || "", s.panelDrop[3] || [])
        } else if (s.panelMode !== undefined) {
            panel.mode = s.panelMode
        } else if (s.minimize !== undefined) {
            win.showMinimized()
        } else if (s.hide !== undefined) {
            win.hide()
        } else if (s.show !== undefined) {
            win.showNormal()
            win.raise()
            win.requestActivate()
        } else if (s.waitTitle !== undefined) {
            // Wait until the browser page's title is the one named (a page that tells of what it did in its title).
            if (panel.pageProperty("title") !== s.waitTitle && waited < (s.timeout || 15000)) {
                waited += 100
                stepper.interval = 100
                stepper.start()
                return
            }
            if (panel.pageProperty("title") !== s.waitTitle)
                console.warn("step " + stepIndex + ": timed out waiting for the title " + JSON.stringify(s.waitTitle))
            waited = 0
        } else if (s.keyFacts !== undefined) {
            // What keys did (browser_keys.sh): the Browser's tabs and which panel has the keyboard, the page of the tab
            // that has it (else the one showing) and its address field, the shells, the search, and places in the window
            // for the pointer: the page and the terminal, [x, y, width, height].
            var keyTab = view.keyPanel() || view.panel
            var keyItem = keyTab.indexOf("browser") === 0 ? view.tabItem(keyTab) : null
            var spots = {}
            if (keyItem) {
                var keyAt = keyItem.mapToItem(null, 0, 0)
                var keyArea = keyItem.pageProperty("pageArea") || [0, 0, 0, 0]
                spots.page = [keyAt.x + keyArea[0], keyAt.y + keyArea[1], keyArea[2], keyArea[3]]
            }
            var termAt = term.mapToItem(null, 0, 0)
            spots.term = [termAt.x, termAt.y, term.width, term.height]
            launch.writeFile(s.keyFacts, JSON.stringify({ tabs: view.tabFacts(), keyTab: keyTab, keysIn: view.keyPanel(), page: keyItem ? keyItem.tell("facts", null) : null,
                                                           address: keyItem ? keyItem.pageProperty("addressFacts") : null, termKeys: term.activeFocus,
                                                           focus: String(win.activeFocusItem), shells: win.views.length, shellAt: win.at, search: search.shown,
                                                           box: writing ? { text: writing.text, live: writing.live } : null,
                                                           closed: view.closedTabs !== undefined ? view.closedTabs.length : -1, devtools: view.devtoolsFacts(), where: spots }))
        } else if (s.cursorFacts !== undefined) {
            // The pointer's shape the window gives the desktop now (Qt's numbers, 24 a picture of the page's own), the
            // Browser panel's own, and where the page and the panel's pointer button are in the window.
            var panelAt = panel.mapToItem(null, 0, 0)
            var area = panel.pageProperty("pageArea") || [0, 0, 0, 0]
            var button = panel.tell("buttons", null).pointer
            launch.writeFile(s.cursorFacts, JSON.stringify({ window: term.windowCursor(), panel: panel.stats().pointer, offscreen: panel.drawingOffscreen,
                                                              page: [panelAt.x + area[0], panelAt.y + area[1], area[2], area[3]], seam: view.columnFacts().seamX,
                                                              pointerButton: [panelAt.x + button.x, panelAt.y + button.y] }))
        } else if (s.panelStats !== undefined) {
            launch.writeFile(s.panelStats, JSON.stringify(panel.stats(), null, 1))
        } else if (s.panelType !== undefined) {
            panel.typeText(s.panelType)
        } else if (s.panelWheel !== undefined) {
            panel.wheel(s.panelWheel[0], s.panelWheel[1], s.panelWheel[2])
        } else if (s.externally !== undefined) {
            // Open an address as a link does outside a check. The check stands in for the program that opens it.
            Qt.openUrlExternally(s.externally)
        } else if (s.draft !== undefined) {
            writing.text = s.draft
            writing.cursorToEnd()
        } else if (s.send !== undefined) {
            writing.submit()
        } else if (s.waitStatus !== undefined) {
            // Wait until Claude Code's status is the one named.
            if (claude.status !== s.waitStatus && waited < (s.timeout || 15000)) {
                waited += 100
                stepper.interval = 100
                stepper.start()
                return
            }
            if (claude.status !== s.waitStatus)
                console.warn("step " + stepIndex + ": timed out waiting for status " + s.waitStatus + ", it is " + claude.status)
            waited = 0
        } else if (s.answerUntilDone !== undefined) {
            // Say yes to each thing Claude Code asks, as a person would from its card, until its turn is done or
            // the time is up: a permission and a plan are allowed, and each question gets its first choice. What
            // was asked is saved to <save>-N.json, with the window's picture beside it.
            if (claude.status !== "done" && claude.status !== "failed" && waited < s.answerUntilDone) {
                if (claude.requestId > 0 && claude.requestId !== lastAnswered) {
                    lastAnswered = claude.requestId
                    launch.writeFile(s.save + "-" + answeredCount + ".json", JSON.stringify({ kind: claude.requestKind, tool: claude.requestTool,
                        what: claude.requestWhat, why: claude.requestWhy, rule: claude.requestRule, questions: claude.requestQuestions, plan: claude.requestPlan }))
                    term.grabWindowTo(s.save + "-" + answeredCount + ".png")
                    answeredCount += 1
                    if (claude.requestKind === "question") {
                        var asked = JSON.parse(claude.requestQuestions || "[]")
                        for (var q = 0; q < asked.length; q++) {
                            writing.pick(asked[q].choices[0].label)
                            writing.next()
                        }
                    } else {
                        claude.answer(true, false, "")
                    }
                }
                waited += 300
                stepper.interval = 300
                stepper.start()
                return
            }
            if (claude.status !== "done")
                console.warn("step " + stepIndex + ": Claude Code's turn did not finish, its status is " + claude.status)
            waited = 0
        } else if (s.claudeState !== undefined) {
            launch.writeFile(s.claudeState, JSON.stringify({
                status: claude.status, prompt: claude.prompt, doing: claude.doing, tasksDone: claude.tasksDone,
                tasksTotal: claude.tasksTotal, task: claude.task, agentsRunning: claude.agentsRunning,
                model: claude.model, context: claude.context, requestId: claude.requestId, requestKind: claude.requestKind, requestTool: claude.requestTool, requestWhat: claude.requestWhat,
                requestWhy: claude.requestWhy, requestLines: JSON.parse(claude.requestLines || "{}"), requestRule: claude.requestRule, requestOptions: JSON.parse(claude.requestOptions || "[]"), lastMessage: claude.lastMessage,
                mode: claude.mode, model: claude.model }, null, 1))
        } else if (s.runs !== undefined) {
            // Save the session's runs as the window has them.
            launch.writeFile(s.runs, runs.list)
        } else if (s.runAgain !== undefined) {
            // Run again the newest finished run whose command holds this text, as its button does.
            var finished = JSON.parse(runs.list).filter(r => r.endedMs !== 0 && r.command.indexOf(s.runAgain) >= 0)
            if (finished.length > 0)
                view.runAgain(finished[finished.length - 1].command)
            else
                console.warn("step " + stepIndex + ": no finished run holds " + JSON.stringify(s.runAgain))
        } else if (s.writingText !== undefined) {
            launch.writeFile(s.writingText, writing.text)
        } else if (s.stopRun !== undefined) {
            // Stop the first run whose command holds this text.
            var all = JSON.parse(runs.list)
            for (var k = 0; k < all.length; k++) {
                if (all[k].endedMs === 0 && all[k].command.indexOf(s.stopRun) >= 0) {
                    // (As the panel's Stop button does, which also notes the run as stopped.)
                    view.processesPanel.stopRun(all[k].id)
                    break
                }
            }
        } else if (s.mediaFacts !== undefined) {
            // Save what the Media panel is showing, with the column's panel and the browser's page.
            var facts = media.facts()
            facts.panel = view.panel
            facts.browserUrl = view.browserUrl
            facts.mediaNews = view.mediaNews
            facts.chart = view.chart
            facts.copied = term.lastCopied()
            facts.openedOutside = view.openedOutside
            launch.writeFile(s.mediaFacts, JSON.stringify(facts))
        } else if (s.mediaAdd !== undefined) {
            // A picture or a video joins the session's media as one the person opened: [path, "picture" | "video"].
            view.addMedia(s.mediaAdd[0], s.mediaAdd[1], "You", "opened", "", Date.now())
        } else if (s.media !== undefined) {
            // What a person's hand does to the Media panel (see MediaPanel.qml's `step`).
            media.step(s.media)
        } else if (s.mediaPress !== undefined) {
            // A press through the real window at the place a share [u, v] of the picture's or video's own frame is
            // drawn (the panel finds the place with Qt's own transform), or at [x, y, "at"] in the panel's pixels.
            // [x, y, "stage"] counts from the corner of the stage the picture is shown on.
            var stageAt = media.facts().stage
            var spot = s.mediaPress[0] === "fullButton" ? { x: media.facts().fullButtonAt[0], y: media.facts().fullButtonAt[1] }
                : s.mediaPress[0] === "outsideButton" ? { x: media.facts().outsideButtonAt[0], y: media.facts().outsideButtonAt[1] }
                : s.mediaPress[2] === "at" ? { x: s.mediaPress[0], y: s.mediaPress[1] }
                : s.mediaPress[2] === "stage" ? { x: stageAt[0] + s.mediaPress[0], y: stageAt[1] + s.mediaPress[1] }
                : media.placeOf(s.mediaPress[0], s.mediaPress[1])
            // To the window the panel is in, which is the full screen window while the panel is full.
            var spotOn = media.mapToItem(null, spot.x, spot.y)
            term.hostPointerIn(media.Window.window, 1, spotOn.x, spotOn.y)
            term.hostPointerIn(media.Window.window, 2, spotOn.x, spotOn.y)
        } else if (s.mediaMenu !== undefined) {
            // The secondary button pressed and let go at a place in the stage ([x, y], in its pixels; the middle by default),
            // through the window the panel is in.
            var menuStage = media.facts().stage
            var menuPlace = s.mediaMenu === true ? [menuStage[2] / 2, menuStage[3] / 2] : s.mediaMenu
            var menuOn = media.mapToItem(null, menuStage[0] + menuPlace[0], menuStage[1] + menuPlace[1])
            term.hostPointerIn(media.Window.window, 1, menuOn.x, menuOn.y, 0, 2)
            term.hostPointerIn(media.Window.window, 2, menuOn.x, menuOn.y, 0, 2)
        } else if (s.outsideRefused !== undefined) {
            // The desktop is made to refuse to open a file in a program (a check opens nothing outside the app).
            view.outsideRefused = s.outsideRefused
        } else if (s.mediaGrab !== undefined) {
            // The picture of the window the Media panel is in (the full screen window while the panel is full).
            if (term !== null && !term.grabOtherWindowTo(media.Window.window, s.mediaGrab))
                console.warn("could not save " + s.mediaGrab)
        } else if (s.mediaPointFacts !== undefined) {
            launch.writeFile(s.mediaPointFacts, JSON.stringify(media.facts()))
        } else if (s.chart !== undefined) {
            // What a person's hand does to the Chart panel (see ChartPanel.qml's `step`).
            chartPanel.step(s.chart)
        } else if (s.chartOpenPress !== undefined) {
            // A press on the Chart panel's button that opens the chart in another program, through the window the panel is in.
            var chartOpen = chartPanel.openButtonAt()
            term.hostPointerIn(chartPanel.Window.window, 1, chartOpen[0], chartOpen[1])
            term.hostPointerIn(chartPanel.Window.window, 2, chartOpen[0], chartOpen[1])
        } else if (s.chartFacts !== undefined) {
            launch.writeFile(s.chartFacts, JSON.stringify(chartPanel.facts()))
        } else if (s.changes !== undefined) {
            // Save the changed files as the window has them: this turn's and the whole session's.
            launch.writeFile(s.changes, JSON.stringify({ turn: view.turnChanges, session: view.sessionChanges, news: view.changesNews, panel: view.panel }))
        } else if (s.pickAgent !== undefined) {
            // Show the work of the session's nth subagent in the main column; -1 goes back to the terminal.
            view.agentId = s.pickAgent < 0 ? "" : view.agents[s.pickAgent].id
        } else if (s.agents !== undefined) {
            view.agentPane.reread()
            launch.writeFile(s.agents, JSON.stringify({ agents: view.agents, picked: view.agentId, story: view.agentPane.facts() }))
        } else if (s.addPanel !== undefined) {
            // What choosing a panel from the plus's menu does.
            view.addPanel(s.addPanel)
        } else if (s.showPanel !== undefined) {
            view.panel = s.showPanel
        } else if (s.windowIcon !== undefined) {
            term.saveWindowIcon(s.windowIcon, s.size || 128)
        } else if (s.settings !== undefined) {
            if (s.settings === "open")
                settingsCard.showSettings()
            else
                settingsCard.hideSettings()
        } else if (s.foldColumn !== undefined) {
            // What the title bar's button for the column does.
            win.columnOpen = !s.foldColumn
        } else if (s.dress !== undefined) {
            // How the windows are dressed: the app's own bar, edges and corners (WindowBar.qml, WindowFrame.qml).
            launch.writeFile(s.dress, JSON.stringify({ main: win.dress(), settings: settingsCard.dress() }))
        } else if (s.stranger !== undefined) {
            // A window the app never had, made up here and never shown: [title, file, buttons]. It wears the app's own
            // frame and bar by being an AppWindow, and says how.
            var other = madeUp.createObject(driver, { title: s.stranger[0], buttons: s.stranger[2] })
            launch.writeFile(s.stranger[1], JSON.stringify(other.dress()))
            other.destroy()
        } else if (s.record !== undefined) {
            if (s.record) {
                recordDir = s.record.dir
                recordFrames = []
                recordText = ""
                recordFrom = Date.now()
                recorder.interval = s.record.everyMs || 100
                recorder.start()
                recordFrame()
            } else {
                recorder.stop()
                launch.writeFile(recordDir + "/frames.json", JSON.stringify(recordFrames))
            }
        } else if (s.pointerIn !== undefined) {
            // A real pointer event in one of the windows, at a place in its own pixels: ["main" | "settings" | "full",
            // kind (0 moves, 1 presses, 2 lets go), x, y].
            term.hostPointerIn(s.pointerIn[0] === "settings" ? settingsCard : s.pointerIn[0] === "full" ? win.fullWindow : win,
                               s.pointerIn[1], s.pointerIn[2], s.pointerIn[3])
            if (s.pointerIn[0] === "main")
                recordPointer = [s.pointerIn[2], s.pointerIn[3], s.pointerIn[1] === 1 ? true : s.pointerIn[1] === 2 ? false : recordPointer[2]]
        } else if (s.settingsChoose !== undefined) {
            // A real press on a choice of the settings' "Up and Down in the writing box" ("cursor" or "history"), through the
            // settings window.
            var chosenAt = settingsCard.upDownPlace(s.settingsChoose)
            term.hostPointerIn(settingsCard, 0, chosenAt.x, chosenAt.y)
            term.hostPointerIn(settingsCard, 1, chosenAt.x, chosenAt.y)
            term.hostPointerIn(settingsCard, 2, chosenAt.x, chosenAt.y)
        } else if (s.settingsGrab !== undefined) {
            // A picture of the settings' own window, drawn by Qt from its scene.
            term.grabOtherWindowTo(settingsCard, s.settingsGrab)
        } else if (s.settingsSize !== undefined) {
            // The settings' window at a size, as a person would drag it to.
            settingsCard.setSize(s.settingsSize[0], s.settingsSize[1])
        } else if (s.pref !== undefined) {
            for (var pref in s.pref)
                prefs[pref] = s.pref[pref]
        } else if (s.limitShown !== undefined) {
            settingsCard.setHidden(s.limitShown[0], !s.limitShown[1])
        } else if (s.settingsFacts !== undefined) {
            var set = settingsCard.facts()
            // What shows: the machine's readings at the rail's foot, and the limits in the Usage panel.
            set.strips = { resources: rail.strips().resources, limits: view.usagePanel.limits.map(l => l.name) }
            set.readings = view.usagePanel.limits.map(l => [l.name, Math.round(l.value)])
            set.usageTab = view.panelList.some(p => p.key === "usage")
            launch.writeFile(s.settingsFacts, JSON.stringify(set))
        } else if (s.usage !== undefined) {
            // The Usage panel: hold its clock at a moment, pick a limit, rest the pointer on a bar.
            if (s.usage.clock !== undefined) view.usagePanel.clock = s.usage.clock
            if (s.usage.pick !== undefined) view.usagePanel.picked = s.usage.pick
            if (s.usage.hover !== undefined) view.usagePanel.testHover = s.usage.hover
            if (s.usage.close) view.closePanel("usage")
            if (s.usage.width !== undefined) view.columnWanted = s.usage.width
        } else if (s.usageFacts !== undefined) {
            // One frame is drawn first: a window that is never shown lays nothing out by itself.
            term.renderOnce()
            var use = view.usagePanel.facts()
            use.tab = view.panelList.some(p => p.key === "usage")
            use.panel = view.panel
            use.offeredInSearch = view.panelsClosed.map(p => p.key)
            use.watched = win.usageWatched
            use.models = win.usageSpent ? win.usageSpent.models.map(m => m.name) : null
            use.rail = rail.strips()
            // The picture itself, read where only one mark can be: the dashed pace in the graph's far upper part,
            // and the line of what is used over the middle of its run, above where the pace has got to (a week
            // whose use so far stays between 19.5 and 30 percent there, as the check's does).
            if (use.graph && use.lineEnds) {
                var roof = use.plot[0], base = use.plot[1]
                var yAt = (share) => base - share / 100 * (base - roof)
                var run = use.lineEnds[1] - use.graphBox[0]
                var paceAt = term.mapFromItem(view.usagePanel, use.graphBox[0] + use.graphBox[2] * 0.70, yAt(95))
                var usedAt = term.mapFromItem(view.usagePanel, use.graphBox[0] + run * 0.35, yAt(30))
                use.ink = { pace: term.inkIn(paceAt.x, paceAt.y, use.graphBox[2] * 0.25, yAt(60) - yAt(95)),
                            used: term.inkIn(usedAt.x, usedAt.y, run * 0.5, yAt(19.5) - yAt(30)) }
            }
            launch.writeFile(s.usageFacts, JSON.stringify(use))
        } else if (s.hostKey !== undefined) {
            // A real key press through the window, to whatever has the keyboard: [qtKey, mods, text].
            term.hostKey(s.hostKey[0], s.hostKey[1] || 0, s.hostKey[2] || "")
        } else if (s.watchCaret !== undefined) {
            caretLog = []
            caretFrom = s.watchCaret ? Date.now() : 0
        } else if (s.caretLog !== undefined) {
            // How the box's cursor blinked since it was watched, with the desktop's own blink time.
            launch.writeFile(s.caretLog, JSON.stringify({ flash: writing.caretFlash, focused: writing.typing, shown: writing.caretShown, lit: writing.caretLit, turns: caretLog }))
        } else if (s.watchBox !== undefined) {
            fadeLog = []
            fadeWatched = s.watchBox
        } else if (s.boxFade !== undefined) {
            // The strengths the writing box passed through since it was watched.
            launch.writeFile(s.boxFade, JSON.stringify(fadeLog))
        } else if (s.boxFacts !== undefined) {
            // One frame is drawn first: a window that is never shown paints nothing by itself.
            term.renderOnce()
            launch.writeFile(s.boxFacts, JSON.stringify({
                painted: term.layoutFacts().painted,
                pictures: writing.pictures.map(p => p.path), canSend: writing.canSend,
                shows: writing.live, there: writing.visible, dim: writing.opacity, typing: writing.typing, termKeys: term.activeFocus, boxHeight: writing.height, prefix: writing.prefix, guardHint: writing.guardHint, copied: term.lastCopied(), cursorAt: writing.cursorAt, cursor: writing.cursorPosition, prefixWide: writing.prefixWide, footer: writing.footer, foot: writing.footFacts(), text: writing.text, draftShown: !writing.draftHidden, asking: writing.asking,
                selected: writing.hasSelection, history: writing.history.slice(-6), historyCount: writing.history.length,
                upDown: writing.upDown, suggestion: writing.suggestion, searching: writing.searching,
                tailKind: term.tailKind, tailFound: term.tailFound, tailRow: term.tailRow, tailHeight: term.tailHeight, tailText: term.tailText,
                takesKeys: term.takesKeys, rows: term.rows, termHeight: term.height, boxTop: writing.y }))
        } else if (s.dropFacts !== undefined) {
            // Where a drop would go and what shows it, with the places that take one in the window's own pixels.
            var dropAt = function (item) { var p = item.mapToItem(null, 0, 0); return [p.x, p.y, item.width, item.height] }
            launch.writeFile(s.dropFacts, JSON.stringify({
                into: view.dropArea.into, over: view.dropArea.over, ring: view.dropMark.visible ? dropAt(view.dropMark) : null,
                area: dropAt(view.dropArea), box: dropAt(writing), terminal: dropAt(term), window: [win.width, win.height],
                live: writing.live, text: writing.text, pictures: writing.pictures.map(p => p.path), termKeys: term.activeFocus }))
        } else if (s.recall !== undefined) {
            writing.recall(s.recall)
        } else if (s.boxKey !== undefined) {
            writing.pressKey(s.boxKey[0], s.boxKey[1], s.boxKey[2])
        } else if (s.boxPicture !== undefined) {
            // What a paste does with a picture on the clipboard, without the person's clipboard: [file, asFile].
            var copied = term.picturesAsIfCopied(s.boxPicture[0], s.boxPicture[1] === true)
            if (copied.length > 0)
                writing.takePictures(copied)
        } else if (s.boxDropPicture !== undefined) {
            if (writing.pictures[s.boxDropPicture])
                writing.dropPicture(writing.pictures[s.boxDropPicture].path)
        } else if (s.boxCursor !== undefined) {
            writing.cursorPosition = s.boxCursor
        } else if (s.helpsFacts !== undefined) {
            term.refreshTail()
            term.renderOnce()
            var known = view.typingHelps.facts()
            known.text = writing.text
            known.cursor = writing.cursorPosition
            known.prefix = writing.prefix
            known.footer = writing.footer
            known.shows = writing.live
            known.painted = term.layoutFacts().painted
            known.tailRow = term.tailRow
            known.tailHeight = term.tailHeight
            known.boxBottom = writing.y + writing.height - term.y
            // Claude Code's own list as the box's menu: what it lists, where it is from the terminal's top, and
            // how much is really drawn on each of its rows (lit pixels of the window's picture).
            var menuFacts = view.helpMenu.facts()
            menuFacts.top = view.helpMenu.mapToItem(term, 0, 0).y
            menuFacts.ink = []
            for (var listed = menuFacts.from; menuFacts.shown && listed < menuFacts.from + menuFacts.rows; listed++) {
                var rowAt = term.mapFromItem(view.helpMenu, 0, view.helpMenu.rowCenter(listed).y - 15)
                menuFacts.ink.push(term.inkIn(rowAt.x + 8, rowAt.y, view.helpMenu.width - 16, 30))
            }
            known.menu = menuFacts
            known.boxTop = writing.y - term.y
            known.windowFoot = win.height - term.mapToItem(null, 0, 0).y
            known.termHeight = term.height
            known.history = writing.history.slice(-3)
            known.suggestion = writing.suggestion
            launch.writeFile(s.helpsFacts, JSON.stringify(known))
        } else if (s.helpPress !== undefined) {
            // A real press on a row of the writing box's menu (Claude Code's own list), by its number.
            // One frame is drawn first: a window that is never shown lays nothing out by itself.
            term.renderOnce()
            var rowIn = view.helpMenu.rowCenter(s.helpPress)
            var rowOn = term.mapFromItem(view.helpMenu, rowIn.x, rowIn.y)
            term.hostPointer(0, rowOn.x, rowOn.y)
            term.hostPointer(1, rowOn.x, rowOn.y)
            term.hostPointer(2, rowOn.x, rowOn.y)
        } else if (s.menuAt !== undefined) {
            if (s.menuAt === "box")
                writing.menuAsked(30, 30)
            else
                term.menuAsked(40, 40)
        } else if (s.menuNear !== undefined) {
            var near = term.mapFromItem(null, win.width - s.menuNear[0], win.height - s.menuNear[1])
            term.menuAsked(near.x, near.y)
        } else if (s.menuPanels !== undefined) {
            view.tabBar.add()
        } else if (s.menuFacts !== undefined) {
            // (One frame is drawn first: the menu's rows are laid out, and its place follows its size.)
            term.renderOnce()
            var shown = view.menuView.facts()
            // (Where the browser panel is in the window, for a menu asked for from a place on a page.)
            var panelSpot = panel ? panel.mapToItem(null, 0, 0) : null
            shown.panelAt = panelSpot ? [panelSpot.x, panelSpot.y] : null
            launch.writeFile(s.menuFacts, JSON.stringify(shown))
        } else if (s.menuKey !== undefined) {
            // A key to the menu, as the keyboard gives it: a real key event to the pop-up's own window, so the
            // sheet's own handling of keys is what answers.
            // (A number, or [key, modifiers, the words it types].)
            var menuKey = typeof s.menuKey === "number" ? [s.menuKey, 0, ""] : s.menuKey
            term.hostKeyTo(view.menuView.popupWindow, menuKey[0], menuKey[1] || 0, menuKey[2] || "")
        } else if (s.menuPress !== undefined) {
            // A press and its release with the primary button on a row of the menu, as the pop-up's own window gets them.
            var menuRow = view.menuView.rowCenter(s.menuPress)
            term.hostPointerIn(view.menuView.popupWindow, 0, menuRow.x, menuRow.y)
            term.hostPointerIn(view.menuView.popupWindow, 1, menuRow.x, menuRow.y)
            term.hostPointerIn(view.menuView.popupWindow, 2, menuRow.x, menuRow.y)
        } else if (s.menuWheel !== undefined) {
            // A real wheel event to the menu's pop-up, in notches (positive is away from you), over its middle.
            term.hostPointerIn(view.menuView.popupWindow, 0, view.menuView.popupWindow.width / 2, view.menuView.popupWindow.height / 2)
            term.hostWheelIn(view.menuView.popupWindow, s.menuWheel, view.menuView.popupWindow.width / 2, view.menuView.popupWindow.height / 2)
        } else if (s.menuControl !== undefined) {
            // A menu that hangs from a control, as a drop-down list or the plus's menu does: [x, y, width, height] of the control in
            // the terminal's pixels, the menu asked for under its foot with a gap of 4 pixels.
            var control = s.menuControl.slice()
            // (With "foot" after the numbers the control's top is that far above the window's foot.)
            if (control[4] === "foot")
                control[1] = term.mapFromItem(null, 0, win.height - control[1]).y
            view.menuView.openAt(term, control[0], control[1] + control[3] + 4, [{ key: "one", name: "One" }, { rule: "" }, { key: "two", name: "Two" }, { rule: "Words" }, { key: "three", name: "Three" }],
                                 (key) => {}, null, null, { control: { x: control[0], y: control[1], width: control[2], height: control[3] } })
        } else if (s.menuRule !== undefined) {
            // The menu's own placing, which runs where the desktop does not turn menus over: {own: true, room: [x, y, w, h]} has the
            // program place menus itself in that room (a check on Wayland, where the desktop would), {own: false} puts it back.
            // (A room of "window" is the shell window's own place and size.)
            view.menuView.placeSelf = s.menuRule.own === undefined ? view.menuView.placeSelf : s.menuRule.own
            view.menuView.roomOverride = s.menuRule.room === "window" ? [win.x, win.y, win.width, win.height] : (s.menuRule.room || null)
        } else if (s.menuProbe !== undefined) {
            // A menu with callbacks that write down what they are told, named `s.menuProbe`: what was chosen and that
            // it closed, in the order they came.
            var probeName = s.menuProbe
            view.menuView.openAt(term, 30, 30, [{ key: "one", name: "One" }, { key: "two", name: "Two" }],
                                 (key) => { probeLog.push(probeName + ":chosen:" + key) }, null, () => { probeLog.push(probeName + ":closed") })
        } else if (s.menuLong !== undefined) {
            // A long list to choose from: 200 rows (the fruit's name and the number), a heading before each twenty, every
            // thirteenth switched off, 400 pixels at the least, the keys starting on the row s.menuLong.
            var fruit = ["Apple", "Banana", "Cherry", "Damson", "Elder", "Fig", "Grape"]
            var longRows = []
            for (var r = 0; r < 200; r++) {
                if (r % 20 === 0)
                    longRows.push({ heading: "Group " + (r / 20 + 1) })
                longRows.push({ key: "o" + r, name: fruit[r % 7] + " " + r, off: r % 13 === 12, inset: true })
            }
            term.renderOnce()
            view.menuView.openAt(term, 30, 30, longRows, (key) => { probeLog.push("long:chosen:" + key) }, null, () => { probeLog.push("long:closed") },
                                 { minWidth: 400, start: s.menuLong, choosing: true })
        } else if (s.menuRows !== undefined) {
            // A menu of the rows given ([rows, options]) at the terminal's corner, for a check of its width.
            term.renderOnce()
            view.menuView.openAt(term, 30, 30, s.menuRows[0], (key) => {}, null, null, s.menuRows[1] || {})
        } else if (s.probeFacts !== undefined) {
            launch.writeFile(s.probeFacts, JSON.stringify(probeLog))
        } else if (s.menuFocusAway !== undefined) {
            // The keyboard goes somewhere else in the window the menu was asked from while the menu is open, so what
            // the menu's closing gives back is seen to be given.
            view.forceActiveFocus()
        } else if (s.menuChoose !== undefined) {
            view.menuView.choose(s.menuChoose)
        } else if (s.newSession !== undefined) {
            win.newSession()
        } else if (s.showSession !== undefined) {
            win.showSession(s.showSession)
        } else if (s.stepSession !== undefined) {
            win.stepSession(s.stepSession)
        } else if (s.railRow !== undefined) {
            // A real pointer event on a shell's row in the rail, at its middle: [row, kind (0 moves, 1 presses, 2 lets go), button (1 or 2)].
            term.renderOnce()
            var rowSpot = rail.rowItems[s.railRow[0]].mapToItem(null, rail.rowItems[s.railRow[0]].width / 2, 12)
            hostInput.pointer(win, s.railRow[1], rowSpot.x, rowSpot.y, s.railRow[2] || 1)
        } else if (s.startRowPress !== undefined) {
            // A press and release on a row of the window's own menu (the rail's plus and a shell's row open it), as its pop-up's window gets them.
            var startSpot = win.startChoices.rowCenter(s.startRowPress)
            hostInput.pointer(win.startChoices.popupWindow, 0, startSpot.x, startSpot.y)
            hostInput.pointer(win.startChoices.popupWindow, 1, startSpot.x, startSpot.y)
            hostInput.pointer(win.startChoices.popupWindow, 2, startSpot.x, startSpot.y)
        } else if (s.pressButton !== undefined) {
            // A real press and release on the first button of the main window with those words (`Button.qml`), at its middle.
            term.renderOnce()
            var buttonsFound = itemsUnder(win.contentItem).filter(i => i.visible && i.text === s.pressButton && i.keys !== undefined && i.primary !== undefined)
            if (buttonsFound.length === 0) {
                console.warn("step " + stepIndex + ": no button says " + JSON.stringify(s.pressButton))
            } else {
                var buttonAt = buttonsFound[0].mapToItem(null, buttonsFound[0].width / 2, buttonsFound[0].height / 2)
                hostInput.pointer(win, 0, buttonAt.x, buttonAt.y)
                hostInput.pointer(win, 1, buttonAt.x, buttonAt.y)
                hostInput.pointer(win, 2, buttonAt.x, buttonAt.y)
            }
        } else if (s.tipOn !== undefined) {
            // A real move of the pointer onto the control whose tooltip says s.tipOn[0], in the window s.tipOn[1] ("main" or
            // "settings"); with a third item "press", a real press and release on it.
            // (One frame is drawn first: a window that is never shown does not lay its items out by itself.)
            term.renderOnce()
            var onControl = tipControl(s.tipOn[0], s.tipOn[1] || "main")
            if (onControl === null) {
                console.warn("step " + stepIndex + ": no control named " + JSON.stringify(s.tipOn[0]))
            } else {
                var onAt = onControl.mapToItem(null, onControl.width / 2, onControl.height / 2)
                hostInput.pointer(windowNamed(s.tipOn[1] || "main"), 0, onAt.x, onAt.y)
                if (s.tipOn[2] === "press") {
                    hostInput.pointer(windowNamed(s.tipOn[1] || "main"), 1, onAt.x, onAt.y)
                    hostInput.pointer(windowNamed(s.tipOn[1] || "main"), 2, onAt.x, onAt.y)
                }
            }
        } else if (s.tipAway !== undefined) {
            // The pointer goes to a place in the main window with nothing that names itself, or with "settings" to the
            // corner of the settings window.
            if (s.tipAway === "settings")
                hostInput.pointer(settingsCard, 0, 3, 3)
            else
                hostInput.pointer(win, 0, win.width / 2, win.height / 2)
        } else if (s.tipFacts !== undefined) {
            // The tooltip open now (see Tooltip.qml's `facts`), every tooltip that has opened, and the shape the window gives the pointer.
            launch.writeFile(s.tipFacts, JSON.stringify({ open: Tips.current ? Tips.current.facts() : null, log: Tips.log, cursor: term ? term.windowCursor() : -1 }))
        } else if (s.controlFacts !== undefined) {
            term.renderOnce()
            launch.writeFile(s.controlFacts, JSON.stringify({ main: controlsIn("main"), settings: controlsIn("settings") }))
        } else if (s.emptyFacts !== undefined) {
            // What the shells' place shows while the window holds no shell: the note's words, the button's words and its
            // place in the window's pixels.
            var emptyAt = win.emptyState.button.mapToItem(null, 0, 0)
            launch.writeFile(s.emptyFacts, JSON.stringify({ shown: win.emptyState.visible, shells: win.views.length, note: win.emptyState.note.text, button: win.emptyState.button.text,
                                                            keys: win.emptyState.button.keys, place: [emptyAt.x, emptyAt.y, win.emptyState.button.width, win.emptyState.button.height],
                                                            size: [win.width, win.height], boxShown: win.emptyState.visible && win.view !== null }))
        } else if (s.emptyPress !== undefined) {
            // A real press on that button.
            var pressAt = win.emptyState.button.mapToItem(null, win.emptyState.button.width / 2, win.emptyState.button.height / 2)
            hostInput.pointer(win, 0, pressAt.x, pressAt.y)
            hostInput.pointer(win, 1, pressAt.x, pressAt.y)
            hostInput.pointer(win, 2, pressAt.x, pressAt.y)
        } else if (s.hoverShell !== undefined) {
            rail.hoverShell(s.hoverShell)
        } else if (s.closeShell !== undefined) {
            rail.pressClose(s.closeShell)
        } else if (s.machineCard !== undefined) {
            // Hold the pointer on the machine's readings at the rail's foot, or take it off.
            machineCard.testHover = s.machineCard.hover === true
        } else if (s.machineFacts !== undefined) {
            term.renderOnce()
            var machineSeen = machineCard.facts()
            machineSeen.window = [win.width, win.height]
            launch.writeFile(s.machineFacts, JSON.stringify(machineSeen))
        } else if (s.railAnswer !== undefined) {
            // A real press on a button of the request on a shell's row: [shell, "allow" | "deny" | "review"].
            term.renderOnce()
            var spot = rail.answerPlace(s.railAnswer[0], s.railAnswer[1])
            var spotIn = term.mapFromItem(null, spot.x, spot.y)
            term.hostPointer(0, spotIn.x, spotIn.y)
            term.hostPointer(1, spotIn.x, spotIn.y)
            term.hostPointer(2, spotIn.x, spotIn.y)
        } else if (s.railFacts !== undefined) {
            var listed = rail.facts()
            listed.sessions = win.views.map(v => ({ id: v.sid, name: v.name, program: v.shell.program, folder: v.shell.folder, shown: v.visible, status: v.hooks.status }))
            launch.writeFile(s.railFacts, JSON.stringify(listed))
        } else if (s.foldRail !== undefined) {
            var from = win.foldFacts()
            foldLog = [{ t: 0, railX: from.railX, mainX: from.mainX, mainWidth: from.mainWidth }]
            foldNoted = Date.now()
            win.railOpen = s.foldRail
        } else if (s.foldFacts !== undefined) {
            launch.writeFile(s.foldFacts, JSON.stringify({ now: win.foldFacts(), noted: foldLog }))
        } else if (s.onTab !== undefined) {
            onTab = s.onTab
        } else if (s.tell !== undefined) {
            panel.tell(s.tell[0], s.tell[1])
        } else if (s.pageFacts !== undefined) {
            launch.writeFile(s.pageFacts, JSON.stringify(panel.tell("facts", null)))
        } else if (s.pageButton !== undefined) {
            // A press on one of the Browser panel's toolbar buttons ("back", "forward", "reload", "pointer",
            // "outside") with the real pointer, wherever the panel draws it.
            var pageButtonAt = panel.tell("buttons", null)[s.pageButton]
            panel.hostPointer(0, pageButtonAt.x, pageButtonAt.y)
            panel.hostPointer(1, pageButtonAt.x, pageButtonAt.y)
            panel.hostPointer(2, pageButtonAt.x, pageButtonAt.y)
        } else if (s.pageButtons !== undefined) {
            // Where each toolbar button is and whether it can be pressed.
            launch.writeFile(s.pageButtons, JSON.stringify(panel.tell("buttons", null)))
        } else if (s.heartbeat !== undefined) {
            heartbeatFile = s.heartbeat
            launch.writeFile(heartbeatFile, JSON.stringify({ t: Date.now(), step: stepIndex }))
        } else if (s.tabFacts !== undefined) {
            // The Browser's tabs: which panel shows, the tabs in the bar, and each tab's page (its address, title and facts).
            launch.writeFile(s.tabFacts, JSON.stringify(view.tabFacts()))
        } else if (s.devtoolsFacts !== undefined) {
            // The web inspectors open, by the page's panel key (see DevToolsWindow.qml).
            launch.writeFile(s.devtoolsFacts, JSON.stringify(view.devtoolsFacts()))
        } else if (s.devtoolsClose !== undefined) {
            // A real press on the close button of the inspector of the page with that panel key.
            var inspector = view.devtoolsOpen[s.devtoolsClose]
            var closeAt = inspector.bar.facts().close
            term.hostPointerIn(inspector, 1, closeAt[0], closeAt[1])
            term.hostPointerIn(inspector, 2, closeAt[0], closeAt[1])
        } else if (s.tabEval !== undefined) {
            // Run words of script in a tab's page: [panel key or "browser", script]; the answer is in the page's facts.
            var evalIn = s.tabEval[0] === "browser" ? view.browser : view.extraItem(s.tabEval[0])
            evalIn.tell("eval", s.tabEval[1])
        } else if (s.outsideFacts !== undefined) {
            // The last address handed to the person's own browser, and whether it was the Browser panel's own page.
            launch.writeFile(s.outsideFacts, JSON.stringify({ openedOutside: view.openedOutside, openedAsPage: view.openedAsPage }))
        } else if (s.formSet !== undefined) {
            for (var field in s.formSet)
                form.setValue(field, s.formSet[field])
        } else if (s.formMenu !== undefined) {
            // The secondary button in the form's first field (the one that has the keyboard).
            form.firstLine.askMenu(10, 10)
        } else if (s.formSend !== undefined) {
            form.submit()
        } else if (s.formDecline !== undefined) {
            form.decline()
        } else if (s.formCancel !== undefined) {
            form.cancel()
        } else if (s.formFacts !== undefined) {
            var shown = form.facts()
            shown.showing = view.form !== null
            shown.columnOpen = win.columnOpen
            shown.writingAsks = writing.asking
            shown.openedOutside = view.openedOutside
            // The card holds the window's focus. (A window that is not shown never has the keyboard itself.)
            shown.keys = form.focus
            launch.writeFile(s.formFacts, JSON.stringify(shown))
        } else if (s.pick !== undefined) {
            // Pick a choice of the question showing in the writing box, by its label.
            writing.pick(s.pick)
        } else if (s.next !== undefined) {
            writing.next()
        } else if (s.tickOption !== undefined) {
            // Tick the nth change Claude Code offers with the permission showing; {"allowTicked": true} then says yes.
            writing.tick(s.tickOption)
        } else if (s.allowTicked !== undefined) {
            writing.yes()
        } else if (s.answer !== undefined) {
            claude.answer(s.answer[0], s.answer[1], s.answer[2] || "")
        } else if (s.search !== undefined) {
            search.step(s.search)
        } else if (s.searchFacts !== undefined) {
            var found = search.facts()
            found.panel = view.panel
            found.writing = writing.text
            found.writingFocus = writing.typing
            found.termFocus = term.activeFocus
            launch.writeFile(s.searchFacts, JSON.stringify(found))
        } else if (s.card !== undefined) {
            card.step(s.card)
        } else if (s.cardAnswer !== undefined) {
            // The real pointer onto one of the hover card's answers, and a press there unless the step says
            // "move": ["allow" | "deny" | "always" | "review", "press" | "move"].
            term.renderOnce()
            var cardSpot = card.answerPlace(s.cardAnswer[0])
            var cardIn = term.mapFromItem(null, cardSpot.x, cardSpot.y)
            term.hostPointer(0, cardIn.x, cardIn.y)
            if (s.cardAnswer[1] !== "move") {
                term.hostPointer(1, cardIn.x, cardIn.y)
                term.hostPointer(2, cardIn.x, cardIn.y)
            }
        } else if (s.cardFacts !== undefined) {
            launch.writeFile(s.cardFacts, JSON.stringify(card.facts()))
        } else if (s.pictureFacts !== undefined) {
            // Draw a frame first: Qt places a Row's children when a frame is drawn, and a window that is not shown draws none.
            term.renderOnce()
            var shownRows = view.pictureRows.facts()
            shownRows.layout = term.layoutFacts()
            var panelFacts = media.facts()
            shownRows.media = { panel: view.panel, at: panelFacts.at, name: panelFacts.name, count: panelFacts.count, kind: panelFacts.kind }
            launch.writeFile(s.pictureFacts, JSON.stringify(shownRows))
        } else if (s.videoStill !== undefined) {
            var askedStills = Object.assign({}, stillSaves)
            askedStills[s.videoStill[0]] = s.videoStill[1]
            stillSaves = askedStills
            VideoStills.request(s.videoStill[0])
        } else if (s.thumb !== undefined) {
            term.renderOnce()
            var thumbs = view.pictureRows.facts().thumbs
            // (-1 is the last one.)
            if (s.thumb < 0)
                s.thumb = thumbs.length + s.thumb
            if (s.thumb < 0 || s.thumb >= thumbs.length) {
                console.warn("step " + stepIndex + ": there is no thumbnail " + s.thumb + ", only " + thumbs.length)
            } else {
                var t = thumbs[s.thumb]
                term.hostPointer(0, t.x + t.width / 2, t.y + t.height / 2)
                term.hostPointer(1, t.x + t.width / 2, t.y + t.height / 2)
                term.hostPointer(2, t.x + t.width / 2, t.y + t.height / 2)
            }
        } else if (s.rowWord !== undefined) {
            // A double press on words in the terminal, at the third character of the first place they show: it
            // selects the word there, as a hand does.
            term.renderOnce()
            var wordRows = term.screenText().split("\n")
            for (var wordRow = 0; wordRow < wordRows.length; wordRow++) {
                var wordCol = wordRows[wordRow].indexOf(s.rowWord)
                if (wordCol < 0)
                    continue
                var wordX = term.padding + (wordCol + 2.5) * term.cellWidth, wordY = term.layoutFacts().painted[wordRow] + term.lineHeight / 2
                term.hostPointer(0, wordX, wordY)
                for (var wordPress = 0; wordPress < 2; wordPress++) {
                    term.hostPointer(1, wordX, wordY)
                    term.hostPointer(2, wordX, wordY)
                }
                break
            }
        } else if (s.rowTriple !== undefined) {
            var at3 = rowPoint(s.rowTriple)
            term.hostPointer(0, at3.x, at3.y)
            for (var press = 0; press < 3; press++) {
                term.hostPointer(1, at3.x, at3.y)
                term.hostPointer(2, at3.x, at3.y)
            }
        } else if (s.wordClicks !== undefined) {
            // Clicks at one word of the terminal's screen, as Qt delivers them: a press and a release for the first, a
            // press, then the double click event, then a release for the second (observed with a Qt Quick item under
            // Qt 6.11), a press and a release for each after. {"line": the words a screen line starts with, "at": the
            // word to click, "clicks": n}.
            var wcLines = term.screenText().split("\n")
            var wcRow = wcLines.findIndex(l => l.indexOf(s.wordClicks.line) === 0)
            if (wcRow < 0) {
                console.warn("step " + stepIndex + ": no line starting with " + JSON.stringify(s.wordClicks.line))
            } else {
                var wcLaid = term.layoutFacts()
                var wcCol = wcLines[wcRow].indexOf(s.wordClicks.at) + (s.wordClicks.into || 0)
                var wcX = wcLaid.padding + (wcCol + 0.5) * wcLaid.cellWidth
                var wcY = wcLaid.rowTops[wcRow] + wcLaid.lineHeight / 2
                term.hostPointer(0, wcX, wcY)
                for (var wcClick = 1; wcClick <= s.wordClicks.clicks; wcClick++) {
                    term.hostPointer(1, wcX, wcY)
                    if (wcClick === 2)
                        term.hostPointer(3, wcX, wcY)
                    term.hostPointer(2, wcX, wcY)
                }
            }
        } else if (s.rowPress !== undefined) {
            var at1 = rowPoint(s.rowPress)
            term.hostPointer(0, at1.x, at1.y)
            term.hostPointer(1, at1.x, at1.y)
            term.hostPointer(2, at1.x, at1.y)
        } else if (s.rowDrag !== undefined) {
            // From one row to another, through whatever lies between them (a gap, too).
            var from = rowPoint(s.rowDrag[0])
            var to = rowPoint(s.rowDrag[1])
            term.hostPointer(0, from.x, from.y)
            term.hostPointer(1, from.x, from.y)
            term.hostPointer(0, to.x, to.y)
            term.hostPointer(2, to.x, to.y)
        } else if (s.gapPress !== undefined) {
            // A press in the middle of the nth gap in view, at the right, where no thumbnail is.
            var gap = shownGaps()[s.gapPress]
            term.hostPointer(0, term.width - 80, gap.top + gap.height / 2)
            term.hostPointer(1, term.width - 80, gap.top + gap.height / 2)
            term.hostPointer(2, term.width - 80, gap.top + gap.height / 2)
        } else if (s.signal !== undefined) {
            // Tell a stand-in that waits for a file to go on.
            launch.writeFile(s.signal, "go")
        } else if (s.wheel !== undefined) {
            term.wheel(s.wheel[0], 0, s.wheel[1], s.wheel[2])
        } else if (s.linkPointer !== undefined || s.linkMenu !== undefined) {
            // A real pointer event on words in the terminal: [kind, words, ctrl held], at the third character of
            // the first place the words show. {"linkMenu": words} opens the secondary button's menu there.
            var wanted = s.linkMenu !== undefined ? s.linkMenu : s.linkPointer[1]
            var shown = term.screenText().split("\n")
            for (var lineAt = 0; lineAt < shown.length; lineAt++) {
                var colAt = shown[lineAt].indexOf(wanted)
                if (colAt < 0)
                    continue
                var tops = term.layoutFacts().painted
                var px = term.padding + (colAt + 2.5) * term.cellWidth, py = tops[lineAt] + term.lineHeight / 2
                if (s.linkMenu !== undefined)
                    term.menuAsked(px, py)
                else
                    term.hostPointer(s.linkPointer[0], px, py, false, s.linkPointer[2] ? Qt.ControlModifier : 0)
                break
            }
        } else if (s.linkFacts !== undefined) {
            term.renderOnce()
            var linked = term.linkFacts()
            linked.browserUrl = view.browserUrl
            linked.panel = view.panel
            linked.selection = term.selectionText()
            linked.openedOutside = view.openedOutside
            launch.writeFile(s.linkFacts, JSON.stringify(linked))
        } else if (s.blockFacts !== undefined) {
            // The shell's commands as blocks: what the terminal says of each, with its output and its command as
            // text, read a moment after the terminal has drawn.
            term.renderOnce()
            var blockFile = s.blockFacts
            Qt.callLater(function () {
                var told = term.blocks.map(b => Object.assign({}, b, { output: term.blockOutput(b.id), command: term.blockCommand(b.id), chosen: term.chosenBlock === b.id }))
                launch.writeFile(blockFile, JSON.stringify({ blocks: told, tops: term.layoutFacts().painted, lineHeight: term.lineHeight, width: term.width }))
            })
        } else if (s.scheme !== undefined) {
            // Hold the window to light or dark, as the desktop's own change would turn it.
            launch.scheme = s.scheme
        } else if (s.schemeFacts !== undefined) {
            // The window's own picture at three empty places (the terminal, the rail, the title bar), the theme's
            // colors for them, and what is drawn of the first place the given words show: [file, words].
            term.renderOnce()
            var schemeAt = term.mapToItem(null, term.width - 60, term.height / 2)
            var schemeSeen = term.windowColors([[schemeAt.x, schemeAt.y], [60, win.height * 0.6], [260, 10]])
            var schemeText = term.screenText().split("\n")
            var schemeInk = { found: false }
            for (var schemeRow = 0; schemeRow < schemeText.length; schemeRow++) {
                var schemeCol = schemeText[schemeRow].indexOf(s.schemeFacts[1])
                if (schemeCol < 0)
                    continue
                schemeInk = term.inkSpan(term.padding + schemeCol * term.cellWidth, term.layoutFacts().painted[schemeRow], s.schemeFacts[1].length * term.cellWidth, term.lineHeight)
                schemeInk.found = true
                break
            }
            // The glyph of the column's first tab: what is drawn in its 14 pixels.
            var schemeTab = view.tabBar.facts().tabs[0]
            var schemeGlyph = term.mapFromItem(view.tabBar, schemeTab.x + 10, (view.tabBar.height - 14) / 2)
            schemeInk.glyph = term.inkSpan(schemeGlyph.x, schemeGlyph.y, 14, 14)
            launch.writeFile(s.schemeFacts[0], JSON.stringify({ light: Theme.light, desktop: win.desktopScheme, seen: { terminal: schemeSeen[0], rail: schemeSeen[1], title: schemeSeen[2] },
                                                                theme: { terminal: String(Theme.termBg), fg: String(Theme.termFg) }, ink: schemeInk }))
        } else if (s.pointerShapes !== undefined) {
            // The shape the window gives the pointer after a real move to: the words of the writing box, its button
            // that sends, and the terminal's rows. (Qt's numbers: 0 an arrow, 4 a text bar, 13 a hand.)
            term.renderOnce()
            var shapeAt = function (item, x, y) {
                var place = term.mapFromItem(item, x, y)
                term.hostPointer(0, place.x, place.y)
                return term.windowCursor()
            }
            launch.writeFile(s.pointerShapes, JSON.stringify({ words: shapeAt(writing, writing.width / 2, 22), button: shapeAt(writing.sendItem, writing.sendItem.width / 2, writing.sendItem.height / 2),
                                                               terminal: shapeAt(term, term.width / 2, 40), canSend: writing.canSend }))
        } else if (s.startMenu !== undefined) {
            // The rail's plus and its menu: {"open": true} presses the plus, {"choose": key} chooses a row.
            if (s.startMenu.open)
                rail.pressPlus()
            if (s.startMenu.choose !== undefined)
                win.startChoices.choose(s.startMenu.choose)
        } else if (s.startFacts !== undefined) {
            term.renderOnce()
            launch.writeFile(s.startFacts, JSON.stringify(win.startFacts()))
        } else if (s.barFacts !== undefined) {
            // What the session bar shows: the folder, the branch, the commits waiting for push, the commands running,
            // and what it says of Claude Code's Remote Control.
            term.renderOnce()
            launch.writeFile(s.barFacts, JSON.stringify({ folder: view.shell.folder, branch: view.shell.branch, push: view.shell.push, running: view.commands.running, remote: view.barRemote() }))
        } else if (s.processFacts !== undefined) {
            launch.writeFile(s.processFacts, JSON.stringify(view.processesPanel.facts()))
        } else if (s.blockPress !== undefined) {
            // A real press and release of the main button on the nth block in view, in its second row.
            term.renderOnce()
            var pressedBlock = term.blocks[s.blockPress]
            term.hostPointer(1, 200, pressedBlock.y + term.lineHeight * 1.5)
            term.hostPointer(2, 200, pressedBlock.y + term.lineHeight * 1.5)
        } else if (s.blockAgain !== undefined) {
            // Run a block's command again, as its button does: the nth block in view.
            view.runAgain(term.blockCommand(term.blocks[s.blockAgain].id))
        } else if (s.cellInk !== undefined) {
            // Measure what is drawn in a stretch of cells: [file, words, columns, rows], from the first cell of the
            // first place the words show, so many columns across and rows down (see TerminalView's inkSpan).
            term.renderOnce()
            var cellText = term.screenText().split("\n")
            var measured = { found: false }
            for (var cellRow = 0; cellRow < cellText.length; cellRow++) {
                var cellCol = cellText[cellRow].indexOf(s.cellInk[1])
                if (cellCol < 0)
                    continue
                var cellTops = term.layoutFacts().painted
                measured = term.inkSpan(term.padding + cellCol * term.cellWidth, cellTops[cellRow], s.cellInk[2] * term.cellWidth, s.cellInk[3] * term.lineHeight)
                measured.found = true
                break
            }
            launch.writeFile(s.cellInk[0], JSON.stringify(measured))
        } else if (s.hostWheel !== undefined) {
            // A real wheel event through the window, at a share of the terminal's width and height.
            // ("box" for the height: the middle of the writing box, wherever the terminal's foot is under it.)
            term.hostWheel(s.hostWheel[0], term.width * s.hostWheel[1], s.hostWheel[2] === "box" ? term.mapFromItem(writing, 0, writing.height / 2).y : term.height * s.hostWheel[2])
        } else if (s.barPointer !== undefined) {
            // A real pointer event on the terminal's scroll bar: at the thumb's middle, near the bar's foot, or at
            // a height in the terminal's pixels.
            var bar = term.scrollFacts()
            var barY = s.barPointer[1] === "thumb" ? bar.thumb[1] + bar.thumb[3] / 2 : s.barPointer[1] === "foot" ? term.height - term.scrollFoot - 6 : s.barPointer[1]
            term.hostPointer(s.barPointer[0], term.width - 9, barY)
        } else if (s.scrollFacts !== undefined) {
            term.renderOnce()
            // The window hears where the thumb is a moment after the terminal has drawn, so it is read after that.
            var scrollFile = s.scrollFacts
            Qt.callLater(function () {
                var scrolled = term.scrollFacts()
                // The thumb as the window draws it.
                scrolled.foot = term.scrollFoot
                scrolled.drawn = { x: view.scrollBar.x - term.x, y: view.scrollBar.y - term.y, width: view.scrollBar.width, height: view.scrollBar.height,
                                   radius: view.scrollBar.radius, strength: view.scrollBar.opacity, shown: view.scrollBar.visible }
                launch.writeFile(scrollFile, JSON.stringify(scrolled))
            })
        } else if (s.selection !== undefined) {
            launch.writeFile(s.selection, term.selectionText())
        } else if (s.dump !== undefined) {
            launch.writeFile(s.dump, term.screenText())
        } else if (s.appId !== undefined) {
            // The name the window gives the desktop (Wayland's app id), for the check that the installed desktop file has it.
            launch.writeFile(s.appId, launch.appId())
        } else if (s.stats !== undefined) {
            term.renderOnce()
            launch.writeFile(s.stats, JSON.stringify(term.stats(), null, 1))
        } else if (s.grab !== undefined) {
            // (A terminal takes the window's picture. With no shell in the window there is none, and no picture.)
            if (term !== null && !term.grabWindowTo(s.grab))
                console.warn("could not save " + s.grab)
        } else if (s.colPointer !== undefined) {
            var kind = s.colPointer[0]
            // A press fixes where the tabs and the seam are for the drag that follows, as a hand's would.
            if (kind === 1)
                colSnap = view.columnSnapshot()
            var snap = colSnap || view.columnSnapshot()
            var spec = s.colPointer[1]
            var wy = view.columnView.mapToItem(null, 0, s.colPointer[2]).y
            var wx = 0
            if (typeof spec === "number") {
                wx = view.columnView.mapToItem(null, spec, 0).x
            } else {
                var named = /^(tab|close|seam|add)(?::([a-z][a-z0-9:]*))?([+-]\d+)?$/.exec(spec)
                var base = named[1] === "seam" ? snap.seam : named[1] === "add" ? snap.add : snap.tabs[named[2]][named[1] === "tab" ? "center" : "close"]
                wx = base + (named[3] ? parseInt(named[3]) : 0)
            }
            var local = term.mapFromItem(null, wx, wy)
            // A fourth number names the button: 2 is the secondary one.
            term.hostPointer(kind, local.x, local.y, false, 0, s.colPointer[3] || 1)
            if (kind === 2)
                colSnap = null
        } else if (s.columnFacts !== undefined) {
            launch.writeFile(s.columnFacts, JSON.stringify(view.columnFacts()))
        } else if (s.panelProps !== undefined) {
            var props = {}
            for (var n = 0; n < s.panelProps[1].length; n++)
                props[s.panelProps[1][n]] = panel.pageProperty(s.panelProps[1][n])
            launch.writeFile(s.panelProps[0], JSON.stringify(props))
        } else if (s.panelKey !== undefined) {
            panel.hostKey(s.panelKey[0], s.panelKey[1], s.panelKey[2])
        } else if (s.panelHostType !== undefined) {
            panel.hostType(s.panelHostType)
        } else if (s.winKey !== undefined) {
            term.hostKey(s.winKey[0], s.winKey[1], s.winKey[2])
        } else if (s.takeFocus !== undefined) {
            // The keyboard goes where the shell takes it: its writing box, or its terminal while a program has it.
            view.takeFocus()
        } else if (s.settingsKey !== undefined) {
            term.hostKeyTo(settingsCard, s.settingsKey[0], s.settingsKey[1], s.settingsKey[2])
        } else if (s.tabWalk !== undefined) {
            launch.writeFile(s.tabWalk.file, JSON.stringify(tabWalk(s.tabWalk)))
        } else if (s.tabUntil !== undefined) {
            launch.writeFile(s.tabUntil.file, JSON.stringify(tabUntil(s.tabUntil)))
        } else if (s.focusFacts !== undefined) {
            // Who has the keyboard in a window, and whether its ring shows.
            var focusWhere = s.focusFacts.window || "main"
            var focusAt = windowNamed(focusWhere).activeFocusItem
            launch.writeFile(s.focusFacts.file, JSON.stringify({ at: focusAt ? describeFocus(focusAt, focusWhere) : null, keyboardItem: KeyboardFocus.item !== null ? pathOf(KeyboardFocus.item) : null,
                                                                 box: { typing: writing.typing, termKeys: term.activeFocus, text: writing.text } }))
        } else if (s.panelClose !== undefined) {
            // The person closes a panel's tab.
            view.closePanel(s.panelClose)
        } else if (s.keysLeaveBox !== undefined) {
            // The keyboard leaves the writing box's words, as it does when a pop-up window that is really shown has it
            // (a menu's pop-up is never shown in a run of checks, so the words would keep the keyboard).
            term.forceActiveFocus()
        } else if (s.focusAs !== undefined) {
            // The control the keyboard is on takes it again for another reason, after the shell has had it: the keyboard from a
            // press of the pointer ("mouse") or from Tab ("tab").
            var holder = windowNamed(s.focusAs.window || "main").activeFocusItem
            view.takeFocus()
            holder.forceActiveFocus(s.focusAs.reason === "mouse" ? Qt.MouseFocusReason : Qt.TabFocusReason)
        } else if (s.stateFacts !== undefined) {
            launch.writeFile(s.stateFacts, JSON.stringify({ railOpen: win.railOpen, columnOpen: win.columnOpen, panel: view ? view.panel : "", shells: win.views.length, settingsOpen: settingsCard.wanted,
                                                            menuOpen: view ? view.menuView.open : false, region: win.regionOf(win.activeFocusItem), regions: win.regionNames.filter(n => win.regionShown(n)) }))
        } else if (s.settingsClose !== undefined) {
            // The desktop closes the settings window (Alt+F4): the window's own `closing` answers.
            term.hostCloseTo(settingsCard)
        } else if (s.mainClose !== undefined) {
            // The desktop closes the main window (its close button, Alt+F4). What the app then asks of its other
            // windows is saved; the app is to end by itself, so no step follows.
            term.hostCloseTo(win)
            launch.writeFile(s.mainClose, JSON.stringify({ settingsWanted: settingsCard.wanted, settingsShown: settingsCard.visible, fullWanted: win.fullWanted }))
        } else if (s.chooser !== undefined) {
            // The app's own file chooser (FileChooser.qml), through the real window it is a window of: {"chooser": step}, where the
            // step is {"facts": file}, {"ask": {mode, accept, name}} (asks it directly; the answers are kept in its facts), {"press": [what, index, modifiers, "double"]} (what: "row", "place", "head", "choose", "cancel",
            // "up", "back", "hidden", "dropdown", "path", "name"; a real pointer event at the middle of that part), {"key": [key,
            // modifiers, text]}, {"type": words} (each letter a key), {"menuPress": row} (a press on a row of its drop-down's menu),
            // {"menuKey": [key, modifiers, text]}, {"menuFacts": file}, {"close": true} (the desktop closing it), {"grab": file}, {"wheel": notches}.
            var chosen = s.chooser
            var chooserWindow = win.fileChooser
            if (chosen.facts !== undefined) {
                term.renderOnce()
                var chooserFacts = chooserWindow.facts()
                chooserFacts.menu = chooserWindow.filterList.facts()
                launch.writeFile(chosen.facts, JSON.stringify(chooserFacts))
            } else if (chosen.press !== undefined) {
                var chooserAt = chooserWindow.pointAt(chosen.press[0], chosen.press[1])
                var chooserMods = chosen.press[2] || 0
                if (chooserAt === null) {
                    console.warn("step " + stepIndex + ": the chooser has nothing to press at " + JSON.stringify(chosen.press))
                } else {
                    term.hostPointerIn(chooserWindow, 0, chooserAt[0], chooserAt[1])
                    term.hostPointerIn(chooserWindow, 1, chooserAt[0], chooserAt[1], chooserMods)
                    term.hostPointerIn(chooserWindow, 2, chooserAt[0], chooserAt[1], chooserMods)
                    if (chosen.press[3] === "double") {
                        // (As Qt delivers a second click: a press, then the double click event, then the release.)
                        term.hostPointerIn(chooserWindow, 1, chooserAt[0], chooserAt[1], chooserMods)
                        term.hostPointerIn(chooserWindow, 3, chooserAt[0], chooserAt[1], chooserMods)
                        term.hostPointerIn(chooserWindow, 2, chooserAt[0], chooserAt[1], chooserMods)
                    }
                }
            } else if (chosen.ask !== undefined) {
                // The chooser asked directly (a save, which no page of the checks can ask for), its answers kept in `answered`.
                chooserWindow.ask(chosen.ask, (files) => { chooserWindow.answered = chooserWindow.answered.concat([files === null ? "turned down" : files]) })
            } else if (chosen.drag !== undefined) {
                // A press on a part, a pull of it by [dx, dy] in three moves with the button held, and the release.
                var dragFrom = chooserWindow.pointAt(chosen.drag[0], 0)
                term.hostPointerIn(chooserWindow, 0, dragFrom[0], dragFrom[1])
                term.hostPointerIn(chooserWindow, 1, dragFrom[0], dragFrom[1])
                for (var dragStep = 1; dragStep <= 3; dragStep++)
                    term.hostPointerIn(chooserWindow, 0, dragFrom[0] + chosen.drag[1] * dragStep / 3, dragFrom[1] + chosen.drag[2] * dragStep / 3)
                term.hostPointerIn(chooserWindow, 2, dragFrom[0] + chosen.drag[1], dragFrom[1] + chosen.drag[2])
            } else if (chosen.key !== undefined) {
                term.hostKeyTo(chooserWindow, chosen.key[0], chosen.key[1] || 0, chosen.key[2] || "")
            } else if (chosen.type !== undefined) {
                for (var letter = 0; letter < chosen.type.length; letter++) {
                    var code = chosen.type.charCodeAt(letter)
                    term.hostKeyTo(chooserWindow, code >= 97 && code <= 122 ? code - 32 : code, 0, chosen.type[letter])
                }
            } else if (chosen.menuPress !== undefined) {
                var chooserRow = chooserWindow.filterList.rowCenter(chosen.menuPress)
                term.hostPointerIn(chooserWindow.filterList.popupWindow, 0, chooserRow.x, chooserRow.y)
                term.hostPointerIn(chooserWindow.filterList.popupWindow, 1, chooserRow.x, chooserRow.y)
                term.hostPointerIn(chooserWindow.filterList.popupWindow, 2, chooserRow.x, chooserRow.y)
            } else if (chosen.menuKey !== undefined) {
                term.hostKeyTo(chooserWindow.filterList.popupWindow, chosen.menuKey[0], chosen.menuKey[1] || 0, chosen.menuKey[2] || "")
            } else if (chosen.menuFacts !== undefined) {
                launch.writeFile(chosen.menuFacts, JSON.stringify(chooserWindow.filterList.facts()))
            } else if (chosen.close !== undefined) {
                term.hostCloseTo(chooserWindow)
            } else if (chosen.grab !== undefined) {
                term.renderOnce()
                term.grabOtherWindowTo(chooserWindow, chosen.grab)
            } else if (chosen.wheel !== undefined) {
                term.hostPointerIn(chooserWindow, 0, chooserWindow.width / 2, chooserWindow.height / 2)
                term.hostWheelIn(chooserWindow, chosen.wheel, chooserWindow.width / 2, chooserWindow.height / 2)
            }
        } else if (s.fullClose !== undefined) {
            // The desktop closes the full screen window (its own close, Alt+F4).
            term.hostCloseTo(win.fullWindow)
        } else if (s.fullKey !== undefined) {
            term.hostKeyTo(win.fullWindow, s.fullKey[0], s.fullKey[1], s.fullKey[2])
        } else if (s.tool !== undefined) {
            // Claude calls one of Ectoshell's tools ([name, arguments]); the window carries it out as it does a real call.
            claude.toolCalled(0, s.tool[0], JSON.stringify(s.tool[1]))
        } else if (s.mediaFocus !== undefined) {
            media.forceActiveFocus()
        } else if (s.fullFacts !== undefined) {
            launch.writeFile(s.fullFacts, JSON.stringify(view.fullFacts()))
        } else if (s.mediaZoom !== undefined) {
            media.zoom = s.mediaZoom
        } else if (s.quit) {
            Qt.quit()
            return
        }
        stepIndex += 1
        stepper.interval = next
        stepper.start()
    }
}
