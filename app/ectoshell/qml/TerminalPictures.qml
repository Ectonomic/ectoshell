import QtQuick
import QtQuick.Effects
import Ectoshell

// Pictures and video in the terminal (the mock's media()): a row of thumbnails right under the line that read or
// opened them, five terminal lines tall. Claude Code sends the terminal no picture; it prints two lines, and this
// finds them and has the terminal make room under them (TerminalView's marks and gaps), then draws the thumbnails in
// that room. The program in the terminal never knows: the terminal keeps its rows, only the view places them
// differently. A press on a thumbnail opens that picture in the Media panel. A video shows a still picture of its first
// frame (made once and kept as a file, see `posters`); nothing plays here.
//
// Placed over the terminal, and the same size.
Item {
    id: host
    required property var terminal
    // The session's hooks (what Claude Code says it read) and the app's launch object (to tell a picture from a video).
    required property var hooks
    required property var launch
    // The file the Media panel is showing, ringed here.
    property string current: ""
    // A thumbnail was pressed: the picture, with the words and the time it came with.
    signal opened(string path, string kind, string caption, real atMs)

    // How many terminal lines of room a row of pictures takes, and how close (in terminal rows) two pictures' lines
    // must be to share one row.
    readonly property int roomLines: 5
    readonly property int shareRows: 4
    // How long a line is looked for. A picture's hook can arrive before Claude Code has drawn its line. The first
    // part of the time only a call with its result line drawn under it counts, so the room goes under the result.
    readonly property int lookMs: 6000
    readonly property int strictMs: 2500

    // The rows of pictures: a list of {mark, items: [{uid, path, kind}]}. Each stands on one mark of the terminal.
    property var groups: []
    // Every thumbnail of every row, one to a model row ({uid, path, kind}), kept in step with `groups` by adding and
    // taking away only what changed: a thumbnail is made once and stays while its row moves with the terminal's rows.
    // (Made anew from a list each time the rows moved, every thumbnail read its picture or opened its video again at
    // every line of output and every step of the wheel.)
    ListModel { id: thumbList }
    property int serial: 0
    // Each thumbnail's width by its uid, for placing the ones after it in its row.
    property var widths: ({})
    onGroupsChanged: {
        var want = {}
        for (var g = 0; g < groups.length; g++)
            for (var k = 0; k < groups[g].items.length; k++)
                want[groups[g].items[k].uid] = groups[g].items[k]
        for (var i = thumbList.count - 1; i >= 0; i--) {
            if (want[thumbList.get(i).uid])
                delete want[thumbList.get(i).uid]
            else
                thumbList.remove(i)
        }
        Object.keys(want).map(Number).sort((a, b) => a - b).forEach(uid => thumbList.append({ uid: uid, path: want[uid].path, kind: want[uid].kind, how: want[uid].how, caption: want[uid].caption || "", atMs: want[uid].atMs || 0 }))
    }
    // Where a thumbnail stands: its row's mark and its number in that row, or null.
    function spotOf(uid) {
        for (var g = 0; g < groups.length; g++)
            for (var k = 0; k < groups[g].items.length; k++)
                if (groups[g].items[k].uid === uid)
                    return { mark: groups[g].mark, items: groups[g].items, at: k }
        return null
    }
    // Pictures whose lines are not found yet: {path, kind, how, since}.
    property var waiting: []
    // The reads already taken, by file and time.
    property var taken: ({})

    // How many thumbnails have been made since the start (a check reads it: a thumbnail is made once, and is not made
    // again each time the terminal's rows move).
    property int built: 0

    function nameOf(path) { return path.slice(path.lastIndexOf("/") + 1) }
    function url(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/") }
    function clock(ms) {
        var s = Math.max(0, Math.round(ms / 1000)), m = Math.floor(s / 60), r = s % 60
        return m + ":" + (r < 10 ? "0" : "") + r
    }
    function entry(mark) {
        var list = terminal.gapPlaces
        for (var i = 0; i < list.length; i++)
            if (list[i].mark === mark) return list[i]
        return null
    }
    function groupOf(mark) {
        for (var i = 0; i < groups.length; i++)
            if (groups[i].mark === mark) return groups[i]
        return null
    }

    function want(path, kind, how, caption) {
        waiting = waiting.concat([{ path: path, kind: kind, how: how, caption: caption || "", since: Date.now() }])
        look.start()
        lookNow()
    }

    // The words a picture's line holds, as Claude Code writes them. Claude Code shows a Read's path from its own
    // folder, so the file's name closes it; a tool call of ours names the tool and the file.
    //
    // Claude Code also folds calls into one line with no names in it: "Read 2 files (ctrl+o to expand)" for reads
    // (seen with Claude Code 2.1.325 on November 16, 2026) and "Called ectoshell (ctrl+o to expand)" for a tool of
    // ours. Those lines are tried last, and have no result line under them.
    function wordsFor(item, strict) {
        var name = nameOf(item.path)
        if (item.how === "read")
            return [{ words: ["Read(", "/" + name + ")"], result: strict }, { words: ["Read(", "(" + name + ")"], result: strict },
                    { words: ["Read ", " file", "(ctrl+o"], result: false }]
        return (strict ? [{ words: ["media_show", name], result: true }, { words: [name + "\""], result: true }] : [{ words: ["media_show", name], result: false }])
            .concat([{ words: ["Called ectoshell"], result: false }])
    }

    // What the person sent starts a turn, and a call's line is looked for under the last of them only: the person's
    // own words can name the tool and the file, and the turns before have their own lines of calls. Claude Code draws
    // what was sent as `❯ words` (`> words` before), and its own box to write in as the same mark under a rule of `─`.
    readonly property var turnStarts: ["\u276f ", "> "]

    function lookNow() {
        var left = []
        for (var i = 0; i < waiting.length; i++) {
            var item = waiting[i]
            var age = Date.now() - item.since
            var strict = age < strictMs
            var mark = 0
            var sets = wordsFor(item, strict)
            for (var s = 0; s < sets.length && mark === 0; s++)
                mark = terminal.markLine(sets[s].words, "⎿", sets[s].result, turnStarts, "─")
            if (mark > 0)
                place(item, mark)
            else if (age < lookMs)
                left.push(item)
        }
        waiting = left
        if (left.length === 0)
            look.stop()
    }
    Timer { id: look; interval: 250; repeat: true; onTriggered: host.lookNow() }

    // Make the room, and join a row that is close by: pictures read one after another share one row, placed under
    // the last of them.
    function place(item, mark) {
        terminal.setGap(mark, roomLines)
        var at = entry(mark)
        var near = null
        if (at !== null && at.state === "shown") {
            for (var i = 0; i < groups.length && near === null; i++) {
                var other = entry(groups[i].mark)
                if (other !== null && other.state === "shown" && Math.abs(other.row - at.row) <= shareRows)
                    near = groups[i]
            }
        }
        if (near === null) {
            groups = groups.concat([{ mark: mark, items: [{ uid: ++serial, path: item.path, kind: item.kind, how: item.how, caption: item.caption, atMs: item.since }] }])
            return
        }
        var items = near.items.some(m => m.path === item.path) ? near.items : near.items.concat([{ uid: ++serial, path: item.path, kind: item.kind, how: item.how, caption: item.caption, atMs: item.since }])
        var oldMark = near.mark
        var keep = at.row > entry(oldMark).row ? mark : oldMark
        terminal.dropMark(keep === mark ? oldMark : mark)
        groups = groups.map(g => g === near ? { mark: keep, items: items } : g)
    }

    // Claude Code draws its last lines anew whenever something is added above them (a recap, a notice), and the same
    // words land on other rows: a row of pictures would be left standing on whatever is written there now. So each
    // row in view is looked at a few times a second, and one whose line has moved is put back under its line.
    function settle() {
        var marks = groups.map(g => g.mark)
        for (var i = 0; i < groups.length; i++) {
            var g = groups[i]
            var at = entry(g.mark)
            if (at === null || at.state !== "shown")
                continue
            var sets = []
            for (var k = 0; k < g.items.length; k++)
                wordsFor(g.items[k], false).forEach(s => sets.push(s.words))
            var moved = terminal.settleMark(g.mark, sets, "⎿", marks, turnStarts, "─")
            if (moved > 0) {
                var old = g.mark
                terminal.setGap(moved, roomLines)
                terminal.dropMark(old)
                groups = groups.map(x => x === g ? { mark: moved, items: g.items } : x)
                return
            }
        }
    }
    Timer { interval: 300; repeat: true; running: host.groups.length > 0 && host.visible; onTriggered: host.settle() }

    // The still pictures of the videos, by path: {image, duration, aspect}. A thumbnail that held a video player of
    // its own had the player squeeze a full-size frame into a hundred pixels at every draw (rough to look at), and
    // opened the file again whenever the thumbnail was made anew, showing nothing until then. `VideoStills` reads a
    // video's first frame once, without playing it, and keeps it as a file in the app's cache, so the next window
    // that shows the video finds the picture at once; the thumbnails draw that file.
    property var posters: ({})
    property var posterAsked: ({})
    function wantPoster(path) {
        if (posters[path] || posterAsked[path])
            return
        var asked = Object.assign({}, posterAsked)
        asked[path] = true
        posterAsked = asked
        VideoStills.request(path)
    }
    Connections {
        target: VideoStills
        function onReady(path, image, duration, aspect, from) {
            if (!host.posterAsked[path])
                return
            var all = Object.assign({}, host.posters)
            all[path] = { image: image, duration: duration, aspect: aspect, from: from }
            host.posters = all
        }
    }

    // A row whose line was erased has nothing to stand on.
    Connections {
        target: host.terminal
        function onGapPlacesChanged() {
            var list = host.terminal.gapPlaces
            for (var i = 0; i < list.length; i++) {
                if (list[i].state === "gone") {
                    host.terminal.dropMark(list[i].mark)
                    host.groups = host.groups.filter(g => g.mark !== list[i].mark)
                    return
                }
            }
        }
    }

    // What Claude read, and what Claude opened with media_show.
    Connections {
        target: host.hooks
        function onPicturesChanged() {
            // Each read is taken once. A read is told from the next by its file and its time together: two files
            // read in the same millisecond are two reads.
            var read = JSON.parse(host.hooks.pictures)
            var still = {}
            for (var i = 0; i < read.length; i++) {
                var key = read[i].path + "@" + read[i].at_ms
                still[key] = true
                if (host.taken[key])
                    continue
                if (host.launch.fileKind(read[i].path) === "picture")
                    host.want(read[i].path, "picture", "read")
            }
            host.taken = still
        }
        function onToolCalled(id, tool, argumentsText) {
            if (tool !== "media_show")
                return
            var path = JSON.parse(argumentsText).path || ""
            var kind = host.launch.fileKind(path)
            if (kind === "picture" || kind === "video")
                host.want(path, kind, "shown", JSON.parse(argumentsText).caption || "")
        }
    }

    // The thumbnails, in the room the terminal made. Rows pushed above the terminal's top padding are cut there.
    Item {
        id: field
        y: host.terminal.paddingY
        width: parent.width
        height: parent.height - host.terminal.paddingY
        clip: true

        // The mock: a row starts under the line's own text, five characters in, and stands in the middle of its room.
        Repeater {
            id: thumbs
            model: thumbList
            Item {
                id: seat
                required property int uid
                required property string path
                required property string kind
                required property string how
                required property string caption
                required property real atMs
                readonly property var spot: host.spotOf(uid)
                readonly property var place: spot ? host.entry(spot.mark) : null
                readonly property bool shown: place !== null && place.state === "shown"
                readonly property real before: {
                    var sum = 0
                    for (var k = 0; spot && k < spot.at; k++)
                        sum += (host.widths[spot.items[k].uid] || 0) + 8
                    return sum
                }
                visible: shown
                x: host.terminal.padding + Math.round(5 * host.terminal.cellWidth) + before
                y: place ? place.top - host.terminal.paddingY + Math.round((place.height - height) / 2) : 0
                width: face.item ? face.item.width : 0
                height: 100
                onWidthChanged: {
                    var all = Object.assign({}, host.widths)
                    all[uid] = width
                    host.widths = all
                }
                // The thumbnail is made when its row first comes into view, and kept: a row that comes back into view
                // shows its pictures at once.
                property bool wanted: false
                onShownChanged: if (shown) wanted = true
                Component.onCompleted: if (shown) wanted = true
                readonly property Item thumb: face.item
                Loader {
                    id: face
                    active: seat.wanted
                    sourceComponent: Thumb {
                        path: seat.path
                        kind: seat.kind
                        on: host.current === seat.path
                        onActivated: host.opened(seat.path, seat.kind, seat.caption, seat.atMs)
                    }
                }
            }
        }
    }

    // One thumbnail: 100 pixels tall, as wide as its picture, rounded, with its file's name on it, and for a video
    // its length with a play mark.
    component Thumb: Item {
        id: th
        required property string path
        required property string kind
        property bool on: false
        signal activated()
        readonly property bool video: kind === "video"
        readonly property var poster: video ? (host.posters[path] || null) : null
        readonly property real aspect: video ? (poster ? poster.aspect : 16 / 9)
            : (pic.implicitHeight > 0 ? pic.implicitWidth / pic.implicitHeight : 1.6)
        Component.onCompleted: { host.built += 1; if (video) host.wantPoster(path) }
        width: Math.round(Math.max(60, Math.min(320, 100 * aspect)))
        height: 100
        // Tab reaches each picture the terminal shows in a row; Space and Enter open it in the Media panel.
        activeFocusOnTab: true
        readonly property string tip: path.split("/").pop()
        Keys.onPressed: (event) => Keyboard.activate(event, th, () => th.activated())
        FocusRing { radius: 8; z: 100 }
        // A video's length in milliseconds, once it has loaded.
        readonly property real length: poster ? poster.duration : 0

        // The picture shown now in the Media panel: the terminal's ground, then a ring.
        Rectangle { anchors.fill: parent; anchors.margins: -2; visible: th.on; radius: 8; color: Theme.termBg }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -4
            visible: th.on
            radius: 10
            color: "transparent"
            border { width: 2; color: Theme.fgMuted }
        }

        Item {
            id: face
            anchors.fill: parent
            layer.enabled: true
            layer.smooth: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: mask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }
            Rectangle { anchors.fill: parent; color: Theme.bgSubtle }
            // The picture, or the video's still picture. Kept at twice the height it is drawn at and scaled down
            // smoothly, so its lines stay clean.
            Image {
                id: pic
                anchors.fill: parent
                source: th.video ? (th.poster ? th.poster.image : "") : host.url(th.path)
                visible: source != ""
                sourceSize.height: 200
                fillMode: Image.PreserveAspectCrop
                asynchronous: !th.video
                smooth: true
                mipmap: true
            }
            // Pressed: the picture dims, so the press is seen.
            Rectangle { anchors.fill: parent; color: "black"; opacity: touch.pressed ? 0.3 : 0 }
            // The file's name, bottom left.
            Rectangle {
                x: 5
                y: parent.height - height - 5
                height: 20
                width: Math.min(name.implicitWidth + 12, parent.width - 10)
                radius: 4
                color: Qt.rgba(10 / 255, 10 / 255, 10 / 255, 0.78)
                Text {
                    id: name
                    x: 6
                    width: parent.width - 12
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    text: host.nameOf(th.path)
                    elide: Text.ElideRight
                    color: "#e4e4e7"
                    font { family: Theme.sans; pixelSize: Theme.textSmall }
                }
            }
            // A video's length, top right.
            Rectangle {
                visible: th.video && th.length > 0
                x: parent.width - width - 5
                y: 5
                height: 20
                width: length.implicitWidth + 11 + 4 + 6
                radius: 4
                color: Qt.rgba(10 / 255, 10 / 255, 10 / 255, 0.78)
                Icon { x: 5; anchors.verticalCenter: parent.verticalCenter; name: "play"; size: 10; stroke: 1; color: "#fafafa"; fill: "#fafafa" }
                Text {
                    id: length
                    x: 5 + 10 + 4
                    anchors.verticalCenter: parent.verticalCenter
                    text: host.clock(th.length)
                    color: "#fafafa"
                    font { family: Theme.sans; pixelSize: Theme.textSmall; weight: Font.Medium }
                }
            }
        }
        // The rounded shape the face is cut to, and the thin edge drawn along it.
        Item {
            id: mask
            width: th.width
            height: th.height
            visible: false
            layer.enabled: true
            Rectangle { anchors.fill: parent; radius: 6; color: "black" }
        }
        Rectangle {
            anchors.fill: parent
            radius: 6
            color: "transparent"
            border { width: 1; color: touch.containsMouse ? Theme.fgSubtle : Theme.popEdge }
        }
        MouseArea {
            id: touch
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: th.activated()
        }
    }

    // For checks: the thumbnails showing, with where each is in the terminal's pixels.
    function facts() {
        var shown = [], spots = []
        var list = terminal.gapPlaces.filter(p => p.state === "shown")
        for (var i = 0; i < list.length; i++) {
            var group = groupOf(list[i].mark)
            for (var j = 0; group && j < group.items.length; j++) {
                var t = null
                for (var k = 0; k < thumbs.count && t === null; k++)
                    if (thumbs.itemAt(k) && thumbs.itemAt(k).uid === group.items[j].uid) t = thumbs.itemAt(k).thumb
                if (!t) continue
                var at = t.mapToItem(host, 0, 0)
                shown.push({ path: t.path, name: nameOf(t.path), kind: t.kind, x: at.x, y: at.y, width: t.width, height: t.height,
                             on: t.on, length: t.length, still: t.poster ? t.poster.image : "", stillFrom: t.poster ? t.poster.from : "", mark: list[i].mark })
            }
            spots.push({ y: list[i].top - terminal.paddingY, height: list[i].height, stripY: Math.round((list[i].height - 100) / 2), stripHeight: 100 })
        }
        return { thumbs: shown, built: built, posters: Object.keys(posters).length, groups: groups.map(g => ({ mark: g.mark, items: g.items.map(m => ({ path: m.path, kind: m.kind })) })), waiting: waiting.length, rooms: spots }
    }
}
