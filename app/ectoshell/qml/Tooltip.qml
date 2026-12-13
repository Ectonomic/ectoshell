import QtQuick
import QtQuick.Window
import QtQml
import Ectoshell

// The name of a control that is only an icon, shown after the pointer has rested on it for a moment (the usual
// delay), and gone when the pointer leaves or presses. Put it inside the control: it is that control's name, and
// the control says whether the pointer is on it (`hovered`) and pressed (`pressed`). It is drawn as a small window of
// its own on top (a Qt.ToolTip window with the control's window as its transient parent, as ContextMenu.qml makes a
// menu), so the window's edge does not clip it. The window is made only while a tooltip is showing.
// This is the one tooltip part of the app: every control with only an icon gets its name from it.
Item {
    id: tip
    // The control's name, and the key that does the same, if it has one ("Ctrl Shift T").
    property string text: ""
    property string keys: ""
    property bool hovered: false
    property bool pressed: false
    // How long the pointer rests before it shows, in milliseconds.
    property int delay: Theme.tooltipMs
    // Whether it is showing (or kept showing by a check).
    property bool shown: false
    readonly property bool open: shown
    // A press puts the tooltip away, and it stays away until the pointer has left and come back.
    property bool pressedAway: false
    // The control is in a window that shows it.
    readonly property bool onShow: !!parent && parent.visible && !!parent.Window.window
    visible: false

    onHoveredChanged: if (!hovered) { tip.shown = false; tip.pressedAway = false }
    onPressedChanged: if (pressed) { tip.shown = false; tip.pressedAway = true }
    onOnShowChanged: if (!onShow) tip.shown = false
    onShownChanged: {
        if (shown) {
            if (Tips.current && Tips.current !== tip)
                Tips.current.shown = false
            Tips.current = tip
            Tips.log = Tips.log.concat([tip.text])
        } else if (Tips.current === tip) {
            Tips.current = null
        }
    }
    Component.onDestruction: if (Tips.current === tip) Tips.current = null
    Timer {
        interval: tip.delay
        running: tip.hovered && !tip.pressedAway && !tip.shown && tip.onShow && tip.text !== ""
        onTriggered: tip.shown = true
    }

    // For a check: what the window is, where it stands in the pixels of the window it was made for, and where the
    // control is there.
    readonly property alias windows: maker
    function facts() {
        var pop = maker.objectAt(0)
        if (!pop)
            return { shown: false }
        var owner = pop.transientParent
        var at = parent.mapToItem(null, 0, 0)
        return { shown: true, text: tip.text, keys: tip.keys, ownWindow: true, tooltip: (pop.flags & 0xff) === Qt.ToolTip, parented: !!owner,
                 place: [pop.x - (owner ? owner.x : 0), pop.y - (owner ? owner.y : 0)], size: [pop.width, pop.height], room: owner ? [owner.width, owner.height] : [0, 0],
                 control: [at.x, at.y, parent.width, parent.height], enabled: parent.enabled, shownOnDesktop: pop.visible, size12: pop.wordsSize, readsKeys: pop.keysText }
    }
    Instantiator {
        id: maker
        model: 1
        active: tip.shown
        delegate: Window {
            id: pop
            readonly property int wordsSize: words.font.pixelSize
            readonly property string keysText: hint.text
            readonly property var owner: tip.parent.Window.window
            flags: Qt.ToolTip | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
            // Clear, so nothing is drawn in the card's round corners. (Sized from the card's own numbers: a window that
            // is never shown, in a run of checks, gives its content no size.) The shadow is the desktop's.
            color: "transparent"
            width: card.width
            height: card.height
            transientParent: owner
            visible: false
            Component.onCompleted: {
                // Under the control, its middle over the control's, and kept inside the window it belongs to. With no
                // room under it, over it. (A program cannot know where its window is on Wayland, so the place is the
                // window's own and the desktop puts the rest right.)
                var gap = 6
                var room = owner ? owner.width : 0
                var under = tip.parent.mapToItem(null, tip.parent.width / 2 - card.width / 2, tip.parent.height + gap)
                var left = room > card.width + 8 ? Math.max(4, Math.min(under.x, room - card.width - 4)) : under.x
                var top = under.y
                if (owner && top + card.height + 4 > owner.height) {
                    var over = tip.parent.mapToItem(null, 0, -card.height - gap)
                    if (over.y >= 4)
                        top = over.y
                }
                pop.x = (owner ? owner.x : 0) + left
                pop.y = (owner ? owner.y : 0) + top
                pop.visible = !Tips.kept
            }
            Item {
                width: pop.width
                height: pop.height
                WindowShadow { window: pop; radius: card.radius; enabled: true }
                Rectangle {
                    id: card
                    width: row.implicitWidth + 2 * 9
                    height: 26
                    radius: Theme.radiusControl
                    color: Theme.pop
                    border { width: 1; color: Theme.popEdge }
                    Row {
                        id: row
                        anchors.centerIn: parent
                        spacing: 8
                        Text {
                            id: words
                            anchors.verticalCenter: parent.verticalCenter
                            text: tip.text
                            color: Theme.fg
                            font { family: Theme.sans; pixelSize: Theme.textSmall }
                        }
                        Text {
                            id: hint
                            visible: text !== ""
                            anchors.verticalCenter: parent.verticalCenter
                            text: tip.keys
                            color: Theme.fgSubtle
                            font { family: Theme.mono; pixelSize: Theme.textSmall }
                        }
                    }
                }
            }
        }
    }
}
