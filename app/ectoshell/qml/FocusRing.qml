import QtQuick
import Ectoshell

// The ring that says which control has the keyboard: one part for every control that Tab reaches (Button, IconButton,
// Segmented, the tabs, the settings' ticks, ...). Put it inside the control, last, with nothing else set:
//
//     FocusRing { }
//
// It shows only for the keyboard: the control has the keyboard and it was Tab, Shift+Tab, the arrow keys in a strip or a
// region key that gave it (`KeyboardFocus`, which Qt Quick's plain items need as they have no `visualFocus` of their own),
// never a press of the pointer or the program putting the keyboard there. A ring is a signal, so it is the brand's lime (`Theme.accent`, the darker green on
// a light ground) in a line and never a fill. It sits just outside the control's own edge, and `inset` brings it in where
// the control's parent would cut it off.
Rectangle {
    id: ring
    // The control it rings (the item it sits in, unless the ring is drawn on a part of the control, which then names the control).
    property Item control: parent
    // The item the ring is drawn around: the one it sits in, or a neighbor of it (where the control is in a Row or a Column,
    // which would lay the ring out as one of its own parts).
    property Item around: parent
    // How far outside the control's edge the ring is drawn, in pixels (negative: inside it).
    property real grow: 2
    property real inset: 0
    readonly property real thickness: 2

    // (`KeyboardFocus` is named first: it is made, and starts to watch, when the first ring is, before the keyboard has moved.)
    visible: KeyboardFocus.item === control && control !== null && control.activeFocus
    z: 100
    anchors { fill: ring.around; margins: -(ring.grow - ring.inset) }
    radius: (control && control.radius !== undefined ? control.radius : Theme.radiusControl) + (ring.grow - ring.inset)
    color: "transparent"
    border { width: ring.thickness; color: Theme.accent }
}
