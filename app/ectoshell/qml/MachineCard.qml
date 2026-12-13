import QtQuick
import QtQuick.Effects

// The machine's hover card (the mock's mach_card): what the readings at the rail's foot are of. It shows beside
// the readings after the pointer has rested on them, and goes when the pointer leaves: the processor and the
// graphics card by name, how many threads the processor's share is of, how warm the card is, memory and the
// card's memory as amounts, and the programs holding the most of the card's memory. The amounts are read only
// while the pointer is there. A machine that gives no reading for a line has no such line.
Item {
    id: card
    // The machine's parts and amounts (see `Machine.detail`), or null before the first reading.
    property var details: null
    // The readings as the rail shows them, in percent.
    property real cpu: 0
    property real gpu: 0
    property bool hasCard: false
    // The readings the card stands beside, and whether the pointer is on them.
    property Item strip: null
    property bool hovering: false
    // A check holds the pointer on the readings (TestDriver.qml).
    property bool testHover: false
    readonly property bool pointerOn: hovering || testHover
    property bool shown: false
    // The amounts are wanted, or no longer.
    signal wanted(bool on)
    onPointerOnChanged: {
        wanted(pointerOn)
        if (pointerOn) {
            rest.restart()
        } else {
            rest.stop()
            shown = false
        }
    }
    // A short rest of the pointer before the card appears, as for a shell's card.
    Timer { id: rest; interval: 450; onTriggered: card.shown = card.pointerOn && card.details !== null }
    // (The first amounts may come after the rest is over.)
    onDetailsChanged: if (pointerOn && !rest.running && details !== null) shown = true

    function amount(used, total) { return used.toFixed(1) + " of " + total.toFixed(1) + " GB" }
    readonly property string parts: details === null ? "" : [details.cpuName, details.cardName].filter(name => name !== "").join(" \u00b7 ")
    readonly property var rows: {
        if (details === null)
            return []
        var out = [["CPU", Math.round(cpu) + "% of " + Words.count(details.threads, "thread")]]
        if (hasCard)
            out.push(["GPU", Math.round(gpu) + "%" + (details.cardWarm !== null ? ", at " + Math.round(details.cardWarm) + "\u00b0C" : "")])
        if (details.ramTotal > 0)
            out.push(["RAM", amount(details.ramUsed, details.ramTotal)])
        if (details.vramUsed !== null && details.vramTotal !== null)
            out.push(["VRAM", amount(details.vramUsed, details.vramTotal)])
        if (details.holders.length > 0)
            out.push(["Held by", details.holders.map(h => h[0] + " " + h[1].toFixed(1) + " GB").join(", ")])
        return out
    }

    // For the checks: what the card draws.
    function facts() { return { shown: shown, parts: parts, rows: rows, x: frame.x, y: frame.y, width: frame.width, height: frame.height } }

    visible: shown
    z: 40

    Item {
        id: frame
        width: Theme.cardWidth
        height: box.height
        // Beside the readings, its foot level with theirs, kept inside the window.
        x: card.strip ? card.strip.mapToItem(card, card.strip.width, 0).x + 12 : 0
        y: Math.max(8, card.height - height - 12)

        Rectangle {
            id: shadowShape
            anchors.fill: parent
            radius: Theme.radiusCard
            color: "black"
            layer.enabled: true
            visible: false
        }
        MultiEffect {
            anchors.fill: shadowShape
            source: shadowShape
            shadowEnabled: true
            shadowColor: Theme.shadow
            shadowBlur: 1.0
            shadowVerticalOffset: 12
            shadowScale: 0.96
        }
        Rectangle {
            id: box
            width: parent.width
            height: content.height + 22 + 20
            radius: Theme.radiusCard
            color: Theme.pop
            border { width: 1; color: Theme.popEdge }
            Column {
                id: content
                x: 22
                y: 22
                width: parent.width - 44
                Text {
                    width: parent.width
                    height: 22
                    verticalAlignment: Text.AlignVCenter
                    text: "This machine"
                    color: Theme.fg
                    font { family: Theme.sans; pixelSize: 15; weight: Font.DemiBold; letterSpacing: -0.15 }
                }
                Item { width: 1; height: 4; visible: card.parts !== "" }
                Text {
                    visible: card.parts !== ""
                    width: parent.width
                    text: card.parts
                    wrapMode: Text.Wrap
                    lineHeight: 20
                    lineHeightMode: Text.FixedHeight
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: Theme.textUi }
                }
                Item { width: 1; height: 16 }
                Rectangle { width: parent.width; height: 1; color: Theme.hair }
                Item { width: 1; height: 16 }
                FactList { width: parent.width; rows: card.rows }
            }
        }
    }
}
