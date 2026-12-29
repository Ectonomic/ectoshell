import QtQuick
import QtQuick.Shapes
import QtWebEngine

// The browser panel: Qt's built-in Chromium, in the session's own column. It draws its own toolbar (the mock's
// browser_tool()): back, forward and reload, the page's address, the pointer button, and a button that opens the
// page in your own browser. The address is a field: a press selects it, Enter goes there, Escape puts the page's
// own address back.
//
// Claude's pointer: when Claude's own browser tools move or press the mouse on the page, an arrow with Claude's name
// shows where, with a ring that widens at a press, and the panel's foot says what was pressed (the mock's POINTER
// and the column's foot). It is only shown: the page is not told of it, and it goes a few seconds after Claude's
// last move. The window says where (`told("claudePointer", ...)`, from the relay Claude's tools go through).
//
// Pointing: with the pointer button on, a press on the page does not reach the page. It marks what is there, a
// note opens beside it, and the two go to Claude as your message (the window sends them; this page only says
// `said("pointed", message)`).
Rectangle {
    id: page
    // The keyboard given to the page as a whole (the window's menu closing, the panel taking the keyboard) goes on
    // to the page itself.
    onActiveFocusChanged: if (activeFocus) web.forceActiveFocus()
    property alias url: web.url
    // Where the page itself is drawn in the panel, [x, y, width, height] (for checks).
    readonly property var pageArea: [web.x, web.y, web.width, web.height]
    // The address field: whether it has the keyboard, what is chosen in it and its words (for checks).
    readonly property var addressFacts: ({ keys: field.input.activeFocus, chosen: field.input.selectedText, text: field.text })
    // The page's id for DevTools, empty until the page has started loading: asking for it earlier makes the page
    // come up with no size.
    readonly property string devToolsId: web.loadProgress > 0 ? web.devToolsId : ""
    color: Theme.panel
    // The page's own address changed (a link, a redirect, the field): the window keeps its note of it, so Claude's
    // next request for an address is judged against the page as it is.
    signal said(string what, string text)

    // Whether there is a Claude Code in the session to tell. The window says.
    property bool listener: false
    property bool pointing: false
    // What was pointed at: {kind, text, selector, x, y, w, h, round} in the page's pixels, or null.
    property var pointed: null
    property bool noteSent: false
    property string noteText: ""
    // The page is full screen (its own button or script asked for it): the toolbar and the foot go and the page fills
    // the panel, which sits in a full screen window of its own. The shell is told through `said("full", ...)`.
    property bool full: false
    // What the browser itself last answered to a request to be full screen or to leave it. `full` goes back at once when
    // the window asks the page to leave; this follows the browser, so a check can tell that it really left.
    property bool engineFull: false
    // The note about Escape has been shown since the page last went full screen (it is gone after three seconds).
    property bool fullNoteSeen: false
    onFullChanged: {
        if (full) {
            fullNoteSeen = true
            fullNote.begin()
        } else {
            fullNote.end()
            fullNoteSeen = false
        }
    }

    // Claude's pointer: where its tools' latest mouse command was, {x, y, pressed, count} in the page's pixels (null
    // before the first), when, and what its latest press was on, in the words a person would use for the thing.
    property var claudeAt: null
    property double claudeMs: 0
    property string claudeOn: ""
    property double claudeOnMs: 0
    property bool claudeShown: false
    property double clock: Date.now()
    Timer { interval: 1000; repeat: true; running: page.claudeOn !== ""; onTriggered: page.clock = Date.now() }
    Timer { id: claudeRest; interval: 6000; onTriggered: page.claudeShown = false }
    function claudeMoved(at) {
        claudeAt = at
        claudeMs = Date.now()
        claudeShown = true
        claudeRest.restart()
        if (!at.pressed)
            return
        press.restart()
        // What is under the press, named as pointing names a thing.
        web.runJavaScript(finder + "(" + Number(at.x) + "," + Number(at.y) + ")", WebEngineScript.ApplicationWorld, function(found) {
            if (!found)
                return
            var thing = JSON.parse(found)
            page.claudeOn = thing.text !== "" ? thing.text : "a " + thing.kind
            page.claudeOnMs = Date.now()
            page.clock = Date.now()
        })
    }
    // A new page: what Claude pressed was on the one before.
    function claudeForgets() {
        claudeOn = ""
        claudeShown = false
    }

    // The page's own menu for what was pressed, as the window's menu takes it: {x, y, link, items}.
    property var menuAsked: null
    function menuFor(request) {
        menuField = null
        var items = []
        var link = request.linkUrl.toString()
        var picture = request.mediaType === ContextMenuRequest.MediaTypeImage ? request.mediaUrl.toString() : ""
        var flags = request.editFlags
        if (link !== "")
            items.push({ "key": "openLink", "name": "Open link" }, { "key": "openTab", "name": "Open link in new tab" },
                       { "key": "outside", "name": "Open link in your browser" },
                       { "key": "copyLink", "name": "Copy link" })
        if (picture !== "")
            items.push({ "key": "openPicture", "name": "Open picture" }, { "key": "copyPicture", "name": "Copy picture" })
        if (request.isContentEditable) {
            if (items.length > 0)
                items.push({ "rule": "" })
            items.push({ "key": "undo", "name": "Undo", "keys": "Ctrl Z", "off": !(flags & ContextMenuRequest.CanUndo) },
                       { "key": "cut", "name": "Cut", "keys": "Ctrl X", "off": !(flags & ContextMenuRequest.CanCut) },
                       { "key": "copy", "name": "Copy", "keys": "Ctrl C", "off": !(flags & ContextMenuRequest.CanCopy) },
                       { "key": "paste", "name": "Paste", "keys": "Ctrl V", "off": !(flags & ContextMenuRequest.CanPaste) },
                       { "key": "selectAll", "name": "Select all", "keys": "Ctrl A", "off": !(flags & ContextMenuRequest.CanSelectAll) })
        } else if (link === "" && picture === "") {
            // Plain words on the page: copy what is chosen, and choose everything.
            if (items.length > 0)
                items.push({ "rule": "" })
            if (request.selectedText !== "")
                items.push({ "key": "copy", "name": "Copy", "keys": "Ctrl C" })
            items.push({ "key": "selectAll", "name": "Select all", "keys": "Ctrl A" })
        } else if (request.selectedText !== "") {
            if (items.length > 0)
                items.push({ "rule": "" })
            items.push({ "key": "copy", "name": "Copy", "keys": "Ctrl C" })
        }
        if (items.length > 0)
            items.push({ "rule": "" })
        items.push({ "key": "back", "name": "Back", "keys": "Alt Left", "off": !web.canGoBack },
                   { "key": "forward", "name": "Forward", "keys": "Alt Right", "off": !web.canGoForward },
                   { "key": "reload", "name": "Reload", "keys": "F5", "off": blank },
                   { "rule": "" },
                   { "key": "print", "name": "Print", "keys": "Ctrl P", "off": blank },
                   { "key": "pdf", "name": "Save as PDF", "off": blank },
                   { "key": "source", "name": "View page source", "keys": "Ctrl U", "off": !canViewSource },
                   { "key": "inspect", "name": "Inspect", "keys": "F12", "off": blank })
        menuAsked = { "link": link, "picture": picture }
        return { "x": web.x + request.position.x, "y": web.y + request.position.y, "link": link, "items": items }
    }
    // One of the panel's own fields (the address, a question's answer) asks for the window's menu: it goes the way
    // the page's menu does, and what is chosen comes back to that field, with the keyboard.
    property Item menuField: null
    function fieldMenu(asker, asked) {
        // (Before the window is asked: a menu it refuses closes at once, and that close finds the asker.)
        menuField = asker
        var at = asker.mapToItem(page, asked.x, asked.y)
        page.said("menu", JSON.stringify({ "x": at.x, "y": at.y, "link": "", "items": asked.items }))
    }
    // Give the keyboard back to a field that asked for the menu, once the window has given it to the page.
    function fieldBack(asker) {
        Qt.callLater(() => {
            asker.input.forceActiveFocus()
            asker.menuOpen = false
        })
    }
    // The menu closed with nothing chosen (Escape, a press outside, the desktop took it away): a field that asked
    // gets the keyboard back and lets go of the menu.
    function menuClosed(serial) {
        // A menu for a list of the page says which list; one that is not the list asked for last was closed
        // when the next was asked for, and that list was let go then.
        if (serial !== null && serial !== undefined) {
            if (selectOpen && selectAsk && serial === selectAsk.serial)
                finishSelect(-1)
            return
        }
        if (menuField === null)
            return
        var asker = menuField
        menuField = null
        fieldBack(asker)
    }
    function menuChosen(key) {
        if (selectOpen) {
            finishSelect(parseInt(key))
            return
        }
        if (menuField !== null) {
            var asker = menuField
            menuField = null
            asker.menuChosen(key)
            fieldBack(asker)
            return
        }
        var asked = menuAsked || { "link": "", "picture": "" }
        if (key === "openLink")
            web.url = asked.link
        else if (key === "openTab")
            // (As in other browsers, a tab opened from the menu is behind this one.)
            page.said("tab", JSON.stringify({ "url": asked.link, "background": true }))
        else if (key === "openPicture")
            web.url = asked.picture
        else if (key === "copyLink")
            web.triggerWebAction(WebEngineView.CopyLinkToClipboard)
        else if (key === "copyPicture")
            web.triggerWebAction(WebEngineView.CopyImageToClipboard)
        else if (key === "undo")
            web.triggerWebAction(WebEngineView.Undo)
        else if (key === "cut")
            web.triggerWebAction(WebEngineView.Cut)
        else if (key === "copy")
            web.triggerWebAction(WebEngineView.Copy)
        else if (key === "paste")
            web.triggerWebAction(WebEngineView.Paste)
        else if (key === "selectAll")
            web.triggerWebAction(WebEngineView.SelectAll)
        else if (key === "back")
            web.goBack()
        else if (key === "forward")
            web.goForward()
        else if (key === "reload")
            web.reload()
        else if (key === "print")
            printPage()
        else if (key === "pdf")
            savePdf()
        else if (key === "source")
            viewSource()
        else if (key === "inspect")
            inspect(true)
    }

    // The inspector: F12 and Ctrl+Shift+I open the browser's web inspector for this page in a window of its own (the
    // window makes it, see SessionView.qml's `openDevTools`), and "Inspect" in the page's menu opens it on the thing that
    // was pressed. A Browser with no page has nothing to inspect. `webView` is the page's view, which the inspector is
    // told to inspect. `inspected` counts how often the browser was asked to inspect the pressed thing, for a check.
    readonly property var webView: web
    property int inspected: 0
    function inspect(element) {
        if (blank)
            return
        page.said("devtools", element ? "element" : "open")
    }
    // The inspector is open (the window made it): inspect what was pressed in the page's menu. The browser takes this
    // only once the inspector is attached to the page.
    function inspectPressed() {
        web.triggerWebAction(WebEngineView.InspectElement)
        inspected += 1
    }

    // View source: the page's source (a `view-source:` address) opens in a new tab beside this one, which comes forward.
    // A page that is itself a source has none to show, and a Browser with no page has nothing.
    readonly property bool canViewSource: !blank && address.indexOf("view-source:") !== 0
    function viewSource() {
        if (!canViewSource)
            return
        page.said("tab", JSON.stringify({ "url": "view-source:" + address, "background": false, "source": true, "label": web.title !== "" ? web.title : host }))
    }

    // New tabs. A link or a script that asks for a new tab or window opens a Browser tab in the same column, and this page
    // stays as it is. The window makes the tab (`said("tab", {url, background})`). A request made for a background tab
    // (a middle press, Ctrl and a press) does not take the column; every other (target="_blank", window.open, Shift and
    // a press, a pop-up) comes forward. A script that opens a window with no address of its own (to write into it) and
    // one nobody asked for (no press or key behind it: a pop-up that opens itself) open nothing.
    // `tab` is true for a page that is one of those tabs, and not the Browser's first one: it does not go full screen (it
    // has no full screen window to go to). Claude sees and drives it as it does the first.
    property bool tab: false
    // What the last script a check ran in the page answered.
    property string evaluated: ""
    function newTab(request) {
        var target = request.requestedUrl.toString()
        if (target === "" || target === "about:blank" || !request.userInitiated)
            return
        page.said("tab", JSON.stringify({ "url": target, "background": request.destination === WebEngineNewWindowRequest.InNewBackgroundTab }))
    }
    // Print: the window shows the desktop's own print dialog (see SessionView.qml's `printAsk`) and, when the person has
    // chosen there, tells this page where to write a PDF and for which paper (`told("printFor", ...)`); the browser
    // writes the file, this page says it is written (`said("printed", ...)`), and the window hands it to the desktop to
    // print. The foot then says where the page went (`told("printSaid", ...)`). "Save as PDF", and Print on a desktop
    // with no print service, save the PDF in the person's Downloads folder the way a download is, under the page's
    // title and a name no file there has: the window picks the name (it can see the folder; see `printTo` there) and
    // hands it back with `told("printTo", path)`.
    function printPage() {
        if (blank)
            return
        page.said("print", JSON.stringify({ "folder": String(web.profile.downloadPath), "title": web.title !== "" ? web.title : host }))
    }
    function savePdf() {
        if (blank)
            return
        page.said("pdf", JSON.stringify({ "folder": String(web.profile.downloadPath), "title": web.title !== "" ? web.title : host }))
    }
    function printWrite(path) {
        web.printToPdf(path)
    }
    // The file being written for the desktop to print ("" when none is).
    property string printing: ""
    function printFor(asked) {
        printing = asked.path
        web.printToPdf(asked.path, asked.paper, asked.landscape ? WebEngineView.Landscape : WebEngineView.Portrait)
    }
    // The browser's answer: the file is there (or it is not).
    function printed(path, success) {
        if (printing !== "" && String(path) === printing) {
            printing = ""
            return page.said("printed", JSON.stringify({ "path": String(path), "success": success }))
        }
        var parts = String(path).split("/")
        var name = parts[parts.length - 1]
        saidDownload = success ? "Saved " + name + " to " + (parts.length > 1 ? parts[parts.length - 2] : "") : "Could not print " + name
        downloadRest.restart()
    }

    // The page's drop-down lists (`<select>`) are drawn by the window's own menu, not by the browser's pop-up (see
    // PageSelect.qml for why). A script in every frame of the page (`selectWatcher`) tells this page when one is
    // pressed or opened by its keys, in a console message that carries `selectToken`: a random word made for this panel
    // that only the script and this page know, so a page's own console messages cannot pass for the script's.
    readonly property string selectToken: {
        var word = ""
        for (var i = 0; i < 4; i++)
            word += Math.floor(Math.random() * 0x100000000).toString(36)
        return word
    }
    // Whether the menu is open for a list of the page.
    property bool selectOpen: false
    // The last list the page asked for ({x, y, w, h, selected, options} in the page's own pixels), for a check.
    property var selectAsk: null
    // A message the page's scripts printed to the console. True when it was the watcher's and was dealt with here.
    function heard(message) {
        var lead = PageSelect.lead(selectToken)
        if (message.indexOf(lead) !== 0)
            return false
        var ask = null
        try {
            ask = JSON.parse(message.slice(lead.length))
        } catch (e) {
            return true
        }
        if (ask && Array.isArray(ask.options))
            openSelect(ask)
        return true
    }
    // The window's menu under the list: its left edge on the list's, its top at the list's foot, as wide as the list at
    // the least, with the keys on the option now chosen. The page's pixels are this panel's at the view's zoom.
    function openSelect(ask) {
        var rows = []
        var start = -1
        for (var i = 0; i < ask.options.length; i++) {
            var option = ask.options[i]
            if (option.heading !== undefined) {
                rows.push({ "heading": String(option.heading) })
                continue
            }
            if (option.i === ask.selected)
                start = rows.length
            rows.push({ "key": String(option.i), "name": String(option.label), "off": !!option.off, "inset": !!option.inset })
        }
        var zoom = web.zoomFactor
        menuField = null
        if (selectOpen)
            finishSelect(-1)
        selectAsk = ask
        selectOpen = true
        page.said("menu", JSON.stringify({ "x": web.x + Number(ask.x) * zoom, "y": web.y + (Number(ask.y) + Number(ask.h)) * zoom, "link": "", "items": rows, "serial": String(ask.serial),
                                          "minWidth": Number(ask.w) * zoom, "start": start, "choosing": true }))
        // (A menu the window refused has closed already, and `menuClosed` has let the list go.)
    }
    // The menu is done: put the choice into the page (-1: none) and give the keyboard back to it.
    function finishSelect(index) {
        selectOpen = false
        web.runJavaScript(PageSelect.finish(index, selectAsk ? selectAsk.serial : ""), WebEngineScript.ApplicationWorld)
        web.forceActiveFocus()
    }

    // The question the page is asking, or null; its kind ("alert", "confirm", "prompt", "leave") and words.
    property var asking: null
    readonly property string askKind: asking === null ? "" : asking.type === JavaScriptDialogRequest.DialogTypeAlert ? "alert"
        : asking.type === JavaScriptDialogRequest.DialogTypeConfirm ? "confirm" : asking.type === JavaScriptDialogRequest.DialogTypePrompt ? "prompt" : "leave"
    // Who asks, as the card names it: the site of the page (or of the frame) whose script asked, "This file" for a file.
    readonly property string askWho: asking === null ? "" : PageSites.nameOf(asking.securityOrigin.toString())
    readonly property var askFacts: asking === null ? null : { "kind": askKind, "message": asking.message, "answer": answerField.text, "selected": answerField.selected,
                                                               "who": page.askWho, "heading": askCard.heading.text }
    function ask(request) {
        asking = request
        answerField.text = request.defaultText
        if (askKind === "prompt") {
            answerField.takeKeys()
            // The page's own words are chosen, so what is typed replaces them.
            Qt.callLater(answerField.input.selectAll)
        } else
            askCard.takeKeys()
    }
    function answer(yes) {
        var request = asking, words = askKind === "prompt" ? answerField.text : ""
        asking = null
        if (request === null)
            return
        if (yes)
            request.dialogAccept(words)
        else
            request.dialogReject()
        web.forceActiveFocus()
    }

    // What the window tells this page (through the panel's `tell`).
    function told(what, value) {
        if (what === "menu") {
            menuChosen(value)
            return true
        }
        if (what === "inspect") {
            inspectPressed()
            return true
        }
        if (what === "eval") {
            // (For a check: script run in the page, its answer kept in `evaluated`.)
            evaluated = ""
            web.runJavaScript(String(value), WebEngineScript.ApplicationWorld, function(answer) { page.evaluated = String(answer) })
            return true
        }
        if (what === "tab") {
            // The window says this page is a tab of its own (see `tab`).
            tab = value
            return true
        }
        if (what === "printTo") {
            printWrite(value)
            return true
        }
        if (what === "printFor") {
            printFor(JSON.parse(value))
            return true
        }
        if (what === "printSaid") {
            saidDownload = String(value)
            downloadRest.restart()
            return true
        }
        if (what === "menuClosed") {
            menuClosed(value)
            return true
        }
        if (what === "files") {
            filesChosen(value)
            return true
        }
        if (what === "claudePointer") {
            claudeMoved(value)
        } else if (what === "claudeLeft") {
            // (Claude's tools are on another tab now.)
            claudeShown = false
        } else if (what === "listener") {
            listener = value
            if (!value)
                pointing = false
        } else if (what === "pointing") {
            pointing = value && listener
        } else if (what === "address") {
            // The keyboard goes to the address field (a Browser opened with no page yet).
            if (blank)
                field.text = ""
            field.takeKeys()
            return true
        } else if (what === "leaveFull") {
            web.triggerWebAction(WebEngineView.ExitFullScreen)
            full = false
        } else if (what === "zoom") {
            // (For a check: the page at another zoom, which the drop-down lists' menus must follow.)
            web.zoomFactor = value
        } else if (what === "pointAt") {
            pointAt(value[0], value[1])
        } else if (what === "note") {
            sendNote(value)
        } else if (what === "buttons") {
            // (For a check: the middle of each toolbar button, in the panel's pixels, for a press with the pointer.)
            var centers = {}
            var named = { "back": backButton, "forward": forwardButton, "reload": reloadButton, "pointer": pointer, "outside": after, "address": field,
                          "findNext": findBar.nextButton, "findPrevious": findBar.previousButton, "findClose": findBar.closeButton,
                          "permissionAllow": permissionCard.yesButton, "permissionBlock": permissionCard.noButton, "questionYes": askCard.yesButton, "questionNo": askCard.noButton,
                          "colorOk": colorCard.yesButton, "colorCancel": colorCard.noButton }
            var swatchNumber = 0
            for (var each = 0; each < swatchRow.children.length; each++)
                if (swatchRow.children[each].modelData !== undefined)
                    named["swatch" + swatchNumber++] = swatchRow.children[each]
            for (var name in named) {
                var at = named[name].mapToItem(page, named[name].width / 2, named[name].height / 2)
                centers[name] = { "x": at.x, "y": at.y, "enabled": named[name].enabled }
            }
            return centers
        } else if (what === "facts") {
            return { title: web.title, claude: { at: claudeAt, on: claudeOn, shown: claudeShown, foot: foot.news, size: foot.note },
                     listener: listener, pointing: pointing, pointed: pointed, noteSent: noteSent, noteText: noteText,
                     noteShown: note.visible, noteAt: [note.x, note.y], pinAt: [pin.x, pin.y, pin.width, pin.height],
                     tab: tab, evaluated: evaluated, inspected: inspected, full: full, webSize: [web.width, web.height], webAt: [web.x, web.y], zoom: web.zoomFactor, zoomShown: zoomShown, footNote: foot.note, site: site, said: saidDownload,
                     color: { asking: coloring !== null, who: colorCard.heading.text, text: colorField.text, held: colorHeld, wrong: colorWrong, swatches: swatches.length, keys: colorField.editing, selected: colorField.selected, previewColor: String(colorPreview.color), swatchBox: swatchRow.height },
                     permission: { asking: permissionAsking !== null, who: permissionCard.heading.text, words: permissionCard.message, waiting: permissionWaiting.length, held: PageSites.answers, yes: permissionCard.yes, no: permissionCard.no, keys: permissionCard.card.activeFocus },
                     find: { open: findBar.open, text: findBar.text, selected: findBar.field.selected, matches: findBar.matches, active: findBar.active, count: findBar.count, editing: findBar.field.editing, height: findBar.height, webAt: web.y, pageKeys: web.activeFocus }, selectOpen: selectOpen, selectAsk: selectAsk, pageSize: [page.width, page.height], toolShown: tool.visible, footShown: foot.visible,
                     fullNoteShown: fullNote.visible, fullNoteSeen: fullNoteSeen, engineFull: engineFull, filing: filing !== null, loading: web.loading, address: address,
                     back: web.canGoBack, forward: web.canGoForward }
        }
        return null
    }
    onPointingChanged: letGo()
    function letGo() {
        pointed = null
        noteSent = false
        noteText = ""
    }

    // Find what is at a place on the page, in the page's own code, away from the page's scripts. The answer is
    // the thing a person would name: the button or link a word sits in, not the word's own wrapper.
    readonly property string finder: "(function(x, y) {"
        + "var el = document.elementFromPoint(x, y); if (!el) return '';"
        + "el = el.closest('a[href],button,input,select,textarea,summary,label,[role=button],[role=link],[role=tab],[role=menuitem],[role=checkbox]') || el;"
        + "var tag = el.localName, role = el.getAttribute('role') || '';"
        + "var kinds = {a: 'link', button: 'button', input: 'field', select: 'field', textarea: 'field', img: 'picture', svg: 'picture', video: 'video', canvas: 'canvas', li: 'list item', p: 'paragraph', label: 'label', h1: 'heading', h2: 'heading', h3: 'heading', h4: 'heading', h5: 'heading', h6: 'heading'};"
        + "var kind = role === 'button' || role === 'link' || role === 'tab' ? role : kinds[tag] || '<' + tag + '> element';"
        + "if (tag === 'input' && /^(button|submit|reset)$/.test(el.type)) kind = 'button';"
        + "var text = el.getAttribute('aria-label') || el.getAttribute('alt') || (kind === 'field' ? el.getAttribute('placeholder') || el.getAttribute('name') || '' : el.innerText || el.value || '') || el.getAttribute('title') || '';"
        + "text = String(text).replace(/\\s+/g, ' ').trim(); if (text.length > 80) text = text.slice(0, 77) + '...';"
        + "var one = function(s) { try { return document.querySelectorAll(s).length === 1; } catch (e) { return false; } };"
        + "var parts = [];"
        + "for (var n = el; n && n.nodeType === 1 && n !== document.documentElement; n = n.parentElement) {"
        + "  if (n.id && one('#' + CSS.escape(n.id))) { parts.unshift('#' + CSS.escape(n.id)); break; }"
        + "  var s = n.localName + Array.from(n.classList).slice(0, 2).map(function(c) { return '.' + CSS.escape(c); }).join('');"
        + "  var same = n.parentElement ? Array.from(n.parentElement.children).filter(function(c) { return c.localName === n.localName; }) : [];"
        + "  if (same.length > 1) s += ':nth-of-type(' + (same.indexOf(n) + 1) + ')';"
        + "  parts.unshift(s); if (one(parts.join(' > '))) break;"
        + "}"
        + "var r = el.getBoundingClientRect(), round = parseFloat(getComputedStyle(el).borderTopLeftRadius) || 0;"
        + "return JSON.stringify({kind: kind, text: text, selector: parts.join(' > '), x: r.left, y: r.top, w: r.width, h: r.height, round: round});"
        + "})"
    function pointAt(x, y) {
        if (!pointing)
            return
        web.runJavaScript(finder + "(" + Number(x) + "," + Number(y) + ")", WebEngineScript.ApplicationWorld, function(found) {
            if (!found || !page.pointing)
                return
            page.noteSent = false
            page.noteText = ""
            page.pointed = JSON.parse(found)
            note.begin()
        })
    }
    // The pointed thing in words, as Claude is told it.
    function pointedWords() {
        var p = pointed
        var what = "the " + p.kind + (p.text !== "" ? " \"" + p.text + "\"" : "")
        return "I pointed at " + what + " in the Browser panel (page " + address + ", selector " + p.selector + ")."
    }
    function sendNote(text) {
        if (pointed === null || noteSent || !listener)
            return
        noteText = text
        noteSent = true
        page.said("pointed", pointedWords() + (text !== "" ? " " + text : ""))
    }

    // The address, split as the mock draws it: the host in full ink and the rest quieter.
    readonly property string address: web.url.toString()
    readonly property var parts: /^[a-z][a-z0-9+.-]*:\/\/([^\/?#]*)(.*)$/i.exec(address)
    readonly property string host: parts ? parts[1] : address
    readonly property string rest: parts ? (parts[2] || "/") : ""
    // The page's title, and what the field is doing, for the window's checks.
    readonly property string title: web.title
    readonly property bool editing: field.editing
    readonly property string fieldText: field.text
    // For a check: how often the address field's cursor has blinked, and the desktop's blink time.
    readonly property int caretTurns: field.caretTurns
    readonly property string fieldSelected: field.selected
    // The address field is keeping its selection for a menu that is open (see `LineField.menuOpen`).
    readonly property bool fieldMenuOpen: field.menuOpen
    readonly property int caretFlash: Application.styleHints.cursorFlashTime
    readonly property string chosen: field.input.selectedText
    property bool refused: false
    // The last address the field took the page to.
    property string went: ""

    onAddressChanged: if (address !== "") said("url", address)
    // The tab's name follows the page's title (see SessionView.qml).
    onTitleChanged: said("title", title)

    // No page yet: a Browser the person opened from the plus.
    readonly property bool blank: address === "about:blank" || address === ""
    function plain(text) {
        return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }

    // What a person typed, as an address to go to, or "" when it is not one. An address with its scheme goes as it
    // is. Without one: `localhost` and an address with a port get http://, and anything with a dot in a host name
    // gets https://. Anything else is not searched for: it is not an address.
    function normalized(typed) {
        var text = String(typed).trim()
        if (text === "" || /\s/.test(text))
            return ""
        if (/^[a-z][a-z0-9+.-]*:\/\//i.test(text))
            return /^(https?|file):\/\/./i.test(text) ? text : ""
        if (/^localhost(:\d+)?([\/?#]|$)/i.test(text) || /^[^\/?#:]+:\d+([\/?#]|$)/.test(text))
            return "http://" + text
        if (/^([^\/?#:.]+\.)+[^\/?#:.]+([\/?#]|$)/.test(text))
            return "https://" + text
        return ""
    }
    // Enter in the address field goes there. With Ctrl, a bare name is a .com address ("example" goes to
    // www.example.com), as in Chrome and Firefox; with Alt, the address opens in a new tab that comes forward, and this
    // page stays.
    function go(typed, modifiers) {
        var text = String(typed).trim()
        if ((modifiers & Qt.ControlModifier) && /^[a-z0-9-]+$/i.test(text))
            text = "www." + text + ".com"
        var target = normalized(text)
        refused = target === ""
        if (refused)
            return
        if (modifiers & Qt.AltModifier) {
            said("tab", JSON.stringify({ "url": target, "background": false }))
            web.forceActiveFocus()
            return
        }
        went = target
        web.url = target
        web.forceActiveFocus()
    }
    // Back, forward and reload, from the toolbar and from the keys the page's menu names (a field of the panel that has
    // the keyboard gives it back to the page).
    // The keyboard to the address field with the whole address chosen, so typing replaces it.
    function focusAddress() {
        field.takeKeys()
        field.input.selectAll()
    }
    // Save the page into the person's Downloads folder, as one file (MHTML) under the page's title, as a download is
    // saved (see `downloadAsked`): the foot says where it went.
    function savePage() {
        if (blank)
            return
        web.triggerWebAction(WebEngineView.SavePage)
    }
    // F11: the Browser's first tab goes full screen, or leaves it.
    function toggleFull() {
        if (tab)
            return
        if (full) {
            if (engineFull)
                web.triggerWebAction(WebEngineView.ExitFullScreen)
            engineFull = false
            full = false
            said("full", "off")
        } else {
            full = true
            said("full", "on")
        }
    }
    function goBack() {
        web.goBack()
        leave()
    }
    function goForward() {
        web.goForward()
        leave()
    }
    function reload(skipCache) {
        // (A Browser with no page has nothing to reload.)
        if (blank)
            return
        if (skipCache)
            web.reloadAndBypassCache()
        else
            web.reload()
        leave()
    }
    // A key pressed while the page or the panel's own field has the keyboard: true when it was one of the page's own
    // (the browser's keys are not the page's to see). Reload is F5 and Ctrl+R (Ctrl+Shift+R, Ctrl+F5 and Shift+F5 too
    // skip what the browser kept), back and forward are Alt+Left and Alt+Right.
    function pageKey(event) {
        // (A question the page asks has the keyboard to itself.)
        if (asking !== null)
            return false
        var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
        var alt = (event.modifiers & Qt.AltModifier) !== 0
        var shift = (event.modifiers & Qt.ShiftModifier) !== 0
        // F6 goes to the address field, as in Chrome and Firefox; from the address field, and with Shift (backward) or Ctrl,
        // it leaves the Browser for the next region of the window: Tab is the page's own here.
        if (event.key === Qt.Key_F6 && !alt && !event.isAutoRepeat) {
            if (!ctrl && !shift && !field.input.activeFocus)
                focusAddress()
            else
                said("region", String(event.modifiers))
            return true
        }
        // The address field: Ctrl+L and Alt+D, the whole address chosen.
        if ((ctrl && !alt && !shift && event.key === Qt.Key_L) || (alt && !ctrl && !shift && event.key === Qt.Key_D)) {
            focusAddress()
            return true
        }
        // Save the page: Ctrl+S.
        if (ctrl && !alt && !shift && event.key === Qt.Key_S) {
            savePage()
            return true
        }
        // Full screen: F11, in the Browser's first tab (a tab has no full screen window to go to).
        if (event.key === Qt.Key_F11 && event.modifiers === Qt.NoModifier && !event.isAutoRepeat) {
            toggleFull()
            return true
        }
        // The tabs the page leaves to the Browser: Ctrl+1 to Ctrl+8 pick a tab and Ctrl+9 the last (Alt+1 to Alt+9 too, as
        // Chrome and Firefox have them on Linux); Ctrl+Shift+PgUp and Ctrl+Shift+PgDown move this tab along the bar.
        // (Close, new, reopen and the next and previous tab are kept by the window before the page sees them: see
        // Main.qml.)
        if (ctrl !== alt && !shift && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            said("tabKey", JSON.stringify({ "action": "pick", "n": event.key - Qt.Key_0 }))
            return true
        }
        if (ctrl && shift && !alt && (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown)) {
            said("tabKey", JSON.stringify({ "action": "move", "n": event.key === Qt.Key_PageDown ? 1 : -1 }))
            return true
        }
        if (event.key === Qt.Key_F5 && !alt) {
            reload(ctrl || shift)
            return true
        }
        if (event.key === Qt.Key_R && ctrl && !alt) {
            reload(shift)
            return true
        }
        if (event.key === Qt.Key_Left && alt && !ctrl && !shift) {
            goBack()
            return true
        }
        if (event.key === Qt.Key_Right && alt && !ctrl && !shift) {
            goForward()
            return true
        }
        // Zoom: Ctrl+plus (Ctrl+= is the same key without Shift), Ctrl+minus and Ctrl+0.
        if (ctrl && !alt && (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal)) {
            zoomStep(1)
            return true
        }
        if (ctrl && !alt && (event.key === Qt.Key_Minus || event.key === Qt.Key_Underscore)) {
            zoomStep(-1)
            return true
        }
        if (ctrl && !alt && !shift && event.key === Qt.Key_0) {
            zoomTo(1)
            return true
        }
        // Print: Ctrl+P. View source: Ctrl+U.
        if (ctrl && !alt && !shift && event.key === Qt.Key_P) {
            printPage()
            return true
        }
        if (ctrl && !alt && !shift && event.key === Qt.Key_U) {
            viewSource()
            return true
        }
        // The inspector: F12 and Ctrl+Shift+I.
        if ((event.key === Qt.Key_F12 && !ctrl && !alt && !shift) || (ctrl && shift && !alt && event.key === Qt.Key_I)) {
            inspect(false)
            return true
        }
        // Find in the page: Ctrl+F opens the bar; F3 and Ctrl+G (with Shift, backward) go on to the next place.
        if (ctrl && !alt && !shift && event.key === Qt.Key_F) {
            openFind()
            return true
        }
        if (findBar.open && !alt && (event.key === Qt.Key_F3 || (ctrl && event.key === Qt.Key_G))) {
            findIn(findBar.text, shift)
            return true
        }
        return false
    }

    // The file input: the browser asks for files (one, several, a folder, or a name to save under) and the window opens its
    // own chooser (FileChooser.qml; it is a window of its own, so the shell asks, as for a menu). What the person chose
    // comes back through `told("files", paths)`: an empty list is a no, and the page is told so. A page that goes (a new page
    // loads) takes the question with it.
    property var filing: null
    function askFiles(request) {
        // A question still open is turned down first (the chooser closes with nothing chosen and tells nobody).
        filesCancel()
        filing = request
        var kinds = FileDialogRequest
        var mode = request.mode === kinds.FileModeOpenMultiple ? "multiple" : request.mode === kinds.FileModeUploadFolder ? "folder"
                 : request.mode === kinds.FileModeSave ? "save" : "open"
        said("files", JSON.stringify({ "mode": mode, "accept": request.acceptedMimeTypes, "name": request.defaultFileName }))
    }
    function filesChosen(paths) {
        var request = filing
        if (request === null)
            return
        filing = null
        if (paths && paths.length > 0)
            request.dialogAccept(paths)
        else
            request.dialogReject()
        web.forceActiveFocus()
    }
    function filesCancel() {
        var request = filing
        if (request === null)
            return
        filing = null
        request.dialogReject()
        said("filesCancel", "")
    }

    // The color input: the browser asks for a color, and a card over the page takes the answer (Qt's own dialog is a window
    // of the toolkit's, unstyled, and what it chose never reached the page). It shows the color now held, a field for a hex
    // value (the keyboard is there, its words chosen), a row of a dozen swatches, OK and Cancel. What is chosen goes to
    // the page, which gets `input` and `change` as for any choice.
    property var coloring: null
    // The color held, as "#rrggbb" ("" while the field holds words that are no color).
    readonly property string colorHeld: colorParse(colorField.text)
    // A dozen colors to choose from: data, not part of the app's own look.
    readonly property var swatches: ["#000000", "#ffffff", "#ef4444", "#f97316", "#eab308", "#22c55e", "#14b8a6", "#3b82f6", "#6366f1", "#a855f7", "#ec4899", "#6b7280"]
    // A hex color as "#rrggbb": three or six digits, with or without the "#"; "" for anything else.
    function colorParse(text) {
        var found = /^#?([0-9a-f]{3}|[0-9a-f]{6})$/i.exec(String(text).trim())
        if (!found)
            return ""
        var digits = found[1].toLowerCase()
        if (digits.length === 3)
            digits = digits[0] + digits[0] + digits[1] + digits[1] + digits[2] + digits[2]
        return "#" + digits
    }
    function pickColor(request) {
        if (coloring !== null)
            coloring.dialogReject()
        coloring = request
        colorField.text = String(request.color).toLowerCase()
        colorWrong = false
        colorField.takeKeys()
        Qt.callLater(colorField.input.selectAll)
    }
    // The field is marked when OK is pressed with words in it that are no color.
    property bool colorWrong: false
    function colorSet(color) {
        colorField.text = color
        colorWrong = false
    }
    function colorOk() {
        var request = coloring
        if (request === null)
            return
        if (colorHeld === "") {
            colorWrong = true
            return
        }
        coloring = null
        request.dialogAccept(colorHeld)
        web.forceActiveFocus()
    }
    function colorCancel() {
        var request = coloring
        if (request === null)
            return
        coloring = null
        request.dialogReject()
        web.forceActiveFocus()
    }

    // A site's request to use something of the computer (its camera, its place, the clipboard): a card over the page asks
    // the person, with the site's name and what it wants in plain words, Allow and Block. The answer holds for that site
    // (its origin) and that kind of request while the app runs, for every Browser panel (see PageSites.qml), and is not
    // kept after. One request is asked at a time, the rest wait their turn. A page that goes (a new page loads) takes its
    // requests with it, and the card closes.
    // Not asked, and blocked: notifications (the panel has no way to show a page's notices), sharing the screen (no way to
    // choose what is shared) and anything the engine cannot name.
    property var permissionAsking: null
    property var permissionWaiting: []
    // Which kind of request is which, in the words that finish "<site> wants to".
    function permissionWords(permission) {
        var kinds = WebEnginePermission.PermissionType
        switch (permission.permissionType) {
        case kinds.MediaAudioCapture: return "Use your microphone"
        case kinds.MediaVideoCapture: return "Use your camera"
        case kinds.MediaAudioVideoCapture: return "Use your camera and microphone"
        case kinds.MouseLock: return "Hide your pointer and take over the pointer's movement"
        case kinds.Geolocation: return "Know where you are"
        case kinds.ClipboardReadWrite: return "Read what you have copied"
        case kinds.LocalFontsAccess: return "See the fonts installed on this computer"
        }
        return ""
    }
    function permissionAsked(permission) {
        // (Blocked without asking: a kind there are no words for, which is also what notifications and sharing the screen are.)
        if (permissionWords(permission) === "") {
            permission.deny()
            return
        }
        permissionWaiting = permissionWaiting.concat([permission])
        permissionNext()
    }
    // The next request in line is answered from what the person said before, or asked about now.
    function permissionNext() {
        while (permissionAsking === null && permissionWaiting.length > 0) {
            var permission = permissionWaiting[0]
            permissionWaiting = permissionWaiting.slice(1)
            var held = PageSites.answerFor(PageSites.originOf(permission.origin.toString()), permission.permissionType)
            if (held === true)
                permission.grant()
            else if (held === false)
                permission.deny()
            else
                permissionAsking = permission
        }
        if (permissionAsking !== null)
            permissionCard.takeKeys()
    }
    function permissionAnswer(allowed) {
        var permission = permissionAsking
        permissionAsking = null
        if (permission === null)
            return
        PageSites.answer(PageSites.originOf(permission.origin.toString()), permission.permissionType, allowed)
        if (allowed)
            permission.grant()
        else
            permission.deny()
        if (permissionWaiting.length > 0)
            permissionNext()
        else
            web.forceActiveFocus()
    }
    // The page the requests came from is gone: they are answered no, and the card goes.
    function permissionsWithdrawn() {
        var all = permissionWaiting.slice()
        if (permissionAsking !== null)
            all.push(permissionAsking)
        permissionAsking = null
        permissionWaiting = []
        for (var i = 0; i < all.length; i++)
            all[i].deny()
    }

    // Downloads: a link or a script that saves a file is taken and saved into the person's own Downloads folder (the
    // desktop's own place for it; the engine gives the file a name no file there has, so nothing is written over), and
    // the panel's foot says where it went, or in plain words why it did not. Every Browser panel hears the profile's
    // downloads, so each takes only those of its own page.
    property string saidDownload: ""
    Timer { id: downloadRest; interval: 8000; onTriggered: page.saidDownload = "" }
    function downloadWhy(download) {
        var reason = download.interruptReason
        if (reason === WebEngineDownloadRequest.FileAccessDenied)
            return "the folder does not allow new files"
        if (reason === WebEngineDownloadRequest.FileNoSpace)
            return "there is no room on the disk"
        if (reason === WebEngineDownloadRequest.FileNameTooLong)
            return "the file's name is too long"
        if (reason === WebEngineDownloadRequest.FileTooLarge)
            return "the file is too large for the disk"
        if (reason === WebEngineDownloadRequest.UserCanceled)
            return "the download was cancelled"
        if (reason >= WebEngineDownloadRequest.NetworkFailed && reason <= WebEngineDownloadRequest.NetworkInvalidRequest)
            return "the connection failed"
        if (reason === WebEngineDownloadRequest.ServerUnauthorized || reason === WebEngineDownloadRequest.ServerForbidden)
            return "the site did not allow the download"
        if (reason >= WebEngineDownloadRequest.ServerFailed && reason <= WebEngineDownloadRequest.ServerUnreachable)
            return "the site could not send the file"
        return String(download.interruptReasonString).toLowerCase()
    }
    function downloadChanged(download) {
        if (download.state === WebEngineDownloadRequest.DownloadCompleted) {
            var parts = String(download.downloadDirectory).replace(/\/+$/, "").split("/")
            saidDownload = "Saved " + download.downloadFileName + " to " + parts[parts.length - 1]
        } else if (download.state === WebEngineDownloadRequest.DownloadInterrupted || download.state === WebEngineDownloadRequest.DownloadCancelled) {
            saidDownload = "Could not save " + download.downloadFileName + ": " + downloadWhy(download)
        } else {
            return
        }
        downloadRest.restart()
    }
    function downloadAsked(download) {
        if (download.view !== web)
            return
        download.stateChanged.connect(() => page.downloadChanged(download))
        // The page itself (Ctrl+S): one file, the page and what it shows together.
        if (download.isSavePageDownload)
            download.savePageFormat = WebEngineDownloadRequest.MimeHtmlSaveFormat
        download.accept()
    }
    Connections {
        target: web.profile
        function onDownloadRequested(download) { page.downloadAsked(download) }
    }

    // Find in the page, with the browser's own search (`findText`): the bar says what to look for, and the browser answers
    // with how many places hold it and which is the one chosen (`findTextFinished`).
    function openFind() {
        if (!blank)
            findBar.begin()
    }
    function findIn(words, backward) {
        if (words === "") {
            web.findText("")
            findBar.matches = 0
            findBar.active = 0
            return
        }
        web.findText(words, backward ? WebEngineView.FindBackward : 0)
    }
    // The bar goes, the marks go with it, and the keyboard is the page's.
    function closeFind() {
        findBar.end()
        web.forceActiveFocus()
    }

    // Zoom, in the browser's steps (25 to 500 percent). The person's choice is kept for the site, so its other pages and
    // a reload show it too, until the app ends (see PageSites.qml). The level shows in the panel's foot for a moment.
    readonly property string site: PageSites.siteOf(address)
    property bool zoomShown: false
    function zoomTo(factor) {
        web.zoomFactor = Math.max(0.25, Math.min(5, factor))
        PageSites.setZoom(site, web.zoomFactor)
        zoomShown = true
        zoomRest.restart()
    }
    function zoomStep(direction) {
        zoomTo(PageSites.stepFrom(web.zoomFactor, direction))
    }
    // A page of another site (or the same site again) comes up at the zoom kept for its site.
    function zoomForPage() {
        var wanted = PageSites.zoomFor(PageSites.siteOf(web.url.toString()))
        if (Math.abs(web.zoomFactor - wanted) > 0.001)
            web.zoomFactor = wanted
    }
    Timer { id: zoomRest; interval: 1500; onTriggered: page.zoomShown = false }
    // The address field gives the keyboard back to the page, showing the page's own address again.
    function leave() {
        refused = false
        field.text = blank ? "" : address
        web.forceActiveFocus()
    }

    Item {
        id: tool
        visible: !page.full
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.barHeight
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 1
            color: Theme.panelRule
        }
        Row {
            id: before
            x: 6
            anchors.top: parent.top
            anchors.topMargin: (Theme.barHeight - 1 - Theme.controlBox) / 2
            spacing: 2
            IconButton { id: backButton; icon: "arrow-left"; tip: "Back"; tipKeys: "Alt Left"; enabled: web.canGoBack; onClicked: page.goBack() }
            IconButton { id: forwardButton; icon: "arrow-right"; tip: "Forward"; tipKeys: "Alt Right"; enabled: web.canGoForward; onClicked: page.goForward() }
            IconButton { id: reloadButton; icon: "rotate-cw"; tip: "Reload"; tipKeys: "F5"; enabled: !page.blank; onClicked: page.reload(false) }
        }
        LineField {
            id: field
            onMenuAsked: (asker, asked) => page.fieldMenu(asker, asked)
            anchors { left: before.right; leftMargin: 4 + 2; right: pointer.left; rightMargin: 4 + 2; top: before.top }
            height: Theme.controlBox
            ground: Theme.bg
            edge: Theme.border
            startInset: 32
            selectAllOnPress: true
            covered: true
            wrong: page.refused
            onEdited: page.refused = false
            onEntered: page.go(field.text, field.enterModifiers)
            onEscaped: page.leave()
            onEditingChanged: if (!editing) page.refused = false
            // The page's address while the field is not being edited. (Not a binding on the text: the person's
            // typing replaces it, and it comes back when the keyboard leaves.)
            Binding { target: field; property: "text"; value: page.blank ? "" : page.address; when: !field.editing; restoreMode: Binding.RestoreNone }
            hint: "Type a web address"
            Icon {
                id: globe
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                name: "globe"
                size: 14
                color: Theme.fgSubtle
            }
            Text {
                visible: !field.editing
                anchors { left: globe.right; leftMargin: 8; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                textFormat: Text.StyledText
                elide: Text.ElideRight
                color: Theme.fgSubtle
                font { family: Theme.sans; pixelSize: Theme.textUi }
                text: page.blank ? "" : "<font color='" + Theme.fg + "'>" + page.plain(page.host) + "</font>" + page.plain(page.rest)
            }
        }
        // (After the address field, so that Tab goes through the toolbar in the order it stands.)
        IconButton {
            id: after
            anchors { right: parent.right; rightMargin: 6; top: before.top }
            icon: "external-link"
            tip: "Open in your browser"
            // (The shell opens it: a new window of the person's browser, where they are.)
            onClicked: page.said("outside", web.url.toString())
        }
        IconButton {
            id: pointer
            anchors { right: after.left; rightMargin: 2; top: before.top }
            icon: "mouse-pointer-click"
            tip: "Point at something for Claude"
            enabled: page.listener
            on: page.pointing
            onClicked: page.pointing = !page.pointing
        }
    }
    PageFind {
        id: findBar
        visible: open && !page.full
        anchors { left: parent.left; right: parent.right; top: tool.bottom }
        onFind: (words, backward) => page.findIn(words, backward)
        onCloseAsked: page.closeFind()
        onMenuAsked: (asker, asked) => page.fieldMenu(asker, asked)
    }
    WebEngineView {
        id: web
        // The drop-down lists of every page and frame (see `selectToken`).
        userScripts.collection: [
            {
                name: "ectoshell-select",
                injectionPoint: WebEngineScript.DocumentCreation,
                worldId: WebEngineScript.ApplicationWorld,
                runsOnSubFrames: true,
                sourceCode: PageSelect.watcher(page.selectToken)
            }
        ]
        onPdfPrintingFinished: (path, success) => page.printed(path, success)
        onJavaScriptConsoleMessage: (level, message, lineNumber, sourceId) => page.heard(message)
        // A site asks for a permission.
        onPermissionRequested: (permission) => page.permissionAsked(permission)
        // The color input asks for a color: the card takes it (Qt's own dialog is not shown).
        onColorDialogRequested: (request) => {
            request.accepted = true
            page.pickColor(request)
        }
        // The file input asks for files: the window's own chooser takes it (Qt's own dialog is not shown).
        onFileDialogRequested: (request) => {
            request.accepted = true
            page.askFiles(request)
        }
        // What the browser found: how many places hold the words, and which of them is chosen.
        onFindTextFinished: (result) => {
            findBar.matches = result.numberOfMatches
            findBar.active = result.activeMatch
        }
        settings.scrollAnimatorEnabled: true
        // Qt's browser ships with full screen off: a page's own full screen button (a video's, say) does nothing without this.
        settings.fullScreenSupportEnabled: true
        // Qt's browser ships with the clipboard closed to pages: a page's own Copy button did nothing. With this a
        // page may put words on the clipboard, as in any browser. Reading the clipboard stays closed to pages
        // (javascriptCanPaste is left off); the person's own paste, with the keys or the menu, is not a page's read.
        settings.javascriptCanAccessClipboard: true
        anchors { left: parent.left; right: parent.right; top: page.full ? page.top : findBar.open ? findBar.bottom : tool.bottom; bottom: page.full ? page.bottom : foot.top }
        // The page asks to go full screen or to leave it. It is always granted: the panel goes into a full screen window
        // (see SessionView.qml and FullWindow.qml), and Escape or the page's own button leaves.
        onFullScreenRequested: (request) => {
            // (A tab has no full screen window to go to.)
            if (page.tab && request.toggleOn) {
                request.reject()
                return
            }
            request.accept()
            page.engineFull = request.toggleOn
            page.full = request.toggleOn
            page.said("full", request.toggleOn ? "on" : "off")
        }
        // A link or a script that asks for a new tab or window (target="_blank", a middle press, Ctrl and a press,
        // window.open) opens a Browser tab beside this one (see `newTab`).
        onNewWindowRequested: (request) => page.newTab(request)
        // The page's own menu (a press with the secondary button) is the window's menu, with what can be done to
        // what was pressed: a link, a picture, words chosen, a field. The window draws it; what is chosen comes
        // back through `told("menu", key)`.
        // The page's own questions (alert, confirm, prompt, and whether to leave a page with unsaved work) are a card
        // over the page, in the window's own look, and answered there (Qt's own dialog showed its words in a gray
        // that could hardly be read, and took no keys).
        onJavaScriptDialogRequested: (request) => {
            request.accepted = true
            page.ask(request)
        }
        onContextMenuRequested: (request) => {
            request.accepted = true
            page.said("menu", JSON.stringify(page.menuFor(request)))
        }
        // No page yet is the panel's own ground, not a white sheet; a page with no ground of its own keeps white.
        backgroundColor: page.blank ? Theme.panel : "white"
        // What was pointed at belongs to the page it was on, and so does what Claude pressed.
        onUrlChanged: {
            page.letGo()
            page.zoomForPage()
        }
        onLoadingChanged: (load) => {
            if (load.status === WebEngineView.LoadStartedStatus) {
                page.letGo()
                page.claudeForgets()
                page.permissionsWithdrawn()
                page.colorCancel()
                page.filesCancel()
                // The words found were on the page before.
                findBar.matches = 0
                findBar.active = 0
            } else if (load.status === WebEngineView.LoadSucceededStatus) {
                // (The browser sets its own zoom as a page commits; the kept one is put back once it is there.)
                page.zoomForPage()
                // An open find bar looks for its words on the new page.
                if (findBar.open && findBar.text !== "")
                    page.findIn(findBar.text, false)
            }
        }
    }

    // Ctrl and the wheel zoom the page a step for each notch (a touchpad's small turns add up to one). It takes the
    // wheel only with Ctrl held, and no press: the page under it keeps all else. A handler on a plain item, not a
    // MouseArea: a MouseArea gives the pointer an arrow of its own wherever it lies (Qt sets one as it is made), and
    // the window then wore that arrow over the whole page in place of the page's own pointer.
    Item {
        anchors.fill: web
        WheelHandler {
            property real carried: 0
            acceptedModifiers: Qt.ControlModifier
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            target: null
            onWheel: (wheel) => {
                carried += wheel.angleDelta.y
                while (Math.abs(carried) >= 120) {
                    page.zoomStep(carried > 0 ? 1 : -1)
                    carried -= carried > 0 ? 120 : -120
                }
                wheel.accepted = true
            }
        }
    }

    // Claude's pointer, over the page. It takes no presses and no hover: the page under it stays the person's.
    Item {
        anchors.fill: web
        clip: true
        Item {
            id: claudePointer
            visible: opacity > 0
            opacity: page.claudeShown && page.claudeAt !== null ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
            x: page.claudeAt ? page.claudeAt.x : 0
            y: page.claudeAt ? page.claudeAt.y : 0
            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            // The ring: a line of the brand's lime around the place, which widens and goes at each press.
            Rectangle {
                id: ring
                x: -15
                y: -15
                width: 30
                height: 30
                radius: 15
                color: "transparent"
                border { width: 2; color: Theme.brand }
                opacity: 0
                SequentialAnimation {
                    id: press
                    ParallelAnimation {
                        NumberAnimation { target: ring; property: "scale"; from: 0.5; to: 1.3; duration: 520; easing.type: Easing.OutCubic }
                        SequentialAnimation {
                            NumberAnimation { target: ring; property: "opacity"; from: 0; to: 1; duration: 80 }
                            NumberAnimation { target: ring; property: "opacity"; to: 0; duration: 440 }
                        }
                    }
                }
            }
            // The arrow, light with a dark edge so it shows on any page.
            Item {
                x: -3
                y: -2
                width: 20
                height: 20
                layer.enabled: true
                layer.samples: 4
                Shape {
                    scale: 20 / 24
                    transformOrigin: Item.TopLeft
                    preferredRendererType: Shape.GeometryRenderer
                    ShapePath {
                        fillColor: "#fafafa"
                        strokeColor: "#0a0a0a"
                        strokeWidth: 1.5
                        joinStyle: ShapePath.RoundJoin
                        PathSvg { path: "M4.037 4.688a.495.495 0 0 1 .651-.651l16 6.5a.5.5 0 0 1-.063.947l-6.124 1.58a2 2 0 0 0-1.438 1.435l-1.579 6.126a.5.5 0 0 1-.947.063z" }
                    }
                }
            }
            Rectangle {
                x: 16
                y: 18
                width: who.implicitWidth + 14
                height: 20
                radius: 5
                color: "#0a0a0a"
                border { width: 1; color: "#3f3f46" }
                Text {
                    id: who
                    anchors.centerIn: parent
                    text: "Claude"
                    color: "#fafafa"
                    font { family: Theme.sans; pixelSize: 12; weight: Font.Medium }
                }
            }
        }
    }

    // The page's question: a card over the page, which waits for its answer. Enter answers yes (OK, or Leave), Escape
    // no (Cancel, or Stay; an alert has only OK, which Escape also answers).
    PageCard {
        id: askCard
        anchors.fill: web
        z: 20
        open: page.asking !== null
        who: page.askWho + (page.askKind === "leave" ? " asks whether to leave" : " says")
        message: page.askKind === "leave" ? "Leave this page? Changes you made may not be saved." : page.asking ? page.asking.message : ""
        yes: page.askKind === "leave" ? "Leave" : "OK"
        no: page.askKind === "alert" ? "" : page.askKind === "leave" ? "Stay" : "Cancel"
        showsContent: page.askKind === "prompt"
        onAccepted: page.answer(true)
        onRejected: page.answer(page.askKind === "alert")
        LineField {
            id: answerField
            onMenuAsked: (asker, asked) => page.fieldMenu(asker, asked)
            visible: page.askKind === "prompt"
            width: parent.width
            onEntered: page.answer(true)
            onEscaped: page.answer(false)
        }
    }

    // A site's request for a permission (see `permissionAsked`).
    PageCard {
        id: permissionCard
        anchors.fill: web
        z: 20
        open: page.permissionAsking !== null
        who: page.permissionAsking === null ? "" : PageSites.nameOf(page.permissionAsking.origin.toString()) + " wants to"
        message: page.permissionAsking === null ? "" : page.permissionWords(page.permissionAsking)
        yes: "Allow"
        no: "Block"
        onAccepted: page.permissionAnswer(true)
        onRejected: page.permissionAnswer(false)
    }

    // The color input's card (see `pickColor`).
    PageCard {
        id: colorCard
        anchors.fill: web
        z: 20
        open: page.coloring !== null
        who: PageSites.nameOf(page.address) + " asks for a color"
        message: ""
        yes: "OK"
        no: "Cancel"
        showsContent: true
        onAccepted: page.colorOk()
        onRejected: page.colorCancel()
        Column {
            width: parent.width
            spacing: 12
            Row {
                width: parent.width
                spacing: 10
                // The color held now.
                Rectangle {
                    id: colorPreview
                    width: Theme.controlBox
                    height: Theme.controlBox
                    radius: Theme.radiusControl
                    color: page.colorHeld !== "" ? page.colorHeld : "transparent"
                    border { width: 1; color: Theme.borderStrong }
                }
                LineField {
                    id: colorField
                    onMenuAsked: (asker, asked) => page.fieldMenu(asker, asked)
                    width: parent.width - colorPreview.width - parent.spacing
                    hint: "#rrggbb"
                    wrong: page.colorWrong
                    onEdited: page.colorWrong = false
                    onEntered: page.colorOk()
                    onEscaped: page.colorCancel()
                }
            }
            Flow {
                id: swatchRow
                width: parent.width
                spacing: 8
                Repeater {
                    model: page.swatches
                    Rectangle {
                        required property string modelData
                        width: 24
                        height: 24
                        radius: Theme.radiusControl
                        color: modelData
                        border { width: page.colorHeld === modelData ? 2 : 1; color: page.colorHeld === modelData ? Theme.fg : Theme.borderStrong }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: page.colorSet(parent.modelData)
                        }
                    }
                }
            }
        }
    }

    // The panel's foot: what the person's last download did, else what Claude last pressed on the page, and the page's size.
    PanelFoot {
        id: foot
        visible: !page.full
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        icon: page.saidDownload !== "" ? "download" : "mouse-pointer-2"
        readonly property bool justNow: page.clock - page.claudeOnMs < 1500
        news: page.saidDownload !== "" ? page.plain(page.saidDownload) : page.claudeOn === "" ? ""
            : "<font color='" + Theme.fgMuted + "'><b>Claude</b></font> " + (justNow ? "is pressing " : "pressed ") + Words.plain(page.claudeOn)
              + (justNow ? "" : " " + Words.span(page.clock - page.claudeOnMs) + " ago")
        note: page.zoomShown ? Math.round(web.zoomFactor * 100) + "%" : Math.round(web.width) + " \u00d7 " + Math.round(web.height)
    }
    Text {
        visible: page.blank
        x: 18
        y: tool.height + 18
        text: "No page is open. Type a web address above."
        color: Theme.fgSubtle
        font { family: Theme.sans; pixelSize: Theme.textUi }
    }
    // What the field says when what it holds is not an address.
    Rectangle {
        visible: page.refused
        z: 5
        x: field.x
        y: tool.height + 4
        width: refusal.implicitWidth + 24
        height: refusal.implicitHeight + 16
        radius: Theme.radiusControl
        color: Theme.pop
        border { width: 1; color: Theme.popEdge }
        Text {
            id: refusal
            anchors.centerIn: parent
            text: "That is not a web address."
            color: Theme.fgMuted
            font { family: Theme.sans; pixelSize: Theme.textSmall }
        }
    }

    // A small note at the top, for three seconds from the moment the page goes full screen.
    Rectangle {
        id: fullNote
        visible: opacity > 0
        opacity: 0
        z: 30
        anchors { top: parent.top; topMargin: 16; horizontalCenter: parent.horizontalCenter }
        width: fullNoteText.implicitWidth + 28
        height: fullNoteText.implicitHeight + 16
        radius: Theme.radiusControl
        color: Theme.pop
        border { width: 1; color: Theme.popEdge }
        Behavior on opacity { NumberAnimation { duration: 200 } }
        function begin() { opacity = 1; fullNoteRest.restart() }
        function end() { fullNoteRest.stop(); opacity = 0 }
        Timer { id: fullNoteRest; interval: 3000; onTriggered: fullNote.opacity = 0 }
        Text {
            id: fullNoteText
            anchors.centerIn: parent
            text: "Press Esc to leave full screen"
            color: Theme.fgMuted
            font { family: Theme.sans; pixelSize: Theme.textSmall }
        }
    }

    // While pointing, presses stop here. The wheel still scrolls the page, and lets go of the mark, which would
    // no longer sit on what it marks.
    Item {
        id: over
        anchors.fill: web
        visible: page.pointing
        clip: true
        MouseArea {
            property bool pointerOnly: true
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.CrossCursor
            onClicked: (mouse) => page.pointAt(mouse.x, mouse.y)
            onWheel: (wheel) => {
                if (page.pointed !== null && !page.noteSent)
                    page.letGo()
                else if (page.pointed !== null)
                    page.pointed = null
                wheel.accepted = false
            }
        }
        // The mark (the mock's .pin): a line of the brand's lime around the thing, and a soft ring outside it.
        PointMark {
            id: pin
            visible: page.pointed !== null
            x: page.pointed ? page.pointed.x - 2 : 0
            y: page.pointed ? page.pointed.y - 2 : 0
            width: page.pointed ? page.pointed.w + 4 : 0
            height: page.pointed ? page.pointed.h + 4 : 0
            radius: page.pointed ? Math.min(page.pointed.round + 2, height / 2) : 0
        }
        PointNote {
            id: note
            visible: page.pointed !== null
            // Under the mark, or over it when there is no room under; kept inside the page.
            x: Math.max(8, Math.min(pin.x + 6, over.width - width - 8))
            y: pin.y + pin.height + 13 + height <= over.height - 8 ? pin.y + pin.height + 13 : Math.max(8, pin.y - 13 - height)
            sent: page.noteSent
            sentText: page.noteText
            onSend: (text) => page.sendNote(text)
            onLetGo: page.letGo()
        }
    }
    // The browser's own keys. A key goes to the page first; one the page leaves comes back here from Qt's browser (it
    // sends a key the page did not take to the view's parent), and `pageKey` takes the browser's own. A page that takes
    // Ctrl+F, Ctrl+P or F5 itself keeps it, as in Chrome. The keys a browser keeps before the page are the window's
    // (Main.qml).
    Keys.onPressed: (event) => { if (page.pageKey(event)) event.accepted = true }
    // Escape stops a page that is loading. The browser does not give Escape back while a page loads, so it is taken here
    // before the page, and only then, with the keyboard in the page itself.
    Shortcut {
        sequence: "Escape"
        enabled: web.loading && web.activeFocus && !page.pointing && page.asking === null
        onActivated: web.stop()
    }
    Keys.onEscapePressed: (event) => {
        if (page.pointed !== null)
            page.letGo()
        else if (page.pointing)
            page.pointing = false
        else
            event.accepted = false
    }
}
