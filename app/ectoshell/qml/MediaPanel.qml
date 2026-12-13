import QtQuick
import QtMultimedia

// The Media panel (the mock's media_col and video_col): the pictures and videos of the session, one at a time, with
// the others in a strip under it. A picture can be zoomed, dragged and turned; a video has its own transport.
//
// Pointing (the mock's media_tool(pointing=True)): with the pointer button on, a press on a picture or a video marks
// the spot, a note opens beside it, and the place and the note go to Claude as your message (the window sends
// them; this panel only says `said("pointed", message)`). The place is told as shares of the picture's own width and
// height from its top left, as it is in the file, whatever the zoom, the drag and the turns show; a video's place is
// told in its frame, with the moment it was paused at.
Item {
    id: panel
    // The session's media, oldest first: a list of {path, kind ("picture" or "video"), caption, by ("Claude" or
    // "You"), how ("read", "opened"), atMs}.
    property var items: []
    // Which one is showing. The session says; the panel asks for another with `pick` and never sets this itself,
    // so the one the session shows next (a picture Claude has just read) always arrives.
    property int at: -1
    signal pick(int index)
    readonly property var item: at >= 0 && at < items.length ? items[at] : null
    readonly property bool isVideo: item !== null && item.kind === "video"
    readonly property string showing: item !== null ? item.path : ""

    // A picture's zoom: 0 means "fit the panel"; otherwise the picture's own pixels times this.
    property real zoom: 0
    property int turns: 0
    onItemChanged: { zoom = 0; turns = 0; letGo() }

    // Compare (the mock's "Two pictures side by side, zoomed and moved together. Made for a before and an after."):
    // the picture showing on the right, and beside it on the left the picture before it in the session (or, for
    // the first, the one after it). One zoom and one place serve both.
    property bool comparing: false
    readonly property int against: {
        if (item === null || isVideo)
            return -1
        for (var before = at - 1; before >= 0; before--)
            if (items[before].kind === "picture")
                return before
        for (var after = at + 1; after < items.length; after++)
            if (items[after].kind === "picture")
                return after
        return -1
    }
    readonly property bool split: comparing && against >= 0
    // One pane was moved: the other goes to the same share of its own way.
    property bool following: false
    function follow(from, to) {
        if (following || !split)
            return
        following = true
        var acrossFrom = from.contentWidth - from.width, downFrom = from.contentHeight - from.height
        to.contentX = acrossFrom > 0 ? from.contentX / acrossFrom * Math.max(0, to.contentWidth - to.width) : 0
        to.contentY = downFrom > 0 ? from.contentY / downFrom * Math.max(0, to.contentHeight - to.height) : 0
        following = false
    }
    // One frame of the video showing, in milliseconds: from the file's own frame rate, or a thirtieth of a second.
    readonly property real frameMs: {
        var rate = isVideo ? Number(player.metaData.value(MediaMetaData.VideoFrameRate)) : 0
        return rate > 0 ? 1000 / rate : 1000 / 30
    }
    function stepFrame() {
        if (!isVideo)
            return
        letGo()
        player.pause()
        player.position = Math.min(player.duration, Math.round(player.position + frameMs))
    }
    // Open the file in the program the desktop gives it (the button at the bar's end and the menu's first row). When the
    // desktop does not take it, the foot says so.
    function openOutside() {
        if (item === null)
            return
        var kind = isVideo ? "video" : "picture"
        var address = url(item.path)
        var told = (ok) => { if (ok) notice = ""; else say("The desktop did not open this " + kind + " in a program.") }
        if (opener)
            opener(address, told)
        else
            told(Qt.openUrlExternally(address))
    }
    // The menu of the secondary button, at (x, y) in the stage's pixels.
    function askMenu(x, y) {
        if (contextMenu === null || item === null)
            return
        var kind = isVideo ? "video" : "picture"
        var rows = [{ "key": "open", "name": "Open in your " + (isVideo ? "player" : "viewer") },
                    { "key": "copypath", "name": "Copy the file's path" }]
        if (isVideo)
            rows.push({ "key": "full", "name": full ? "Leave full screen" : "Full screen", "keys": "F" })
        var at = panel.mapFromItem(stage, x, y)
        var shownFile = item.path
        contextMenu.openAt(panel, at.x, at.y, rows, (key) => {
            if (key === "open") {
                openOutside()
            } else if (key === "copypath") {
                copyAsked(shownFile)
                say("Copied the path of this " + kind + ".")
            } else if (key === "full") {
                fullAsked(!full)
            }
        }, null, () => panel.forceActiveFocus())
    }
    // The next or the last one, as the arrows and the arrow keys ask.
    function go(by) {
        if (at + by >= 0 && at + by < items.length)
            pick(at + by)
    }
    // The keys, once the panel has been pressed (it takes the keyboard then): Left and Right show the last and the next
    // picture or video of the session, as the arrows in the bar do; on a video, Space plays and pauses (as a click on
    // it does), and Shift with Left or Right moves the video back or on by five seconds, a mark let go as a drag on the
    // track lets it go. F is full screen and Escape leaves it (below).
    readonly property int seekStep: 5000
    function seekBy(ms) {
        if (!isVideo || !player.seekable)
            return
        letGo()
        player.position = Math.max(0, Math.min(player.duration, player.position + ms))
    }
    function playOrPause() {
        if (isVideo)
            player.playbackState === MediaPlayer.PlayingState ? player.pause() : player.play()
    }

    // Full screen, as in Chrome, for a video: the shell moves the panel into a full screen window and sets `full`. The
    // panel only asks (`fullAsked`); the session decides. F toggles it, Escape leaves it, and so does a double press
    // on the video.
    property bool full: false
    signal fullAsked(bool on)
    Keys.onPressed: (event) => {
        var plain = event.modifiers === Qt.NoModifier
        if (event.key === Qt.Key_F && plain && isVideo) {
            fullAsked(!full)
        } else if (event.key === Qt.Key_Space && plain && isVideo) {
            // (A key held down does not play and pause again and again.)
            if (!event.isAutoRepeat)
                playOrPause()
        } else if ((event.key === Qt.Key_Left || event.key === Qt.Key_Right) && event.modifiers === Qt.ShiftModifier && isVideo) {
            seekBy(event.key === Qt.Key_Left ? -seekStep : seekStep)
        } else if ((event.key === Qt.Key_Left || event.key === Qt.Key_Right) && plain) {
            go(event.key === Qt.Key_Left ? -1 : 1)
        } else {
            return
        }
        event.accepted = true
    }
    // The video showing, its player and the output that draws it (see VideoPicture.qml).
    readonly property var player: stageVideo.media
    readonly property var screen: stageVideo.output
    // The ground, black while the video is full.
    Rectangle { anchors.fill: parent; z: -1; visible: panel.full; color: Theme.fullGround }

    // Whether there is a Claude Code in the session to tell. The window says.
    property bool listener: false
    property bool pointing: false
    // What was pointed at: {u, v} as shares (0 to 1) of the picture's or the video's frame, from its top left,
    // and for a video {ms}, the moment. Or null.
    property var pointed: null
    property bool noteSent: false
    property string noteText: ""
    signal said(string what, string text)
    // The window's menu (ContextMenu.qml), which the session gives, opened by the secondary button on the stage: open the
    // file in the desktop's own program, copy its path, and full screen for a video. `copyAsked` has the session copy
    // words, and `opener` is its way of opening a file in another program: it is given the file's address and a function
    // that is told whether the desktop took it. (The panel cannot take an item off the session's list, so the menu
    // does not offer that.)
    property var contextMenu: null
    property var opener: null
    signal copyAsked(string text)
    // What the panel says in its foot about what it was just asked to do (a refused open, a copied path), until another
    // item shows or a few seconds pass.
    property string notice: ""
    onShowingChanged: notice = ""
    Timer { id: noticeTimer; interval: 8000; onTriggered: panel.notice = "" }
    function say(words) {
        notice = words
        noticeTimer.restart()
    }
    onListenerChanged: if (!listener) pointing = false
    onPointingChanged: letGo()
    // Let go of what was pointed at, and take the keyboard so that Escape reaches this panel.
    function letGo() {
        pointed = null
        noteSent = false
        noteText = ""
        if (pointing)
            forceActiveFocus()
    }
    // The spot pressed, as shares of the picture's own frame. (x, y) is a place in the window, as a press reports
    // it: a handler inside the pane is given places in the pane's moving content, which is not where the picture
    // is once it has been dragged. Qt turns the place back through the zoom, the drag and the quarter turns; null
    // when the press is off the picture.
    function pictureSpot(x, y) {
        if (picture.width <= 0 || picture.height <= 0)
            return null
        var p = picture.mapFromItem(null, x, y)
        var u = p.x / picture.width, v = p.y / picture.height
        return u >= 0 && u < 1 && v >= 0 && v < 1 ? { u: u, v: v } : null
    }
    // The same on a video: (x, y) is a place in the window, and the video's picture sits inside the output's
    // content rectangle.
    function videoSpot(x, y) {
        var r = screen.contentRect
        if (r.width <= 0 || r.height <= 0)
            return null
        var p = screen.mapFromItem(null, x, y)
        var u = (p.x - r.x) / r.width, v = (p.y - r.y) / r.height
        return u >= 0 && u < 1 && v >= 0 && v < 1 ? { u: u, v: v } : null
    }
    function pointAt(spot) {
        if (!pointing || item === null)
            return
        noteSent = false
        noteText = ""
        if (spot === null) {
            pointed = null
            return
        }
        if (isVideo) {
            // The person means this frame: read the moment, then hold it.
            spot.ms = player.position
            player.pause()
        }
        pointed = spot
        note.begin()
    }
    function percent(share) { return Math.round(share * 100) }
    // The pointed spot in words, as Claude is told it.
    function pointedWords() {
        var w = Math.round(isVideo ? screen.sourceRect.width : picture.sourceSize.width)
        var h = Math.round(isVideo ? screen.sourceRect.height : picture.sourceSize.height)
        var words = "I pointed at a spot in the " + (isVideo ? "video " : "picture ") + item.path + ", "
            + percent(pointed.u) + "% across and " + percent(pointed.v) + "% down"
        if (w > 0 && h > 0)
            words += " (pixel " + Math.min(w - 1, Math.floor(pointed.u * w)) + ", " + Math.min(h - 1, Math.floor(pointed.v * h)) + " of " + w + " by " + h + ")"
        if (isVideo)
            words += ", at " + clock(pointed.ms) + " of " + clock(player.duration)
        return words + "."
    }
    function sendNote(text) {
        if (pointed === null || noteSent || !listener)
            return
        noteText = text
        noteSent = true
        forceActiveFocus()
        panel.said("pointed", pointedWords() + (text !== "" ? " " + text : ""))
    }
    // Where the mark sits in the stage. It follows the picture when the picture is dragged, zoomed or turned, so
    // every number the place depends on is read here, even the ones that are not used.
    readonly property point spotAt: {
        var follow = [pan.contentX, pan.contentY, frame.x, frame.y, frame.width, frame.height, picture.width, picture.height,
                      picture.rotation, panel.turns, videoBox.x, videoBox.y, videoBox.width, videoBox.height, screen.contentRect]
        if (pointed === null)
            return Qt.point(0, 0)
        if (isVideo) {
            var r = screen.contentRect
            var q = screen.mapToItem(stage, r.x + pointed.u * r.width, r.y + pointed.v * r.height)
            return Qt.point(q.x, q.y)
        }
        var s = picture.mapToItem(stage, pointed.u * picture.width, pointed.v * picture.height)
        return Qt.point(s.x, s.y)
    }

    property double now: Date.now()
    Timer { interval: 1000; running: panel.visible; repeat: true; triggeredOnStart: true; onTriggered: panel.now = Date.now() }

    function nameOf(path) { return path.slice(path.lastIndexOf("/") + 1) }
    function url(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/") }
    // A length of video as the transport shows it: 0:05, 1:02:07.
    function clock(ms) {
        var s = Math.floor(ms / 1000), h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60
        return (h > 0 ? h + ":" + (m < 10 ? "0" : "") : "") + m + ":" + (r < 10 ? "0" : "") + r
    }
    // The zoom steps the buttons move through.
    readonly property var steps: [0.1, 0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4, 8]
    readonly property real fit: picture.sourceSize.width > 0
        ? Math.min(1, (pan.width - 32) / (turned ? picture.sourceSize.height : picture.sourceSize.width),
                      (stage.height - 32) / (turned ? picture.sourceSize.width : picture.sourceSize.height))
        : 1
    readonly property bool turned: turns % 2 === 1
    readonly property real scale: zoom > 0 ? zoom : fit
    function zoomBy(direction) {
        var current = scale
        if (direction > 0) {
            for (var i = 0; i < steps.length; i++)
                if (steps[i] > current * 1.01) { zoom = steps[i]; return }
        } else {
            for (var j = steps.length - 1; j >= 0; j--)
                if (steps[j] < current * 0.99) { zoom = steps[j]; return }
        }
    }

    Item {
        id: tool
        visible: !panel.full
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.barHeight
        Row {
            id: left
            x: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            IconButton { icon: "chevron-left"; tip: "Previous"; tipKeys: "Left"; enabled: panel.at > 0; onClicked: { panel.forceActiveFocus(); panel.go(-1) } }
            IconButton { icon: "chevron-right"; tip: "Next"; tipKeys: "Right"; enabled: panel.at < panel.items.length - 1; onClicked: { panel.forceActiveFocus(); panel.go(1) } }
        }
        Text {
            id: title
            anchors { left: left.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
            width: Math.min(implicitWidth, tool.width - left.width - right.width - count.width - 40)
            elide: Text.ElideMiddle
            text: panel.item ? panel.nameOf(panel.item.path) : ""
            color: Theme.fg
            font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.DemiBold }
        }
        Text {
            id: count
            anchors { left: title.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
            text: panel.item ? (panel.at + 1) + " of " + panel.items.length : ""
            color: Theme.fgSubtle
            font { family: Theme.mono; pixelSize: 12 }
        }
        Row {
            id: right
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            spacing: 2
            IconButton { visible: !panel.isVideo; icon: "zoom-out"; tip: "Zoom out"; enabled: panel.item !== null; onClicked: panel.zoomBy(-1) }
            Rectangle {
                id: fitBox
                visible: !panel.isVideo
                anchors.verticalCenter: parent.verticalCenter
                width: 52
                height: Theme.controlBox
                radius: Theme.radiusControl
                // Tab reaches it; Space and Enter go back to fitting the panel.
                activeFocusOnTab: true
                Keys.onPressed: (event) => Keyboard.activate(event, fitBox, () => panel.zoom = 0)
                FocusRing { }
                color: Theme.bgSubtle
                Text {
                    anchors.centerIn: parent
                    text: panel.zoom > 0 ? Math.round(panel.zoom * 100) + "%" : "Fit"
                    color: Theme.fgMuted
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
                // A press goes back to fitting the panel.
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: panel.zoom = 0 }
            }
            IconButton { visible: !panel.isVideo; icon: "zoom-in"; tip: "Zoom in"; enabled: panel.item !== null; onClicked: panel.zoomBy(1) }
            IconButton { visible: !panel.isVideo; icon: "rotate-cw"; tip: "Turn"; enabled: panel.item !== null; onClicked: panel.turns = (panel.turns + 1) % 4 }
            // Two pictures side by side; offered while there is another picture to set beside this one.
            IconButton { id: compare; visible: !panel.isVideo; icon: "columns-2"; tip: "Compare with the one before"; enabled: panel.against >= 0; on: panel.split; onClicked: panel.comparing = !panel.comparing }
            // Point at something for Claude; offered while there is a Claude Code in the session to tell.
            IconButton { id: pointer; icon: "mouse-pointer-click"; tip: "Point at something for Claude"; enabled: panel.listener && panel.item !== null; on: panel.pointing; onClicked: panel.pointing = !panel.pointing }
            // Open the file in your own viewer or player.
            IconButton { id: outsideButton; icon: "external-link"; tip: "Open in your viewer"; enabled: panel.item !== null; onClicked: panel.openOutside() }
        }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 1
            color: Theme.panelRule
        }
    }

    Item {
        id: stage
        // (A hidden item keeps its place, so while full the stage and the transport are anchored to the panel itself.)
        anchors {
            left: parent.left; right: parent.right
            top: panel.full ? parent.top : tool.bottom
            bottom: transport.visible ? transport.top : panel.full ? parent.bottom : (strip.visible ? strip.top : foot.top)
        }
        clip: true

        Text {
            visible: panel.item === null
            x: 18
            y: 18
            text: "No pictures or videos in this session yet."
            color: Theme.fgSubtle
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }

        // A picture: fitted to the panel, or at a zoom, dragged about when it is larger than the panel.
        Flickable {
            id: pan
            x: panel.split ? Math.round(stage.width / 2) : 0
            width: stage.width - x
            height: stage.height
            clip: panel.split
            onContentXChanged: panel.follow(pan, pan2)
            onContentYChanged: panel.follow(pan, pan2)
            visible: panel.item !== null && !panel.isVideo
            contentWidth: Math.max(width, frame.width + 32)
            contentHeight: Math.max(height, frame.height + 32)
            boundsBehavior: Flickable.StopAtBounds
            Item {
                id: frame
                x: (pan.contentWidth - width) / 2
                y: (pan.contentHeight - height) / 2
                width: (panel.turned ? picture.sourceSize.height : picture.sourceSize.width) * panel.scale
                height: (panel.turned ? picture.sourceSize.width : picture.sourceSize.height) * panel.scale
                Rectangle {
                    anchors { fill: parent; margins: -1 }
                    radius: 7
                    color: "transparent"
                    border { width: 1; color: Theme.popEdge }
                }
                Image {
                    id: picture
                    anchors.centerIn: parent
                    width: sourceSize.width * panel.scale
                    height: sourceSize.height * panel.scale
                    rotation: panel.turns * 90
                    source: panel.item !== null && !panel.isVideo ? panel.url(panel.item.path) : ""
                    asynchronous: true
                    cache: false
                    smooth: panel.scale < 2
                    mipmap: true
                }
            }
            // The pointer over a picture larger than its frame is an open hand, a closed one while the picture is dragged
            // about, and the plain arrow over a picture that fits.
            readonly property bool movable: contentWidth > width + 0.5 || contentHeight > height + 0.5
            readonly property int cursor: !movable ? Qt.ArrowCursor : dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            HoverHandler { cursorShape: pan.cursor }
            // The wheel zooms, as in a photo viewer; a double press goes between fitting the panel and full size.
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: (event) => panel.zoomBy(event.angleDelta.y > 0 ? 1 : -1)
            }
            TapHandler { property bool pointerOnly: true; enabled: !panel.pointing; onTapped: panel.forceActiveFocus(); onDoubleTapped: panel.zoom = panel.zoom === 1 ? 0 : 1 }
            // While pointing, a press that is not a drag marks the spot under it. A drag still moves the picture.
            TapHandler { property bool pointerOnly: true; enabled: panel.pointing; onTapped: (point) => panel.pointAt(panel.pictureSpot(point.scenePosition.x, point.scenePosition.y)) }
        }

        // Compare: the other picture, on the left, at the same zoom and the same share of its way across and down.
        Flickable {
            id: pan2
            width: pan.x
            height: stage.height
            clip: true
            visible: panel.split && pan.visible
            contentWidth: Math.max(width, frame2.width + 32)
            contentHeight: Math.max(height, frame2.height + 32)
            boundsBehavior: Flickable.StopAtBounds
            onContentXChanged: panel.follow(pan2, pan)
            onContentYChanged: panel.follow(pan2, pan)
            Item {
                id: frame2
                x: (pan2.contentWidth - width) / 2
                y: (pan2.contentHeight - height) / 2
                width: (panel.turned ? picture2.sourceSize.height : picture2.sourceSize.width) * panel.scale
                height: (panel.turned ? picture2.sourceSize.width : picture2.sourceSize.height) * panel.scale
                Rectangle {
                    anchors { fill: parent; margins: -1 }
                    radius: 7
                    color: "transparent"
                    border { width: 1; color: Theme.popEdge }
                }
                Image {
                    id: picture2
                    anchors.centerIn: parent
                    width: sourceSize.width * panel.scale
                    height: sourceSize.height * panel.scale
                    rotation: panel.turns * 90
                    source: panel.split ? panel.url(panel.items[panel.against].path) : ""
                    asynchronous: true
                    cache: false
                    smooth: panel.scale < 2
                    mipmap: true
                }
            }
            HoverHandler { cursorShape: pan.cursor }
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: (event) => panel.zoomBy(event.angleDelta.y > 0 ? 1 : -1)
            }
            TapHandler { property bool pointerOnly: true; onTapped: panel.forceActiveFocus(); onDoubleTapped: panel.zoom = panel.zoom === 1 ? 0 : 1 }
        }
        // Between the two, and each one's name.
        Rectangle { visible: pan2.visible; x: pan.x; width: 1; height: stage.height; color: Theme.panelRule }
        Repeater {
            model: pan2.visible ? [{ "x": 0, "at": panel.against }, { "x": pan.x, "at": panel.at }] : []
            Rectangle {
                required property var modelData
                x: modelData.x + 10
                y: 10
                width: Math.min(sideName.implicitWidth + 16, stage.width / 2 - 20)
                height: 24
                radius: 5
                color: Theme.pop
                border { width: 1; color: Theme.popEdge }
                Text {
                    id: sideName
                    anchors { left: parent.left; leftMargin: 8; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideMiddle
                    text: panel.nameOf(panel.items[modelData.at].path)
                    color: Theme.fgMuted
                    font { family: Theme.sans; pixelSize: 12 }
                }
            }
        }

        // The small map (the mock's .mini): while the picture is larger than its pane, the whole picture in a corner
        // with the part in view outlined. Its inks are the mock's own, set for a picture of any color.
        Item {
            id: mini
            visible: pan.visible && pan.movable && frame.width > 0 && frame.height > 0
            readonly property real shrink: Math.min(128 / Math.max(1, frame.width), 80 / Math.max(1, frame.height))
            width: Math.round(frame.width * shrink)
            height: Math.round(frame.height * shrink)
            x: stage.width - width - 12
            y: stage.height - height - 12
            // The part of the picture in view, as shares of the picture as it is shown.
            readonly property real viewLeft: Math.max(0, Math.min(1, (pan.contentX - frame.x) / frame.width))
            readonly property real viewTop: Math.max(0, Math.min(1, (pan.contentY - frame.y) / frame.height))
            readonly property real viewRight: Math.max(0, Math.min(1, (pan.contentX + pan.width - frame.x) / frame.width))
            readonly property real viewBottom: Math.max(0, Math.min(1, (pan.contentY + pan.height - frame.y) / frame.height))
            Rectangle {
                anchors { fill: parent; margins: -1 }
                radius: 6
                color: "#3f3f46"
            }
            Rectangle {
                anchors.fill: parent
                radius: 5
                color: "#18181b"
                clip: true
                Image {
                    anchors.centerIn: parent
                    width: panel.turned ? mini.height : mini.width
                    height: panel.turned ? mini.width : mini.height
                    rotation: panel.turns * 90
                    source: picture.source
                    sourceSize { width: 256; height: 256 }
                    asynchronous: true
                    opacity: 0.7
                }
                // What is out of view is dimmed, and what is in view is outlined.
                Rectangle { width: parent.width; height: view.y; color: "black"; opacity: 0.35 }
                Rectangle { y: view.y + view.height; width: parent.width; height: parent.height - y; color: "black"; opacity: 0.35 }
                Rectangle { y: view.y; width: view.x; height: view.height; color: "black"; opacity: 0.35 }
                Rectangle { x: view.x + view.width; y: view.y; width: parent.width - x; height: view.height; color: "black"; opacity: 0.35 }
                Rectangle {
                    id: view
                    x: mini.viewLeft * mini.width
                    y: mini.viewTop * mini.height
                    width: (mini.viewRight - mini.viewLeft) * mini.width
                    height: (mini.viewBottom - mini.viewTop) * mini.height
                    radius: 2
                    color: "transparent"
                    border { width: 1.5; color: "#fafafa" }
                }
            }
        }

        // A video: opened at its start, and played only when asked.
        Item {
            id: videoBox
            anchors { fill: parent; margins: panel.full ? 0 : 16 }
            visible: panel.isVideo
            VideoPicture {
                id: stageVideo
                anchors.fill: parent
                source: panel.isVideo ? panel.url(panel.item.path) : ""
                audioOutput: sound
            }
            AudioOutput { id: sound }
            // A mark belongs to the moment it was made at.
            Connections {
                target: stageVideo.media
                function onPlaybackStateChanged() { if (stageVideo.media.playbackState === MediaPlayer.PlayingState) panel.letGo() }
            }
            TapHandler {
                property bool pointerOnly: true
                onTapped: (point) => {
                    panel.forceActiveFocus()
                    if (panel.pointing)
                        panel.pointAt(panel.videoSpot(point.scenePosition.x, point.scenePosition.y))
                    else
                        player.playbackState === MediaPlayer.PlayingState ? player.pause() : player.play()
                }
            }
            // A double press goes in and out of full screen. (Each press of it also played or paused, so the two
            // leave the video as it was.)
            TapHandler { property bool pointerOnly: true; enabled: !panel.pointing; onDoubleTapped: panel.fullAsked(!panel.full) }
        }

        // The secondary button: the window's menu for what is showing.
        TapHandler { property bool pointerOnly: true; acceptedButtons: Qt.RightButton; onTapped: (point) => panel.askMenu(point.position.x, point.position.y) }

        // While pointing: the cursor, the mark and its note.
        HoverHandler { enabled: panel.pointing; cursorShape: Qt.CrossCursor }
        PointMark {
            id: pin
            visible: panel.pointed !== null
            x: panel.spotAt.x - width / 2
            y: panel.spotAt.y - height / 2
            width: 28
            height: 28
            radius: 14
        }
        PointNote {
            id: note
            visible: panel.pointed !== null
            // Under the mark, or over it when there is no room under; kept inside the stage.
            x: Math.max(8, Math.min(pin.x + 6, stage.width - width - 8))
            y: pin.y + pin.height + 13 + height <= stage.height - 8 ? pin.y + pin.height + 13 : Math.max(8, pin.y - 13 - height)
            sent: panel.noteSent
            sentText: panel.noteText
            onSend: (text) => panel.sendNote(text)
            onLetGo: panel.letGo()
        }
    }

    // The transport, for a video.
    Item {
        id: transport
        visible: panel.isVideo
        anchors { left: parent.left; right: parent.right; bottom: panel.full ? parent.bottom : strip.visible ? strip.top : foot.top }
        height: 44
        Rectangle { width: parent.width; height: 1; color: Theme.panelRule }
        IconButton {
            id: playButton
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            icon: player.playbackState === MediaPlayer.PlayingState ? "pause" : "play"
            tip: player.playbackState === MediaPlayer.PlayingState ? "Pause" : "Play"
            onClicked: player.playbackState === MediaPlayer.PlayingState ? player.pause() : player.play()
        }
        Text {
            id: passed
            anchors { left: playButton.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
            text: panel.clock(player.position)
            color: Theme.fgMuted
            font { family: Theme.mono; pixelSize: 12 }
        }
        Item {
            id: track
            anchors { left: passed.right; leftMargin: 10; right: total.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            height: 20
            readonly property real part: player.duration > 0 ? player.position / player.duration : 0
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: Theme.borderStrong }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width * track.part; height: 4; radius: 2; color: Theme.fgMuted }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; x: parent.width * track.part - 7; width: 14; height: 14; radius: 7; color: Theme.fg }
            MouseArea {
                property bool pointerOnly: true
                anchors.fill: parent
                enabled: player.seekable
                function seek(x) { panel.letGo(); player.position = Math.max(0, Math.min(1, x / width)) * player.duration }
                onPressed: (mouse) => seek(mouse.x)
                onPositionChanged: (mouse) => seek(mouse.x)
            }
        }
        Text {
            id: total
            anchors { right: sideButtons.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            text: panel.clock(player.duration)
            color: Theme.fgMuted
            font { family: Theme.mono; pixelSize: 12 }
        }
        Row {
            id: sideButtons
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 4
            // Full screen, and back.
            IconButton { id: fullButton; icon: panel.full ? "minimize-2" : "maximize-2"; tip: panel.full ? "Leave full screen" : "Full screen"; tipKeys: "F"; onClicked: { panel.forceActiveFocus(); panel.fullAsked(!panel.full) } }
            // One frame forward, held there.
            IconButton { id: frameButton; icon: "step-forward"; tip: "One frame on"; enabled: player.seekable; onClicked: panel.stepFrame() }
            // The speed: a press moves to the next one.
            Rectangle {
                id: speedBox
                anchors.verticalCenter: parent.verticalCenter
                width: 40
                height: Theme.controlBox
                radius: Theme.radiusControl
                color: Theme.bgSubtle
                readonly property var speeds: [1, 1.5, 2, 0.5]
                // Tab reaches it; Space and Enter move to the next speed.
                activeFocusOnTab: true
                Keys.onPressed: (event) => Keyboard.activate(event, speedBox, () => player.playbackRate = speedBox.speeds[(speedBox.speeds.indexOf(player.playbackRate) + 1) % speedBox.speeds.length])
                FocusRing { }
                Text {
                    anchors.centerIn: parent
                    text: player.playbackRate + "×"
                    color: Theme.fgMuted
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: player.playbackRate = parent.speeds[(parent.speeds.indexOf(player.playbackRate) + 1) % parent.speeds.length]
                }
            }
            // Sound on or off.
            IconButton { icon: "volume-2"; tip: sound.muted ? "Turn the sound on" : "Mute"; opacity: sound.muted ? 0.4 : 1; onClicked: sound.muted = !sound.muted }
        }
    }

    // The strip: every picture and video of the session; the one showing is ringed.
    Item {
        id: strip
        visible: panel.items.length > 1 && !panel.full
        anchors { left: parent.left; right: parent.right; bottom: foot.top }
        height: 14 + 55 + 16
        Rectangle { width: parent.width; height: 1; color: Theme.panelRule }
        ListView {
            id: cells
            anchors { fill: parent; leftMargin: 16; rightMargin: 16; topMargin: 14; bottomMargin: 16 }
            orientation: ListView.Horizontal
            spacing: 10
            clip: true
            model: panel.items
            currentIndex: panel.at
            boundsBehavior: Flickable.StopAtBounds
            delegate: Item {
                id: cell
                required property var modelData
                required property int index
                readonly property bool on: index === panel.at
                // A video's first frame is showing in the cell.
                readonly property bool still: firstFrame.item !== null && firstFrame.item.shown
                width: 88
                height: 55
                // Tab reaches each picture and video of the strip; Space and Enter show it.
                activeFocusOnTab: true
                readonly property string tip: modelData.path.split("/").pop()
                Keys.onPressed: (event) => Keyboard.activate(event, cell, () => { panel.forceActiveFocus(); panel.pick(cell.index) })
                FocusRing { inset: 3 }
                Rectangle {
                    anchors { fill: parent; margins: on ? 2 : 0 }
                    radius: 5
                    color: Theme.bgSubtle
                    clip: true
                    Image {
                        anchors.fill: parent
                        visible: cell.modelData.kind === "picture"
                        source: cell.modelData.kind === "picture" ? panel.url(cell.modelData.path) : ""
                        sourceSize { width: 176; height: 110 }
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        opacity: cell.on ? 1 : 0.62
                    }
                    // A video's first frame: loaded, held at its start, never played, and with no sound. The film mark
                    // stays over it, so a video is told from a picture.
                    Loader {
                        id: firstFrame
                        anchors.fill: parent
                        active: cell.modelData.kind === "video"
                        opacity: cell.on ? 1 : 0.62
                        sourceComponent: VideoPicture {
                            readonly property bool shown: holding
                            source: panel.url(cell.modelData.path)
                            fillMode: VideoOutput.PreserveAspectCrop
                        }
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        visible: cell.modelData.kind === "video"
                        width: 26
                        height: 26
                        radius: 13
                        color: "black"
                        opacity: 0.55
                    }
                    Icon {
                        anchors.centerIn: parent
                        visible: cell.modelData.kind === "video"
                        name: "film"
                        size: 14
                        color: "#fafafa"
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: "transparent"
                    border { width: cell.on ? 2 : 1; color: cell.on ? Theme.fg : Theme.popEdge }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { panel.forceActiveFocus(); panel.pick(cell.index) } }
            }
        }
    }

    PanelFoot {
        id: foot
        visible: !panel.full
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        icon: panel.pointed !== null ? "mouse-pointer-click" : panel.isVideo ? "film" : "image"
        news: panel.notice !== "" ? panel.notice
            : panel.pointed !== null ? "<font color='" + Theme.fgMuted + "'><b>You</b></font> pointed at the " + (panel.isVideo ? "video" : "picture")
            : panel.item
            ? "<font color='" + Theme.fgMuted + "'><b>" + panel.item.by + "</b></font> " + panel.item.how + " this " + (panel.isVideo ? "video" : "picture") + " "
              + Words.span(panel.now - panel.item.atMs) + " ago" + (panel.item.caption ? ": " + Words.plain(panel.item.caption) : "")
            : ""
        note: panel.item === null ? ""
            : panel.isVideo ? (screen.sourceRect.width > 0 ? Math.round(screen.sourceRect.width) + " × " + Math.round(screen.sourceRect.height) + ", " : "") + Words.span(player.duration)
            : picture.sourceSize.width > 0 ? picture.sourceSize.width + " × " + picture.sourceSize.height + ", shown at " + Math.round(panel.scale * 100) + "%" : ""
    }

    // Escape leaves full screen; otherwise it lets go of the mark, and then switches pointing off. False when there was nothing to let go of.
    function pressEscape() {
        if (full)
            fullAsked(false)
        else if (pointed !== null)
            letGo()
        else if (pointing)
            pointing = false
        else
            return false
        return true
    }
    Keys.onEscapePressed: (event) => { if (!panel.pressEscape()) event.accepted = false }

    // For checks: what the panel is showing.
    function facts() {
        var out = { at: at, count: items.length, name: item ? nameOf(item.path) : "", kind: item ? item.kind : "",
                 pictureWidth: picture.sourceSize.width, pictureHeight: picture.sourceSize.height, scale: scale, zoom: zoom,
                 videoMs: player.duration, playing: player.playbackState === MediaPlayer.PlayingState, note: foot.note,
                 movable: pan.movable, cursor: pan.cursor,
                 listener: listener, pointing: pointing, pointerEnabled: pointer.enabled, pointed: pointed, noteShown: note.visible, noteSent: noteSent, noteText: noteText,
                 noteAt: [note.x, note.y], pinAt: [pin.x, pin.y, pin.width, pin.height], foot: foot.news, turns: turns,
                 positionMs: player.position, sourceWidth: screen.sourceRect.width, sourceHeight: screen.sourceRect.height,
                 stage: [stage.x, stage.y, stage.width, stage.height], pressed: lastPress, windowWidth: panel.Window.width,
                 comparing: comparing, split: split, against: against, compareOffered: compare.enabled,
                 panes: [[pan2.x, pan2.width, pan2.contentX, pan2.contentY, picture2.width, picture2.sourceSize.width], [pan.x, pan.width, pan.contentX, pan.contentY, picture.width, picture.sourceSize.width]],
                 mini: { shown: mini.visible, size: [mini.width, mini.height], view: [mini.viewLeft, mini.viewTop, mini.viewRight, mini.viewBottom] },
                 frameMs: frameMs, frameOffered: frameButton.enabled, keys: activeFocus, stills: 0,
                 full: full, fullIcon: fullButton.icon, fullButtonShown: fullButton.visible && transport.visible,
                 outsideButtonAt: (() => { var o = outsideButton.mapToItem(panel, outsideButton.width / 2, outsideButton.height / 2); return [o.x, o.y] })(), notice: notice,
                 fullButtonAt: (() => { var b = fullButton.mapToItem(panel, fullButton.width / 2, fullButton.height / 2); return [b.x, b.y] })(), size: [panel.width, panel.height],
                 toolShown: tool.visible, stripShown: strip.visible, footShown: foot.visible, transportAt: [transport.x, transport.y, transport.width, transport.height],
                 videoBoxAt: [videoBox.x, videoBox.y, videoBox.width, videoBox.height] }
        for (var c = 0; c < cells.contentItem.children.length; c++)
            if (cells.contentItem.children[c].still === true)
                out.stills += 1
        // Where the picture's own corners are drawn, in this panel's pixels (Qt's own transform of the picture
        // item, turns included), so a check can find a place in the picture without trusting the pointing's math.
        var corner = (item, x, y) => { var q = item.mapToItem(panel, x, y); return [q.x, q.y] }
        out.corners = isVideo
            ? { topLeft: corner(screen, screen.contentRect.x, screen.contentRect.y), topRight: corner(screen, screen.contentRect.x + screen.contentRect.width, screen.contentRect.y),
                bottomLeft: corner(screen, screen.contentRect.x, screen.contentRect.y + screen.contentRect.height) }
            : { topLeft: corner(picture, 0, 0), topRight: corner(picture, picture.width, 0), bottomLeft: corner(picture, 0, picture.height) }
        var window = panel.mapToItem(null, 0, 0)
        out.panelInWindow = [window.x, window.y]
        // Where the stage and each video's thumbnail are drawn in the window's own pixels, for a check that reads the picture.
        var stageAtWindow = stage.mapToItem(null, 0, 0)
        out.stageInWindow = [stageAtWindow.x, stageAtWindow.y, stage.width, stage.height]
        out.thumbs = []
        for (var t = 0; t < cells.contentItem.children.length; t++) {
            var cell = cells.contentItem.children[t]
            if (cell.modelData !== undefined && cell.modelData.kind === "video") {
                var cellAt = cell.mapToItem(null, 0, 0)
                out.thumbs.push({ name: nameOf(cell.modelData.path), rect: [cellAt.x, cellAt.y, cell.width, cell.height] })
            }
        }
        return out
    }

    // For checks: the place in this panel where a share (u, v) of the picture's or the video's own frame is drawn,
    // found by Qt's own transform of the item. `lastPress` keeps it and whether it lies on the stage, for the facts.
    property var lastPress: null
    function placeOf(u, v) {
        var q = isVideo
            ? screen.mapToItem(panel, screen.contentRect.x + u * screen.contentRect.width, screen.contentRect.y + v * screen.contentRect.height)
            : picture.mapToItem(panel, u * picture.width, v * picture.height)
        var inStage = q.x >= stage.x && q.x < stage.x + stage.width && q.y >= stage.y && q.y < stage.y + stage.height
        var w = panel.mapToItem(null, q.x, q.y)
        lastPress = { x: q.x, y: q.y, inStage: inStage, window: [w.x, w.y] }
        return lastPress
    }
    // For checks: what a person's hand does to the panel.
    function step(s) {
        if (s.at !== undefined) pick(s.at)
        if (s.zoom !== undefined) zoom = s.zoom
        if (s.turns !== undefined) turns = s.turns
        if (s.drag !== undefined) { pan.contentX = s.drag[0]; pan.contentY = s.drag[1] }
        if (s.seek !== undefined) player.position = s.seek
        // (A check mutes the video before it plays one, so nothing is ever heard from it.)
        if (s.muted !== undefined) sound.muted = s.muted
        if (s.play) player.play()
        if (s.pause) player.pause()
        if (s.compare !== undefined) comparing = s.compare
        if (s.frame) stepFrame()
        if (s.key !== undefined) { if (s.key === Qt.Key_Left) go(-1); else if (s.key === Qt.Key_Right) go(1) }
        if (s.pointing !== undefined) pointing = s.pointing && listener
        if (s.note !== undefined) sendNote(s.note)
        if (s.escape) pressEscape()
    }
}
