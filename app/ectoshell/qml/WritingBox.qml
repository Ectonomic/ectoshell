import QtQuick

// The writing box (the mock's write() and command_box()): Ectoshell's own text field under the terminal. It is an
// ordinary text field: the mouse places the cursor, text is selected, copied and pasted as anywhere else, and no
// key clears what you wrote. Enter sends; Shift+Enter starts a new line.
//
// `command` is the plain shell's box: set in the terminal's type, and it says Run.
//
// The box stands in for the program's own prompt, which the terminal does not draw while the box shows. `prefix`
// is that prompt's mark, shown before the words: the shell's `user@host:~$`, or Claude Code's `❯`. `footer` is
// the line Claude Code keeps under its own prompt (its mode, its hints), shown small at the box's foot, and `model` the
// model Claude Code is running, at the other end of that line. What was
// sent before is had back with the two carets at the box's foot or Ctrl with an arrow; the plain arrow keys move
// through the words, or, when the settings say so, go through what was sent before from the first and last lines.
// Words that start something sent before are finished in gray after the cursor, and Tab, the Right arrow or End
// takes that.
//
// The program's own typing helps (the shell's Tab, Claude Code's lists of commands and files) are `helps`, a
// TypingHelps: it sees each key first, and the box's words are typed into the program through it.
//
// A question from Claude Code that needs you is drawn inside the box (the mock's ask()): the question on top, the
// text area under it for your own words, and the answers where Send sits. There are three kinds: permission to
// use a tool, questions from Claude with choices, and a plan to approve.
Rectangle {
    id: box
    // Shortcut protection (the settings' tick): the keys that are both an everyday editing shortcut and a program's
    // "stop" or "end" (Ctrl+C, Ctrl+D) do their editing job, and reach the program only at a second press.
    property bool guard: true
    // What plain Up and Down do (the settings' "Up and Down in the writing box"): "cursor" moves the cursor between the
    // lines of the words, and from the first or last line to their start or end; "history" goes through what was sent
    // before from the first or last line (inside several lines they still move between lines first). Ctrl Up and
    // Ctrl Down, and the two carets at the box's foot, walk the history in both. The switch beside the carets changes it.
    property string upDown: "cursor"
    // The switch at the box's foot, beside the two carets, asks for the other of the two (the window keeps the setting).
    signal upDownAsked(string mode)
    // Whether words are selected in the terminal: a function, asked when Ctrl+C is pressed.
    property var hasTermSelection: function () { return false }
    // The key that was pressed once and waits for its second press (0 for none), and what the foot says of it.
    property int guardKey: 0
    readonly property string guardWho: box.command ? "the shell" : "Claude Code"
    readonly property string guardHint: guardKey === Qt.Key_C ? "Press Ctrl C again to interrupt " + guardWho
        : guardKey === Qt.Key_D ? "Press Ctrl D again to end " + guardWho : ""
    Timer { id: guardGone; interval: 2000; onTriggered: box.guardKey = 0 }
    // The cursor's blink: the desktop's own time for one whole blink in milliseconds (none where it has blinking
    // off), and whether the cursor is lit just now.
    readonly property int caretFlash: Application.styleHints.cursorFlashTime
    property bool caretLit: true
    // Whether the box's cursor is drawn just now (a check reads it).
    property bool caretShown: false
    // The box's menu is open (its owner says so): the keyboard is in the menu, and the box's cursor stays.
    property bool menuOpen: false
    // Where the cursor stands and how wide the prompt's words are, in the box's own text area; for a check.
    readonly property real cursorAt: edit.x + edit.cursorRectangle.x
    readonly property real prefixWide: promptMark.visible ? promptMark.width : 0
    // The button that sends, for a check to find.
    readonly property Item sendItem: sendButton
    property bool command: false
    property alias text: edit.text
    readonly property bool hasText: edit.text.length > 0
    // A key that shows another shell (Shift Left and Right in an empty box): true when it was taken.
    property var shellKey: function(event) { return false }
    // F6 and Shift+F6 leave the box for the next region of the window (the window's `regionKey`): Tab cannot, being the
    // shell's own here.
    property var regionKey: function(event) { return false }
    // The keyboard is in the box's text.
    readonly property bool typing: edit.activeFocus
    property string prefix: ""
    property string footer: ""
    property string model: ""
    // For a check: the words the foot draws, and whether each is cut short.
    function footFacts() {
        return { left: footWords.visible ? footWords.text : "", leftCut: footWords.truncated, leftAt: [footWords.x, footWords.width],
                 model: modelWords.visible ? modelWords.text : "", modelCut: modelWords.truncated, modelAt: [modelWords.x, modelWords.width], buttonsAt: buttons.x }
    }
    // The program's own typing helps (see TypingHelps.qml), when the window has them for this box.
    property var helps: null
    // The words are being handed over: the box empties, which is not the person erasing them.
    property bool sending: false
    property alias cursorPosition: edit.cursorPosition
    // Claude is in the middle of a turn: Stop is offered (the mock's write(working=True)).
    property bool working: false
    signal stop()
    // The secondary button was pressed in the box, at a place in the box's own pixels.
    signal menuAsked(real x, real y)
    // Ctrl Shift C: copy what is selected in the terminal, which has no keyboard while the box shows.
    signal copyTerminal()
    readonly property bool hasSelection: edit.selectedText.length > 0
    // Where a copied picture is read from (the terminal: `clipboardPictures()`, `clipboardHasPicture`).
    property var clip: null
    // The box writes to Claude Code, which takes pictures: a pasted picture is attached to the words. Where it does
    // not (a shell's command line), a pasted picture's file is named in the words.
    property bool takesPictures: false
    // The pictures attached: a list of {path, name}. They go with the words when they are sent.
    property var pictures: []
    readonly property bool canSend: hasText || pictures.length > 0
    readonly property bool canPaste: edit.canPaste || (clip !== null && clip.clipboardHasPicture)
    function cut() { edit.cut() }
    function copy() { edit.copy() }
    // A paste takes the pictures on the clipboard when it holds any, and its words when it does not.
    function paste() {
        var files = clip !== null ? clip.clipboardPictures() : []
        if (files.length > 0)
            takePictures(files)
        else
            edit.paste()
    }
    function takePictures(files) {
        if (!takesPictures) {
            insertNames(shellNames(files))
            return
        }
        var all = pictures.slice()
        for (var i = 0; i < files.length; i++)
            if (!all.some(p => p.path === files[i]))
                // A picture saved from the clipboard has no name of its own; a file keeps its.
                all.push({ "path": files[i], "name": /\/pasted-\d{8}-\d{6}-\d+\.png$/.test(files[i]) ? "Pasted picture" : files[i].split("/").pop() })
        pictures = all
        edit.forceActiveFocus()
    }
    // Files dropped on the box. With Claude Code in front, a picture is attached to the words as a pasted one is, and
    // any other file (a PDF, code, a folder) is named in the words with Claude Code's at sign, which has Claude Code
    // read the file in with them. At a command line each file is named for the shell.
    function takeFiles(files) {
        if (!takesPictures) {
            insertNames(shellNames(files))
            return
        }
        var taken = clip !== null ? clip.pictureFiles(files) : []
        var named = files.filter(f => taken.indexOf(f) < 0)
        if (named.length > 0)
            insertNames(named.map(claudeName).join(" ") + " ")
        if (taken.length > 0)
            takePictures(taken)
    }
    // Files named for a command line: each in quotes the shell reads as one word, with a space after the last.
    function shellNames(files) { return files.map(f => "'" + f.replace(/'/g, "'\\''") + "'").join(" ") + " " }
    // A file named for Claude Code with its at sign: "@/a/b.pdf", or "@\"/a/b c.pdf\"" for a name with a space. A name the
    // at sign cannot carry (one with a "#", which Claude Code reads as the lines to take, or with both a space and a
    // double quote) is written as it is: Claude can still open the file by it. (Seen with Claude Code 2.1.354.)
    function claudeName(file) {
        if (file.indexOf("#") < 0 && !/\s/.test(file))
            return "@" + file
        if (file.indexOf("#") < 0 && file.indexOf("\"") < 0)
            return "@\"" + file + "\""
        return file
    }
    // Names put in at the cursor, set apart by a space from a word that ends right before it.
    function insertNames(names) {
        var before = edit.text.charAt(edit.selectionStart - 1)
        insertWords((before !== "" && !/\s/.test(before) ? " " : "") + names)
    }
    function dropPicture(path) { pictures = pictures.filter(p => p.path !== path) }
    onTakesPicturesChanged: if (!takesPictures) pictures = []
    function selectAll() { edit.selectAll() }
    // Put the cursor after the last word, where it is after typing. (A check that sets the words does this.)
    function cursorToEnd() { edit.cursorPosition = edit.length }
    // Put words in at the cursor, in place of anything selected.
    function insertWords(words) {
        edit.remove(edit.selectionStart, edit.selectionEnd)
        edit.insert(edit.cursorPosition, words)
        edit.forceActiveFocus()
    }
    // What was sent before, oldest first: at a shell's prompt the shell's own history with what this box sent
    // since, with Claude Code in front what this box sent to Claude. The window keeps the lists; the box says when
    // it has sent something more (`kept`).
    property var history: []
    signal kept(string words)
    // Where the arrows have got to in the history (its length for "not in it"), and the words that were being
    // written when they first went up: Up and Down then go only through what starts with those words, and the
    // words come back at the bottom.
    property int historyAt: 0
    property string historyDraft: ""
    onHistoryChanged: historyAt = history.length
    // Whether there is anything further back, and anything further forward, for the two carets.
    readonly property bool canOlder: !asking && historyAt > 0
    readonly property bool canNewer: !asking && historyAt < history.length
    function keep(words) {
        if (words.trim() !== "")
            box.kept(words)
        historyAt = history.length
    }
    function recall(step) {
        if (historyAt === history.length)
            historyDraft = edit.text
        var to = historyAt + step
        while (to >= 0 && to < history.length && history[to].indexOf(historyDraft) !== 0)
            to += step
        if (to < 0 || to > history.length)
            return false
        historyAt = to
        setting = true
        edit.text = to === history.length ? historyDraft : history[to]
        setting = false
        edit.cursorPosition = edit.length
        return true
    }
    // What a plain Up (-1) or Down (1) does: inside several lines the field's own move between lines (not taken here);
    // from the first line going up, and from the last going down, either the history (when `upDown` says so and there
    // is more in that direction) or the cursor to the start or the end of the words.
    function arrowKey(step) {
        var line = Math.max(1, edit.cursorRectangle.height / 2)
        var edge = step < 0 ? edit.positionToRectangle(0) : edit.positionToRectangle(edit.length)
        if (Math.abs(edit.cursorRectangle.y - edge.y) >= line)
            return false
        if (upDown === "history" && recall(step))
            return true
        edit.cursorPosition = step < 0 ? 0 : edit.length
        return true
    }
    // The box is putting words in by itself (from the history), which is not the person writing.
    property bool setting: false
    // The newest thing sent before that starts with what is written: shown in gray after the words, and taken with
    // the Right arrow or End at the end of the line (the mock's gray suggestion).
    readonly property string suggestion: {
        var words = edit.text
        if (box.asking || words === "" || words.indexOf("\n") >= 0 || edit.cursorPosition !== edit.length || searching)
            return ""
        for (var i = history.length - 1; i >= 0; i--)
            if (history[i].length > words.length && history[i].indexOf(words) === 0)
                return history[i]
        return ""
    }
    function takeSuggestion() {
        if (suggestion === "")
            return false
        setting = true
        edit.text = suggestion
        setting = false
        edit.cursorPosition = edit.length
        return true
    }
    // Ctrl R looks back through the history for the words that were written when it was first pressed; each press
    // goes one further back. Any writing ends the search.
    property bool searching: false
    property string searchFor: ""
    property int searchAt: 0
    function searchBack() {
        if (!searching) {
            searchFor = edit.text
            searchAt = history.length
            searching = true
        }
        for (var i = searchAt - 1; i >= 0; i--) {
            if (history[i].indexOf(searchFor) >= 0) {
                searchAt = i
                setting = true
                edit.text = history[i]
                setting = false
                edit.cursorPosition = edit.length
                return true
            }
        }
        return false
    }
    // The words to send. The box is emptied once they are handed over.
    // The words to send, and the files of the pictures attached to them.
    signal send(string text, var pictures)
    // Keys the box has no use for go to the program in the terminal: Escape, and Shift+Tab.
    signal passKey(int key, int modifiers, string text)
    // Whether the program scrolls its own screen (Claude Code's full-screen mode), and the keys that do it there.
    property var programScrolls: function () { return false }
    function scrollsProgram(event) {
        var mods = event.modifiers & ~Qt.KeypadModifier
        return (mods === 0 && (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown))
            || (mods === Qt.ControlModifier && (event.key === Qt.Key_Home || event.key === Qt.Key_End))
    }
    // A key that writes or erases words was pressed: the terminal goes back to its newest lines, as it does for any
    // key typed into the program.
    signal typed()

    property bool asking: false
    // When the request showing now appeared, and when a key was last pressed in the box (milliseconds). A key
    // pressed less than a second before a request appeared was meant for what was being written, so Enter answers
    // nothing until that second has passed: a request that comes up while the person types is never answered by
    // the Enter they meant for their words.
    property double askedAt: 0
    property double keyAt: 0
    function asked() { if (asking) askedAt = Date.now() }
    onAskKindChanged: asked()
    onAskWhatChanged: asked()
    onAskQuestionsChanged: asked()
    onAskPlanChanged: asked()
    function enterTooSoon() { return keyAt > 0 && keyAt <= askedAt && Date.now() - keyAt < 1000 }
    // "permission", "question" or "plan".
    property string askKind: "permission"
    property string askTool: ""
    property string askWhat: ""
    property string askWhy: ""
    // For an edit: the lines it would change, {lines, more} (see DiffLines.qml).
    property var askLines: ({ "lines": [], "more": 0 })
    property string askRule: ""
    // Claude's questions: a list of {question, header, choices: [{label, description}], multi}.
    property var askQuestions: []
    // The plan, in Markdown.
    property string askPlan: ""
    // Yes to a permission or a plan. `remember` adds the rule Claude Code offered.
    signal allow(bool remember)
    // What Claude Code offers to add to a yes, in words (remember a rule, allow a folder, change the mode), and
    // which of them are ticked, by their places in the list. Yes to a permission carries the ticked ones.
    property var askOptions: []
    property var ticks: []
    signal allowWith(var ticks)
    function tick(at) {
        var now = ticks.slice()
        var found = now.indexOf(at)
        if (found >= 0)
            now.splice(found, 1)
        else
            now.push(at)
        ticks = now.sort()
    }
    function yes() {
        if (askKind === "permission" && askOptions.length > 0)
            box.allowWith(ticks)
        else
            box.allow(remember.ticked)
    }
    // No, with the person's words for Claude when there are any.
    signal deny(string message)
    // The answers to Claude's questions: a list of [question, answer] pairs.
    signal answers(var pairs)

    // Which question is showing, and what has been picked for each (a list of labels) or written (own words).
    property int step: 0
    property var picked: []
    property var written: []
    readonly property var current: askKind === "question" && askQuestions.length > step ? askQuestions[step] : null
    readonly property bool lastStep: step >= askQuestions.length - 1
    readonly property bool stepAnswered: hasText || (picked[step] !== undefined && picked[step].length > 0)

    onAskingChanged: {
        asked()
        remember.ticked = false
        ticks = []
        step = 0
        picked = []
        written = []
    }

    // What a key does in the box.
    function keyPressed(event) {
        if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            && ((event.text !== "" && !/[\u0000-\u001f\u007f]/.test(event.text)) || event.key === Qt.Key_Backspace || event.key === Qt.Key_Delete))
            box.typed()
        var enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter
        if (enter && !(event.modifiers & Qt.ShiftModifier) && box.asking && box.enterTooSoon()) {
            // Too soon after a key pressed before the request appeared: nothing, and the press is not counted, so
            // a second Enter in the same second is held too.
            event.accepted = true
            return
        }
        box.keyAt = Date.now()
        // Tab takes the gray suggestion that is showing: what the person sees offered is what Tab finishes. (Not
        // while Claude Code's own list shows, or the program is answering: Tab is theirs then.) With no
        // suggestion, Tab is the program's own.
        var plainTab = event.key === Qt.Key_Tab && !(event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
        if (box.shellKey(event) || box.regionKey(event)) {
            event.accepted = true
        } else if (plainTab && !box.asking && box.suggestion !== "" && !(box.helps && (box.helps.listShowing || box.helps.busy))) {
            event.accepted = box.takeSuggestion()
        } else if (!box.asking && box.helps && box.helps.key(event)) {
            event.accepted = true
        } else if (enter && !(event.modifiers & Qt.ShiftModifier)) {
            if (box.asking)
                box.answerWithEnter()
            else
                box.submit()
            event.accepted = true
        } else if (box.scrollsProgram(event) && box.programScrolls()) {
            box.passKey(event.key, event.modifiers & ~Qt.KeypadModifier, "")
            event.accepted = true
        } else if (event.key === Qt.Key_Escape && box.asking) {
            box.deny("")
            event.accepted = true
        } else if (event.key === Qt.Key_Escape || event.key === Qt.Key_Backtab) {
            box.passKey(event.key, event.modifiers, "")
            event.accepted = true
        } else if ((event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier) && (event.key === Qt.Key_C || event.key === Qt.Key_V)) {
            // The terminal's own copy and paste keys, which people's hands know.
            if (event.key === Qt.Key_C)
                box.copyTerminal()
            else
                box.paste()
            event.accepted = true
        } else if (box.clip !== null && box.clip.clipboardHasPicture
                   && ((event.key === Qt.Key_V && (event.modifiers & Qt.ControlModifier) && !(event.modifiers & Qt.AltModifier))
                       || (event.key === Qt.Key_Insert && (event.modifiers & Qt.ShiftModifier)))) {
            // The text field's own paste keys, when what was copied is a picture: the field would paste nothing.
            box.paste()
            event.accepted = true
        } else if ((event.modifiers & Qt.ControlModifier) && !(event.modifiers & (Qt.ShiftModifier | Qt.AltModifier)) && event.key === Qt.Key_R && !box.asking) {
            box.searchBack()
            event.accepted = true
        } else if ((event.key === Qt.Key_Right || event.key === Qt.Key_End) && !event.modifiers && box.suggestion !== "") {
            event.accepted = box.takeSuggestion()
        } else if ((event.key === Qt.Key_Up || event.key === Qt.Key_Down) && (event.modifiers & Qt.ControlModifier) && !box.asking) {
            // What was sent before is had with Ctrl and an arrow, or with the two carets at the box's foot, whatever
            // the plain arrows do (`upDown`).
            box.recall(event.key === Qt.Key_Up ? -1 : 1)
            event.accepted = true
        } else if ((event.key === Qt.Key_Up || event.key === Qt.Key_Down) && !(event.modifiers & ~Qt.KeypadModifier) && !box.asking) {
            event.accepted = box.arrowKey(event.key === Qt.Key_Up ? -1 : 1)
        } else if ((event.modifiers & Qt.ControlModifier) && !(event.modifiers & (Qt.ShiftModifier | Qt.AltModifier)) && !box.asking
                   && (event.key === Qt.Key_C || event.key === Qt.Key_D || event.key === Qt.Key_L)) {
            // The program's own keys. Ctrl+C with words selected copies them, as anywhere.
            if (event.key === Qt.Key_C && edit.selectedText.length > 0)
                return
            if (box.guard && event.key !== Qt.Key_L) {
                // Shortcut protection. Ctrl+C with words selected in the terminal copies those. Otherwise Ctrl+C
                // and Ctrl+D (with nothing written) reach the program only at a second press within two
                // seconds; the first says so at the box's foot and changes nothing. A draft is never thrown
                // away by Ctrl+C.
                if (event.key === Qt.Key_C && box.hasTermSelection()) {
                    box.copyTerminal()
                } else if (event.key === Qt.Key_D && box.hasText) {
                    // (Nothing: the program's "end of input" has no meaning with words in the box.)
                } else if (box.guardKey === event.key) {
                    box.guardKey = 0
                    guardGone.stop()
                    box.passKey(event.key, event.modifiers, String.fromCharCode(event.key - 64))
                } else {
                    box.guardKey = event.key
                    guardGone.restart()
                }
                event.accepted = true
                return
            }
            // Without it: with a draft Ctrl+C lets the draft go; with nothing written it goes to the program
            // (interrupt). Ctrl+D with nothing written, and Ctrl+L, go to the program.
            if (event.key === Qt.Key_C && box.hasText)
                edit.clear()
            else if (event.key !== Qt.Key_D || !box.hasText)
                box.passKey(event.key, event.modifiers, String.fromCharCode(event.key - 64))
            event.accepted = true
        }
    }
    // Press a key as the keyboard would (a check does).
    function pressKey(key, modifiers, text) {
        var event = { "key": key, "modifiers": modifiers, "text": text || "", "accepted": false }
        keyPressed(event)
        return event.accepted
    }
    function takeFocus() { edit.forceActiveFocus() }
    // Put words in the box without sending them: after a draft that is already there, on a new line. The cursor
    // goes to the end and the box takes the keyboard.
    function place(words) {
        edit.text = box.hasText ? edit.text + "\n" + words : words
        edit.cursorPosition = edit.length
        edit.forceActiveFocus()
    }
    function submit() {
        if (!box.canSend)
            return
        var words = edit.text
        var files = pictures.map(p => p.path)
        box.sending = true
        edit.clear()
        pictures = []
        keep(words)
        box.send(words, files)
        box.sending = false
    }
    function takeWords() {
        var words = edit.text
        edit.clear()
        return words
    }
    // Pick a choice of the question showing: one of them, or any number when the question allows several.
    function pick(label) {
        var all = picked.slice()
        var mine = (all[step] || []).slice()
        var at = mine.indexOf(label)
        if (current.multi) {
            if (at >= 0)
                mine.splice(at, 1)
            else
                mine.push(label)
        } else {
            mine = at >= 0 ? [] : [label]
        }
        all[step] = mine
        picked = all
    }
    // Go to the next question, or hand all the answers over after the last. Your own words, when you wrote any,
    // are the answer in place of the choices.
    function next() {
        if (!stepAnswered)
            return
        var all = written.slice()
        all[step] = takeWords()
        written = all
        if (!lastStep) {
            step += 1
            return
        }
        var pairs = []
        for (var i = 0; i < askQuestions.length; i++)
            pairs.push([askQuestions[i].question, written[i] ? written[i] : (picked[i] || []).join(", ")])
        box.answers(pairs)
    }
    // Enter takes the first answer while the text area is empty. With words in it, Enter sends the words, so
    // the answer is no, with the words as what to do instead.
    function answerWithEnter() {
        if (askKind === "question")
            next()
        else if (box.hasText)
            box.deny(takeWords())
        else
            box.yes()
    }

    readonly property int lineHeight: Math.ceil(metrics.height)
    readonly property int maxLines: 10
    // Qt's text field sets its own line height from the font (about 18 for Geist at 14); the mock's is 22. The
    // difference is a known gap.
    FontMetrics { id: metrics; font: edit.font }

    height: area.y + area.height + attached.height + foot.height
    radius: Theme.radiusRow
    color: Theme.termSel
    border { width: 1; color: Theme.borderStrong }

    Item {
        id: question
        visible: box.asking
        width: parent.width
        height: visible ? card.height + 28 + 1 : 0
        Column {
            id: card
            x: 16
            y: 14
            width: parent.width - 32

            // The heading: what kind of question, and where it comes from.
            Item {
                width: parent.width
                height: 22
                Icon {
                    id: mark
                    anchors.verticalCenter: parent.verticalCenter
                    name: box.askKind === "question" ? "message-square" : (box.askKind === "plan" ? "scroll-text" : "hand")
                    size: 14
                    color: Theme.attention
                }
                Text {
                    anchors { left: mark.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    text: box.askKind === "question" ? (box.askQuestions.length > 1 ? "Claude has questions" : "Claude has a question")
                        : box.askKind === "plan" ? "Claude has a plan"
                        : box.askTool === "Bash" ? "Claude wants to run a command" : "Claude wants to use " + box.askTool
                    color: Theme.fg
                    font { family: Theme.sans; pixelSize: 13; weight: Font.DemiBold }
                }
                Text {
                    visible: box.askKind !== "question"
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: box.askKind === "plan" ? "Plan mode" : box.askTool
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: 12 }
                }
                // Several questions: a chip for each, the one showing marked.
                Row {
                    visible: box.askKind === "question" && box.askQuestions.length > 1
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 2
                    Repeater {
                        model: box.askKind === "question" ? box.askQuestions : []
                        Rectangle {
                            required property var modelData
                            required property int index
                            readonly property bool on: index === box.step
                            height: 22
                            width: chip.implicitWidth + 18
                            radius: 11
                            color: on ? Theme.termBg : "transparent"
                            border { width: on ? 1 : 0; color: Theme.termLine }
                            Text {
                                id: chip
                                anchors.centerIn: parent
                                text: parent.modelData.header || ("Question " + (parent.index + 1))
                                color: parent.on ? Theme.fg : Theme.fgSubtle
                                font { family: Theme.sans; pixelSize: 12 }
                            }
                        }
                    }
                }
            }

            // Permission: what would run, and Claude's own words for why.
            Column {
                visible: box.askKind === "permission"
                width: parent.width
                topPadding: 10
                Rectangle {
                    width: parent.width
                    height: code.height + 20
                    radius: 7
                    color: Theme.termBg
                    border { width: 1; color: Theme.termLine }
                    Text {
                        id: code
                        x: 12
                        y: 10
                        width: parent.width - 24
                        text: box.askWhat
                        wrapMode: Text.WrapAnywhere
                        maximumLineCount: 12
                        elide: Text.ElideRight
                        color: Theme.fg
                        lineHeight: 20
                        lineHeightMode: Text.FixedHeight
                        font { family: Theme.mono; pixelSize: 13 }
                    }
                }
                // An edit: the lines it would change, as the Changes panel shows them once it is made.
                Item { width: 1; height: 8; visible: edit_.visible }
                Rectangle {
                    id: edit_
                    visible: box.askLines.lines.length > 0
                    width: parent.width
                    height: Math.min(changed.height + 16, 248)
                    radius: 7
                    color: Theme.termBg
                    border { width: 1; color: Theme.termLine }
                    Flickable {
                        anchors { fill: parent; topMargin: 8; bottomMargin: 8; leftMargin: 1; rightMargin: 1 }
                        contentHeight: changed.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: changed
                            width: parent.width
                            DiffLines { id: askRows; width: parent.width; lines: box.askLines.lines }
                            Text {
                                visible: box.askLines.more > 0
                                x: 90
                                height: 24
                                verticalAlignment: Text.AlignBottom
                                text: Words.count(box.askLines.more, "more line") + " not shown"
                                color: Theme.fgSubtle
                                font { family: Theme.sans; pixelSize: Theme.textSmall }
                            }
                        }
                    }
                }
                Item { width: 1; height: 8; visible: why.visible }
                Text {
                    id: why
                    visible: box.askWhy !== ""
                    width: parent.width
                    text: box.askWhy
                    wrapMode: Text.Wrap
                    color: Theme.fgMuted
                    lineHeight: 20
                    lineHeightMode: Text.FixedHeight
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
                // What a yes can carry with it: each change Claude Code offers, to tick or leave.
                Item { width: 1; height: 10; visible: box.askOptions.length > 0 }
                Repeater {
                    model: box.askKind === "permission" ? box.askOptions : []
                    Item {
                        id: option
                        required property string modelData
                        required property int index
                        width: card.width
                        height: Math.max(26, optionWords.height + 8)
                        // Tab reaches each change on offer; Space and Enter tick it or leave it.
                        activeFocusOnTab: true
                        Keys.onPressed: (event) => Keyboard.activate(event, option, () => box.tick(option.index))
                        FocusRing { inset: 1 }
                        TickBox { id: optionBox; y: 5; on: box.ticks.indexOf(option.index) >= 0 }
                        Text {
                            id: optionWords
                            anchors { left: optionBox.right; leftMargin: 9; right: parent.right }
                            y: 4
                            text: option.modelData
                            wrapMode: Text.Wrap
                            color: Theme.fgMuted
                            font { family: Theme.sans; pixelSize: Theme.textUi }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: box.tick(option.index)
                        }
                    }
                }
            }

            // A question from Claude: its words, then its choices. One may be picked, or several when it says so.
            Column {
                visible: box.askKind === "question" && box.current !== null
                width: parent.width
                topPadding: 10
                Text {
                    width: parent.width
                    text: box.current ? box.current.question : ""
                    wrapMode: Text.Wrap
                    color: Theme.fg
                    font { family: Theme.sans; pixelSize: 15; weight: Font.DemiBold; letterSpacing: -0.15 }
                }
                Item { width: 1; height: 4 }
                Repeater {
                    model: box.current ? box.current.choices : []
                    Choice {
                        required property var modelData
                        width: card.width
                        title: modelData.label
                        detail: modelData.description
                        multi: box.current ? box.current.multi : false
                        on: (box.picked[box.step] || []).indexOf(modelData.label) >= 0
                        ground: Theme.termBg
                        line: Theme.termLine
                        onTapped: box.pick(modelData.label)
                    }
                }
            }

            // A plan: Claude's own text, set as it wrote it. A long one scrolls inside its box.
            Column {
                visible: box.askKind === "plan"
                width: parent.width
                topPadding: 10
                Rectangle {
                    width: parent.width
                    height: Math.min(planText.implicitHeight, 320) + 24
                    radius: 7
                    color: Theme.termBg
                    border { width: 1; color: Theme.termLine }
                    Flickable {
                        x: 14
                        y: 12
                        width: parent.width - 28
                        height: parent.height - 24
                        contentHeight: planText.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        Text {
                            id: planText
                            width: parent.width
                            text: box.askPlan
                            textFormat: Text.MarkdownText
                            wrapMode: Text.Wrap
                            color: Theme.fg
                            lineHeight: 20
                            lineHeightMode: Text.ProportionalHeight
                            font { family: Theme.sans; pixelSize: 13 }
                        }
                    }
                }
            }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 1; rightMargin: 1 }
            height: 1
            color: Theme.borderStrong
        }
    }

    // While a command runs the faded box shows the running command alone, as its prompt line holds it. A draft the
    // person had not sent stays in the box (it is not thrown away) but is not drawn after the command, where it
    // read as part of it (`sleep 30 z`); it is drawn again when the box is live again.
    readonly property bool draftHidden: command && !enabled
    // The words are more than the box shows at once, so the wheel moves them.
    readonly property bool wordsScroll: area.contentHeight > area.height
    Flickable {
        id: area
        x: 16
        y: question.height + 12
        width: parent.width - 32
        height: Math.min(Math.max(edit.contentHeight, box.lineHeight), box.maxLines * box.lineHeight) + 4
        contentWidth: width
        contentHeight: edit.contentHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        function follow(r) {
            if (contentY > r.y)
                contentY = r.y
            else if (contentY + height < r.y + r.height)
                contentY = r.y + r.height - height
        }
        TextEdit {
            id: edit
            opacity: box.draftHidden ? 0 : 1
            // The person writing ends a look back through the history and starts the arrows from the bottom again.
            onTextChanged: if (!box.setting) { box.searching = false; box.historyAt = box.history.length }
            // The prompt's mark stands before the first line; every line starts clear of it. (The words are moved
            // over as a whole, not padded: a TextEdit with nothing in it left its cursor where it was when its
            // padding changed, so the cursor stood on top of the prompt's words.)
            x: promptMark.visible ? promptMark.width + 9 : 0
            width: area.width - x
            wrapMode: box.command ? TextEdit.WrapAnywhere : TextEdit.Wrap
            textFormat: TextEdit.PlainText
            color: Theme.fg
            font { family: box.command ? Theme.mono : Theme.sans; pixelSize: 14 }
            selectByMouse: true
            selectionColor: Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.36)
            selectedTextColor: Theme.fg
            // The window's own cursor (see Caret.qml); the box keeps whether it is lit, for a check.
            cursorDelegate: Caret {
                owner: edit
                held: box.menuOpen
                onVisibleChanged: box.caretShown = visible
                Component.onCompleted: box.caretShown = visible
                onLitChanged: box.caretLit = lit
            }
            onCursorRectangleChanged: area.follow(cursorRectangle)
            Keys.onPressed: (event) => box.keyPressed(event)
            // A press in the words ends whatever the desktop's own input helper had open for them (the list of
            // characters a held key offers): left open, it followed the cursor to the new place. The handler only
            // watches; the press is still the text's own.
            TapHandler {
                // (It only watches presses in the words.)
                property bool pointerOnly: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onPressedChanged: if (pressed) { Qt.inputMethod.commit(); Qt.inputMethod.reset() }
            }
        }
        // The rest of the suggestion, in gray after the words.
        Text {
            visible: box.suggestion !== "" && !box.draftHidden
            x: edit.x + edit.cursorRectangle.x + 1
            y: edit.cursorRectangle.y
            width: Math.max(0, area.width - x)
            elide: Text.ElideRight
            text: box.suggestion.slice(edit.text.length).split("\n")[0]
            color: Theme.fgSubtle
            opacity: 0.7
            font: edit.font
        }
        // The prompt's mark: the shell's own prompt words, or Claude Code's `❯`.
        Text {
            id: promptMark
            visible: !box.asking && box.prefix !== ""
            y: edit.topPadding
            // A long prompt gives way so there is always room to write.
            width: Math.min(implicitWidth, area.width * 0.6)
            elide: Text.ElideLeft
            text: box.prefix
            color: Theme.fgSubtle
            font { family: Theme.mono; pixelSize: 14 }
        }
        Text {
            visible: box.asking && !box.hasText && edit.preeditText === ""
            x: edit.x + 5
            text: box.askKind === "question" ? "Or write your own answer"
                : box.askKind === "plan" ? "Or tell Claude what to change" : "Or tell Claude what to do instead"
            color: Theme.fgSubtle
            font: edit.font
        }
        // The secondary button opens the window's menu for the box.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            cursorShape: Qt.IBeamCursor
            onPressed: (mouse) => {
                edit.forceActiveFocus()
                var at = mapToItem(box, mouse.x, mouse.y)
                box.menuAsked(at.x, at.y)
            }
        }
    }
    MouseArea {
        // A press anywhere in the box that is not on the text puts the cursor in it. (It is the text field's own surface:
        // the keyboard is in the field.)
        property bool pointerOnly: true
        anchors.fill: parent
        z: -1
        cursorShape: Qt.IBeamCursor
        onPressed: edit.forceActiveFocus()
    }

    // The pictures attached (the mock's .att): a small view of each with its file's name, and a mark that takes it
    // off again.
    Flow {
        id: attached
        visible: box.pictures.length > 0
        x: 16
        anchors.top: area.bottom
        width: parent.width - 32
        height: visible ? implicitHeight : 0
        topPadding: 8
        bottomPadding: 4
        spacing: 8
        Repeater {
            id: chips
            model: box.pictures
            Rectangle {
                id: chip
                required property var modelData
                width: 4 + 44 + 8 + chipName.width + 6 + 20 + 4
                height: 36
                radius: 7
                color: Theme.bg
                border { width: 1; color: Theme.border }
                Item {
                    x: 4
                    y: 4
                    width: 44
                    height: 28
                    clip: true
                    Image {
                        anchors.fill: parent
                        source: "file://" + encodeURI(chip.modelData.path).replace(/#/g, "%23").replace(/\?/g, "%3F")
                        sourceSize { width: 176; height: 112 }
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                    }
                }
                Text {
                    id: chipName
                    x: 4 + 44 + 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 180)
                    elide: Text.ElideMiddle
                    text: chip.modelData.name
                    color: Theme.fgMuted
                    font { family: Theme.sans; pixelSize: 12 }
                }
                Rectangle {
                    id: chipOff
                    x: parent.width - 4 - 20
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20
                    height: 20
                    radius: Theme.radiusControl
                    color: offArea.pressed ? Theme.panelPick : offArea.containsMouse ? Theme.tint : "transparent"
                    activeFocusOnTab: true
                    Keys.onPressed: (event) => Keyboard.activate(event, chipOff, () => { box.dropPicture(chip.modelData.path); edit.forceActiveFocus() })
                    FocusRing { }
                    Icon { anchors.centerIn: parent; name: "x"; size: 12; color: offArea.containsMouse ? Theme.fg : Theme.fgSubtle }
                    MouseArea {
                        id: offArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { box.dropPicture(chip.modelData.path); edit.forceActiveFocus() }
                    }
                    Tooltip { text: "Take the picture off"; hovered: offArea.containsMouse; pressed: offArea.pressed }
                }
            }
        }
    }

    Item {
        id: foot
        anchors { left: parent.left; right: parent.right; top: attached.bottom }
        height: 6 + Theme.controlBox + 8

        // "Don't ask again", when Claude Code offers a rule to remember.
        Row {
            id: remember
            property bool ticked: false
            // (Shown only where the card lists no offered changes of its own; see `askOptions`.)
            visible: box.asking && box.askKind === "permission" && box.askRule !== "" && box.askOptions.length === 0
            x: 16
            height: Theme.controlBox
            y: 6
            spacing: 8
            TickBox { anchors.verticalCenter: parent.verticalCenter; on: remember.ticked }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.StyledText
                text: "Don't ask again for <font color='" + Theme.fg + "' face='" + Theme.mono + "'>"
                    + box.askRule.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") + "</font>"
                color: Theme.fgMuted
                elide: Text.ElideRight
                width: Math.min(implicitWidth, box.width - 16 - 24 - buttons.width - 24)
                font { family: Theme.sans; pixelSize: Theme.textUi }
            }
            TapHandler { onTapped: remember.ticked = !remember.ticked }
            // Tab reaches it; Space and Enter tick it or leave it.
            activeFocusOnTab: true
            Keys.onPressed: (event) => Keyboard.activate(event, remember, () => remember.ticked = !remember.ticked)
        }
        FocusRing { control: remember; around: remember; inset: 1 }
        // Which of Claude's questions is showing.
        Text {
            id: questionAt
            visible: box.asking && box.askKind === "question" && box.askQuestions.length > 1
            x: 16
            y: 6
            height: Theme.controlBox
            verticalAlignment: Text.AlignVCenter
            text: "Question " + (box.step + 1) + " of " + box.askQuestions.length
            color: Theme.fgSubtle
            font { family: Theme.sans; pixelSize: 12 }
        }

        // What Claude Code keeps under its own prompt (its mode, its hints), now that the prompt is not drawn.
        Text {
            id: footWords
            visible: !box.asking && text !== ""
            anchors { left: parent.left; leftMargin: 16; right: modelWords.visible ? modelWords.left : buttons.left; rightMargin: modelWords.visible ? 16 : 12 }
            y: 6
            height: Theme.controlBox
            verticalAlignment: Text.AlignVCenter
            text: box.guardHint !== "" ? box.guardHint
                : box.searching ? "Looking back for \u201c" + box.searchFor + "\u201d \u00b7 Ctrl R for the one before" : box.footer
            elide: Text.ElideRight
            color: box.guardHint !== "" ? Theme.warning : Theme.fgSubtle
            font { family: Theme.sans; pixelSize: 12 }
        }

        // The model, in view as long as Claude Code is in front: its own word of it is in the lines it starts with, which
        // scroll away. In a narrow box the program's hints give way to it; a line that asks something of the person does not.
        Text {
            id: modelWords
            readonly property real taken: box.asking ? (questionAt.visible ? questionAt.width + 16 : remember.visible ? remember.width + 16 : 0)
                : box.guardHint !== "" || box.searching ? Math.ceil(footWords.implicitWidth) + 16 : 0
            readonly property real room: buttons.x - 12 - 16 - taken
            visible: box.model !== "" && room >= 48
            anchors { right: buttons.left; rightMargin: 12 }
            width: Math.min(Math.ceil(implicitWidth), room)
            y: 6
            height: Theme.controlBox
            verticalAlignment: Text.AlignVCenter
            text: box.model
            elide: Text.ElideRight
            color: Theme.fgSubtle
            font { family: Theme.sans; pixelSize: 12 }
        }

        Row {
            id: buttons
            anchors { right: parent.right; rightMargin: 8; top: parent.top; topMargin: 6 }
            spacing: 4
            // The two answers, in the rail's order. With words in the text area the second becomes the main one.
            Button {
                visible: box.asking && box.askKind !== "question"
                text: box.askKind === "plan" ? "Approve" : "Allow"
                keys: box.hasText ? "" : "↵"
                primary: !box.hasText
                onClicked: box.yes()
            }
            Button {
                visible: box.asking && box.askKind !== "question"
                text: (box.askKind === "plan" ? "Keep planning" : "Deny") + (box.hasText ? " and send" : "")
                keys: box.hasText ? "↵" : "Esc"
                primary: box.hasText
                onClicked: box.deny(box.takeWords())
            }
            // Claude's questions: on to the next one, or all the answers after the last.
            Button {
                visible: box.asking && box.askKind === "question"
                text: box.lastStep ? "Answer" : "Next"
                keys: "↵"
                primary: box.stepAnswered
                off: !box.stepAnswered
                onClicked: box.next()
            }
            Button {
                visible: box.asking && box.askKind === "question"
                text: "Don't answer"
                keys: "Esc"
                onClicked: box.deny("")
            }
            // What was sent before: the caret up goes one back, the caret down one forward (Ctrl with an arrow does
            // the same). They are here and not on the arrow keys, which move through the words.
            Row {
                visible: !box.asking && box.history.length > 0
                anchors.verticalCenter: parent.verticalCenter
                rightPadding: 4
                // The settings' "Up and Down in the writing box", within reach of the hand: on, the plain arrows walk
                // what was sent before; off, they move the cursor.
                IconButton {
                    icon: "arrow-up-down"
                    tip: "Walk history with Up and Down"
                    width: 24
                    glyph: 14
                    on: box.upDown === "history"
                    hoverBackground: Theme.tint
                    onClicked: { box.upDownAsked(box.upDown === "history" ? "cursor" : "history"); edit.forceActiveFocus() }
                }
                Item { width: 4; height: 1 }
                IconButton {
                    icon: "chevron-up"
                    tip: "Previous command"
                    tipKeys: "Ctrl Up"
                    width: 24
                    glyph: 14
                    enabled: box.canOlder
                    hoverBackground: Theme.tint
                    onClicked: { box.recall(-1); edit.forceActiveFocus() }
                }
                IconButton {
                    icon: "chevron-down"
                    tip: "Next command"
                    tipKeys: "Ctrl Down"
                    width: 24
                    glyph: 14
                    enabled: box.canNewer
                    hoverBackground: Theme.tint
                    onClicked: { box.recall(1); edit.forceActiveFocus() }
                }
            }
            Button {
                visible: !box.asking && box.working
                text: "Stop"
                keys: "Esc"
                onClicked: box.stop()
            }
            Button {
                id: sendButton
                visible: !box.asking
                text: box.command ? "Run" : "Send"
                keys: "↵"
                primary: box.canSend
                off: !box.canSend
                onClicked: { box.submit(); edit.forceActiveFocus() }
            }
        }
    }
}
