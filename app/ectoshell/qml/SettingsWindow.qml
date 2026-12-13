import QtQuick
import QtQuick.Window

// Settings, as a window of its own on the desktop: the same card (SettingsCard.qml) filling a window in the app's
// own frame and title bar (AppWindow.qml), which can sit beside Ectoshell while things are changed. It is not tied
// to the app's window (no transient parent), so the desktop places it and it can be moved anywhere by its bar.
// Opening it again brings it forward; Escape or the bar's close button closes it. A run of checks never shows it, as
// it never shows the app's window: what a person would see is kept and laid out all the same.
AppWindow {
    id: box
    required property var prefs
    property bool hasCard: false
    property var limitNames: []
    property string fiveHourName: ""
    // A run of checks: kept, never shown.
    property bool kept: false
    // Whether the settings are open (shown, or kept open by a check).
    property bool wanted: false
    readonly property bool open: wanted

    transientParent: null
    title: "Ectoshell Settings"
    width: 520
    // As tall as what it holds when it opens (no taller than 720), and then the size the person leaves it at: it
    // does not jump while it is open.
    height: 560
    minimumWidth: 400
    minimumHeight: 240
    visible: wanted && !kept
    onDismissed: box.wanted = false

    // Its size is kept, for this run and the next: what the person left it at (`prefs.settingsWidth` and
    // `settingsHeight`), no larger than the screen's room. Its place is not: on Wayland a program cannot place its own
    // windows, so the desktop chooses where it opens, and nothing here tries.
    function remember() {
        if (!wanted)
            return
        prefs.settingsWidth = width
        prefs.settingsHeight = height
    }
    onWidthChanged: remember()
    onHeightChanged: remember()
    function showSettings() {
        if (!wanted) {
            var roomWide = Screen.desktopAvailableWidth > 0 ? Screen.desktopAvailableWidth : 100000
            var roomTall = Screen.desktopAvailableHeight > 0 ? Screen.desktopAvailableHeight : 100000
            width = prefs.settingsWidth > 0 ? Math.min(Math.max(minimumWidth, prefs.settingsWidth), roomWide) : 520
            height = prefs.settingsHeight > 0 ? Math.min(Math.max(minimumHeight, prefs.settingsHeight), roomTall)
                                              : Math.min(Math.max(320, card.natural + Theme.barHeight), 720)
        }
        wanted = true
        if (!kept) {
            raise()
            requestActivate()
        }
        card.forceActiveFocus()
    }
    function hideSettings() { wanted = false }
    function setHidden(name, hide) { card.setHidden(name, hide) }
    function upDownPlace(key) { return card.upDownPlace(key) }
    // What it offers, for a check: the card's facts, and that it is a window of its own of this size.
    function facts() {
        var shown = card.facts()
        shown.open = wanted
        shown.ownWindow = true
        shown.window = [width, height]
        shown.title = title
        shown.dress = dress()
        return shown
    }
    // For a check: a window of this size, as a person would drag it to.
    function setSize(w, h) {
        width = w
        height = h
    }

    // (Sized from the window's own numbers, not by filling it: a window that is never shown, in a run of checks,
    // gives its content no size. The card fills what is under the bar.)
    SettingsCard {
        id: card
        width: box.width
        height: box.height - Theme.barHeight
        windowed: true
        prefs: box.prefs
        hasCard: box.hasCard
        limitNames: box.limitNames
        fiveHourName: box.fiveHourName
        onClosed: box.hideSettings()
    }
}
