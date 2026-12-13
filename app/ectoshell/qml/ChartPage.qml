import QtQuick
import QtWebEngine

// The Chart panel's page: a web view on the page Ectoshell wrote for the chart (chart/chart.html), with nothing
// around it. The page tells how the drawing went through its title: "chart:ok:<rows>" or "chart:error:<why>".
//
// Pointing (the mock's chart_pointed): with pointing on, a press on the chart does not reach it. A press on a mark
// (a bar, a point) marks it the way the mock draws a pinned bar, a note opens above it, and the chart's title with
// the mark's own values (the ones its tooltip shows) and the note go to Claude as your message (the window sends them;
// this page only says `said("pointed", message)`). A press on nothing marks nothing.
Rectangle {
    id: page
    property alias url: web.url
    readonly property string title: web.title
    color: Theme.panel

    // The chart's own title, as Claude gave it, and whether there is a Claude Code in the session to tell. The
    // window says (through the panel's `tell`).
    property string chartTitle: ""
    property bool listener: false
    property bool pointing: false
    // What was pointed at: {kind, values, x, y, w, h, round} in the page's pixels, or null.
    property var pointed: null
    property bool noteSent: false
    property string noteText: ""
    // For checks: the marks the page draws, as [x, y, width, height] in the page's pixels.
    property var marks: []
    // The chart's rows as they stand, as JSON, once asked for (a check reads them).
    property string rowsNow: ""
    // Where the table's cells are drawn and which has the keyboard, as JSON, once asked for (a check reads it).
    property string whereNow: ""
    signal said(string what, string text)

    function told(what, value) {
        if (what === "title") {
            chartTitle = value
        } else if (what === "listener") {
            listener = value
            if (!value)
                pointing = false
        } else if (what === "pointing") {
            pointing = value && listener
        } else if (what === "pointAt") {
            pointAt(value[0], value[1])
        } else if (what === "note") {
            sendNote(value)
        } else if (what === "escape") {
            return pressEscape()
        } else if (what === "mark") {
            // Bars or a line: the page draws the same rows the other way.
            letGo()
            web.runJavaScript("ectoChart.setMark(" + JSON.stringify(String(value)) + ")", WebEngineScript.MainWorld)
        } else if (what === "cell") {
            // A changed cell of the table under the chart: [row, column, text]. And "addRow".
            letGo()
            web.runJavaScript("ectoChart.setCell(" + Number(value[0]) + "," + JSON.stringify(String(value[1])) + "," + JSON.stringify(String(value[2])) + ")", WebEngineScript.MainWorld)
        } else if (what === "addRow") {
            letGo()
            web.runJavaScript("ectoChart.addRow()", WebEngineScript.MainWorld)
        } else if (what === "addColumn") {
            letGo()
            web.runJavaScript("ectoChart.addColumn()", WebEngineScript.MainWorld)
        } else if (what === "removeRow") {
            web.runJavaScript("ectoChart.removeRow(" + Number(value) + ")", WebEngineScript.MainWorld)
        } else if (what === "renameColumn") {
            // A column's new name: [from, to].
            web.runJavaScript("ectoChart.renameColumn(" + JSON.stringify(String(value[0])) + "," + JSON.stringify(String(value[1])) + ")", WebEngineScript.MainWorld)
        } else if (what === "pasteRows") {
            // Rows pasted into a cell: [row, column, text].
            web.runJavaScript("ectoChart.pasteRows(" + Number(value[0]) + "," + JSON.stringify(String(value[1])) + "," + JSON.stringify(String(value[2])) + ")", WebEngineScript.MainWorld)
        } else if (what === "svg") {
            // The chart as a picture file's text, said back as `said("svg", text)`.
            web.runJavaScript("ectoChart.svg()", WebEngineScript.MainWorld, function(text) { if (text) page.said("svg", text) })
        } else if (what === "rows") {
            web.runJavaScript("ectoChart.rows()", WebEngineScript.MainWorld, function(text) { page.rowsNow = text || "" })
        } else if (what === "where") {
            web.runJavaScript("ectoChart.where()", WebEngineScript.MainWorld, function(text) { page.whereNow = text || "" })
        } else if (what === "listMarks") {
            web.runJavaScript("JSON.stringify(Array.from(document.querySelectorAll('g.role-mark path')).map(function(e) { var r = e.getBoundingClientRect(); return [r.left, r.top, r.width, r.height]; }))",
                              WebEngineScript.MainWorld, function(found) { page.marks = found ? JSON.parse(found) : [] })
        } else if (what === "facts") {
            return { listener: listener, pointing: pointing, pointed: pointed, noteSent: noteSent, noteText: noteText, marks: marks,
                     noteShown: note.visible, noteAt: [note.x, note.y, note.width, note.height], pinAt: [pin.x, pin.y, pin.width, pin.height],
                     size: [width, height], chartTitle: chartTitle, rowsNow: rowsNow, whereNow: whereNow }
        }
        return null
    }
    onPointingChanged: letGo()
    function letGo() {
        pointed = null
        noteSent = false
        noteText = ""
    }
    // Escape lets go of the mark, and then switches pointing off (the window is told, as it holds the button).
    function pressEscape() {
        if (pointed !== null) {
            letGo()
        } else if (pointing) {
            pointing = false
            page.said("pointing", "off")
        } else {
            return false
        }
        return true
    }
    // The chart's own page finds the mark: Vega's scene is what knows a bar from the empty plot, and it lives in the
    // page's own scripts, so this one runs in the page's world, not apart from it as the Browser panel's does.
    function pointAt(x, y) {
        if (!pointing)
            return
        web.runJavaScript("markAt(" + Number(x) + "," + Number(y) + ")", WebEngineScript.MainWorld, function(found) {
            if (!page.pointing)
                return
            page.noteSent = false
            page.noteText = ""
            page.pointed = found ? JSON.parse(found) : null
            if (page.pointed !== null)
                note.begin()
        })
    }
    // The mark in words, as Claude is told it: the chart, the mark and its values.
    function pointedWords() {
        var p = pointed
        var values = p.values.map(v => v[0] !== "" ? v[0] + ": " + v[1] : v[1]).join(", ")
        return "I pointed at a " + p.kind + " in the chart \"" + chartTitle + "\" in the Chart panel" + (values !== "" ? " (" + values + ")" : "") + "."
    }
    function sendNote(text) {
        if (pointed === null || noteSent || !listener)
            return
        noteText = text
        noteSent = true
        page.said("pointed", pointedWords() + (text !== "" ? " " + text : ""))
    }

    WebEngineView {
        id: web
        anchors.fill: parent
        backgroundColor: Theme.panel
        settings.scrollAnimatorEnabled: true
        // The page is a file on this machine and loads only the files beside it.
        settings.localContentCanAccessFileUrls: true
        settings.localContentCanAccessRemoteUrls: false
        // A press on a link inside a chart opens nothing here.
        onNewWindowRequested: (request) => {}
        // What was pointed at belongs to the chart it was on, at the size it was drawn at.
        onUrlChanged: page.letGo()
        onLoadingChanged: (load) => { if (load.status === WebEngineView.LoadStartedStatus) page.letGo() }
    }
    onWidthChanged: letGo()
    onHeightChanged: letGo()

    // While pointing, presses stop here. The wheel still scrolls the page, and lets go of the mark, which would no
    // longer sit on what it marks.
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
        // The mark (the mock's .c.pinned .bar): a line of the brand's lime around the mark, set off from it by a
        // line of the panel's ground.
        Rectangle {
            id: gap
            visible: page.pointed !== null
            x: pin.x + 2
            y: pin.y + 2
            width: pin.width - 4
            height: pin.height - 4
            radius: Math.max(0, pin.radius - 2)
            color: "transparent"
            border { width: 2; color: Theme.panel }
        }
        Rectangle {
            id: pin
            visible: page.pointed !== null
            x: page.pointed ? page.pointed.x - 4 : 0
            y: page.pointed ? page.pointed.y - 4 : 0
            width: page.pointed ? page.pointed.w + 8 : 0
            height: page.pointed ? page.pointed.h + 8 : 0
            radius: page.pointed ? page.pointed.round + 4 : 0
            color: "transparent"
            border { width: 2; color: Theme.brand }
        }
        PointNote {
            id: note
            visible: page.pointed !== null
            width: 214
            // Above the mark, its right edge a little past the mark's middle (the mock's note over the pinned bar).
            // A tall bar leaves no room above; then the note stands beside it, to its right or, there being no
            // room, to its left, so it covers neither the mark nor the axis. Always inside the page.
            readonly property bool roomAbove: pin.y - 12 - height >= 8
            readonly property bool roomRight: pin.x + pin.width + 12 + width <= over.width - 8
            x: roomAbove ? Math.max(8, Math.min(pin.x + pin.width / 2 + 28 - width, over.width - width - 8))
                         : Math.max(8, roomRight ? pin.x + pin.width + 12 : pin.x - 12 - width)
            y: roomAbove ? pin.y - 12 - height : Math.max(8, Math.min(pin.y, over.height - height - 8))
            sent: page.noteSent
            sentText: page.noteText
            onSend: (text) => page.sendNote(text)
            onLetGo: page.letGo()
        }
    }
    Keys.onEscapePressed: (event) => { if (!page.pressEscape()) event.accepted = false }
}
