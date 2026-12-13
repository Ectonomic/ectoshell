import QtQuick

// What an MCP server asks the person for in the middle of a tool call (the mock's .form, section 05): a short form
// to fill in, or an address to open in their own browser. Claude Code would draw this as a dialog in the terminal;
// its Elicitation hook lets the window draw it and answer.
//
// `form` is {server, message, fields, url, site, odd}. A field is {name, title, description, kind, picks, required,
// start, format, least, most}; its kind is text, number, integer, check, pick or many, and each of its picks is
// {value, title}. With an address, `fields` is empty, `site` is the site the address leads to, and `odd` says that
// site's name is written in a way that can pass for another.
FocusScope {
    id: card
    property var form: null
    // The tallest the card may be; a longer form scrolls inside it.
    property real room: 600
    // What the person has set so far, by field name, and what is wrong with it, by field name.
    property var values: ({})
    property var problems: ({})
    readonly property bool address: form !== null && form.url !== ""
    readonly property var fields: form && form.fields ? form.fields : []
    readonly property bool someOptional: fields.some(f => !f.required && f.kind !== "check")

    // Send the form: `values` is each field's name to what was set.
    signal send(var values)
    // Open the address in the person's own browser.
    signal open(string url)
    signal decline()
    // Closed without an answer.
    signal cancel()
    // One of the form's fields asks for the window's menu.
    signal fieldMenu(Item field, var asked)

    height: Math.min(room, body.height + 32)

    onFormChanged: {
        // Read from the form itself: the properties that follow it may not have caught up yet.
        var asked = form && form.fields ? form.fields : []
        var start = {}
        for (var i = 0; i < asked.length; i++) {
            var f = asked[i]
            if (f.kind === "check")
                start[f.name] = f.start === true
            else if (f.kind === "many")
                start[f.name] = Array.isArray(f.start) ? f.start.slice() : []
            else
                start[f.name] = f.start === null || f.start === undefined ? "" : String(f.start)
        }
        values = start
        problems = {}
        scroll.contentY = 0
    }

    function setValue(name, value) {
        var next = Object.assign({}, values)
        next[name] = value
        values = next
        if (problems[name] !== undefined) {
            var left = Object.assign({}, problems)
            delete left[name]
            problems = left
        }
    }
    function toggle(name, value) {
        var list = (values[name] || []).slice()
        var at = list.indexOf(value)
        if (at >= 0)
            list.splice(at, 1)
        else
            list.push(value)
        setValue(name, list)
    }
    function submit() {
        if (address)
            card.open(form.url)
        else
            card.send(values)
    }
    // What is wrong, as the answer came back: a list of {name, problem}.
    function showProblems(list) {
        var by = {}
        for (var i = 0; i < list.length; i++)
            by[list[i].name] = list[i].problem
        problems = by
    }
    // What the card shows, for a check.
    // The field that takes the keyboard when the form appears, for a check that asks its menu.
    property Item firstLine: null
    function facts() {
        return { server: form ? form.server : "", message: form ? form.message : "", address: address,
                 firstMenuOpen: firstLine !== null ? firstLine.menuOpen : null,
                 names: fields.map(f => f.name), values: values, problems: problems, height: height, scrolls: scroll.contentHeight > scroll.height }
    }
    function escaped(text) {
        return String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }

    Keys.onReturnPressed: submit()
    Keys.onEnterPressed: submit()
    Keys.onEscapePressed: card.cancel()

    Rectangle {
        // The card's own shadow, soft and low, as the mock's popovers have.
        anchors { fill: ground; topMargin: 10; leftMargin: 6; rightMargin: 6; bottomMargin: -14 }
        radius: 14
        color: Qt.rgba(0, 0, 0, 0.35)
    }
    Rectangle {
        id: ground
        anchors.fill: parent
        radius: 10
        color: Theme.pop
        border { width: 1; color: Theme.popEdge }
        // A press on the card is not a press outside it.
        MouseArea { anchors.fill: parent; onWheel: (wheel) => wheel.accepted = true }
    }

    Flickable {
        id: scroll
        anchors { fill: parent; margins: 16 }
        contentHeight: body.height
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: body
            width: scroll.width

            // Who asks.
            Item {
                width: parent.width
                height: 16
                Icon { id: who; anchors.verticalCenter: parent.verticalCenter; name: "plug"; size: 14; color: Theme.fgSubtle }
                Text {
                    anchors { left: who.right; leftMargin: 7; right: kind.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    text: card.form ? card.form.server : ""
                    elide: Text.ElideRight
                    color: Theme.fgMuted
                    font { family: Theme.sans; pixelSize: Theme.textSmall; weight: Font.Medium }
                }
                Text {
                    id: kind
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: "MCP server"
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: Theme.textSmall }
                }
            }
            Item { width: 1; height: 10 }
            Text {
                width: parent.width
                text: card.form ? card.form.message : ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: Theme.fg
                lineHeight: 1.4
                font { family: Theme.sans; pixelSize: 15; weight: Font.DemiBold; letterSpacing: -0.15 }
            }
            Item { width: 1; height: 8 }

            // An address to open: shown whole, the site it leads to in the brighter ink.
            Column {
                visible: card.address
                width: parent.width
                topPadding: 6
                spacing: 10
                Rectangle {
                    width: parent.width
                    height: link.height + 20
                    radius: 8
                    color: Theme.bgMuted
                    border { width: 1; color: Theme.hair }
                    Text {
                        id: link
                        x: 12
                        y: 10
                        width: parent.width - 24
                        wrapMode: Text.WrapAnywhere
                        textFormat: Text.StyledText
                        text: {
                            if (!card.address)
                                return ""
                            var url = card.form.url, site = card.form.site
                            var at = url.indexOf(site, url.indexOf("://") + 3)
                            if (at < 0)
                                return card.escaped(url)
                            return card.escaped(url.slice(0, at)) + "<font color='" + Theme.fg + "'>" + card.escaped(site) + "</font>" + card.escaped(url.slice(at + site.length))
                        }
                        color: Theme.fgSubtle
                        lineHeight: 1.45
                        font { family: Theme.mono; pixelSize: Theme.textUi }
                    }
                }
                Row {
                    visible: card.address && card.form.odd
                    width: parent.width
                    spacing: 8
                    Icon { y: 2; name: "triangle-alert"; size: 14; color: Theme.warning }
                    Text {
                        width: parent.width - 22
                        text: "Look closely at this site's name before you open the site. The name is written in a way that can pass for another site's name."
                        wrapMode: Text.Wrap
                        color: Theme.fgMuted
                        lineHeight: 1.45
                        font { family: Theme.sans; pixelSize: Theme.textUi }
                    }
                }
                Text {
                    width: parent.width
                    text: "The page opens in your own browser, where Claude cannot see what you enter."
                    wrapMode: Text.Wrap
                    color: Theme.fgSubtle
                    font { family: Theme.sans; pixelSize: Theme.textSmall }
                }
            }

            // The fields, in the server's order.
            Repeater {
                model: card.fields
                Column {
                    id: field
                    required property var modelData
                    required property int index
                    readonly property string kind: modelData.kind
                    readonly property bool typed: kind === "text" || kind === "number" || kind === "integer"
                    readonly property string problem: card.problems[modelData.name] || ""
                    // A lone list of choices is the answer to the message above it and needs no name of its own.
                    readonly property bool named: kind !== "check" && (card.fields.length > 1 || modelData.title !== modelData.name)
                    width: body.width
                    topPadding: kind === "check" ? 14 : named ? 12 : 0

                    Item {
                        visible: field.named
                        width: parent.width
                        height: 18
                        Text {
                            anchors { left: parent.left; right: optional.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            text: field.modelData.title
                            elide: Text.ElideRight
                            color: Theme.fg
                            font { family: Theme.sans; pixelSize: 13; weight: Font.Medium }
                        }
                        Text {
                            id: optional
                            visible: card.someOptional && !field.modelData.required
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: "Optional"
                            color: Theme.fgSubtle
                            font { family: Theme.sans; pixelSize: Theme.textSmall }
                        }
                    }
                    Text {
                        visible: field.kind !== "check" && text !== ""
                        width: parent.width
                        topPadding: 2
                        text: field.modelData.description
                        wrapMode: Text.Wrap
                        color: Theme.fgSubtle
                        lineHeight: 1.45
                        font { family: Theme.sans; pixelSize: Theme.textUi }
                    }
                    Item { visible: field.typed && field.named; width: 1; height: 6 }
                    LineField {
                        visible: field.typed
                        onMenuAsked: (asker, asked) => card.fieldMenu(asker, asked)
                        width: parent.width
                        text: field.typed ? (card.values[field.modelData.name] || "") : ""
                        wrong: field.problem !== ""
                        hint: field.kind === "text" ? ({ "email": "An email address", "uri": "A web address", "date": "Year-month-day", "date-time": "Year-month-day, T, then the time" })[field.modelData.format] || ""
                            : field.modelData.least !== null && field.modelData.most !== null ? "From " + field.modelData.least + " to " + field.modelData.most : ""
                        onEdited: card.setValue(field.modelData.name, text)
                        onEntered: card.submit()
                        // The first field takes the keyboard when the form appears.
                        focus: field.typed && card.fields.findIndex(f => f.kind === "text" || f.kind === "number" || f.kind === "integer") === field.index
                        Component.onCompleted: if (focus) card.firstLine = this
                    }
                    Repeater {
                        model: field.kind === "pick" || field.kind === "many" ? field.modelData.picks : []
                        Choice {
                            required property var modelData
                            width: field.width
                            title: modelData.title
                            multi: field.kind === "many"
                            on: multi ? (card.values[field.modelData.name] || []).indexOf(modelData.value) >= 0 : card.values[field.modelData.name] === modelData.value
                            onTapped: multi ? card.toggle(field.modelData.name, modelData.value)
                                : card.setValue(field.modelData.name, on && !field.modelData.required ? "" : modelData.value)
                        }
                    }
                    Item {
                        // A yes or no (the mock's .chk).
                        id: yesNo
                        visible: field.kind === "check"
                        width: parent.width
                        height: Math.max(16, tickWords.height)
                        // Tab reaches it; Space and Enter turn it.
                        activeFocusOnTab: true
                        Keys.onPressed: (event) => Keyboard.activate(event, yesNo, () => card.setValue(field.modelData.name, !(card.values[field.modelData.name] === true)))
                        FocusRing { inset: 1 }
                        TickBox { id: tick; y: 1; on: card.values[field.modelData.name] === true }
                        Column {
                            id: tickWords
                            anchors { left: tick.right; leftMargin: 9; right: parent.right }
                            Text {
                                width: parent.width
                                text: field.modelData.title
                                wrapMode: Text.Wrap
                                color: Theme.fgMuted
                                font { family: Theme.sans; pixelSize: Theme.textUi }
                            }
                            Text {
                                visible: text !== ""
                                width: parent.width
                                text: field.modelData.description
                                wrapMode: Text.Wrap
                                color: Theme.fgSubtle
                                lineHeight: 1.45
                                font { family: Theme.sans; pixelSize: Theme.textSmall }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: card.setValue(field.modelData.name, !(card.values[field.modelData.name] === true))
                        }
                    }
                    Text {
                        visible: field.problem !== ""
                        width: parent.width
                        topPadding: 6
                        text: field.problem
                        wrapMode: Text.Wrap
                        color: Theme.error
                        font { family: Theme.sans; pixelSize: Theme.textSmall }
                    }
                }
            }

            // The answers (the mock's .fa).
            Item { width: 1; height: 16 }
            Rectangle { width: parent.width; height: 1; color: Theme.hair }
            Item { width: 1; height: 14 }
            Row {
                spacing: 6
                Button {
                    primary: true
                    text: card.address ? "Open the link" : "Send"
                    keys: "↵"
                    onClicked: card.submit()
                }
                Button {
                    quiet: true
                    text: "Decline"
                    onClicked: card.decline()
                }
            }
        }
    }
}
