import QtQuick
import Ectoshell

// The Chart panel (the mock's done_col): a chart Claude drew from a Vega-Lite description, with its rows as a table
// under it. The drawing is a page of Ectoshell's own (ChartPage.qml); this is the frame around it.
//
// Pointing (the mock's chart_pointed): the pointer button here switches the page's pointing on; the page marks a mark
// and says what was pointed at (`said("pointed", message)`), which this panel passes to the window.
Item {
    id: panel
    // The chart showing: {title, url, atMs}, or null.
    property var chart: null
    // Whether there is a Claude Code in the session to tell. The window says.
    property bool listener: false
    property bool pointing: false
    signal said(string what, string text)
    onListenerChanged: { if (!listener) pointing = false; tellPage() }
    onPointingChanged: tellPage()
    onChartChanged: { savedAs = ""; notice = ""; tellPage() }
    // The page is told what it needs to point: it is made when its chart is first shown, so everything is told again
    // once it has a title to read.
    function tellPage() {
        view.tell("title", chart ? chart.title : "")
        view.tell("listener", listener)
        view.tell("pointing", pointing && listener)
    }
    // How this chart's page says the drawing went: "" while it draws, then "ok:<rows>" or "error:<why>". The page
    // names itself in its title ("chart:3:ok:7"), so the last chart's word is never taken for this one's.
    readonly property string outcome: {
        var mine = chart ? "chart:" + (/chart-(\d+)\.html$/.exec(chart.url) || [0, ""])[1] + ":" : "none"
        var title = String(view.pageTitle || "")
        return title.indexOf(mine) === 0 ? title.slice(mine.length) : ""
    }
    readonly property int rows: outcome.indexOf("ok:") === 0 ? parseInt(outcome.slice(3)) : 0
    // The rest of what the page says: whether the chart is bars or a line, whether it can be turned into the other,
    // and how many changes the person has made to its rows.
    readonly property var said_: outcome.indexOf("ok:") === 0 ? outcome.split(":") : []
    readonly property string mark: said_.length > 2 ? said_[2] : ""
    readonly property bool canSwitch: said_.length > 3 && said_[3] === "1"
    readonly property int edits: said_.length > 4 ? parseInt(said_[4]) : 0
    // The chart as a picture file's text, to be saved; and the name it was last saved under.
    signal save(string svg)
    property string savedAs: ""

    // The session's way of opening an address in another program, which tells the function it is given whether the desktop took
    // it; and what the foot says of an open the desktop did not take, until another chart shows or a few seconds pass.
    property var opener: null
    property string notice: ""
    Timer { id: noticeTimer; interval: 8000; onTriggered: panel.notice = "" }
    function openOutside() {
        if (chart === null)
            return
        var told = (ok) => {
            if (ok) {
                notice = ""
            } else {
                notice = "The desktop did not open this chart in a program."
                noticeTimer.restart()
            }
        }
        if (opener)
            opener(chart.url, told)
        else
            told(Qt.openUrlExternally(chart.url))
    }

    property double now: Date.now()
    Timer { interval: 1000; running: panel.visible; repeat: true; triggeredOnStart: true; onTriggered: panel.now = Date.now() }

    Item {
        id: tool
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.barHeight
        Text {
            anchors { left: parent.left; leftMargin: 14; right: kind.visible ? kind.left : download.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            elide: Text.ElideRight
            text: panel.chart ? panel.chart.title : ""
            color: Theme.fg
            font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.DemiBold }
        }
        // Bars or a line (the mock's .seg), for a chart that is one of the two.
        Segmented {
            id: kind
            visible: panel.canSwitch
            anchors { right: download.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
            choices: [ { "key": "bar", "name": "Bars" }, { "key": "line", "name": "Line" } ]
            current: panel.mark
            onPicked: (key) => view.tell("mark", key)
        }
        // Save the chart as a picture file.
        IconButton {
            id: download
            anchors { right: pointer.left; rightMargin: 2; verticalCenter: parent.verticalCenter }
            icon: "download"
            tip: "Download the chart"
            enabled: panel.rows > 0 || panel.outcome.indexOf("ok:") === 0
            onClicked: view.tell("svg", null)
        }
        // Point at a mark for Claude; offered while there is a Claude Code in the session to tell, and a chart drawn.
        IconButton {
            id: pointer
            anchors { right: open.left; rightMargin: 2; verticalCenter: parent.verticalCenter }
            icon: "mouse-pointer-click"
            tip: "Point at something for Claude"
            enabled: panel.listener && panel.rows > 0
            on: panel.pointing
            onClicked: panel.pointing = !panel.pointing
        }
        // Open the chart's page in your own browser.
        IconButton {
            id: open
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            icon: "external-link"
            tip: "Open in your browser"
            enabled: panel.chart !== null
            onClicked: panel.openOutside()
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 1
            color: Theme.panelRule
        }
    }

    OffscreenPanel {
        id: view
        anchors { left: parent.left; right: parent.right; top: tool.bottom; bottom: foot.top }
        source: Qt.resolvedUrl("ChartPage.qml")
        url: panel.chart ? panel.chart.url : ""
        running: panel.chart !== null
        // The page's title, read on a short tick: the panel item offers properties by name, not as bindings.
        property string pageTitle: ""
        Timer { interval: 150; running: panel.chart !== null; repeat: true; onTriggered: view.pageTitle = String(view.pageProperty("title") || "") }
        onPageTitleChanged: panel.tellPage()
        // The mark was pointed at and a note written: the words go on to the window. Escape on the chart's page
        // with nothing marked switches pointing off here, where the button is.
        onSaid: (what, text) => {
            if (what === "pointing" && text === "off")
                panel.pointing = false
            else if (what === "svg")
                panel.save(text)
            else
                panel.said(what, text)
        }
    }

    PanelFoot {
        id: foot
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        icon: "chart-column"
        news: !panel.chart ? ""
            : panel.notice !== "" ? panel.notice
            : panel.savedAs !== "" ? "<font color='" + Theme.fgMuted + "'><b>You</b></font> saved the chart as " + panel.savedAs.replace(/&/g, "&amp;").replace(/</g, "&lt;")
            : panel.edits > 0 ? "<font color='" + Theme.fgMuted + "'><b>You</b></font> changed the chart's rows"
            : "<font color='" + Theme.fgMuted + "'><b>" + (panel.chart.by || "Claude") + "</b></font> opened the chart " + Words.span(panel.now - panel.chart.atMs) + " ago"
        note: panel.rows > 0 ? Words.count(panel.rows, "row") : ""
    }

    // The keyboard to the chart's page, where its table is.
    function takeKeys() { view.forceActiveFocus() }

    // For checks: what the panel and its page hold.
    function facts() {
        var out = view.tell("facts", null) || {}
        out.mark = mark
        out.canSwitch = canSwitch
        out.edits = edits
        out.savedAs = savedAs
        out.chart = chart
        out.rows = rows
        out.outcome = outcome
        out.news = foot.news
        out.panelListener = listener
        out.panelPointing = pointing
        out.pointerEnabled = pointer.enabled
        out.pageAt = [view.x, view.y]
        var w = view.mapToItem(null, 0, 0)
        out.pageInWindow = [w.x, w.y]
        return out
    }
    // For checks: where the button that opens the chart in another program is, in the window's pixels.
    function openButtonAt() {
        var o = open.mapToItem(null, open.width / 2, open.height / 2)
        return [o.x, o.y]
    }
    // For checks: what a person's hand does to the panel. A press goes through the real window's whole path.
    function step(s) {
        if (s.pointing !== undefined) pointing = s.pointing && listener
        if (s.listMarks) view.tell("listMarks", null)
        if (s.pressMark) {
            // A press by a mark: [index, share across, share down, pixels down], the marks being the page's own drawing.
            var m = (view.tell("facts", null) || {}).marks[s.pressMark[0]]
            var at = [m[0] + s.pressMark[1] * m[2], m[1] + s.pressMark[2] * m[3] + (s.pressMark[3] || 0)]
            view.hostPointer(1, at[0], at[1])
            view.hostPointer(2, at[0], at[1])
        }
        if (s.another) chart = { title: chart.title + " again", url: chart.url + "?again", atMs: chart.atMs }
        if (s.press) { view.hostPointer(1, s.press[0], s.press[1]); view.hostPointer(2, s.press[0], s.press[1]) }
        if (s.mark) view.tell("mark", s.mark)
        if (s.cell) view.tell("cell", s.cell)
        if (s.addRow) view.tell("addRow", null)
        if (s.addColumn) view.tell("addColumn", null)
        if (s.removeRow !== undefined) view.tell("removeRow", s.removeRow)
        if (s.renameColumn) view.tell("renameColumn", s.renameColumn)
        if (s.pasteRows) view.tell("pasteRows", s.pasteRows)
        if (s.save) view.tell("svg", null)
        if (s.readRows) view.tell("rows", null)
        if (s.where) view.tell("where", null)
        // A press with the primary button in a cell of the table, as it was found by `where`: [row (-1 the heading), column's name], or on
        // the table's "Add a row" and "Add a column": ["add", "row" or "column"]. And `hoverCell` rests the pointer in a cell
        // the same way (the mark that takes a row out shows under it).
        var cellSpot = (which) => {
            var found = JSON.parse((view.tell("facts", null) || {}).whereNow || "{}")
            var box = which[0] === "add" ? (found.add || []).find(a => a.add === which[1])
                : (found.cells || []).find(c => c.row === which[0] && c.column === which[1])
            return box ? [box.rect[0] + box.rect[2] / 2, box.rect[1] + box.rect[3] / 2] : null
        }
        if (s.pressCell) {
            var spot = cellSpot(s.pressCell)
            if (spot) {
                view.hostPointer(1, spot[0], spot[1])
                view.hostPointer(2, spot[0], spot[1])
            }
        }
        if (s.hoverCell) {
            var over = cellSpot(s.hoverCell)
            if (over)
                view.hostPointer(0, over[0], over[1])
        }
        // Keys through the real window to the page: [key, modifiers, the words it types].
        if (s.key) view.hostKey(s.key[0], s.key[1] || 0, s.key[2] || "")
        if (s.note !== undefined) view.tell("note", s.note)
        if (s.escape) view.tell("escape", null)
    }
}
