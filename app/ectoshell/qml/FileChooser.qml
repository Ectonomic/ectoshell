import QtQuick
import QtQuick.Window
import QtCore
import Ectoshell

// The app's own file chooser, a window of its own in the app's frame and title bar (AppWindow.qml), modal to the
// window it is asked from and centered on it. A page's file input asks for it (the Browser panel's `<input
// type=file>`, with `multiple`, `webkitdirectory` and an accept list), and so does a save. It replaces the toolkit's
// dialog, which was unstyled and printed binding-loop warnings.
//
// What it offers: a path bar to type in (Enter goes there, or chooses the file it names), back and up, the places of the
// person's own home (Home, Desktop, Documents and Downloads, as the desktop names them), a list of folders and then
// files with their size and when they changed, which a click on a heading sorts, a toggle for hidden names, a drop-down
// of what the page accepts and "All files", several files chosen with Ctrl and Shift where the page allows it, folders
// chosen where it asks for one, a double press that opens a folder or chooses a file, and the keys: Up, Down, Home, End,
// Page Up and Page Down, Enter, Backspace and Alt+Up for the folder above, Alt+Left for back, Ctrl+L for the path bar,
// Ctrl+H for hidden names, Alt+Down for the drop-down, Ctrl+A for every file, and typing the first letters of a name.
// A folder that cannot be read says why where its list would be.
//
// It is asked with `ask(what, then)`: `what` is {mode, accept, name}, where `mode` is "open", "multiple", "folder" or
// "save", `accept` the page's accepted types and endings, and `name` the name to save under; `then` is told the chosen
// paths (a list), or null when the person turned it down. What the listing is made of comes from the Rust side
// (`Launch.listFolder`, `ecto-machine`'s `files`).
AppWindow {
    id: box
    required property var launch
    // A run of checks: kept, never shown.
    property bool kept: false
    // The window it is modal to and centered on.
    property var host: null
    // Whether it is open (shown, or kept open by a check).
    property bool wanted: false
    readonly property bool open: wanted

    // What is asked.
    property string mode: "open"
    property var then: null
    // What it was last asked to hand back, for a check: each answer's paths, or null for a turning down.
    property var answered: []
    // What the page said it accepts, as it said it.
    property var accepted: []
    // Where the last choice was made, for the next time it opens (kept while the app runs).
    property string lastFolder: ""
    // The accepted types, as the drop-down offers them: [{label, patterns}], with "All files" last.
    property var filters: []
    property int filterAt: 0
    // Where it is, what it holds and why it holds nothing.
    property string folder: ""
    property var entries: []
    property string error: ""
    property bool anyAtAll: false
    property var before: []
    // How it is sorted and what it shows.
    property string sortKey: "name"
    property bool descending: false
    property bool showHidden: false
    // What is chosen: the names, and the row the keys are on.
    property var picked: ({})
    property int current: -1
    property int anchorAt: -1
    // What is wrong, said under the buttons (a path that leads nowhere, a save over a file that is there).
    property string warning: ""
    // What the foot says: that, or how many are chosen.
    readonly property string note: warning !== "" ? warning : several && pickedNames().length > 1 ? pickedNames().length + (foldersOnly ? " folders" : " files") + " chosen" : ""
    // The name to save under (a save).
    property string saveName: ""
    // A save over a file that is there asks a second time.
    property string replaceAsked: ""
    // What was typed to find a name, until a moment passes.
    property string typed: ""
    readonly property string home: localPath(StandardPaths.writableLocation(StandardPaths.HomeLocation))
    property var places: []

    // The menu of the drop-down, for a check.
    readonly property alias filterList: filterMenu
    readonly property bool several: mode === "multiple"
    readonly property bool foldersOnly: mode === "folder"
    readonly property bool saving: mode === "save"
    // The columns, in the pixels of a row's own box (a row's box is the list's width less 12 at the sides and 8 for the thumb):
    // the date's last 12 pixels short of the box's edge, the size's text right-aligned 8 pixels before it.
    readonly property int sizeWidth: 70
    readonly property int dateWidth: 130
    readonly property int rowWidth: list.width - 20
    readonly property int dateX: rowWidth - dateWidth - 12
    readonly property int sizeX: dateX - 8 - sizeWidth

    transientParent: host
    title: mode === "folder" ? "Choose a folder" : mode === "multiple" ? "Choose files" : mode === "save" ? "Save as" : "Choose a file"
    width: 780
    height: 520
    minimumWidth: 560
    minimumHeight: 360
    visible: wanted && !kept
    modality: wanted ? Qt.WindowModal : Qt.NonModal
    onDismissed: if (wanted) cancel()

    // A place's address as the desktop gives it (file:///srv/x) as a path.
    function localPath(url) {
        var text = String(url)
        if (text.indexOf("file://") === 0)
            text = text.substring(7)
        try {
            return decodeURIComponent(text)
        } catch (e) {
            return text
        }
    }
    function join(parent, name) { return parent === "/" ? "/" + name : parent + "/" + name }
    function baseName(path) { return path.substring(path.lastIndexOf("/") + 1) }
    function seen(path) { return JSON.parse(launch.resolvePath(path, "/", home)) }

    // The places that are there, with the folder each one names.
    function findPlaces() {
        var wanted = [["Home", "house", StandardPaths.HomeLocation], ["Desktop", "monitor", StandardPaths.DesktopLocation],
                      ["Documents", "file", StandardPaths.DocumentsLocation], ["Downloads", "download", StandardPaths.DownloadLocation]]
        var found = []
        for (var i = 0; i < wanted.length; i++) {
            var path = localPath(StandardPaths.writableLocation(wanted[i][2]))
            if (path !== "" && seen(path).kind === "folder")
                found.push({ "name": wanted[i][0], "icon": wanted[i][1], "path": path })
        }
        return found
    }

    // Open it. `what` is {mode, accept, name}; `answer` is told the chosen paths, or null.
    function ask(what, answer) {
        if (wanted)
            finish(null)
        then = answer
        mode = what.mode || "open"
        // The engine's suggestion for a save is a whole path (its folder and the name the page suggested): the folder is where
        // it opens, if it is there, and the name is what goes in the name field.
        var suggested = what.name || ""
        var suggestedIn = ""
        if (suggested.indexOf("/") >= 0) {
            suggestedIn = suggested.substring(0, suggested.lastIndexOf("/"))
            suggested = suggested.substring(suggested.lastIndexOf("/") + 1)
        }
        saveName = suggested
        replaceAsked = ""
        warning = ""
        typed = ""
        // Each time it opens it is sorted by name and shows no hidden names, whatever it was left at.
        sortKey = "name"
        descending = false
        showHidden = false
        var made = []
        accepted = what.accept || []
        var one = accepted.length > 0 ? JSON.parse(launch.acceptFilter(JSON.stringify(accepted))) : null
        if (one && !foldersOnly)
            made.push(one)
        made.push({ "label": "All files", "patterns": [] })
        filters = made
        filterAt = 0
        before = []
        places = findPlaces()
        var start = saving && suggestedIn !== "" && seen(suggestedIn).kind === "folder" ? suggestedIn
                  : lastFolder !== "" && seen(lastFolder).kind === "folder" ? lastFolder : home
        showFolder(start, "")
        wanted = true
        if (host) {
            x = Math.round(host.x + (host.width - width) / 2)
            y = Math.round(host.y + (host.height - height) / 2)
        }
        if (!kept) {
            raise()
            requestActivate()
        }
        if (saving)
            nameField.takeKeys()
        else
            pane.forceActiveFocus()
    }
    // Close it with what was chosen, or with nothing.
    function finish(files) {
        var told = then
        then = null
        wanted = false
        if (files !== null)
            lastFolder = folder
        if (told)
            told(files)
    }
    function cancel() { finish(null) }

    // Read the folder again and show it. `select` is a name to have the keys on afterwards.
    function showFolder(path, select) {
        var patterns = filterAt < filters.length ? filters[filterAt].patterns : []
        var got = JSON.parse(launch.listFolder(path, sortKey, descending, showHidden, foldersOnly, JSON.stringify(patterns)))
        folder = got.path
        entries = got.entries
        error = got.error
        anyAtAll = got.entries.length > 0
        picked = ({})
        current = -1
        anchorAt = -1
        pathField.text = got.path
        pathField.wrong = false
        warning = ""
        replaceAsked = ""
        list.positionViewAtBeginning()
        if (select !== "") {
            for (var i = 0; i < entries.length; i++) {
                if (entries[i].name === select) {
                    current = i
                    list.positionViewAtIndex(i, ListView.Contain)
                    break
                }
            }
        }
    }
    // Go to a folder, so Back can come back to this one.
    function goTo(path, select) {
        if (folder !== "" && path !== folder)
            before = before.concat([folder]).slice(-50)
        showFolder(path, select || "")
    }
    function goBack() {
        if (before.length === 0)
            return
        var last = before[before.length - 1]
        before = before.slice(0, -1)
        showFolder(last, "")
    }
    function goUp() {
        var above = seen(folder + "/..")
        if (above.path !== folder)
            goTo(above.path, baseName(folder))
    }
    function again() { showFolder(folder, current >= 0 && current < entries.length ? entries[current].name : "") }
    function setFilter(index) {
        filterAt = index
        again()
    }
    function sortBy(key) {
        if (sortKey === key) {
            descending = !descending
        } else {
            sortKey = key
            descending = false
        }
        again()
    }
    function toggleHidden() {
        showHidden = !showHidden
        again()
    }

    // What can be chosen: files, or folders where it asks for one; never a name the file system gives that cannot be
    // handed on, or a link that leads nowhere.
    function selectable(i) {
        var entry = entries[i]
        return !!entry && entry.usable && (foldersOnly ? entry.folder : !entry.folder)
    }
    function pickedNames() {
        var names = []
        for (var i = 0; i < entries.length; i++)
            if (picked[entries[i].name])
                names.push(entries[i].name)
        return names
    }
    function choose(indices) {
        var made = ({})
        for (var i = 0; i < indices.length; i++)
            if (selectable(indices[i]))
                made[entries[indices[i]].name] = true
        picked = made
    }
    // A press on a row.
    function press(i, modifiers) {
        current = i
        if (!selectable(i)) {
            if (!(modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                choose([])
            return
        }
        if (several && (modifiers & Qt.ShiftModifier) && anchorAt >= 0) {
            var range = []
            for (var r = Math.min(anchorAt, i); r <= Math.max(anchorAt, i); r++)
                range.push(r)
            var keep = ({})
            if (modifiers & Qt.ControlModifier)
                keep = picked
            choose(range)
            if (modifiers & Qt.ControlModifier) {
                var merged = ({})
                for (var k in keep) merged[k] = true
                for (var m in picked) merged[m] = true
                picked = merged
            }
        } else if (several && (modifiers & Qt.ControlModifier)) {
            var next = ({})
            for (var name in picked)
                next[name] = true
            if (next[entries[i].name])
                delete next[entries[i].name]
            else
                next[entries[i].name] = true
            picked = next
            anchorAt = i
        } else {
            choose([i])
            anchorAt = i
        }
        if (saving && !entries[i].folder)
            saveName = entries[i].name
    }
    // The keys on a row (arrows and the like): the row is chosen, or the range from where the keys began.
    function moveTo(i, shift) {
        if (entries.length === 0)
            return
        i = Math.max(0, Math.min(entries.length - 1, i))
        if (shift && several) {
            if (anchorAt < 0)
                anchorAt = current >= 0 ? current : i
            var range = []
            for (var r = Math.min(anchorAt, i); r <= Math.max(anchorAt, i); r++)
                range.push(r)
            current = i
            choose(range)
        } else {
            current = i
            choose([i])
            anchorAt = i
            if (saving && selectable(i))
                saveName = entries[i].name
        }
        list.positionViewAtIndex(i, ListView.Contain)
    }
    function pageRows() { return Math.max(1, Math.floor(list.height / 30) - 1) }
    // A double press, or Enter on the row the keys are on: a folder opens, a file is chosen.
    function openRow(i) {
        var entry = entries[i]
        if (!entry || !entry.usable)
            return
        if (entry.folder)
            goTo(join(folder, entry.name), "")
        else if (!saving && !foldersOnly)
            finish([join(folder, entry.name)])
        else if (saving)
            chooseNow()
    }
    // Typing the first letters of a name goes to it.
    function typeAhead(text) {
        typed += text.toLowerCase()
        typedTimer.restart()
        var from = typed.length === 1 && current >= 0 ? current + 1 : Math.max(0, current)
        for (var n = 0; n < entries.length; n++) {
            var i = (from + n) % entries.length
            if (entries[i].name.toLowerCase().indexOf(typed) === 0) {
                moveTo(i, false)
                return
            }
        }
    }
    Timer { id: typedTimer; interval: 900; onTriggered: box.typed = "" }

    // Whether the button that chooses can be pressed.
    readonly property bool canChoose: saving ? nameField.text.trim() !== "" && !/\//.test(nameField.text) : foldersOnly ? true : pickedNames().length > 0
    // The button that chooses, and the paths it hands on.
    function chooseNow() {
        if (!canChoose)
            return
        if (saving) {
            var name = nameField.text.trim()
            var path = join(folder, name)
            if (seen(path).kind === "file" && replaceAsked !== path) {
                replaceAsked = path
                warning = name + " is already in this folder. Press Save again to replace the file."
                return
            }
            if (seen(path).kind === "folder") {
                warning = name + " is a folder."
                return
            }
            finish([path])
            return
        }
        var names = pickedNames()
        if (foldersOnly && names.length === 0) {
            finish([folder])
            return
        }
        finish(names.map(n => join(folder, n)))
    }
    // The path bar: Enter goes to a folder, or chooses a file.
    function pathEntered() {
        var found = seen(pathField.text)
        if (found.kind === "folder") {
            goTo(found.path, "")
            pane.forceActiveFocus()
        } else if (found.kind === "file" && !foldersOnly && !saving) {
            finish([found.path])
        } else {
            pathField.wrong = true
            warning = found.kind === "file" ? "That is a file, not a folder." : "Nothing is at that path."
        }
    }

    // For a check: what it shows, and where each part is, in the window's own pixels.
    function at(item) {
        var spot = item.mapToItem(null, item.width / 2, item.height / 2)
        return [spot.x, spot.y]
    }
    function rowAt(i) {
        list.positionViewAtIndex(i, ListView.Contain)
        list.forceLayout()
        var item = list.itemAtIndex(i)
        return item ? at(item) : null
    }
    function facts() {
        return { open: wanted, mode: mode, title: title, accept: accepted, patterns: filters.map(f => f.patterns), headings: [at(headName), at(headSize), at(headDate)],
                 currentInView: current >= 0 && !!list.itemAtIndex(current) ? (list.itemAtIndex(current).y >= list.contentY - 1 && list.itemAtIndex(current).y + 30 <= list.contentY + list.height + 1) : null,
                 thumb: thumb.visible, thumbAt: [thumb.y, thumb.height], scrolled: list.contentY, rowWidth: rowWidth, listWidth: list.width,
                 sizeAt: list.itemAtIndex(2) ? [list.itemAtIndex(2).mapToItem(null, 6 + sizeX, 0).x, list.itemAtIndex(2).mapToItem(null, 6 + sizeX + sizeWidth, 0).x] : null,
                 dateAt: list.itemAtIndex(2) ? [list.itemAtIndex(2).mapToItem(null, 6 + dateX, 0).x, list.itemAtIndex(2).mapToItem(null, 6 + dateX + dateWidth, 0).x] : null, folder: folder, entries: entries.map(e => e.name), folders: entries.filter(e => e.folder).map(e => e.name),
                 usable: entries.filter(e => !e.usable).map(e => e.name), picked: pickedNames(), current: current, currentName: current >= 0 && current < entries.length ? entries[current].name : "",
                 error: error, note: note, filters: filters.map(f => f.label), filterAt: filterAt, sortKey: sortKey, descending: descending, showHidden: showHidden,
                 places: places.map(p => p.name), pathText: pathField.text, pathWrong: pathField.wrong, pathEditing: pathField.editing, listKeys: pane.activeFocus,
                 canChoose: canChoose, chooseWords: chooseButton.text, nameEditing: nameField.editing, answered: answered, backOn: backButton.enabled, upOn: upButton.enabled, size: [width, height], at: [x, y], hostAt: host ? [host.x, host.y, host.width, host.height] : null,
                 modal: modality === Qt.WindowModal, transient: transientParent !== null, saveName: nameField.text, replaceAsked: replaceAsked,
                 dropdown: dropdown.visible, emptyWords: empty.visible ? empty.text : "", before: before.length, typed: typed,
                 sizes: entries.map(e => e.folder ? "" : sizeWords(e.size)), dress: dress(),
                 rows: list.count, rowsTall: list.height, listFits: list.contentHeight <= list.height }
    }
    function pointAt(what, index) {
        if (what === "row") return rowAt(index)
        if (what === "place") return at(placeRows.itemAt(index))
        if (what === "head") return at({ "name": headName, "size": headSize, "modified": headDate }[index])
        if (what === "choose") return at(chooseButton)
        if (what === "cancel") return at(cancelButton)
        if (what === "up") return at(upButton)
        if (what === "back") return at(backButton)
        if (what === "hidden") return at(hiddenButton)
        if (what === "dropdown") return at(dropdown)
        if (what === "path") return at(pathField)
        if (what === "name") return at(nameField)
        if (what === "thumb") return at(thumb)
        return null
    }

    function sizeWords(bytes) {
        if (bytes < 1000)
            return bytes + " B"
        var units = ["kB", "MB", "GB", "TB"]
        var value = bytes
        var unit = -1
        while (value >= 1000 && unit < units.length - 1) {
            value /= 1000
            unit++
        }
        return (value < 10 ? value.toFixed(1) : Math.round(value)) + " " + units[unit]
    }
    function whenWords(ms) {
        if (ms === null || ms === undefined)
            return ""
        var then = new Date(ms)
        var now = new Date()
        var sameDay = then.getFullYear() === now.getFullYear() && then.getMonth() === now.getMonth() && then.getDate() === now.getDate()
        return sameDay ? then.toLocaleTimeString(Qt.locale(), Locale.ShortFormat) : then.toLocaleDateString(Qt.locale(), Locale.ShortFormat)
    }

    FocusScope {
        id: root
        width: box.width
        height: box.height - Theme.barHeight
        Rectangle { anchors.fill: parent; color: Theme.pop }

        // Back, up, the path and the toggle for hidden names.
        IconButton {
            id: backButton
            x: 12
            y: 10
            icon: "arrow-left"
            tip: "Back"
            tipKeys: "Alt Left"
            enabled: box.before.length > 0
            onClicked: box.goBack()
        }
        IconButton {
            id: upButton
            x: 12 + 28 + 4
            y: 10
            icon: "arrow-up"
            tip: "Up one folder"
            tipKeys: "Alt Up"
            enabled: box.folder !== "/"
            onClicked: box.goUp()
        }
        LineField {
            id: pathField
            x: 12 + 2 * 32 + 4
            y: 8
            width: root.width - x - 12 - 28 - 8
            hint: "Type a path"
            ground: Theme.bgMuted
            onEdited: { wrong = false; box.warning = "" }
            onEntered: box.pathEntered()
            onEscaped: box.cancel()
            onMenuAsked: (field, asked) => box.fieldMenu(field, asked)
        }
        IconButton {
            id: hiddenButton
            x: root.width - 12 - 28
            y: 10
            icon: box.showHidden ? "eye" : "eye-off"
            on: box.showHidden
            tip: box.showHidden ? "Hide hidden files" : "Show hidden files"
            tipKeys: "Ctrl H"
            onClicked: box.toggleHidden()
        }

        Rectangle { x: 0; y: 48; width: parent.width; height: 1; color: Theme.panelRule }

        // The places.
        Column {
            x: 6
            y: 48 + 8
            width: 150 - 12
            spacing: 2
            Repeater {
                id: placeRows
                model: box.places
                delegate: Rectangle {
                    id: place
                    required property var modelData
                    width: parent.width
                    height: 30
                    radius: Theme.radiusControl
                    color: box.folder === modelData.path ? Theme.panelPick : placeArea.containsMouse ? Theme.panelHover : "transparent"
                    Icon {
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        name: place.modelData.icon
                        size: 14
                        color: box.folder === place.modelData.path ? Theme.fg : Theme.fgSubtle
                    }
                    Text {
                        x: 34
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 34 - 8
                        elide: Text.ElideRight
                        text: place.modelData.name
                        color: Theme.fg
                        font { family: Theme.sans; pixelSize: Theme.textUi }
                    }
                    MouseArea {
                        id: placeArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { box.goTo(place.modelData.path, ""); pane.forceActiveFocus() }
                    }
                }
            }
        }
        Rectangle { x: 150; y: 49; width: 1; height: root.height - 49 - foot.height; color: Theme.panelRule }

        // The headings, which sort.
        Item {
            id: heads
            x: 151
            y: 49
            width: root.width - 151
            height: 28
            component Head: Item {
                id: head
                property string key
                property string words
                property bool atRight: false
                readonly property bool on: box.sortKey === key
                height: 28
                Row {
                    anchors { verticalCenter: parent.verticalCenter; right: head.atRight ? parent.right : undefined; left: head.atRight ? undefined : parent.left }
                    layoutDirection: head.atRight ? Qt.RightToLeft : Qt.LeftToRight
                    spacing: 4
                    Text {
                        text: head.words
                        color: head.on || headArea.containsMouse ? Theme.fg : Theme.fgSubtle
                        font { family: Theme.sans; pixelSize: Theme.textSmall; weight: Font.Medium }
                    }
                    Icon {
                        visible: head.on
                        anchors.verticalCenter: parent.verticalCenter
                        name: box.descending ? "chevron-down" : "chevron-up"
                        size: 12
                        color: Theme.fg
                    }
                }
                MouseArea {
                    id: headArea
                    anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: box.sortBy(head.key)
                }
            }
            Head { id: headName; key: "name"; words: "Name"; x: 6 + 34; width: 120 }
            Head { id: headSize; key: "size"; words: "Size"; atRight: true; x: 6 + box.sizeX; width: box.sizeWidth }
            Head { id: headDate; key: "modified"; words: "Modified"; x: 6 + box.dateX; width: box.dateWidth }
        }
        Rectangle { x: 151; y: 49 + 28; width: root.width - 151; height: 1; color: Theme.panelRule }

        // The list: folders, then files.
        FocusScope {
            id: pane
            x: 151
            y: 49 + 29
            width: root.width - 151
            height: foot.y - y
            activeFocusOnTab: true
            clip: true

            ListView {
                id: list
                anchors { fill: parent; rightMargin: 0 }
                model: box.entries
                boundsBehavior: Flickable.StopAtBounds
                cacheBuffer: 600
                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool chosen: !!box.picked[modelData.name]
                    width: list.width
                    height: 30
                    opacity: modelData.usable ? 1 : 0.5
                    Rectangle {
                        x: 6
                        width: parent.width - 12 - 8
                        height: 30
                        radius: Theme.radiusControl
                        color: row.chosen ? Theme.panelPick : box.current === row.index || rowArea.containsMouse ? Theme.panelHover : "transparent"
                        Icon {
                            x: 10
                            anchors.verticalCenter: parent.verticalCenter
                            name: row.modelData.folder ? "folder" : "file"
                            size: 14
                            color: row.chosen ? Theme.fg : Theme.fgSubtle
                        }
                        Text {
                            x: 34
                            anchors.verticalCenter: parent.verticalCenter
                            width: box.sizeX - 34 - 8
                            elide: Text.ElideRight
                            text: row.modelData.name
                            textFormat: Text.PlainText
                            color: Theme.fg
                            font { family: Theme.sans; pixelSize: Theme.textUi }
                        }
                        Text {
                            x: box.sizeX
                            anchors.verticalCenter: parent.verticalCenter
                            width: box.sizeWidth
                            horizontalAlignment: Text.AlignRight
                            text: !row.modelData.usable ? "Not available" : row.modelData.folder ? "" : box.sizeWords(row.modelData.size)
                            color: Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: Theme.textSmall }
                        }
                        Text {
                            x: box.dateX
                            anchors.verticalCenter: parent.verticalCenter
                            width: box.dateWidth
                            text: box.whenWords(row.modelData.modified)
                            color: Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: Theme.textSmall }
                        }
                        MouseArea {
                            id: rowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onPressed: (mouse) => { pane.forceActiveFocus(); box.press(row.index, mouse.modifiers) }
                            onDoubleClicked: box.openRow(row.index)
                        }
                    }
                }
            }
            // What stands where the list would be: why a folder shows nothing.
            Text {
                id: empty
                visible: box.entries.length === 0
                anchors { centerIn: parent }
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: box.error !== "" ? box.error : box.foldersOnly ? "There are no folders here." : box.filters.length > 1 && box.filterAt === 0 ? "No folders or accepted files here." : "This folder is empty."
                color: box.error !== "" ? Theme.error : Theme.fgSubtle
                font { family: Theme.sans; pixelSize: Theme.textUi }
            }
            // The thumb of a list longer than the room, which can be dragged.
            Rectangle {
                id: thumb
                visible: list.contentHeight > list.height + 1
                x: parent.width - 8
                y: 2 + (list.height - 4 - height) * (list.contentY / Math.max(1, list.contentHeight - list.height))
                width: 6
                height: Math.max(24, (list.height - 4) * list.height / Math.max(1, list.contentHeight))
                radius: 3
                color: Theme.fg
                opacity: thumbDrag.active || thumbArea.containsMouse ? 0.4 : 0.22
                MouseArea {
                    id: thumbArea
                    anchors.fill: parent
                    anchors.leftMargin: -4
                    anchors.rightMargin: -2
                    hoverEnabled: true
                }
                DragHandler {
                    id: thumbDrag
                    target: null
                    yAxis.enabled: true
                    xAxis.enabled: false
                    property real startY: 0
                    onActiveChanged: if (active) startY = list.contentY
                    onTranslationChanged: {
                        if (!active)
                            return
                        var room = Math.max(1, list.height - 4 - thumb.height)
                        list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, startY + translation.y * (list.contentHeight - list.height) / room))
                    }
                }
            }

            Keys.onPressed: (event) => {
                var alt = (event.modifiers & Qt.AltModifier) !== 0
                var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
                var shift = (event.modifiers & Qt.ShiftModifier) !== 0
                var key = event.key
                event.accepted = true
                if (alt && key === Qt.Key_Up)
                    box.goUp()
                else if (alt && key === Qt.Key_Left)
                    box.goBack()
                else if (alt && key === Qt.Key_Down)
                    box.openFilters()
                else if (key === Qt.Key_Backspace)
                    box.goUp()
                else if (key === Qt.Key_Down)
                    box.moveTo(box.current + 1, shift)
                else if (key === Qt.Key_Up)
                    box.moveTo(box.current < 0 ? 0 : box.current - 1, shift)
                else if (key === Qt.Key_Home)
                    box.moveTo(0, shift)
                else if (key === Qt.Key_End)
                    box.moveTo(box.entries.length - 1, shift)
                else if (key === Qt.Key_PageDown)
                    box.moveTo(box.current + box.pageRows(), shift)
                else if (key === Qt.Key_PageUp)
                    box.moveTo(box.current - box.pageRows(), shift)
                else if ((key === Qt.Key_Return || key === Qt.Key_Enter) && ctrl)
                    box.chooseNow()
                else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
                    if (box.current >= 0)
                        box.openRow(box.current)
                    else
                        box.chooseNow()
                }
                else if (ctrl && key === Qt.Key_A && box.several) {
                    var all = []
                    for (var i = 0; i < box.entries.length; i++)
                        all.push(i)
                    box.choose(all)
                }
                else if (ctrl && key === Qt.Key_H)
                    box.toggleHidden()
                else if (ctrl && key === Qt.Key_L) {
                    pathField.takeKeys()
                    Qt.callLater(pathField.input.selectAll)
                }
                else if (key === Qt.Key_Escape)
                    box.cancel()
                else if (key === Qt.Key_Space && box.typed === "" && box.several && box.current >= 0)
                    box.press(box.current, Qt.ControlModifier)
                else if (!ctrl && !alt && event.text.length === 1 && event.text >= " " && event.text !== "\u007f")
                    box.typeAhead(event.text)
                else
                    event.accepted = false
            }
        }

        // The foot: the drop-down of what is accepted, a word about what is wrong or chosen, and the two buttons.
        Item {
            id: foot
            y: root.height - height
            width: root.width
            height: box.saving ? 100 : 56
            Rectangle { width: parent.width; height: 1; color: Theme.panelRule }
            Row {
                visible: box.saving
                x: 12
                y: 10
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 150 - 12 - 8 + 8
                    text: "Name"
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
                LineField {
                    id: nameField
                    width: root.width - 150 - 12 - 8
                    text: box.saveName
                    hint: "A name for the file"
                    onEdited: { box.saveName = text; box.replaceAsked = ""; box.warning = "" }
                    onEntered: box.chooseNow()
                    onEscaped: box.cancel()
                    onMenuAsked: (field, asked) => box.fieldMenu(field, asked)
                }
            }
            Rectangle {
                id: dropdown
                visible: box.filters.length > 1
                x: 12
                y: parent.height - 28 - 14
                width: 220
                height: 28
                radius: Theme.radiusControl
                color: dropArea.containsMouse || filterMenu.open ? Theme.tint : "transparent"
                border { width: 1; color: Theme.hair }
                Text {
                    x: 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 10 - 28
                    elide: Text.ElideRight
                    text: box.filterAt < box.filters.length ? box.filters[box.filterAt].label : ""
                    color: Theme.fg
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
                Icon {
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    name: "chevron-down"
                    size: 14
                    color: Theme.fgSubtle
                }
                MouseArea {
                    id: dropArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: box.openFilters()
                }
            }
            Text {
                x: dropdown.visible ? dropdown.x + dropdown.width + 12 : 12
                y: dropdown.y
                height: 28
                width: buttons.x - x - 12
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                text: box.note
                color: pathField.wrong || box.replaceAsked !== "" ? Theme.error : Theme.fgSubtle
                font { family: Theme.sans; pixelSize: Theme.textSmall }
            }
            Row {
                id: buttons
                anchors { right: parent.right; rightMargin: 12 }
                y: parent.height - 28 - 14
                spacing: 8
                Button { id: cancelButton; text: "Cancel"; keys: "Esc"; onClicked: box.cancel() }
                Button {
                    id: chooseButton
                    text: box.saving ? "Save" : "Choose"
                    keys: box.foldersOnly ? "Ctrl Enter" : "Enter"
                    primary: true
                    off: !box.canChoose
                    opacity: box.canChoose ? 1 : 0.4
                    onClicked: box.chooseNow()
                }
            }
        }

        ContextMenu { id: filterMenu; kept: box.kept }
    }

    function openFilters() {
        if (filters.length < 2)
            return
        var rows = filters.map((f, i) => ({ "key": String(i), "name": f.label }))
        filterMenu.openAt(dropdown, 0, dropdown.height + 4, rows, (key) => { setFilter(parseInt(key)); pane.forceActiveFocus() }, null, () => {},
                          { "minWidth": dropdown.width, "start": filterAt, "choosing": true, "control": { "x": 0, "y": 0, "width": dropdown.width, "height": dropdown.height } })
    }
    // A field's menu (Cut, Copy, Paste, Select all), as the window's other fields ask it.
    function fieldMenu(field, asked) {
        filterMenu.openAt(field.input, asked.x - field.input.x, asked.y - field.input.y, asked.items, (key) => field.menuChosen(key), null, () => { field.menuOpen = false })
    }
}
