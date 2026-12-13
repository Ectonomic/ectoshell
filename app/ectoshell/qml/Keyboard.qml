pragma Singleton
import QtQuick

// What every control Tab reaches does with the other keys, in one place, so a control has the same keys wherever it is:
// Space and Enter press it, and the arrow keys move along a strip of them (the column's tabs, a segmented choice).
// Tab and Shift+Tab are Qt's own: a control sets `activeFocusOnTab` and wears a FocusRing, which shows only for the keyboard.
QtObject {
    // The focus reason that shows the ring (see FocusRing.qml): the arrow keys in a strip are Tab by another key.
    readonly property int byKey: Qt.TabFocusReason

    // Space and Enter press `control` (`act` is what a press does). A key held down does not press again, and a key
    // with Ctrl, Alt or Meta is not this one's. Returns whether the key was taken.
    function activate(event, control, act) {
        if (event.isAutoRepeat || (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
            return false
        if (event.key !== Qt.Key_Space && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)
            return false
        if (control.enabled)
            act()
        event.accepted = true
        return true
    }

    // The arrow keys along a strip: `items` are the strip's controls in order, `from` the one with the keyboard, and
    // `vertical` says whether the strip runs down (Up and Down) or along (Left and Right). The next one that can take the
    // keyboard gets it, as by Tab. Returns whether the key was taken (at the strip's ends it is, and does nothing).
    function along(event, items, from, vertical) {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier | Qt.ShiftModifier))
            return false
        var back = vertical ? Qt.Key_Up : Qt.Key_Left
        var forward = vertical ? Qt.Key_Down : Qt.Key_Right
        if (event.key !== back && event.key !== forward)
            return false
        var step = event.key === forward ? 1 : -1
        var at = items.indexOf(from)
        for (var i = at + step; i >= 0 && i < items.length; i += step) {
            var one = items[i]
            if (one && one.visible && one.enabled) {
                one.forceActiveFocus(byKey)
                break
            }
        }
        event.accepted = true
        return true
    }
}
