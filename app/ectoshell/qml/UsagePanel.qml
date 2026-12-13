import QtQuick
import QtQuick.Shapes

// The Usage panel (the mock's usage_panel, section 05.13): how much of each of the plan's limits is used, and two
// graphs of the one picked. The switch at the top names every limit with its percent. Under it: the percent, a bar
// with a mark for how much of the limit's time has gone, and when it resets. The first graph is the limit's time so
// far: the line of what is used, climbing to the plan's own figure, over a dashed line for an even pace. The
// second is the days (the half hours of a five-hour limit): a bar for each, split by model, with its share over
// it. The sentence under them says when the limit would run out at this pace.
//
// The percents and the resets are Claude Code's own. The days are worked out here from the records Claude Code
// keeps on this machine (see ecto_claude::usage), so a day's share is an estimate and the total is not.
Item {
    id: panel
    // The limits to show: a list of {name, value, resets, period, models, resetsAt} (see PlanLimits).
    property var limits: []
    // What this machine's records say was used: {step, models: [{id, name}], spent: [[seconds, model, weight]]},
    // or null before the first reading.
    property var spent: null
    // When the limits were last read, in milliseconds since 1970; 0 before the first reading.
    property double readMs: 0
    // The time the panel draws for. A check sets `clock` (milliseconds since 1970) to hold it still.
    property double clock: 0
    property double now: clock > 0 ? clock : Date.now()
    Timer { interval: 30000; running: panel.visible && panel.clock === 0; repeat: true; triggeredOnStart: true; onTriggered: panel.now = Date.now() }

    // The limit picked, by name; the first one Claude Code lists until the person picks.
    property string picked: ""
    readonly property var limit: limits.find(l => l.name === picked) || (limits.length > 0 ? limits[0] : null)

    // What a limit runs over, by Claude Code's word for it: how long, and how many bars the graph gives it.
    readonly property var periods: ({
        "week": { "seconds": 604800, "slots": 7, "each": "day", "all": "week" },
        "session": { "seconds": 18000, "slots": 10, "each": "half hour", "all": "5 hours" }
    })
    // The models that take a shade of their own: those with at least this share of the records' use, by name.
    // The rest are drawn together as Other.
    readonly property real ownColorFrom: 0.005
    readonly property var colored: {
        if (!spent)
            return []
        var by = {}, rate = {}, all = 0
        for (var i = 0; i < spent.spent.length; i++) {
            var name = spent.models[spent.spent[i][1]].name
            by[name] = (by[name] || 0) + spent.spent[i][2]
            all += spent.spent[i][2]
        }
        for (var m = 0; m < spent.models.length; m++)
            rate[spent.models[m].name] = Math.max(rate[spent.models[m].name] || 0, spent.models[m].rate || 0)
        var names = Object.keys(by).filter(n => all > 0 && by[n] / all >= ownColorFrom)
        // No more than there are shades: the lightest users give theirs up.
        names.sort((a, b) => by[b] - by[a])
        names = names.slice(0, Theme.series.length)
        // The dearest model first: it takes the strongest shade and the base of every bar. The order is by price
        // and then by name, never by use, so a model keeps its shade from one limit to the next.
        return names.sort((a, b) => (rate[b] || 0) - (rate[a] || 0) || (a < b ? -1 : a > b ? 1 : 0))
    }
    function colorOf(name) {
        var at = colored.indexOf(name)
        if (at < 0)
            return Theme.fgSubtle
        // Fewer models than shades are spread over the whole run, so two neighbors are told apart.
        var last = Theme.series.length - 1
        return Theme.series[colored.length > 1 ? Math.round(at * last / (colored.length - 1)) : 0]
    }

    // Everything the graph draws for the picked limit, in the limit's own units (percent of it).
    readonly property var chart: build(limit, spent, now)
    function build(limit, spent, nowMs) {
        if (!limit)
            return null
        var period = periods[limit.period]
        var end = limit.resetsAt > 0 ? limit.resetsAt : Words.moment(limit.resets, nowMs) / 1000
        var out = { "known": false, "percent": limit.value, "bars": [], "line": [], "legend": [], "total": 0, "period": period || null, "end": end }
        if (!period || !(end > 0))
            return out
        var start = end - period.seconds
        var nowS = Math.min(end, Math.max(start, nowMs / 1000))
        var slot = period.seconds / period.slots
        out.known = true
        out.start = start
        out.nowS = nowS
        out.gone = (nowS - start) / period.seconds * 100
        var weights = []
        for (var i = 0; i < period.slots; i++)
            weights.push({})
        var rises = [], total = 0
        if (spent) {
            // The models the limit counts: all of them, or those Claude Code names it for.
            var scope = String(limit.models || "").toLowerCase()
            var counted = spent.models.map(m => scope === "" || m.id.toLowerCase().indexOf(scope) >= 0 || m.name.toLowerCase().indexOf(scope) >= 0)
            for (var j = 0; j < spent.spent.length; j++) {
                var at = spent.spent[j][0], model = spent.spent[j][1], weight = spent.spent[j][2]
                if (!counted[model] || at + spent.step <= start || at >= end)
                    continue
                var name = spent.models[model].name
                if (colored.indexOf(name) < 0)
                    name = "Other"
                var place = Math.min(period.slots - 1, Math.max(0, Math.floor((at - start) / slot)))
                weights[place][name] = (weights[place][name] || 0) + weight
                rises.push([Math.max(start, at), Math.min(nowS, at + spent.step), weight])
                total += weight
            }
        }
        out.total = total
        // The records' weights become shares of the limit: together they are the plan's own percent.
        var k = total > 0 ? limit.value / total : 0
        var names = colored.concat(["Other"])
        var used = {}
        for (var s = 0; s < period.slots; s++) {
            var from = start + s * slot
            var segments = []
            var sum = 0
            for (var n = 0; n < names.length; n++) {
                var share = (weights[s][names[n]] || 0) * k
                // A share too small to say (it would read as 0.0%) is counted in the day and not listed.
                if (share >= 0.05) {
                    segments.push({ "name": names[n], "share": share, "below": sum })
                    used[names[n]] = true
                }
                sum += share
            }
            out.bars.push({ "from": from, "label": label(limit.period, from, slot, nowS, s), "now": nowS >= from && nowS < from + slot, "begun": nowS >= from, "total": sum, "segments": segments })
        }
        out.legend = names.filter(n => used[n])
        // The line: what was used by the end of each stretch of the limit's time (two hours of a week, ten
        // minutes of five hours), ending on the plan's own figure now. A curve is drawn through them.
        var stretch = Math.max(spent ? spent.step : 600, period.seconds / (period.slots * 12))
        var by = []
        for (var r = 0; r < rises.length; r++) {
            var bin = Math.floor((rises[r][0] - start) / stretch)
            by[bin] = (by[bin] || 0) + rises[r][2]
        }
        var line = [[start, 0]], run = 0
        for (var t = 0; start + (t + 1) * stretch < nowS - stretch / 4; t++) {
            run += by[t] || 0
            line.push([start + (t + 1) * stretch, run * k])
        }
        if (total > 0) {
            line.push([nowS, limit.value])
            out.line = line
        }
        out.most = out.bars.reduce((most, bar) => Math.max(most, bar.total), 0)
        return out
    }
    function label(period, from, slot, nowS, place) {
        var date = new Date((from + slot / 2) * 1000)
        if (period === "week")
            return nowS >= from && nowS < from + slot ? "Today" : Qt.formatDateTime(date, "ddd")
        if (nowS >= from && nowS < from + slot)
            return "Now"
        // A five-hour limit: the clock at every other bar.
        return place % 2 === 0 ? Words.clock(new Date(from * 1000)) : ""
    }
    // The words under the bar and the graph.
    // What the picked limit is a limit of, in words: "the week", "Fable's week", "the 5 hours".
    readonly property string whole: {
        if (!limit)
            return ""
        if (limit.period === "week")
            return limit.models ? limit.models + "'s week" : "the week"
        return limit.period === "session" ? "the 5 hours" : ""
    }
    readonly property string caption: whole !== "" ? "of " + whole + " used" : "used"
    readonly property string when: {
        if (!limit)
            return ""
        if (!chart || !chart.known)
            return limit.resets ? "Resets " + limit.resets : ""
        var at = new Date(chart.end * 1000)
        var day = limit.period === "week" ? Qt.formatDateTime(at, "dddd, MMMM d") + " at " : "at "
        return "Resets " + day + Words.clock(at) + ", in " + Words.left((chart.end - chart.nowS) * 1000)
    }
    readonly property string goneWords: chart && chart.known ? Math.round(chart.gone) + "% of the " + chart.period.all + " gone" : ""
    // When the limit would run out at the pace so far.
    readonly property var pace: {
        if (!limit || !chart || !chart.known)
            return { "words": "", "hot": false }
        var all = chart.period.all
        var elapsed = chart.nowS - chart.start
        if (limit.value >= 100)
            return { "words": "<b>The limit is reached.</b> The limit resets in " + Words.left((chart.end - chart.nowS) * 1000) + ".", "hot": true }
        if (limit.value <= 0 || elapsed <= 0)
            return { "words": "Nothing used yet in this " + (limit.period === "week" ? "week" : all) + ".", "hot": false }
        var hit = chart.start + elapsed * 100 / limit.value
        if (hit < chart.end) {
            var at = new Date(hit * 1000)
            var by = limit.period === "week" ? Qt.formatDateTime(at, "dddd") + " at " + Words.clock(at) : Words.clock(at)
            var early = chart.end - hit
            var before = early >= 86400 ? (early / 86400).toFixed(1) + " days" : Words.span(early * 1000)
            return { "words": "At this pace: <b>100% by " + by + "</b>, " + before + " before the reset", "hot": true }
        }
        if (limit.period === "week") {
            var days = (chart.end - chart.nowS) / 86400
            return { "words": "On pace to last the week · " + Math.round((100 - limit.value) / Math.max(days, 1 / 24)) + "% a day left to spend", "hot": false }
        }
        return { "words": "On pace to last the " + all, "hot": false }
    }
    readonly property string note: {
        if (!chart || !chart.known)
            return limit && limit.resets === "" ? "" : limit ? "Claude Code did not say when this limit resets in words Ectoshell reads, so the days of this limit are not drawn." : ""
        if (!spent)
            return "Reading this machine's Claude Code records."
        if (chart.total <= 0 && limit.value > 0)
            return "This machine's Claude Code records hold no use in this " + chart.period.all.replace("5 hours", "time") + ", so the " + chart.period.each + "s are not drawn."
        var day = limit.period === "week" ? "A day runs from " + Words.clock(new Date(chart.start * 1000)) + " to " + Words.clock(new Date(chart.start * 1000)) + ", as the plan counts days. " : ""
        return day + "Each " + chart.period.each + "'s share is worked out from this machine's Claude Code records, weighed at API prices; the total is the plan's own figure."
    }

    // The bar the pointer is on (-1 for none). A check rests the pointer with `testHover`.
    property int testHover: -1
    property int hoverAt: -1
    readonly property int tipAt: testHover >= 0 ? testHover : hoverAt

    // The tool row: every limit with its percent, and how long ago they were read.
    Item {
        id: tool
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.barHeight
        Segmented {
            id: pick
            x: 6
            anchors.verticalCenter: parent.verticalCenter
            visible: panel.limits.length > 0
            choices: panel.limits.map(l => ({ "key": l.name, "name": l.name, "note": Math.round(l.value) + "%" }))
            current: panel.limit ? panel.limit.name : ""
            onPicked: (key) => panel.picked = key
        }
        Text {
            id: read
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            visible: x > pick.x + pick.width + 12 || !pick.visible
            text: panel.readMs > 0 ? "Read " + (panel.now - panel.readMs < 60000 ? "just now" : Words.span(panel.now - panel.readMs) + " ago") : ""
            color: Theme.fgSubtle
            font { family: Theme.sans; pixelSize: 12 }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 1
            color: Theme.panelRule
        }
    }

    Text {
        visible: panel.limit === null
        x: 18
        y: tool.height + 18
        width: parent.width - 36
        wrapMode: Text.Wrap
        text: panel.readMs > 0 ? "Claude Code reports no limits for this account." : "Reading the plan's limits from Claude Code."
        color: Theme.fgSubtle
        font { family: Theme.sans; pixelSize: Theme.textUi }
    }

    Flickable {
        id: view
        visible: panel.limit !== null
        anchors { left: parent.left; right: parent.right; top: tool.bottom; bottom: foot.top }
        contentHeight: body.height + 16
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: body
            x: 16
            width: parent.width - 32
            topPadding: 22

            // The percent, and of what.
            Item {
                width: parent.width
                height: 40
                Text {
                    id: big
                    anchors.baseline: parent.bottom
                    anchors.baselineOffset: -8
                    text: panel.limit ? Math.round(panel.limit.value) : ""
                    color: Theme.fg
                    font { family: Theme.sans; pixelSize: 36; weight: Font.DemiBold; letterSpacing: -0.7 }
                }
                Text {
                    id: sign
                    anchors { left: big.right; leftMargin: 1; baseline: big.baseline }
                    text: "%"
                    color: Theme.fgMuted
                    font { family: Theme.sans; pixelSize: 18; weight: Font.Medium }
                }
                Text {
                    anchors { left: sign.right; leftMargin: 10; right: parent.right; baseline: big.baseline }
                    elide: Text.ElideRight
                    text: panel.caption
                    color: Theme.fgMuted
                    font { family: Theme.sans; pixelSize: Theme.textRow }
                }
            }
            Item { width: 1; height: 12 }
            // The bar: how much is used, with a mark where the limit's time has got to. Used past the mark is
            // ahead of an even pace.
            Rectangle {
                id: level
                width: parent.width
                height: 4
                radius: 2
                color: Theme.borderStrong
                readonly property bool hot: panel.limit !== null && panel.limit.value >= 80
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(100, panel.limit ? panel.limit.value : 0)) / 100
                    height: parent.height
                    radius: 2
                    color: level.hot ? Theme.warning : Theme.fgMuted
                }
                Rectangle {
                    visible: panel.chart !== null && panel.chart.known
                    x: Math.round(parent.width * (visible ? panel.chart.gone : 0) / 100) - 3
                    y: -5
                    width: 6
                    height: 14
                    radius: 3
                    color: Theme.panel
                    Rectangle { x: 2; y: 2; width: 2; height: 10; radius: 1; color: Theme.fg }
                }
            }
            Item { width: 1; height: 9 }
            Item {
                width: parent.width
                height: 18
                Text {
                    id: whenText
                    anchors { left: parent.left; right: goneText.visible ? goneText.left : parent.right; rightMargin: goneText.visible ? 12 : 0; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: panel.when
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
                Text {
                    id: goneText
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    // It gives way when the column is too narrow for both.
                    visible: text !== "" && whenMeasure.advanceWidth + implicitWidth + 12 <= parent.width
                    text: panel.goneWords
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
                TextMetrics { id: whenMeasure; text: panel.when; font: whenText.font }
            }

            // The limit's time so far: what is used against an even pace. One axis: percent of the limit.
            Item { width: 1; height: lineGraph.visible ? 30 : 0 }
            GraphHead {
                id: lineHead
                visible: lineGraph.visible
                width: parent.width
                title: Words.capital(panel.whole) + " so far"
                marks: (panel.chart && panel.chart.line.length > 1 ? [{ "name": "Used", "kind": "line" }] : []).concat([{ "name": "Even pace", "kind": "dash" }])
            }
            Item { width: 1; height: lineGraph.visible ? 12 : 0 }
            Item {
                id: lineGraph
                visible: panel.chart !== null && panel.chart.known
                width: parent.width
                // It takes the room the panel has, between a least and a most.
                height: visible ? Math.max(150, Math.min(240, view.height - 22 - 40 - 12 - 4 - 9 - 18 - 30 - lineHead.height - 12 - 24 - dayHead.height - 12 - dayGraph.height - 18 - paceText.height - 10 - noteText.height - 16)) : 0
                readonly property real roof: 18
                readonly property real base: height - 8
                function yOf(share) { return base - Math.min(share, 100) / 100 * (base - roof) }
                function xOf(seconds) { return (seconds - panel.chart.start) / panel.chart.period.seconds * width }
                readonly property var points: visible && panel.chart.line.length > 1 ? panel.chart.line.map(p => [xOf(p[0]), yOf(p[1])]) : []
                readonly property string curve: panel.smooth(points)
                readonly property point end: points.length > 0 ? Qt.point(points[points.length - 1][0], points[points.length - 1][1]) : Qt.point(0, 0)

                Repeater {
                    model: [50, 100]
                    Item {
                        required property int modelData
                        width: lineGraph.width
                        Rectangle { y: Math.round(lineGraph.yOf(parent.modelData)); width: parent.width; height: 1; color: Theme.panelRule }
                        Text {
                            y: Math.round(lineGraph.yOf(parent.modelData)) - 5 - height + 3
                            text: parent.modelData + "%"
                            color: Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: 12 }
                        }
                    }
                }
                Rectangle { y: lineGraph.base; width: parent.width; height: 1; color: Theme.panelRule }
                // A tick where each day begins, so the line reads against the bars under it.
                Repeater {
                    model: lineGraph.visible ? panel.chart.bars.length - 1 : 0
                    Rectangle {
                        required property int index
                        x: Math.round((index + 1) * lineGraph.width / panel.chart.bars.length)
                        y: lineGraph.base
                        width: 1
                        height: 5
                        color: Theme.borderStrong
                    }
                }
                // Shape's own edges are not smoothed; drawing the item through a multisampled layer smooths them.
                Item {
                    anchors.fill: parent
                    layer.enabled: true
                    layer.samples: 8
                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.GeometryRenderer
                        // An even pace: from nothing at the start to all of it at the reset.
                        ShapePath {
                            strokeColor: Theme.fgSubtle
                            strokeWidth: 1
                            fillColor: "transparent"
                            strokeStyle: ShapePath.DashLine
                            dashPattern: [3, 4]
                            startX: 0
                            startY: lineGraph.base
                            PathLine { x: lineGraph.width; y: lineGraph.yOf(100) }
                        }
                        // What is used: a soft fill under the line, and the line.
                        ShapePath {
                            strokeColor: "transparent"
                            strokeWidth: 0
                            fillGradient: LinearGradient {
                                x1: 0; y1: lineGraph.roof
                                x2: 0; y2: lineGraph.base
                                GradientStop { position: 0; color: Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0.18) }
                                GradientStop { position: 1; color: Qt.rgba(Theme.fg.r, Theme.fg.g, Theme.fg.b, 0) }
                            }
                            PathSvg { path: lineGraph.curve === "" ? "" : lineGraph.curve + "L" + lineGraph.end.x + " " + lineGraph.base + "L0 " + lineGraph.base + "Z" }
                        }
                        ShapePath {
                            strokeColor: Theme.fg
                            strokeWidth: 2
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            PathSvg { path: lineGraph.curve }
                        }
                    }
                }
                Rectangle {
                    id: dot
                    visible: lineGraph.points.length > 0
                    x: lineGraph.end.x - 6.5
                    y: lineGraph.end.y - 6.5
                    width: 13
                    height: 13
                    radius: 6.5
                    color: Theme.panel
                    Rectangle { anchors.centerIn: parent; width: 9; height: 9; radius: 4.5; color: Theme.fg }
                }
                Text {
                    id: endLabel
                    visible: dot.visible
                    // Beside the dot, on the side that has the room.
                    readonly property bool leftSide: lineGraph.end.x + 10 + implicitWidth > lineGraph.width
                    x: leftSide ? lineGraph.end.x - 10 - implicitWidth : lineGraph.end.x + 10
                    y: lineGraph.end.y - height / 2 + (leftSide ? -12 : 0)
                    text: panel.limit ? Math.round(panel.limit.value) + "%" : ""
                    color: Theme.fg
                    font { family: Theme.sans; pixelSize: 12; weight: Font.DemiBold }
                }
            }

            // The days: a bar for each, split by model. The tallest sets the height, and each carries its share.
            Item { width: 1; height: dayGraph.visible ? 24 : 0 }
            GraphHead {
                id: dayHead
                visible: dayGraph.visible
                width: parent.width
                title: panel.chart && panel.chart.known ? "By " + panel.chart.period.each : ""
                marks: panel.chart && panel.chart.known ? panel.chart.legend.map(n => ({ "name": n, "kind": "box", "color": panel.colorOf(n) })) : []
            }
            Item { width: 1; height: dayGraph.visible ? 12 : 0 }
            Item {
                id: dayGraph
                visible: lineGraph.visible
                width: parent.width
                height: visible ? 112 : 0
                readonly property real roof: 22
                readonly property real base: height - 28
                readonly property int slots: visible ? panel.chart.bars.length : 1
                readonly property real slot: width / slots
                readonly property real barWidth: Math.max(8, Math.min(48, slot - 22))
                readonly property real most: visible && panel.chart.most > 0 ? panel.chart.most : 1
                function tall(share) { return share / most * (base - roof) }

                // The day the pointer is on.
                Rectangle {
                    visible: panel.tipAt >= 0 && panel.tipAt < dayGraph.slots
                    x: panel.tipAt * dayGraph.slot
                    width: dayGraph.slot
                    height: dayGraph.base
                    radius: 6
                    color: Theme.tint
                }
                Repeater {
                    id: bars
                    model: dayGraph.visible ? panel.chart.bars : []
                    Item {
                        id: bar
                        required property var modelData
                        required property int index
                        x: index * dayGraph.slot + (dayGraph.slot - dayGraph.barWidth) / 2
                        width: dayGraph.barWidth
                        height: dayGraph.height
                        // The parts tall enough to draw.
                        readonly property var parts: modelData.segments.filter(s => dayGraph.tall(s.share) >= 1)
                        Rectangle {
                            visible: bar.parts.length === 0
                            y: dayGraph.base - 2
                            width: parent.width
                            height: 2
                            radius: 1
                            color: Theme.borderStrong
                        }
                        // A part for each model, parted by two pixels of the panel's own ground.
                        Repeater {
                            model: bar.parts
                            Rectangle {
                                required property var modelData
                                required property int index
                                readonly property real lower: dayGraph.base - dayGraph.tall(modelData.below) - (index > 0 ? 2 : 0)
                                readonly property real upper: dayGraph.base - dayGraph.tall(modelData.below + modelData.share)
                                readonly property bool last: index === bar.parts.length - 1
                                y: upper
                                width: bar.width
                                height: Math.max(1, lower - upper)
                                topLeftRadius: last ? Math.min(4, height) : 0
                                topRightRadius: last ? Math.min(4, height) : 0
                                color: panel.colorOf(modelData.name)
                            }
                        }
                        Text {
                            visible: bar.parts.length > 0
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: dayGraph.base - dayGraph.tall(bar.modelData.total) - 7 - 12
                            text: panel.share(bar.modelData.total)
                            color: bar.modelData.now ? Theme.fg : Theme.fgMuted
                            font { family: Theme.sans; pixelSize: 12; weight: bar.modelData.now ? Font.DemiBold : Font.Normal }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: dayGraph.height - 8 - 12
                            text: bar.modelData.label
                            color: bar.modelData.now ? Theme.fg : Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: 12; weight: bar.modelData.now ? Font.DemiBold : Font.Normal }
                        }
                    }
                }
                // The pointer, a whole day's width at a time.
                Repeater {
                    model: dayGraph.slots
                    MouseArea {
                        property bool pointerOnly: true
                        required property int index
                        x: index * dayGraph.slot
                        width: dayGraph.slot
                        height: dayGraph.height
                        hoverEnabled: true
                        onContainsMouseChanged: {
                            if (containsMouse)
                                panel.hoverAt = index
                            else if (panel.hoverAt === index)
                                panel.hoverAt = -1
                        }
                    }
                }
                // The day under the pointer, by name, with each model's share of the limit.
                Rectangle {
                    id: tip
                    readonly property var of: panel.tipAt >= 0 && panel.tipAt < dayGraph.slots && dayGraph.visible ? panel.chart.bars[panel.tipAt] : null
                    visible: of !== null && of.begun
                    // Over the day, above the bars, so no other day is covered; kept inside the graph's width.
                    x: Math.max(0, Math.min(dayGraph.width - width, (panel.tipAt + 0.5) * dayGraph.slot - width / 2))
                    y: -height - 6
                    z: 2
                    width: tipBody.width + 24
                    height: tipBody.height + 20
                    radius: 8
                    color: Theme.pop
                    border { width: 1; color: Theme.popEdge }
                    readonly property string title: {
                        if (of === null)
                            return ""
                        var from = new Date(of.from * 1000)
                        var name = panel.limit.period === "week"
                            ? Qt.formatDateTime(new Date((of.from + panel.chart.period.seconds / panel.chart.period.slots / 2) * 1000), "dddd, MMMM d")
                            : Words.clock(from) + " to " + Words.clock(new Date((of.from + panel.chart.period.seconds / panel.chart.period.slots) * 1000))
                        return name + " · " + (of.total > 0 ? panel.share(of.total) + " of " + panel.whole : "nothing used")
                    }
                    Column {
                        id: tipBody
                        x: 12
                        y: 10
                        spacing: 5
                        width: Math.max(tipTitle.implicitWidth, 150)
                        Text {
                            id: tipTitle
                            text: tip.title
                            color: Theme.fg
                            font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.DemiBold }
                        }
                        Repeater {
                            model: tip.of !== null ? tip.of.segments : []
                            Item {
                                required property var modelData
                                width: tipBody.width
                                height: 18
                                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 2; color: panel.colorOf(parent.modelData.name) }
                                Text {
                                    x: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: parent.modelData.name
                                    color: Theme.fgMuted
                                    font { family: Theme.sans; pixelSize: Theme.textUi }
                                }
                                Text {
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    text: panel.share(parent.modelData.share)
                                    color: Theme.fg
                                    font { family: Theme.sans; pixelSize: Theme.textUi }
                                }
                            }
                        }
                    }
                }
            }

            Item { width: 1; height: paceText.visible ? 18 : 0 }
            Text {
                id: paceText
                visible: text !== ""
                width: parent.width
                wrapMode: Text.Wrap
                textFormat: Text.StyledText
                text: panel.pace.words
                color: panel.pace.hot ? Theme.warning : Theme.fgMuted
                lineHeight: 20
                lineHeightMode: Text.FixedHeight
                font { family: Theme.sans; pixelSize: Theme.textRow }
            }
            Item { width: 1; height: noteText.visible ? 10 : 0 }
            Text {
                id: noteText
                visible: text !== ""
                width: Math.min(parent.width, 480)
                wrapMode: Text.Wrap
                text: panel.note
                color: Theme.fgSubtle
                lineHeight: 19
                lineHeightMode: Text.FixedHeight
                font { family: Theme.sans; pixelSize: Theme.textUi }
            }
        }
    }

    PanelFoot {
        id: foot
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        icon: "gauge"
        news: "Read from Claude Code's own <b>/usage</b>"
        note: "This machine's sessions"
    }

    // A curve through the points that never turns back on itself (a monotone cubic), as an SVG path.
    function smooth(points) {
        var n = points.length
        if (n < 2)
            return ""
        var dx = [], slope = [], m = []
        for (var i = 0; i < n - 1; i++) {
            dx.push(points[i + 1][0] - points[i][0])
            slope.push(dx[i] > 0 ? (points[i + 1][1] - points[i][1]) / dx[i] : 0)
        }
        m.push(slope[0])
        for (var j = 1; j < n - 1; j++)
            m.push(slope[j - 1] * slope[j] > 0 ? 3 * (dx[j - 1] + dx[j]) / ((2 * dx[j] + dx[j - 1]) / slope[j - 1] + (dx[j] + 2 * dx[j - 1]) / slope[j]) : 0)
        m.push(slope[n - 2])
        var d = "M" + points[0][0].toFixed(2) + " " + points[0][1].toFixed(2)
        for (var k = 0; k < n - 1; k++)
            d += "C" + (points[k][0] + dx[k] / 3).toFixed(2) + " " + (points[k][1] + m[k] * dx[k] / 3).toFixed(2) + " "
                + (points[k + 1][0] - dx[k] / 3).toFixed(2) + " " + (points[k + 1][1] - m[k + 1] * dx[k] / 3).toFixed(2) + " "
                + points[k + 1][0].toFixed(2) + " " + points[k + 1][1].toFixed(2)
        return d
    }
    // A share of the limit, in words: one place after the point under ten percent.
    function share(percent) { return (percent < 9.95 ? percent.toFixed(1) : Math.round(percent)) + "%" }

    // For checks: what the panel says and draws.
    function facts() {
        var known = chart !== null && chart.known
        var drawn = []
        for (var i = 0; i < bars.count; i++) {
            var item = bars.itemAt(i)
            if (!item)
                continue
            var at = item.mapToItem(panel, 0, 0)
            drawn.push({ "label": item.modelData.label, "now": item.modelData.now, "total": Math.round(item.modelData.total * 10) / 10,
                         "parts": item.parts.map(s => ({ "name": s.name, "share": Math.round(s.share * 10) / 10, "color": String(colorOf(s.name)),
                                                         "height": Math.round(dayGraph.tall(s.share)) })),
                         "x": at.x, "width": item.width })
        }
        var lineAt = lineGraph.mapToItem(panel, 0, 0)
        var headsInside = [lineHead, dayHead].every(h => h.legendRight <= h.width + 0.5)
        return { "limits": limits.map(l => [l.name, Math.round(l.value)]), "picked": limit ? limit.name : "", "percent": limit ? Math.round(limit.value) : null,
                 "caption": caption, "when": when, "gone": goneWords, "goneShown": goneText.visible, "graph": known && lineGraph.visible,
                 "headings": [lineHead.title, dayHead.title], "heading": dayHead.title,
                 "legend": known ? chart.legend : [], "legendsInside": headsInside, "bars": drawn, "slots": known ? chart.bars.length : 0,
                 "lineEnds": dot.visible ? [Math.round(chart.line[chart.line.length - 1][1] * 10) / 10, Math.round(lineGraph.end.x + lineAt.x), Math.round(lineGraph.end.y + lineAt.y)] : null,
                 "linePoints": known ? chart.line.length : 0, "endLabel": endLabel.visible ? endLabel.text : "",
                 "pace": pace.words.replace(/<[^>]+>/g, ""), "paceHot": pace.hot, "note": note, "read": read.text, "empty": limit === null,
                 "tip": tip.visible ? { "title": tip.title, "rows": tip.of.segments.map(s => [s.name, share(s.share)]), "x": tip.x, "width": tip.width, "inside": tip.x >= 0 && tip.x + tip.width <= dayGraph.width } : null,
                 "graphBox": [lineAt.x, lineAt.y, lineGraph.width, lineGraph.height], "plot": [lineAt.y + lineGraph.roof, lineAt.y + lineGraph.base], "width": width, "height": height }
    }
}
