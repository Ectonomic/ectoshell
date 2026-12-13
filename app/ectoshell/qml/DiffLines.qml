import QtQuick

// The changed lines of a file, with their neighbors (the mock's diff rows): each line's number before and after,
// a mark for a line put in or taken out, and the line itself with the part that changed inside it marked. The
// white space every line shares at its start is left off. Used by the Changes panel and by the card that asks
// before an edit.
Column {
    id: rows
    // The lines: a list of {kind ("same", "add", "del", "gap"), old, new, text, mark_from, mark_to}.
    property var lines: []
    readonly property int cut: lead(lines)
    FontMetrics { id: glyphs; font { family: Theme.mono; pixelSize: Theme.textUi } }

    // How many characters of white space every shown line of a file starts with; that much is left off.
    function lead(lines) {
        var least = -1
        for (var i = 0; i < lines.length; i++) {
            var text = lines[i].text
            if (lines[i].kind === "gap" || text.trim() === "")
                continue
            var n = text.length - text.replace(/^[ \t]+/, "").length
            if (least < 0 || n < least)
                least = n
        }
        return Math.max(0, least)
    }
    // How far a line's own indentation reaches past the shared one, in characters (a tab counts as four). The
    // line is drawn that far in, so that a long line wraps under its own first character.
    function indent(line, cut) {
        var own = line.text.slice(cut).match(/^[ \t]*/)[0]
        return own.replace(/\t/g, "    ").length
    }
    // A line's text, ready to draw: its indentation left off, and the part that changed inside it marked.
    function drawn(line, cut, ink) {
        var chars = Array.from(line.text)
        cut += line.text.slice(cut).match(/^[ \t]*/)[0].length
        var piece = (from, to) => Words.plain(chars.slice(Math.max(from, cut), Math.max(to, cut)).join("")).replace(/\t/g, "    ")
        var open = "<span style=\"white-space: pre-wrap;\">"
        if (line.mark_to <= line.mark_from)
            return open + piece(0, chars.length) + "</span>"
        return open + piece(0, line.mark_from) + "<span style=\"background-color: " + ink + ";\">" + piece(line.mark_from, line.mark_to)
            + "</span>" + piece(line.mark_to, chars.length) + "</span>"
    }
    function tint(color, alpha) { return Qt.rgba(color.r, color.g, color.b, alpha) }
    // A color with its alpha, as rich text wants it written.
    function css(color, alpha) {
        return "rgba(" + Math.round(color.r * 255) + "," + Math.round(color.g * 255) + "," + Math.round(color.b * 255) + "," + alpha + ")"
    }

    Repeater {
        model: rows.lines
        Rectangle {
            id: line
            required property var modelData
            readonly property string kind: modelData.kind
            width: rows.width
            height: Math.max(20, code.height)
            color: kind === "add" ? rows.tint(Theme.success, 0.11) : (kind === "del" ? rows.tint(Theme.error, 0.11) : "transparent")
            Text {
                width: 30
                height: 20
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignVCenter
                text: line.modelData.old > 0 ? line.modelData.old : ""
                color: Theme.fgSubtle
                font { family: Theme.mono; pixelSize: 12 }
            }
            Text {
                x: 36
                width: 30
                height: 20
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignVCenter
                text: line.modelData.new > 0 ? line.modelData.new : ""
                color: Theme.fgSubtle
                font { family: Theme.mono; pixelSize: 12 }
            }
            Text {
                x: 72
                width: 18
                height: 20
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: line.kind === "add" ? "+" : (line.kind === "del" ? "−" : (line.kind === "gap" ? "⋯" : ""))
                color: line.kind === "add" ? Theme.success : (line.kind === "del" ? Theme.error : Theme.fgSubtle)
                font { family: Theme.mono; pixelSize: Theme.textUi }
            }
            Text {
                id: code
                x: 90 + rows.indent(line.modelData, rows.cut) * glyphs.averageCharacterWidth
                width: parent.width - x - 14
                visible: line.kind !== "gap"
                textFormat: Text.RichText
                text: rows.drawn(line.modelData, rows.cut, rows.css(line.kind === "add" ? Theme.success : Theme.error, line.kind === "add" ? 0.30 : 0.32))
                wrapMode: Text.WrapAnywhere
                color: line.kind === "same" ? Theme.fgMuted : Theme.fg
                lineHeight: 20
                lineHeightMode: Text.FixedHeight
                font { family: Theme.mono; pixelSize: Theme.textUi }
            }
        }
    }
}
