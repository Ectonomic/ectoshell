import QtQuick

// The program's own typing helps, for the writing box. The box is the window's own text field, so by itself the
// program in the terminal never sees a key until the words are sent, and its helps have nothing to answer: the
// shell's Tab, Claude Code's list of commands after a slash and of files after an at sign. This gives them back
// by letting the program see the words:
//
//   With Claude Code in front, what is written in the box is typed into Claude Code's own line as it is written
//   (`held` is what that line holds). Claude Code then draws its own list under its prompt box, which the window
//   shows as the writing box's menu, above the box (see HelpList.qml). While the list shows, the arrows, Tab, Enter
//   and Escape go to Claude Code, a press on a row takes it, and what Claude Code then makes of its line is read
//   back into the box.
//
//   At a shell's prompt nothing is typed until Tab is pressed. Then the words before the cursor are typed into
//   the shell with a Tab after them, what the shell made of them is read back into the box, and the shell's line
//   is emptied again. A second Tab is sent when the first changed nothing, as a person presses it, so the shell
//   lists what the words could mean in the terminal.
//
// The program's own line is read from the screen up to its cursor (TerminalView's `tailLine`), which leaves out
// what a program suggests in gray after it.
Item {
    id: helps
    required property var term
    required property var box
    // The program in front this moment: a function, asked before words are taken from "Claude Code's line". What
    // this is told of the program (`kind`) is read a few times a second, and for that long after Claude Code has
    // ended the screen can still look like its prompt box with the shell's own words in it.
    property var frontNow: function () { return "claude" }
    // Whose helps: "claude", "shell", or "" for none (no box, a question being answered, another program).
    property string kind: ""
    // Claude Code is the program in front, whether its prompt box is up or not. A redraw can lose the prompt for a moment
    // (`kind` is then ""), and Claude Code's line still holds what was typed into it.
    property bool claudeFront: false
    // What Claude Code's own line holds, as far as this knows.
    property string held: ""
    // The most characters Claude Code's line can hold by what was typed into it, whatever the screen shows: a Claude Code
    // that is slow to keep up shows a line that is behind.
    property int typed: 0
    // The words in the box are not typed into Claude Code: they hold what cannot be typed and erased a key at a
    // time (a pasted page, a tab, characters of several parts). They go as a paste when sent, as before.
    property bool unheld: false
    // Something asked of the program is being waited for. Keys pressed meanwhile are kept and written after.
    property bool busy: false
    // The box's words are being set from what the program holds: not to be typed back into it.
    property bool adopting: false
    property string pending: ""
    property bool pendingSend: false
    // Claude Code's own list is showing under its prompt.
    readonly property bool listShowing: kind === "claude" && term.tailListHeight > 0 && box.hasText
    // The box's menu (HelpList.qml), which shows the rows of Claude Code's list whose name holds what is typed.
    // The keys follow what the menu shows: with rows of Claude Code's but none showing, there is no list to the
    // person, and nothing of Claude Code's unseen choice is taken.
    property var menu: null
    readonly property bool listUsable: listShowing && (menu === null || menu.items.length > 0)
    // For a check: what has been typed into the program by this, in order.
    property var typedOut: []

    onClaudeFrontChanged: emptied()
    onKindChanged: {
        if (kind === "claude")
            reconcile()
        else if (claudeFront)
            lostAt = Date.now()
    }
    // When Claude Code's prompt was last lost.
    property double lostAt: 0
    // Claude Code's line is empty: its words were sent, or this is another Claude Code.
    function emptied() {
        held = ""
        typed = 0
    }

    function out(bytes) {
        if (bytes === "")
            return
        typedOut = typedOut.concat([bytes])
        var erased = bytes.split("\u007f").length - 1
        typed = Math.max(0, typed - erased) + bytes.length - erased
        term.sendText(bytes)
    }
    // Words that can be typed and erased a key at a time.
    function plain(words) {
        return words.length <= 1500 && !/[\u0000-\u0009\u000b-\u001f\u007f̀-ͯ‍️\ud800-\udfff]/.test(words)
    }
    // Two readings of the same words: Claude Code folds a long line by itself, which reads as a new line.
    function same(a, b) { return a.replace(/\s+/g, " ") === b.replace(/\s+/g, " ") }

    // Make Claude Code's own line hold what the box holds: erase back to where they part, and type the rest.
    function sync() {
        if (kind !== "claude" || busy || adopting)
            return
        var words = box.text
        if (words === "")
            unheld = false
        else if (!unheld && (!plain(words) || words.length - held.length > 300))
            unheld = true
        var want = unheld ? "" : words
        if (want === held)
            return
        var p = 0
        while (p < held.length && p < want.length && held[p] === want[p])
            p++
        // A new line is a backslash and Enter to Claude Code.
        out("\u007f".repeat(held.length - p) + want.slice(p).replace(/\n/g, "\\\r"))
        held = want
    }
    // Empty Claude Code's own line, whatever it holds. Erasing an empty line does nothing there.
    function clearProgram() {
        var most = Math.max(held.length, typed, term.tailLineKnown ? term.tailLine.length : 0)
        out("\u007f".repeat(most + 16))
        emptied()
    }

    // Waiting on the program: `pred` says when it has answered (without one: when the screen has been still for
    // three looks), no sooner than `least` and no later than `most` milliseconds. When the program in front is
    // another by then (Claude Code left, a command started), the answer is lost: `lost` runs in place of `then`.
    property var waiting: null
    Timer { id: look; interval: 30; repeat: true; onTriggered: helps.step() }
    function wait(pred, least, most, then, lost) {
        waiting = { "pred": pred, "least": least, "most": most, "then": then, "lost": lost, "kind": kind, "started": Date.now(), "last": "", "still": 0 }
        busy = true
        look.start()
    }
    function step() {
        var w = waiting
        if (w === null) {
            look.stop()
            return
        }
        term.refreshTail()
        var seen = term.tailLine + "\u0000" + term.stats().bytesIn
        w.still = seen === w.last ? w.still + 1 : 0
        w.last = seen
        var waited = Date.now() - w.started
        if (kind === w.kind && waited < w.most && (waited < w.least || !(w.pred ? w.pred() : w.still >= 3)))
            return
        waiting = null
        look.stop()
        busy = false
        if (kind === w.kind) {
            w.then()
        } else {
            if (w.lost)
                w.lost()
            // What the new program's own line holds was not looked at while this was waiting.
            if (!busy)
                reconcile()
        }
        if (!busy)
            flush()
    }
    // What was pressed while waiting, then the box and the program made to agree again.
    function flush() {
        if (pending !== "") {
            var words = pending
            pending = ""
            box.insertWords(words)
        }
        sync()
        if (pendingSend) {
            pendingSend = false
            box.submit()
        }
    }

    // Take what Claude Code's own line holds as the truth, when the two may have parted (it was just found
    // again, or a key went to it that this does not follow), and type the box's words from there. A line that holds the
    // beginning of what was typed is behind, not another: what was typed is still on its way, and is not typed again.
    function behind(line) { return line !== "" && held.replace(/\s+/g, " ").startsWith(line.replace(/\s+/g, " ")) }
    function reconcile() {
        if (kind !== "claude" || busy)
            return
        wait(null, 90, 500, function () {
            if (kind === "claude" && term.tailKind === "claude" && frontNow() === "claude" && term.tailLineKnown && !same(term.tailLine, held) && !behind(term.tailLine))
                held = term.tailLine
        })
    }

    // Set the box's words from what the program made of them: the part the two share stays as the person wrote
    // it, and the rest is the program's.
    // For a check: what the last words taken from the program were, and how things stood then.
    property var lastAdopt: null
    function adopt(actual, after) {
        lastAdopt = { "actual": actual, "kind": kind, "tailKind": term.tailKind, "found": term.tailFound, "known": term.tailLineKnown, "box": box.text, "at": Date.now() }
        var words = box.text.slice(0, box.text.length - after.length), i = 0, j = 0
        while (i < words.length && j < actual.length && (words[i] === actual[j] || (/\s/.test(words[i]) && /\s/.test(actual[j])))) {
            i++
            j++
        }
        var next = words.slice(0, i) + actual.slice(j)
        adopting = true
        box.text = next + after
        box.cursorPosition = next.length
        adopting = false
        return next
    }

    // A key that takes from Claude Code's list (Tab, Enter) goes to Claude Code, and its line is read back. An
    // empty line after Enter, or no prompt at all, is a command that ran or words that were sent.
    function takeFromList(key) {
        var before = term.tailLine, words = box.text
        function taken() {
            emptied()
            adopting = true
            box.keep(words)
            box.text = ""
            adopting = false
        }
        out(key)
        wait(function () { return term.tailFound && term.tailLineKnown && term.tailLine !== before }, 60, 700, function () {
            // (The line read must be Claude Code's own. When the key ended Claude Code, the terminal may already be
            // reading the shell's line while this still thinks Claude Code is in front: the shell's prompt was
            // then taken for Claude Code's line and put in the box.)
            if (frontNow() !== "claude" || term.tailKind !== "claude" || !term.tailFound || !term.tailLineKnown || (key === "\r" && term.tailLine === ""))
                taken()
            else
                held = adopt(term.tailLine, "")
        }, taken)
    }

    // A row of the list pressed with the pointer, so many rows down from the chosen one: the arrows take Claude
    // Code's own choice there, and it is taken as Tab takes it.
    function arrows(steps) {
        for (var i = 0; i < Math.abs(steps); i++)
            term.sendKey(steps > 0 ? Qt.Key_Down : Qt.Key_Up, 0, "")
    }
    // Tab or Enter with the menu showing: Claude Code's own choice is first brought onto a row the menu shows,
    // when it is on one the menu does not.
    function takeShown(key) {
        var steps = menu !== null ? menu.stepsToShown() : 0
        if (steps === 0) {
            takeFromList(key)
            return
        }
        arrows(steps)
        wait(null, 60, 600, function () { if (listShowing) takeFromList(key) })
    }
    function pickFromList(steps) {
        if (!listShowing || busy)
            return
        arrows(steps)
        if (steps === 0)
            takeFromList("\t")
        else
            wait(null, 60, 600, function () { if (listShowing) takeFromList("\t") })
    }

    // Tab at a shell's prompt.
    function completeInShell() {
        var at = box.cursorPosition, before = box.text.slice(0, at), after = box.text.slice(at)
        term.refreshTail()
        if (before.trim() === "" || /[\u0000-\u001f\u007f]/.test(before) || !term.tailLineKnown)
            return
        // The shell's own line is empty, so what it holds up to its cursor is its prompt, blanks and all.
        var prompt = term.tailLine, tabs = 1, asked = 0
        function done(got) {
            // The shell puts a blank after a name it finished; one already there is that blank.
            if (got !== null && got !== before)
                adopt(got, got.endsWith(" ") && after.startsWith(" ") ? after.slice(1) : after)
            // Ctrl U empties the shell's line. The box's prompt words are not read again until it has.
            out("\u0015")
            wait(function () { return term.tailLineKnown && term.tailLine === prompt }, 0, 500, function () {})
        }
        function read() {
            var line = term.tailLineKnown ? term.tailLine : ""
            if (!term.tailLineKnown || !line.startsWith(prompt)) {
                // The shell asks before it lists a great many, and pages a long list: no, and enough.
                if (asked < 3) {
                    asked++
                    out(/--More--/.test(line) ? "q" : "n")
                    wait(null, 90, 1200, read)
                    return
                }
                out("\u0003")
                wait(null, 90, 600, function () {})
                return
            }
            var got = line.slice(prompt.length)
            if (got === before && tabs === 1) {
                tabs = 2
                out("\t")
                wait(null, 150, 1500, read)
                return
            }
            done(got)
        }
        out(before + "\t")
        wait(null, 150, 1500, read)
    }

    // A key pressed in the box. True when it was taken here.
    function key(event) {
        if (kind === "")
            return false
        var mods = event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)
        var enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter
        if (busy) {
            // The program is answering: what is typed meanwhile is written when it has.
            if (enter && mods === 0)
                pendingSend = true
            else if (event.text && event.text.length > 0 && event.text.charCodeAt(0) >= 32 && event.text !== "\u007f")
                pending += event.text
            return true
        }
        if (event.key === Qt.Key_Tab && mods === 0) {
            if (kind === "shell")
                completeInShell()
            else if (listUsable)
                takeShown("\t")
            return true
        }
        if (listUsable && mods === 0) {
            if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
                var by = event.key === Qt.Key_Down ? 1 : -1
                arrows(menu !== null ? menu.stepFor(by) : by)
                return true
            }
            if (enter) {
                takeShown("\r")
                return true
            }
            if (event.key === Qt.Key_Escape) {
                term.sendKey(Qt.Key_Escape, 0, "")
                return true
            }
        }
        return false
    }

    // Send the box's words to the program. Typed into Claude Code already, they go with Enter alone once its own
    // line shows them; otherwise as a paste and Enter, with Claude Code's line emptied first.
    // How many pictures Claude Code's own line holds, by its marks for them ("[Image #1]").
    function picturesHeld() { return term.tailLineKnown ? (term.tailLine.match(/\[Image #\d+\]/g) || []).length : 0 }
    // Words with pictures. Claude Code takes a picture as it takes a dropped file: a paste that is the file's path
    // and nothing else, which it shows as "[Image #1]". Its own line is emptied, each picture is pasted and seen to
    // arrive before the next, then the words are pasted, and Enter sends them all.
    function sendWithPictures(words, pictures) {
        var left = pictures.slice()
        clearProgram()
        unheld = false
        var done = function () {
            if (words !== "")
                term.paste(" " + words)
            wait(null, 120, 1500, function () { term.sendKey(Qt.Key_Return, 0, "\r"); emptied() }, function () { held = "" })
        }
        var next = function () {
            if (left.length === 0) {
                done()
                return
            }
            var before = picturesHeld()
            term.paste(left.shift())
            // A file Claude Code does not take as a picture stays in its line as the file's name, which Claude
            // can still open; the rest follow either way.
            wait(function () { return picturesHeld() > before }, 120, 4000, next, function () { held = "" })
        }
        // The erasing is seen to before the first picture goes in.
        wait(null, 60, 600, next, function () { held = "" })
    }
    // How long words sent to Claude Code wait for a prompt that is being drawn again, or for a line that is behind.
    readonly property int sendPatience: 3000
    function send(words, pictures, since) {
        since = since || Date.now()
        // The prompt was there a moment ago. Nothing is written until the prompt is back (`lost`: the kind changed), or has
        // been gone too long for a redraw.
        if (kind === "" && claudeFront && Date.now() - lostAt < 1000 && Date.now() - since < sendPatience) {
            wait(function () { return false }, 0, 1000, function () { sendWritten(words, since) }, function () { send(words, pictures, since) })
            return
        }
        if (kind === "claude" && pictures && pictures.length > 0) {
            sendWithPictures(words, pictures)
            return
        }
        // Claude Code has a list up with a row chosen, and the menu shows none of its rows (no name holds what is
        // typed). Enter would run that unseen choice. Escape closes Claude Code's list and leaves its line as it is
        // (seen with Claude Code 2.1.328), and the words then go as written.
        if (kind === "claude" && term.tailListHeight > 0 && menu !== null && menu.items.length === 0 && menu.claudeChosen >= 0) {
            term.sendKey(Qt.Key_Escape, 0, "")
            wait(null, 120, 600, function () { sendWritten(words, since) }, function () { held = "" })
            return
        }
        sendWritten(words, since)
    }
    function sendWritten(words, since) {
        if (kind === "claude" && !unheld && held === words && term.tailLineKnown) {
            wait(function () { return term.tailLineKnown && same(term.tailLine, words) }, 0, 400, function () {
                if (term.tailLineKnown && same(term.tailLine, words)) {
                    out("\r")
                } else {
                    clearProgram()
                    term.paste(words)
                    term.sendKey(Qt.Key_Return, 0, "\r")
                }
                emptied()
            }, function () {
                // Claude Code's prompt went while its line was being read. It is looked at again once it is back; a
                // Claude Code that is gone holds the words, and Enter sends them.
                if (claudeFront)
                    send(words, [], since)
                else
                    out("\r")
            })
            return
        }
        if (kind === "claude" || typed > 0)
            clearProgram()
        term.paste(words)
        term.sendKey(Qt.Key_Return, 0, "\r")
        emptied()
        unheld = false
    }

    // What this knows, for a check.
    function facts() {
        return { kind: kind, held: held, unheld: unheld, busy: busy, listShowing: listShowing, listUsable: listUsable, typedOut: typedOut,
                 line: term.tailLine, lineKnown: term.tailLineKnown, listHeight: term.tailListHeight, lastAdopt: lastAdopt, now: Date.now() }
    }
}
