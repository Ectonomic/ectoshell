pragma Singleton
import QtQuick

// The window's tokens, from Ectoshell's design mock: the interface's design tokens, the
// side panels' inks, the seam, and the terminal's colors. Dark is the default; `light` switches every value.
QtObject {
    property bool light: false

    readonly property color bg: light ? "#ffffff" : "#0a0a0a"
    readonly property color bgSubtle: light ? "#fafafa" : "#111113"
    readonly property color bgMuted: light ? "#f4f4f5" : "#18181b"
    readonly property color bgLift: light ? "#f4f4f5" : "#2a2a2e"
    readonly property color border: light ? "#e4e4e7" : "#27272a"
    readonly property color borderStrong: light ? "#d4d4d8" : "#3f3f46"
    readonly property color fg: light ? "#18181b" : "#fafafa"
    readonly property color fgMuted: light ? "#52525b" : "#a1a1aa"
    readonly property color fgSubtle: light ? "#71717a" : "#8b8b94"
    readonly property color info: light ? "#2563eb" : "#60a5fa"
    readonly property color success: light ? "#15803d" : "#4ade80"
    readonly property color warning: "#ca8a04"
    readonly property color error: light ? "#b91c1c" : "#f87171"
    readonly property color attention: light ? "#6d28d9" : "#a78bfa"
    readonly property color brand: "#c8f22e"
    readonly property color brandEnd: "#9be012"
    readonly property color markInk: "#163d0a"
    readonly property color accent: light ? "#4d7c0f" : "#c8f22e"
    readonly property color cursor: light ? accent : brand

    // Side panels: lighter than the terminal beside them; a chosen row is a fill, never an outline.
    readonly property color panel: light ? "#f4f4f5" : "#1f1f23"
    readonly property color panelHover: light ? "#ececee" : "#2a2a30"
    readonly property color panelPick: light ? "#e4e4e7" : "#36363d"
    readonly property color panelRule: light ? "#e4e4e7" : "#2b2b30"
    readonly property color pop: light ? "#ffffff" : "#27272c"
    readonly property color popEdge: light ? "#d4d4d8" : "#3a3a41"
    // The shades a graph gives its series (the Usage panel's models): the app's own green, the strongest first.
    // Each run was checked against its mode's panel ground as an ordered ramp: one hue, even steps of lightness,
    // and the faintest shade still clear of the ground.
    readonly property var series: light ? ["#00451b", "#186319", "#3e8201", "#689f01", "#93bd00"] : ["#c8f22e", "#94d103", "#60b01a", "#2f8e2e", "#026a2e"]
    readonly property color hair: light ? Qt.rgba(0, 0, 0, 0.09) : Qt.rgba(1, 1, 1, 0.09)
    readonly property color tint: light ? Qt.rgba(0, 0, 0, 0.05) : Qt.rgba(1, 1, 1, 0.08)
    // The seam between the window's columns.
    readonly property color seam: light ? "#d4d4d8" : "#3a3a41"
    // Popovers (the search and a session's hover card): the popover ground and its seam are `pop` and `popEdge`;
    // the shadow lifts one off what is behind it (the mock's .menu: 0 12px 28px -8px at half black).
    readonly property color shadow: Qt.rgba(0, 0, 0, 0.5)
    // The ground of a full screen panel (the full screen window's, and under a video that is full): black in either scheme.
    readonly property color fullGround: "#000000"
    readonly property int paletteWidth: 560
    readonly property int cardWidth: 360
    readonly property int radiusCard: 12

    // A note pinned over a page or a picture (the mock's .pnote): dark in daylight too, since what is under it
    // can be any color.
    readonly property color noteBg: "#0a0a0a"
    readonly property color noteFg: "#fafafa"
    readonly property color noteMuted: "#a1a1aa"
    readonly property color noteEdge: "#3f3f46"

    // The terminal.
    readonly property color termBg: light ? "#ffffff" : bgMuted
    readonly property color termFg: light ? "#27272a" : "#e4e4e7"
    // The sixteen colors programs name, in the terminal's order: black, red, green, yellow, blue, magenta, cyan,
    // white, then the bright eight. The six hues are the mock's (--t-red and the rest), which gives one of each, so
    // the bright six are the same; black, white and their bright forms are the theme's own grays, set so that
    // each can be read on the terminal's ground.
    readonly property list<color> termColors: light
        ? ["#18181b", "#b91c1c", "#15803d", "#a16207", "#2563eb", "#6d28d9", "#0e7490", "#52525b",
           "#71717a", "#b91c1c", "#15803d", "#a16207", "#2563eb", "#6d28d9", "#0e7490", "#18181b"]
        : ["#3f3f46", "#f87171", "#4ade80", "#facc15", "#60a5fa", "#a78bfa", "#22d3ee", "#e4e4e7",
           "#8b8b94", "#f87171", "#4ade80", "#facc15", "#60a5fa", "#a78bfa", "#22d3ee", "#fafafa"]
    readonly property color termDim: fgSubtle
    readonly property color termSel: light ? "#f4f4f5" : "#232327"
    readonly property color termLine: light ? "#e4e4e7" : "#2a2a2e"

    // The title bar stays dark in daylight.
    readonly property color titleBg: "#111113"
    readonly property color titleBorder: "#27272a"
    readonly property color titleFg: "#fafafa"
    readonly property color titleFgMuted: "#a1a1aa"
    readonly property color titleFgSubtle: "#8b8b94"
    readonly property color titleHover: "#18181b"
    // The ground of the search box in the title bar: the mock's --bg as the title bar redefines it.
    readonly property color titleField: "#0a0a0a"

    readonly property string sans: "Geist"
    readonly property string mono: "Geist Mono"

    // The grid across the window's top: the rail's heading, the session bar and the column's tab bar.
    readonly property int barHeight: 40
    readonly property int railWidth: 248
    readonly property int columnWidth: 559
    // How far the column's seam can be dragged: the least width the panels still work at, and the room the terminal
    // always keeps.
    readonly property int columnMinWidth: 360
    readonly property int terminalMinWidth: 320
    // How strongly the writing box shows while the terminal takes the typing and the box takes none.
    readonly property real boxAtRest: 0.3
    // How long the column takes to fold and unfold, before the desktop's own animation speed scales it.
    readonly property int furlMs: 180
    // How long a part takes to fade from one strength to another (the writing box at rest, the scroll bar's thumb).
    readonly property int fadeMs: 160
    // How long the pointer rests on a control with only an icon before its name shows.
    readonly property int tooltipMs: 600

    // Sizes the window repeats. Qt sets text in whole pixels, so the mock's 12.5 is 13 here and its 13.5 is 14.
    readonly property int textUi: 13
    readonly property int textRow: 14
    readonly property int textSmall: 12
    readonly property int textCaps: 11
    readonly property int controlBox: 28
    readonly property int windowControlWidth: 44
    readonly property int radiusControl: 6
    readonly property int radiusRow: 10
    // The window's own corners (the mock's `.win`).
    readonly property int radiusWindow: 10
    readonly property int seamWidth: 1
    readonly property int gutter: 20
    // Icon line weights: the mock's .ic (1.75) and the thinner one the title bar's glyphs use (1.4).
    readonly property real strokeIcon: 1.75
    readonly property real strokeThin: 1.4
}
