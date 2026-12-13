import QtQuick
import QtQuick.Window
import QtWebEngine

// A page's web inspector (the browser's own developer tools: elements, console, network), in a window of its own in the
// app's frame and title bar (AppWindow.qml), which can sit beside Ectoshell. It belongs to one Browser page (`inspected`,
// the page's WebEngineView) and goes when the page's tab does (see SessionView.qml's `closeDevTools`). The browser's
// inspector is a second view that is told which view it inspects; the link is let go before either is, as the browser asks.
// A run of checks never shows it, as it never shows the app's window: what a person would see is kept and laid out all the
// same.
AppWindow {
    id: box
    // The page's WebEngineView.
    property var inspected: null
    // A run of checks: kept, never shown.
    property bool kept: false
    // Whether the inspector is open (shown, or kept open by a check).
    property bool wanted: true
    readonly property alias tools: tools

    transientParent: null
    title: "Inspector" + (inspected && inspected.title !== "" ? ": " + inspected.title : "")
    width: 980
    height: 640
    minimumWidth: 480
    minimumHeight: 320
    visible: wanted && !kept

    // The page and the inspector are let go of each other (the browser asks for this before either goes).
    function release() {
        if (tools.inspectedView !== null)
            tools.inspectedView = null
        inspected = null
    }
    function bringForward() {
        wanted = true
        if (!kept) {
            raise()
            requestActivate()
        }
    }

    WebEngineView {
        id: tools
        anchors.fill: parent
        // (The inspector is its own view: it takes none of the page's keys, and the page none of its.)
        inspectedView: box.inspected
        backgroundColor: Theme.panel
        visible: !box.missing
        onLoadingChanged: (info) => {
            if (info.status === WebEngineView.LoadFailedStatus)
                box.missing = true
            else if (info.status === WebEngineView.LoadSucceededStatus) {
                box.missing = false
                box.loaded = true
            }
        }
    }
    // The inspector's own files did not load: Qt WebEngine keeps them apart from the browser, and some systems put them
    // in a package of their own, so a machine can have the browser and no inspector. An installed Ectoshell brings its
    // own copy (see `inspector_setup` in app_init.h); where that is missing too (a run from the build folder, another
    // Qt), the window says so in plain words in place of the browser's error page.
    property bool missing: false
    property bool loaded: false
    Column {
        id: missingNote
        visible: box.missing
        anchors.centerIn: parent
        width: Math.min(parent.width - 2 * Theme.gutter, 520)
        spacing: 8
        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            text: "The inspector's files were not found."
            color: Theme.fg
            font { family: Theme.sans; pixelSize: Theme.textUi; weight: Font.DemiBold }
        }
        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            text: "An installed Ectoshell includes the web inspector's files. This copy of Ectoshell is running without the web inspector's files, or this computer's Qt is a different version from the Qt version the files were made for."
            color: Theme.fgSubtle
            font { family: Theme.sans; pixelSize: Theme.textUi }
        }
    }

    // For a check: what the inspector is, and what it inspects.
    function facts() {
        return { "open": wanted, "shown": visible, "kept": kept, "title": title, "url": String(tools.url), "loadProgress": tools.loadProgress,
                 "inspects": inspected !== null && tools.inspectedView === inspected, "dress": dress(),
                 "state": missing ? "missing" : loaded ? "loaded" : "loading", "note": missingNote.visible, "toolsTitle": tools.title }
    }
}
