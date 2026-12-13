pragma Singleton
import QtQuick

// What the app's tooltips share (see Tooltip.qml): whether a run of checks keeps their windows hidden, the tooltip
// open now, and the words of every tooltip that has opened (for a check).
QtObject {
    // A run of checks: a tooltip is laid out and answers, but its window is never shown on the desktop.
    property bool kept: false
    // The tooltip that is open, or null. One at a time: another opening takes its place.
    property var current: null
    property var log: []
}
