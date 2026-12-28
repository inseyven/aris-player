// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: an add-on's own tab — the page its script gives, drawn by ARIS: what
// it features, its rows and grids, its chips, a TV guide, a note; cinema's
// own (a marquee, whole posters, tickets, a strip of film, a clapperboard,
// end titles); in the add-on's own color. Its buttons open or play its things, go to another of
// its pages (in place, or one step in), open a web page or ask its script.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    property real bottomInset: 0
    signal navigateTo(string page)
    // (on the way back: the page shown in place, its chip)
    readonly property var keep: ["shownPath", "shownArgs"]

    // the add-on (its address) and which of its pages ("" its first)
    property string tab: ""
    property string path: ""
    property string pathTitle: ""
    // what is shown here: the page, or another put in its place by a chip
    property string shownPath: ""
    property var shownArgs: ({})
    onTabChanged: { shownPath = path; shownArgs = ({}); page = null; reload() }
    onPathChanged: { shownPath = path; shownArgs = ({}); reload() }
    onShownPathChanged: reload()

    readonly property var pkg: NativeAddons.packages.find(p => p.url === tab) || null
    readonly property var tabAddon: Addons.tabs.find(a => a.url === tab) || null
    readonly property var tint: pkg && pkg.tab && pkg.tab.accent ? Theme.accentPalette(pkg.tab.accent) : Theme.addonTint(tabAddon)
    readonly property string addonName: pkg ? pkg.name : (tabAddon ? tabAddon.name : "")

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + bottomInset + Theme.dp(72)
    function toTop() { contentY = 0 }

    // ---- the page, asked of its script ----
    property var page: null
    property bool loading: false
    property string error: ""
    property int request: -1
    function reload() { Qt.callLater(load) }
    function load() {
        if (tab.length === 0)
            return
        loading = true
        error = ""
        request = NativeAddons.page(tab, shownPath, shownArgs)
    }
    Connections {
        target: NativeAddons
        function onPageReady(r, p, e) {
            if (r !== root.request)
                return
            root.loading = false
            root.error = e
            if (e.length === 0)
                root.page = p
        }
        function onActionDone(r, result, e) {
            if (r !== root.actionRequest)
                return
            root.actionRequest = -1
            if (e.length > 0) {
                root.say(e)
                return
            }
            if (result.message)
                root.say(result.message)
            if (result.action && result.action.kind)
                root.run(result.action, null)
            if (result.refresh)
                root.load()
        }
        // (its settings, its script: what it shows may be other now)
        function onRefreshed(url) { if (url === root.tab) root.reload() }
    }
    Component.onCompleted: reload()

    readonly property var sections: page ? page.sections : []
    // its chips first: on the header card
    readonly property var headChips: sections.length > 0 && sections[0].type === "chips" ? sections[0].items : []
    readonly property var body: headChips.length > 0 ? sections.slice(1) : sections
    readonly property var heroItems: { const h = sections.find(s => s.type === "hero"); return h ? h.items : [] }

    // ---- what a press does ----
    property int actionRequest: -1
    function run(a, item) {
        if (!a || !a.kind)
            return
        switch (a.kind) {
        case "open":
            root.navigateTo("vaddon|" + a.type + "|" + a.id + "|" + root.tab)
            break
        case "play": {
            const title = a.title || (item && item.title) || ""
            Addons.playBest({ type: a.type, id: a.id, videoId: a.id, name: title, title: title,
                              poster: item ? (item.image || "") : "", background: item ? (item.background || "") : "",
                              addonUrl: root.tab })
            break
        }
        case "page":
            if (a.replace) {
                root.shownArgs = ({})
                root.shownPath = a.path
            } else {
                root.navigateTo("apage|" + root.tab + "|" + encodeURIComponent(a.path) + "|" + encodeURIComponent(a.title || ""))
            }
            break
        case "link":
            Qt.openUrlExternally(a.url)
            break
        case "call":
            root.actionRequest = NativeAddons.action(root.tab, a.name, a.args || ({}))
            break
        case "settings":
            if (root.pkg)
                settings.openFor(root.pkg.id, a.fill)
            break
        }
    }

    // a line from it (what a button did), a moment at the foot of the page
    function say(text) {
        toast.text = text
        toast.shown = true
        toastTimer.restart()
    }
    Timer { id: toastTimer; interval: 4200; onTriggered: toast.shown = false }

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: Theme.dp(34)

        LibraryTitle {
            id: header
            Layout.fillWidth: true
            title: root.pathTitle || (root.page && root.page.title) || root.addonName
            tint: root.tint
            currentTab: root.tab
            showScan: false
            detail: root.page ? root.page.subtitle : ""
            chips: root.headChips.map(c => c.title)
            currentChip: Math.max(0, root.headChips.findIndex(c => c.selected))
            onChipClicked: (i) => root.run(root.headChips[i].action, null)
            // (its stills; a logo cropped in a window says nothing)
            pageArt: { const art = root.heroItems.map(m => m.background).filter(u => u).slice(0, 3); return art.length > 0 ? art : null }
            plusDescription: qsTr("Add a tab or a folder")
            plus: () => tabsNote.open()
            onTabClicked: (key) => root.navigateTo(key ? "movies|" + key : "movies")
            onTabMenu: (key, tile, x, y) => {
                if (key.length === 0)
                    return
                tabActions.key = key
                tabActions.popupAt(tile, x, y)
            }
            // its settings, and asked again
            Row {
                spacing: Theme.dp(8)
                PillButton {
                    visible: !!root.pkg && root.pkg.settings.length > 0
                    implicitHeight: Theme.dp(34)
                    iconText: Icons.settings
                    text: qsTr("Settings")
                    onClicked: settings.openFor(root.pkg.id)
                }
                ToolButton {
                    size: Theme.dp(34)
                    radius: size / 2
                    iconText: Icons.ic_fluent_arrow_sync_24_regular
                    iconSize: Theme.dp(16)
                    description: qsTr("Load Again")
                    enabled: !root.loading
                    onClicked: root.load()
                }
            }
        }

        // asking, or what went wrong
        Item {
            visible: !root.page || root.error.length > 0
            Layout.fillWidth: true
            implicitHeight: Theme.dp(220)
            EmptyState {
                anchors.centerIn: parent
                glyph: root.error.length > 0 ? Icons.info : Icons.topbar_discover
                text: root.error.length > 0 ? root.error : root.loading ? qsTr("Asking %1…").arg(root.addonName) : ""
            }
        }

        Repeater {
            model: root.page && root.error.length === 0 ? root.body : []
            delegate: Loader {
                id: part
                required property var modelData
                required property int index
                Layout.fillWidth: true
                sourceComponent: ({ hero: heroPart, row: rowPart, grid: gridPart, chips: chipsPart, guide: guidePart,
                                    text: textPart, marquee: marqueePart, poster: posterPart, tickets: ticketsPart,
                                    filmstrip: filmstripPart, slate: slatePart, credits: creditsPart })[modelData.type] || null
                // (each part reads its section from here)
                property var section: modelData
            }
        }
    }

    // ---- its parts ----
    Component {
        id: heroPart
        AppHero {
            items: parent ? parent.section.items : []
            tint: root.tint
            onActivated: (item, a) => root.run(a, item)
        }
    }

    Component {
        id: rowPart
        PosterShelf {
            id: shelf
            readonly property var section: parent ? parent.section : ({})
            readonly property string shape: section.shape || "poster"
            // its items, or one of its catalogs asked of it
            property var asked: []
            property int request: -1
            readonly property var items: section.catalog ? asked : (section.items || [])
            Component.onCompleted: {
                if (!section.catalog)
                    return
                const c = Addons.catalogs.find(x => x.addonUrl === root.tab && x.id === section.catalog.id
                                                    && (!section.catalog.type || x.type === section.catalog.type))
                if (c)
                    request = Addons.catalog(c.key, section.catalog.genre ? { genre: section.catalog.genre } : {})
            }
            Connections {
                target: Addons
                function onCatalogReady(r, list, err) {
                    if (r !== shelf.request)
                        return
                    shelf.asked = list.map(m => ({ type: m.type, id: m.id, title: m.name, image: m.poster,
                                                   background: m.background || "", subtitle: m.year ? String(m.year) : "",
                                                   badge: "", progress: -1, action: { kind: "open", type: m.type, id: m.id } }))
                }
            }
            visible: items.length > 0 || title.length > 0
            title: section.title || ""
            tileWidth: shape === "landscape" ? Theme.dp(260) : shape === "square" ? Theme.dp(120) : Theme.dp(140)
            stretch: shape !== "landscape"
            linkText: section.more && section.more.kind ? qsTr("See all") : ""
            onLinkClicked: root.run(section.more, null)
            count: items.length
            Repeater {
                model: shelf.perPage
                delegate: Poster {
                    required property int index
                    readonly property var m: shelf.offset + index < shelf.items.length ? shelf.items[shelf.offset + index] : null
                    visible: m !== null
                    width: shelf.tileSize
                    place: shelf.offset + index
                    title: m ? m.title : ""
                    subtitle: m ? m.subtitle : ""
                    image: m ? m.image : ""
                    shape: shelf.shape
                    glyph: m && (m.type === "series" || m.type === "tv") ? Icons.tv : Icons.topbar_video
                    taped: !!m && m.badge.length > 0
                    tapeText: m ? m.badge.toUpperCase() : ""
                    progress: m ? m.progress : -1
                    onClicked: if (m) root.run(m.action, m)
                }
            }
        }
    }

    Component {
        id: gridPart
        ColumnLayout {
            id: grid
            readonly property var section: parent ? parent.section : ({})
            readonly property string shape: section.shape || "poster"
            readonly property var items: section.items || []
            property int shown: 60
            readonly property real tile: shape === "landscape" ? Theme.dp(250) : shape === "square" ? Theme.dp(124) : Theme.dp(150)
            readonly property real gap: Theme.dp(22)
            // (as many as fit, stretched to fill the line)
            readonly property int perLine: Math.max(2, Math.floor((width + gap) / (tile + gap)))
            readonly property real cell: (width - gap * (perLine - 1)) / perLine
            spacing: Theme.dp(18)
            Label {
                visible: text.length > 0
                text: grid.section.title || ""
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(22)
                font.letterSpacing: -0.02 * Theme.dp(22)
                color: Theme.ink
                Accessible.role: Accessible.Heading
            }
            Flow {
                Layout.fillWidth: true
                spacing: grid.gap
                Repeater {
                    model: grid.items.slice(0, grid.shown)
                    delegate: Poster {
                        required property var modelData
                        required property int index
                        width: grid.cell
                        place: index
                        title: modelData.title || ""
                        subtitle: modelData.subtitle || ""
                        image: modelData.image || ""
                        shape: grid.shape
                        glyph: modelData.type === "series" || modelData.type === "tv" ? Icons.tv : Icons.topbar_video
                        taped: (modelData.badge || "").length > 0
                        tapeText: (modelData.badge || "").toUpperCase()
                        progress: modelData.progress
                        onClicked: root.run(modelData.action, modelData)
                    }
                }
            }
            PillButton {
                visible: grid.items.length > grid.shown
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("Show %n more", "", Math.min(60, grid.items.length - grid.shown))
                onClicked: grid.shown += 60
            }
        }
    }

    Component {
        id: chipsPart
        ColumnLayout {
            id: chipsBox
            readonly property var section: parent ? parent.section : ({})
            spacing: Theme.dp(12)
            Label {
                visible: text.length > 0
                text: chipsBox.section.title || ""
                font.pixelSize: Theme.dp(15)
                font.weight: Font.Bold
                color: Theme.ink
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                Repeater {
                    model: chipsBox.section.items || []
                    delegate: NoteChip {
                        required property var modelData
                        text: modelData.title
                        tint: root.tint
                        selected: modelData.selected
                        onClicked: root.run(modelData.action, null)
                    }
                }
            }
        }
    }

    Component {
        id: guidePart
        AppGuide {
            readonly property var section: parent ? parent.section : ({})
            title: section.title || ""
            channels: section.channels || []
            tint: root.tint
            onActivated: (item, a) => root.run(a, item)
        }
    }

    Component {
        id: textPart
        SoftRect {
            id: textBox
            readonly property var section: parent ? parent.section : ({})
            implicitHeight: note.implicitHeight + Theme.dp(52)
            radius: Theme.dp(26)
            color: root.tint.card
            ColumnLayout {
                id: note
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.dp(26)
                spacing: Theme.dp(10)
                Label {
                    visible: text.length > 0
                    Layout.fillWidth: true
                    text: textBox.section.title || ""
                    wrapMode: Text.Wrap
                    font.family: Theme.displayFamily
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(22)
                    color: Theme.dark ? root.tint.deep : root.tint.onFill
                }
                Label {
                    visible: text.length > 0
                    Layout.fillWidth: true
                    Layout.maximumWidth: Theme.dp(760)
                    text: textBox.section.text || ""
                    wrapMode: Text.Wrap
                    lineHeight: 1.25
                    font.pixelSize: Theme.dp(15)
                    color: Theme.ink
                }
                Row {
                    visible: (textBox.section.actions || []).length > 0
                    Layout.topMargin: Theme.dp(6)
                    spacing: Theme.dp(10)
                    Repeater {
                        model: textBox.section.actions || []
                        delegate: PillButton {
                            required property var modelData
                            required property int index
                            accent: index === 0
                            text: modelData.title
                            onClicked: root.run(modelData.action, null)
                        }
                    }
                }
            }
        }
    }

    // ---- cinema's parts ----
    // a section's name, a line by it, and "See all"
    component Head: RowLayout {
        id: head
        property string title: ""
        property string subtitle: ""
        property var more: null
        visible: title.length > 0 || subtitle.length > 0
        spacing: Theme.dp(12)
        Label {
            visible: text.length > 0
            text: head.title
            font.family: Theme.displayFamily
            font.weight: Font.ExtraBold
            font.pixelSize: Theme.dp(26)
            font.letterSpacing: -0.02 * Theme.dp(26)
            color: Theme.ink
            Accessible.role: Accessible.Heading
        }
        Label {
            visible: text.length > 0
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignBaseline
            text: head.subtitle
            font.pixelSize: Theme.dp(14)
            color: Theme.inkSoft
        }
        Item { visible: head.subtitle.length === 0; Layout.fillWidth: true }
        PillButton {
            id: seeAll
            visible: !!head.more && !!head.more.kind
            Layout.alignment: Qt.AlignVCenter
            implicitHeight: Theme.dp(32)
            text: qsTr("See all")
            onClicked: root.run(head.more, null)
        }
    }

    Component {
        id: marqueePart
        CineMarquee {
            readonly property var section: parent ? parent.section : ({})
            items: section.items || []
            kicker: section.title || ""
            onActivated: (item, a) => root.run(a, item)
        }
    }

    Component {
        id: posterPart
        ColumnLayout {
            id: posters
            readonly property var section: parent ? parent.section : ({})
            readonly property var items: section.items || []
            readonly property real gap: Theme.dp(30)
            readonly property int perLine: Math.max(2, Math.min(6, Math.floor((width + gap) / (Theme.dp(200) + gap))))
            readonly property real cell: (width - gap * (perLine - 1)) / perLine
            property int lines: 1
            spacing: Theme.dp(24)
            Head {
                Layout.fillWidth: true
                title: posters.section.title || ""
                subtitle: posters.section.subtitle || ""
                more: posters.section.more
            }
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(6)
                spacing: posters.gap
                Repeater {
                    model: posters.items.slice(0, posters.perLine * posters.lines)
                    delegate: CinePoster {
                        required property var modelData
                        required property int index
                        width: posters.cell
                        place: index
                        title: modelData.title || ""
                        subtitle: modelData.subtitle || ""
                        image: modelData.image || ""
                        tagline: modelData.tagline || ""
                        credits: modelData.credits || ""
                        sash: modelData.badge || ""
                        onClicked: root.run(modelData.action, modelData)
                    }
                }
            }
            PillButton {
                visible: posters.items.length > posters.perLine * posters.lines
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("Show %n more", "", Math.min(posters.perLine * 2, posters.items.length - posters.perLine * posters.lines))
                onClicked: posters.lines += 2
            }
        }
    }

    Component {
        id: ticketsPart
        ColumnLayout {
            id: tickets
            readonly property var section: parent ? parent.section : ({})
            readonly property var stubs: ["video", "music", "explore", "lists", "home"]
            spacing: Theme.dp(18)
            Head {
                Layout.fillWidth: true
                title: tickets.section.title || ""
                subtitle: tickets.section.subtitle || ""
            }
            GridLayout {
                Layout.fillWidth: true
                columns: Math.max(1, Math.floor((tickets.width + Theme.dp(22)) / Theme.dp(362)))
                columnSpacing: Theme.dp(22)
                rowSpacing: Theme.dp(22)
                Repeater {
                    model: tickets.section.items || []
                    delegate: CineTicket {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        date: modelData.date || modelData.start || 0
                        stub: modelData.stub || ""
                        stubPal: Theme.section(tickets.stubs[index % tickets.stubs.length])
                        kicker: modelData.kicker || modelData.badge || ""
                        title: modelData.title || ""
                        subtitle: modelData.subtitle || ""
                        buttonText: (modelData.buttons || []).length > 0 ? modelData.buttons[0].title : ""
                        onButtonClicked: root.run(modelData.buttons[0].action, modelData)
                        onClicked: root.run(modelData.action, modelData)
                    }
                }
            }
        }
    }

    Component {
        id: filmstripPart
        ColumnLayout {
            id: strip
            readonly property var section: parent ? parent.section : ({})
            spacing: Theme.dp(18)
            Head {
                Layout.fillWidth: true
                title: strip.section.title || ""
                subtitle: strip.section.subtitle || ""
            }
            CineFilmstrip {
                Layout.fillWidth: true
                items: strip.section.items || []
                onActivated: (i) => root.run(strip.section.items[i].action, strip.section.items[i])
            }
        }
    }

    Component {
        id: slatePart
        ColumnLayout {
            id: slateBox
            readonly property var section: parent ? parent.section : ({})
            spacing: Theme.dp(18)
            Head {
                Layout.fillWidth: true
                title: slateBox.section.production ? (slateBox.section.title || "") : ""
            }
            CineSlate {
                Layout.fillWidth: true
                Layout.maximumWidth: Theme.dp(760)
                Layout.topMargin: Theme.dp(6)
                production: slateBox.section.production || slateBox.section.title || ""
                fields: slateBox.section.fields || []
            }
        }
    }

    Component {
        id: creditsPart
        CineCredits {
            readonly property var section: parent ? parent.section : ({})
            title: section.title || ""
            lines: section.lines || []
        }
    }

    // a line from it, a moment
    Rectangle {
        id: toast
        property string text: ""
        property bool shown: false
        parent: root
        z: 10
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.height - height - Theme.dp(28) - (shown ? 0 : Theme.dp(-12))
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        width: Math.min(root.width - Theme.dp(80), toastLabel.implicitWidth + Theme.dp(40))
        height: toastLabel.implicitHeight + Theme.dp(22)
        radius: height / 2
        color: Theme.ink
        Label {
            id: toastLabel
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - Theme.dp(40))
            text: toast.text
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: Theme.dp(14)
            font.weight: Font.DemiBold
            color: Theme.paper
        }
    }

    NativeAddonSettings { id: settings }

    // the "+": an add-on as a tab, or a folder
    VideoTabsNote {
        id: tabsNote
        onShowTab: (url) => root.navigateTo("movies|" + url)
    }

    // a tab's own menu (right click on it)
    GlassMenu {
        id: tabActions
        property string key: ""
        parent: root
        themed: true
        width: Theme.dp(230)
        GlassMenu.Entry {
            text: qsTr("Remove Tab")
            onClicked: {
                const key = tabActions.key
                if (root.tab === key)
                    root.navigateTo("movies")
                Addons.setTab(key, false)
            }
        }
    }
}
