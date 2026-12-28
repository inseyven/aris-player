// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: an add-on's own tab — the page its script gives, made for the
// remote: its chips, what it features big, its rows, its TV guide, its notes;
// up and down from one to the next, left and right along each, LB / RB its
// chips. Its buttons open or play its things, or go to another of its pages
// (B comes back).
import QtQuick
import VISIV.Core

Item {
    id: root
    // { url }: the add-on
    property var spec: ({})
    signal toRail()
    signal options(string title, string subtitle, var list, string picture)
    signal openDetail(var spec)
    readonly property string tab: spec.url || ""
    readonly property var pkg: NativeAddons.packages.find(p => p.url === tab) || null
    readonly property var tint: pkg && pkg.tab && pkg.tab.accent ? Theme.accentPalette(pkg.tab.accent) : Theme.section("video")
    readonly property string addonName: pkg ? pkg.name : ""

    // ---- its page ----
    property string path: ""
    // the pages gone through (B goes back)
    property var trail: []
    property var page: null
    property bool loading: false
    property string error: ""
    property int request: -1
    property int actionRequest: -1
    function load() {
        if (tab.length === 0)
            return
        loading = true
        error = ""
        request = NativeAddons.page(tab, path, {})
    }
    onTabChanged: Qt.callLater(load)
    Component.onCompleted: Qt.callLater(load)
    Connections {
        target: NativeAddons
        function onPageReady(r, p, e) {
            if (r !== root.request)
                return
            root.loading = false
            root.error = e
            if (e.length === 0) {
                root.page = p
                root.block = Math.min(root.block, Math.max(0, root.blocks.length - 1))
            }
        }
        function onActionDone(r, result, e) {
            if (r !== root.actionRequest)
                return
            root.actionRequest = -1
            if (e.length > 0 || result.message)
                root.say(e.length > 0 ? e : result.message)
            if (result.action && result.action.kind)
                root.run(result.action, null)
            if (result.refresh)
                root.load()
        }
        function onRefreshed(url) { if (url === root.tab) Qt.callLater(root.load) }
    }

    // the blocks one moves between (a grid is a row here)
    // (cinema's sections, for the remote: a marquee is what it features,
    // posters, tickets and frames are rows, a clapperboard and end titles notes)
    readonly property var blocks: !page ? [] : page.sections.map(s => {
        if (s.type === "slate")
            return { kind: "text", section: { title: s.production || s.title, actions: [],
                                              text: (s.fields || []).map(f => f.label + ": " + f.value).join("   ·   ") } }
        if (s.type === "credits")
            return { kind: "text", section: { title: s.title, actions: [],
                                              text: (s.lines || []).map(l => (l.role ? l.role + " — " : "") + l.name).join("\n") } }
        if (s.type === "filmstrip")
            return { kind: "row", section: Object.assign({}, s, { shape: "landscape" }) }
        return { kind: ({ grid: "row", poster: "row", tickets: "row", marquee: "hero" })[s.type] || s.type, section: s }
    })
        .filter(b => (b.kind !== "row" && b.kind !== "hero") || (b.section.items || []).length > 0)
        .filter(b => b.kind !== "guide" || (b.section.channels || []).length > 0)
    property int block: 0
    readonly property var currentBlock: blocks.length > 0 ? blocks[Math.min(block, blocks.length - 1)] : null
    function blockItem(i) { return blockRepeater.itemAt(i) ? blockRepeater.itemAt(i).item : null }

    // ---- what a press does ----
    function run(a, item) {
        if (!a || !a.kind)
            return
        switch (a.kind) {
        case "open":
            root.openDetail({ type: a.type, id: a.id, addonUrl: root.tab, name: (item && item.title) || a.title || "",
                              poster: item ? item.image : "", background: item ? item.background : "" })
            break
        case "play": {
            const title = a.title || (item && item.title) || ""
            Addons.playBest({ type: a.type, id: a.id, videoId: a.id, name: title, title: title,
                              poster: item ? (item.image || "") : "", background: item ? (item.background || "") : "",
                              addonUrl: root.tab })
            break
        }
        case "page":
            if (!a.replace)
                root.trail = root.trail.concat([root.path])
            root.path = a.path
            root.block = 0
            root.load()
            break
        case "call":
            root.actionRequest = NativeAddons.action(root.tab, a.name, a.args || ({}))
            break
        case "settings":
            root.say(qsTr("Its settings are in Manage add-ons, on the desktop."))
            break
        case "link":
            root.say(qsTr("This opens a web page: on the desktop."))
            break
        }
    }
    function optionsFor(item) {
        if (!item)
            return
        const list = []
        if (item.action && item.action.kind)
            list.push({ label: item.action.kind === "play" ? qsTr("Play") : qsTr("Open"), run: () => root.run(item.action, item) })
        if (item.type && item.id && (!item.action || item.action.kind !== "open"))
            list.push({ label: qsTr("Details"), run: () => root.run({ kind: "open", type: item.type, id: item.id }, item) })
        if (list.length > 0)
            root.options(item.title || "", item.subtitle || "", list, item.image || "")
    }

    function say(text) {
        toast.text = text
        toast.opacity = 1
        toastTimer.restart()
    }
    Timer { id: toastTimer; interval: 4200; onTriggered: toast.opacity = 0 }

    // ---- the remote ----
    readonly property bool atTop: block === 0 && !(currentBlock && currentBlock.kind === "guide" && blockItem(0) && blockItem(0).row > 0)
    function handle(action, text) {
        const b = currentBlock
        const it = blockItem(block)
        switch (action) {
        case "up":
            if (b && b.kind === "guide" && it && it.move(-1))
                return true
            if (block > 0) {
                block -= 1
                return true
            }
            return true
        case "down":
            if (b && b.kind === "guide" && it && it.move(1))
                return true
            if (block < blocks.length - 1)
                block += 1
            return true
        case "left":
            if (it && it.step(-1))
                return true
            root.toRail()
            return true
        case "right":
            if (it)
                it.step(1)
            return true
        case "accept":
            if (it)
                it.press()
            return true
        case "play": {
            const item = it ? it.current : null
            if (item && item.type && item.id)
                root.run({ kind: "play", type: item.type, id: item.id }, item)
            return true
        }
        case "options":
            if (it && it.current)
                root.optionsFor(it.current)
            return true
        case "prev": case "next": {
            // (its chips, the first of its blocks: one along)
            const c = blocks.findIndex(x => x.kind === "chips")
            const chips = c >= 0 ? blockItem(c) : null
            if (chips && chips.step(action === "next" ? 1 : -1))
                chips.press()
            return true
        }
        case "back":
            if (trail.length > 0) {
                path = trail[trail.length - 1]
                trail = trail.slice(0, -1)
                block = 0
                load()
                return true
            }
            if (block > 0) {
                block = 0
                return true
            }
            return false
        }
        return false
    }

    // ---- what it draws ----
    Flickable {
        id: view
        anchors.fill: parent
        interactive: false
        contentHeight: column.height + TvStyle.px(200)
        // (the block in focus brought into sight)
        readonly property var focusedBlock: blockRepeater.itemAt(root.block)
        readonly property real want: focusedBlock ? Math.max(0, Math.min(contentHeight - height, focusedBlock.y + column.y - TvStyle.px(150))) : 0
        contentY: root.block === 0 ? 0 : want
        Behavior on contentY { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }

        Column {
            id: column
            x: TvStyle.px(60)
            y: TvStyle.px(56)
            width: view.width - TvStyle.px(120)
            spacing: TvStyle.px(44)

            // its name, its words
            Row {
                spacing: TvStyle.px(22)
                SoftRect {
                    anchors.verticalCenter: parent.verticalCenter
                    width: TvStyle.px(72)
                    height: width
                    radius: TvStyle.px(TvStyle.radius)
                    color: root.tint.fill
                    IconLabel {
                        anchors.centerIn: parent
                        text: Icons.tv
                        font.pixelSize: TvStyle.px(32)
                        color: root.tint.onFill
                    }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: TvStyle.px(4)
                    Text {
                        text: (root.page && root.page.title) || root.addonName
                        color: TvStyle.ink
                        font.family: Theme.displayFamily
                        font.pixelSize: TvStyle.px(48)
                        font.weight: Font.ExtraBold
                    }
                    Text {
                        visible: text.length > 0
                        text: root.page ? root.page.subtitle : ""
                        color: TvStyle.soft
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(24)
                        font.weight: Font.DemiBold
                    }
                }
            }

            // asking, or what went wrong
            Text {
                visible: !root.page || root.error.length > 0
                text: root.error.length > 0 ? root.error : qsTr("Asking %1…").arg(root.addonName)
                color: TvStyle.soft
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(28)
                font.weight: Font.DemiBold
            }

            Repeater {
                id: blockRepeater
                model: root.error.length === 0 ? root.blocks : []
                delegate: Loader {
                    id: part
                    required property var modelData
                    required property int index
                    width: column.width
                    readonly property bool focused: index === root.block
                    readonly property var section: modelData.section
                    sourceComponent: ({ chips: chipsPart, hero: heroPart, row: rowPart, guide: guidePart, text: textPart })[modelData.kind] || null
                }
            }
        }
    }

    // ---- its blocks; each: current, step(d), press() ----
    Component {
        id: chipsPart
        Item {
            id: chipsBox
            readonly property var items: parent.section.items || []
            readonly property bool focused: parent.focused
            property int index: Math.max(0, items.findIndex(c => c.selected))
            readonly property var current: null
            function step(d) {
                const i = index + d
                if (i < 0 || i >= items.length)
                    return false
                index = i
                return true
            }
            function press() { if (items[index]) root.run(items[index].action, null) }
            implicitHeight: TvStyle.px(72)
            ListView {
                id: chipList
                anchors.fill: parent
                orientation: ListView.Horizontal
                spacing: TvStyle.px(14)
                interactive: false
                clip: false
                model: chipsBox.items
                currentIndex: chipsBox.index
                highlightRangeMode: ListView.ApplyRange
                preferredHighlightBegin: TvStyle.px(10)
                preferredHighlightEnd: width * 0.7
                highlightMoveDuration: 200
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool lit: chipsBox.focused && index === chipsBox.index
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    width: chipText.implicitWidth + TvStyle.px(52)
                    height: TvStyle.px(60)
                    radius: height / 2
                    color: modelData.selected ? root.tint.fill : Theme.alpha(root.tint.fill, lit ? 0.5 : 0.2)
                    border.width: lit ? TvStyle.px(5) : 0
                    border.color: TvStyle.ink
                    Text {
                        id: chipText
                        anchors.centerIn: parent
                        text: modelData.title
                        color: modelData.selected ? root.tint.onFill : TvStyle.ink
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(24)
                        font.weight: Font.ExtraBold
                    }
                }
            }
        }
    }

    Component {
        id: heroPart
        Item {
            id: hero
            readonly property var items: parent.section.items || []
            readonly property bool focused: parent.focused
            property int index: 0
            readonly property var current: items.length > 0 ? items[Math.min(index, items.length - 1)] : null
            function step(d) {
                const i = index + d
                if (i < 0 || i >= items.length)
                    return false
                index = i
                return true
            }
            function press() { if (current) root.run(current.action, current) }
            property real now: Date.now()
            Timer { interval: 30000; running: true; repeat: true; onTriggered: hero.now = Date.now() }
            readonly property bool timed: !!current && current.start > 0 && current.end > current.start
            readonly property real progress: !current ? -1 : current.progress >= 0 ? current.progress
                                             : timed && now >= current.start && now < current.end ? (now - current.start) / (current.end - current.start) : -1
            implicitHeight: TvStyle.px(380)
            SoftRect {
                anchors.fill: parent
                radius: TvStyle.px(TvStyle.radius * 1.6)
                color: root.tint.card
                border.width: hero.focused ? TvStyle.px(5) : 0
                border.color: TvStyle.ink
            }
            SoftRect {
                id: heroWindow
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: TvStyle.px(22)
                width: Math.min(parent.width * 0.4, height * 16 / 9)
                radius: TvStyle.px(TvStyle.radius)
                color: root.tint.fill
                readonly property bool still: !!hero.current && hero.current.background.length > 0
                RoundedImage {
                    anchors.fill: parent
                    visible: heroWindow.still && status === Image.Ready
                    radius: heroWindow.radius
                    source: heroWindow.still ? hero.current.background : ""
                    fillMode: Image.PreserveAspectCrop
                }
                RoundedImage {
                    anchors.centerIn: parent
                    visible: !heroWindow.still && status === Image.Ready
                    width: Math.min(parent.width, parent.height) * 0.62
                    height: width
                    radius: 0
                    source: !heroWindow.still && hero.current ? hero.current.image : ""
                    fillMode: Image.PreserveAspectFit
                }
            }
            Column {
                anchors.left: parent.left
                anchors.leftMargin: TvStyle.px(44)
                anchors.right: heroWindow.left
                anchors.rightMargin: TvStyle.px(40)
                anchors.verticalCenter: parent.verticalCenter
                spacing: TvStyle.px(12)
                Row {
                    spacing: TvStyle.px(14)
                    Rectangle {
                        visible: !!hero.current && hero.current.badge.length > 0
                        width: badgeText.implicitWidth + TvStyle.px(28)
                        height: TvStyle.px(38)
                        radius: height / 2
                        color: Theme.dark ? root.tint.fill : root.tint.deep
                        Text {
                            id: badgeText
                            anchors.centerIn: parent
                            text: hero.current ? hero.current.badge.toUpperCase() : ""
                            color: Theme.dark ? root.tint.onFill : root.tint.card
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(18)
                            font.weight: Font.ExtraBold
                            font.letterSpacing: TvStyle.px(1.5)
                        }
                    }
                    Text {
                        visible: hero.timed
                        anchors.verticalCenter: parent.verticalCenter
                        text: hero.timed ? Qt.formatTime(new Date(hero.current.start), "HH:mm") + " – " + Qt.formatTime(new Date(hero.current.end), "HH:mm") : ""
                        color: TvStyle.soft
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(22)
                        font.weight: Font.Bold
                    }
                }
                Text {
                    width: parent.width
                    text: hero.current ? hero.current.title : ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: TvStyle.ink
                    font.family: Theme.displayFamily
                    font.pixelSize: TvStyle.px(52)
                    font.weight: Font.ExtraBold
                    lineHeight: 0.95
                }
                Text {
                    width: parent.width
                    visible: text.length > 0
                    text: hero.current ? (hero.current.subtitle || hero.current.description) : ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: TvStyle.soft
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(24)
                    font.weight: Font.DemiBold
                }
                Rectangle {
                    visible: hero.progress >= 0
                    width: TvStyle.px(360)
                    height: TvStyle.px(8)
                    radius: height / 2
                    color: Theme.alpha(TvStyle.ink, 0.14)
                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(1, hero.progress))
                        height: parent.height
                        radius: height / 2
                        color: Theme.dark ? root.tint.deep : root.tint.onFill
                    }
                }
            }
            // the others, a dot each
            Row {
                visible: hero.items.length > 1
                anchors.left: parent.left
                anchors.leftMargin: TvStyle.px(44)
                anchors.bottom: parent.bottom
                anchors.bottomMargin: TvStyle.px(26)
                spacing: TvStyle.px(10)
                Repeater {
                    model: hero.items.length
                    delegate: Rectangle {
                        required property int index
                        width: index === hero.index ? TvStyle.px(34) : TvStyle.px(12)
                        height: TvStyle.px(12)
                        radius: height / 2
                        color: index === hero.index ? (Theme.dark ? root.tint.deep : root.tint.onFill) : Theme.alpha(TvStyle.ink, 0.2)
                        Behavior on width { NumberAnimation { duration: 200 } }
                    }
                }
            }
        }
    }

    Component {
        id: rowPart
        Item {
            id: rowBox
            readonly property var section: parent.section
            readonly property var items: section.items || []
            readonly property bool focused: parent.focused
            readonly property var current: items.length > 0 ? items[Math.min(row.currentIndex, items.length - 1)] : null
            function step(d) { return row.move(d) }
            function press() { if (current) root.run(current.action, current) }
            implicitHeight: row.implicitHeight
            TvRow {
                id: row
                width: parent.width
                title: rowBox.section.title || ""
                shape: rowBox.section.shape === "square" ? "logo" : rowBox.section.shape === "landscape" ? "wide" : "poster"
                focused: rowBox.focused
                items: rowBox.items.map(m => ({ kind: "app", title: m.title, sub: m.subtitle, picture: m.image,
                                               progress: m.progress > 0 ? m.progress : 0, m: { type: m.type || "" } }))
                onActivated: (item, i) => root.run(rowBox.items[i].action, rowBox.items[i])
                onPointed: root.block = parent.parent.index
            }
        }
    }

    Component {
        id: guidePart
        TvGuide {
            readonly property var section: parent.section
            focused: parent.focused
            title: section.title || ""
            channels: section.channels || []
            tint: root.tint
            onActivated: (item, a) => root.run(a, item)
        }
    }

    Component {
        id: textPart
        SoftRect {
            id: note
            readonly property var section: parent.section
            readonly property var buttons: section.actions || []
            readonly property bool focused: parent.focused
            property int index: 0
            readonly property var current: null
            function step(d) {
                const i = index + d
                if (i < 0 || i >= buttons.length)
                    return false
                index = i
                return true
            }
            function press() { if (buttons[index]) root.run(buttons[index].action, null) }
            implicitHeight: noteColumn.implicitHeight + TvStyle.px(72)
            radius: TvStyle.px(TvStyle.radius * 1.4)
            color: root.tint.card
            Column {
                id: noteColumn
                x: TvStyle.px(40)
                y: TvStyle.px(36)
                width: parent.width - TvStyle.px(80)
                spacing: TvStyle.px(14)
                Text {
                    visible: text.length > 0
                    width: parent.width
                    text: note.section.title || ""
                    wrapMode: Text.Wrap
                    color: Theme.dark ? root.tint.deep : root.tint.onFill
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(38)
                    font.weight: Font.ExtraBold
                }
                Text {
                    visible: text.length > 0
                    width: Math.min(parent.width, TvStyle.px(1100))
                    text: note.section.text || ""
                    wrapMode: Text.Wrap
                    color: TvStyle.ink
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(26)
                    lineHeight: 1.2
                }
                Row {
                    visible: note.buttons.length > 0
                    topPadding: TvStyle.px(8)
                    spacing: TvStyle.px(16)
                    Repeater {
                        model: note.buttons
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            readonly property bool lit: note.focused && index === note.index
                            width: buttonText.implicitWidth + TvStyle.px(56)
                            height: TvStyle.px(64)
                            radius: height / 2
                            color: lit ? TvStyle.ink : Theme.alpha(TvStyle.ink, 0.1)
                            Text {
                                id: buttonText
                                anchors.centerIn: parent
                                text: modelData.title
                                color: parent.lit ? TvStyle.ground : TvStyle.ink
                                font.family: TvStyle.font
                                font.pixelSize: TvStyle.px(24)
                                font.weight: Font.ExtraBold
                            }
                        }
                    }
                }
            }
        }
    }

    // a line from it, a moment
    Rectangle {
        id: toast
        property string text: ""
        opacity: 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: TvStyle.px(150)
        width: toastText.implicitWidth + TvStyle.px(60)
        height: TvStyle.px(64)
        radius: height / 2
        color: TvStyle.ink
        Text {
            id: toastText
            anchors.centerIn: parent
            text: toast.text
            color: TvStyle.ground
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(24)
            font.weight: Font.Bold
        }
    }
}
