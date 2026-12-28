// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — the shelf. The card is the reading desk: the work being read,
// big, with its next chapters as tickets, and beside it the new chapters of
// the works kept (or the others being read). Under it the shelf, as many
// volumes to a row as fit, with chips to see some; the add-ons' catalogs to
// find more; and where the works come from, in one line at the foot. ARIS
// brings no works of its own.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    property real bottomInset: 0
    signal navigateTo(string page)
    signal settingsRequested(int page)

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + bottomInset + Theme.dp(72)
    function toTop() { contentY = 0 }

    // the works marked NSFW: out of everything here unless shown (the shelf's
    // button, this session)
    readonly property var hidden: Reader.showNsfw ? [] : Reader.nsfwKeys
    readonly property var shelf: Reader.shelf.filter(w => hidden.indexOf(w.key) < 0)
    readonly property var current: Reader.current.key !== undefined && hidden.indexOf(Reader.current.key) >= 0
                                   ? (shelf.find(w => w.last && w.last.chapterId && w.lastAt > 0) || ({})) : Reader.current
    readonly property var updates: Reader.updates.filter(u => hidden.indexOf(u.key) < 0)
    readonly property var sources: Addons.readingSources
    readonly property var catalogs: Addons.catalogs.filter(c => c.reading && c.browsable)
    readonly property string sampleUrl: (NativeAddons.packages.find(p => p.id === "aris.peppercarrot") || {}).url || ""
    readonly property bool sampleAdded: Addons.installed.some(a => a.url === sampleUrl)
    readonly property var sec: Theme.section("read")

    function workPage(w) {
        return "rwork|" + (w.local ? "local|" + w.id + "|" : w.type + "|" + w.id + "|" + (w.addonUrl || ""))
    }
    function chapterLine(c) {
        if (!c)
            return ""
        const n = c.number > 0 ? qsTr("Ch. %1").arg(c.number) : ""
        return n && c.title ? n + " · " + c.title : (n || c.title || qsTr("Chapter"))
    }
    // the work's chapters, as known (a local work's, read now)
    function detailsOf(w) {
        if (w.local)
            return Reader.localDetails(w.key)
        return Reader.work(w.key)
    }
    function goOn(w) {
        const d = detailsOf(w)
        const chapters = (d && d.chapters) || []
        const last = w.last || {}
        let c = chapters.find(x => x.id === last.chapterId)
        // finished that one: the next
        if (c && last.page >= last.pages - 1) {
            const i = chapters.indexOf(c)
            if (i + 1 < chapters.length)
                c = chapters[i + 1]
        }
        if (!c && last.chapterId)
            c = { id: last.chapterId, title: last.title, number: last.number }
        if (c)
            Reader.read(Object.assign({}, d, w), c, chapters)
        else
            root.navigateTo(workPage(w))
    }
    function readUpdate(u) {
        const w = Reader.work(u.key)
        Reader.read(Object.assign({ key: u.key, type: u.type, id: u.id, addonUrl: u.addonUrl, name: u.name, poster: u.poster }, w),
                    u.chapter, (w && w.chapters) || [])
    }
    // "2 h ago", "Yesterday", "Monday", "3 Dec"
    function ago(ms) {
        if (!(ms > 0))
            return ""
        const d = new Date(ms)
        const today = new Date(); today.setHours(0, 0, 0, 0)
        const then = new Date(ms); then.setHours(0, 0, 0, 0)
        const days = Math.round((today - then) / 86400000)
        if (days <= 0) {
            const mins = Math.floor((Date.now() - ms) / 60000)
            return mins < 1 ? qsTr("Just now") : mins < 60 ? qsTr("%n min ago", "", mins) : qsTr("%n h ago", "", Math.floor(mins / 60))
        }
        if (days === 1)
            return qsTr("Yesterday")
        if (days < 7)
            return Qt.locale().dayName(d.getDay(), Locale.LongFormat)
        return Qt.locale().toString(d, "d MMM")
    }
    // the card is the reading desk when something is being read and there is room
    readonly property bool desk: current.key !== undefined && width > Theme.dp(720)

    // the shelf's chips: all, or some
    property string shelfKind: "all"
    function upToDate(w) { return w.chapterCount > 0 && w.readCount >= w.chapterCount }
    function isKind(w, k) {
        if (k === "reading") return !!(w.last && w.last.chapterId) && !upToDate(w)
        if (k === "new") return w.newCount > 0
        if (k === "done") return upToDate(w)
        if (k === "files") return !!w.local
        return true
    }
    readonly property var shelfKinds: {
        const all = [{ key: "all", text: qsTr("All") }, { key: "reading", text: qsTr("Reading") },
                     { key: "new", text: qsTr("With New Chapters") }, { key: "done", text: qsTr("Up to Date") },
                     { key: "files", text: qsTr("Your files") }]
        return all.map(k => Object.assign({ count: shelf.filter(w => isKind(w, k.key)).length }, k))
                  .filter(k => k.key === "all" || k.count > 0)
    }
    // the shelf's order: the last read first, by name, or the last kept first
    property string shelfSort: "last"
    readonly property var shelfShown: {
        const l = shelf.filter(w => isKind(w, shelfKind))
        if (shelfSort === "name")
            return l.slice().sort((a, b) => String(a.name || "").localeCompare(String(b.name || "")))
        if (shelfSort === "added")
            return l.slice().sort((a, b) => (b.addedAt || 0) - (a.addedAt || 0))
        return l   // (as the shelf keeps them: the last read or kept first)
    }
    onShelfKindsChanged: if (!shelfKinds.some(k => k.key === shelfKind)) shelfKind = "all"
    // the chapters downloaded to read with no connection
    readonly property var offline: Reader.downloads.filter(d => d.state === "done")

    function dayOf(ms) {
        const d = new Date(ms), t = new Date()
        const days = Math.round((new Date(t.getFullYear(), t.getMonth(), t.getDate()) - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 86400000)
        if (days <= 0) return qsTr("today")
        if (days === 1) return qsTr("yesterday")
        return Qt.locale().toString(d, "d MMM")
    }

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: Theme.dp(30)

        LibraryTitle {
            Layout.fillWidth: true
            title: qsTr("Read")
            showScan: false
            showPlus: false
            windowKind: "none"
            // (the desk: the card holds the work being read instead of the title)
            // (the valley, the desk under it)
            cardHeight: Theme.dp(200)
            detail: {
                const parts = []
                parts.push(((root.shelf.length) === 1 ? qsTr("1 work on your shelf") : qsTr("%n works on your shelf", "", root.shelf.length)))
                if (root.updates.length > 0)
                    parts.push(((root.updates.length) === 1 ? qsTr("1 new chapter") : qsTr("%n new chapters", "", root.updates.length)))
                parts.push(((root.sources.length) === 1 ? qsTr("1 add-on") : qsTr("%n add-ons", "", root.sources.length)))
                return parts.join(" · ")
            }

            Row {
                spacing: Theme.dp(10)
                PillButton {
                    visible: root.current.key !== undefined && !(root.desk)
                    accent: true
                    iconText: Icons.bookmark
                    text: qsTr("Continue Reading")
                    onClicked: root.goOn(root.current)
                }
                PillButton {
                    text: qsTr("Add an Add-on")
                    onClicked: addonsNote.open()
                }
                PillButton {
                    text: qsTr("Open a File…")
                    onClicked: root.openFile()
                }
            }
        }

        Loader {
            active: root.desk
            visible: active
            Layout.fillWidth: true
            Layout.topMargin: -Theme.dp(8)
            Layout.preferredHeight: Theme.dp(310)
            sourceComponent: deskStage
        }

        // ---- nothing yet: how works come to the shelf ----
        Item {
            visible: Reader.shelf.length === 0
            Layout.fillWidth: true
            Layout.preferredHeight: welcome.implicitHeight
            SoftRect {
                id: welcome
                width: parent.width
                implicitHeight: welcomeColumn.implicitHeight + Theme.dp(56)
                radius: Theme.dp(26)
                color: root.sec.soft
                ColumnLayout {
                    id: welcomeColumn
                    x: Theme.dp(32)
                    y: Theme.dp(28)
                    width: parent.width - Theme.dp(64)
                    spacing: Theme.dp(12)
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Your shelf is empty")
                        font.family: Theme.displayFamily
                        font.pixelSize: Theme.dp(28)
                        font.weight: Font.ExtraBold
                        color: root.sec.deep
                    }
                    Label {
                        Layout.fillWidth: true
                        Layout.maximumWidth: Theme.dp(720)
                        text: qsTr("Aris comes with no works to read. They come from the add-ons you add — each one says where its pages come from — and from your own comics: .cbz files and folders of pictures.")
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(15)
                        color: Theme.ink
                    }
                    Flow {
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.dp(6)
                        spacing: Theme.dp(10)
                        PillButton {
                            visible: !root.sampleAdded && root.sampleUrl !== ""
                            accent: true
                            text: qsTr("Try the Example (Pepper&Carrot)")
                            onClicked: Addons.install(root.sampleUrl)
                        }
                        PillButton {
                            text: qsTr("Add a Folder…")
                            onClicked: { if (Reader.chooseFolder()) root.navigateTo("rfiles") }
                        }
                        PillButton {
                            text: qsTr("Open a File…")
                            onClicked: {
                                const key = Reader.chooseFile()
                                if (key)
                                    root.navigateTo("rwork|" + key)
                            }
                        }
                        PillButton {
                            text: qsTr("Manage Add-ons")
                            onClicked: root.navigateTo("addons")
                        }
                    }
                    Label {
                        visible: !root.sampleAdded && root.sampleUrl !== ""
                        Layout.fillWidth: true
                        text: qsTr("The example is Pepper&Carrot by David Revoy, a free webcomic (CC BY 4.0), read from peppercarrot.com.")
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(12.5)
                        color: Theme.inkSoft
                    }
                }
            }
        }

        // ---- the shelf: as many to a row as fit, bigger when they are few ----
        ColumnLayout {
            visible: Reader.shelf.length > 0
            Layout.fillWidth: true
            spacing: Theme.dp(16)
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(14)
                Label {
                    text: qsTr("Your Shelf")
                    font.family: Theme.displayFamily
                    font.pixelSize: Theme.dp(22)
                    font.weight: Font.Bold
                    font.letterSpacing: -0.02 * Theme.dp(22)
                    color: Theme.ink
                }
                Row {
                    visible: root.shelfKinds.length > 1
                    spacing: Theme.dp(6)
                    Repeater {
                        model: root.shelfKinds
                        delegate: T.AbstractButton {
                            id: kindChip
                            required property var modelData
                            readonly property bool current: root.shelfKind === modelData.key
                            implicitWidth: kindLabel.implicitWidth + Theme.dp(24)
                            implicitHeight: Theme.dp(28)
                            hoverEnabled: true
                            focusPolicy: Qt.TabFocus
                            Accessible.role: Accessible.RadioButton
                            Accessible.checked: current
                            Accessible.name: modelData.text
                            onClicked: root.shelfKind = modelData.key
                            background: SoftRect {
                                radius: Theme.pill(height)
                                color: kindChip.current ? Theme.ink
                                       : Theme.alpha(Theme.sober ? Theme.ink : root.sec.deep, kindChip.hovered ? 0.16 : 0.08)
                                border.width: kindChip.visualFocus ? Theme.dp(2) : 0
                                border.color: root.sec.deep
                                Behavior on color { ColorAnimation { duration: 160 } }
                            }
                            contentItem: Label {
                                id: kindLabel
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: kindChip.modelData.text + " · " + kindChip.modelData.count
                                font.pixelSize: Theme.dp(13)
                                font.weight: kindChip.current ? Font.Bold : Font.DemiBold
                                color: kindChip.current ? Theme.paper : Theme.ink
                            }
                        }
                    }
                }
                // NSFW: shown or hidden (no count: nothing to tell)
                NsfwButton { }
                Item { Layout.fillWidth: true }
                Label {
                    visible: root.width > Theme.dp(1180)
                    text: qsTr("The ribbon marks how far you are")
                    font.pixelSize: Theme.dp(12.5)
                    color: Theme.inkSoft
                }
                // its order: one click to the next
                PillButton {
                    readonly property var orders: [{ key: "last", text: qsTr("Last Read") }, { key: "name", text: qsTr("By Name") },
                                                   { key: "added", text: qsTr("Last Kept") }]
                    readonly property int at: Math.max(0, orders.findIndex(o => o.key === root.shelfSort))
                    implicitHeight: Theme.dp(30)
                    text: orders[at].text
                    Accessible.name: qsTr("Order of the shelf: %1").arg(orders[at].text)
                    onClicked: root.shelfSort = orders[(at + 1) % orders.length].key
                }
            }
            Flow {
                id: shelfFlow
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(10)
                spacing: Theme.dp(26)
                // (a row's worth of at least six: few works stand bigger)
                readonly property int fits: Math.max(2, Math.floor((width + spacing) / (Theme.dp(150) + spacing)))
                readonly property int columns: Math.min(fits, Math.max(root.shelfShown.length, 6))
                readonly property real tile: Math.min(Theme.dp(210), Math.floor((width - spacing * (columns - 1)) / columns))
                Repeater {
                    model: root.shelfShown
                    delegate: Column {
                        required property var modelData
                        required property int index
                        width: shelfFlow.tile
                        spacing: Theme.dp(12)
                        ReadTomo {
                            width: parent.width
                            height: Math.round(width * 1.5)
                            work: modelData
                            lean: [-1, 0, 0.8, 0, -0.7, 0, 1][index % 7]
                            hasMenu: true
                            onMenuAsked: (from, x, y) => workMenu.openFor(modelData, from, x, y)
                            onClicked: root.navigateTo(root.workPage(modelData))
                        }
                        Column {
                            width: parent.width
                            spacing: Theme.dp(1)
                            Label {
                                width: parent.width
                                text: {
                                    const n = modelData.chapterCount || 0, r = modelData.readCount || 0
                                    if (n > 0 && r >= n) return qsTr("Up to date · %1 of %2").arg(r).arg(n)
                                    const l = modelData.last
                                    // (a chapter with no number, a file's: the page)
                                    if (l && l.chapterId && !(l.number > 0) && l.pages)
                                        return qsTr("Page %1 of %2").arg(l.page + 1).arg(l.pages)
                                    if (l && l.chapterId) return root.chapterLine({ number: l.number, title: "" }) + (n > 0 && l.number > 0 ? qsTr(" of %1").arg(n) : "")
                                    return n > 0 ? ((n) === 1 ? qsTr("1 chapter") : qsTr("%n chapters", "", n)) : ""
                                }
                                font.pixelSize: Theme.dp(13)
                                font.weight: Font.ExtraBold
                                color: Theme.ink
                                elide: Text.ElideRight
                            }
                            Label {
                                width: parent.width
                                text: modelData.local ? qsTr("Your files")
                                                      : ((root.sources.find(s => s.url === modelData.addonUrl) || {}).name || "")
                                font.pixelSize: Theme.dp(12)
                                color: Theme.inkSoft
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }

        // ---- no desk (nothing read yet, or a narrow window): the new chapters here ----
        ColumnLayout {
            visible: !root.desk && root.updates.length > 0
            Layout.fillWidth: true
            spacing: Theme.dp(4)
            Label {
                Layout.bottomMargin: Theme.dp(6)
                text: qsTr("New Chapters")
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(22)
                font.weight: Font.Bold
                color: Theme.ink
            }
            Repeater {
                model: root.desk ? [] : root.updates.slice(0, 8)
                delegate: NewRow {
                    required property var modelData
                    Layout.fillWidth: true
                    update: modelData
                }
            }
        }

        // ---- to find more: the add-ons' catalogs ----
        Repeater {
            model: root.catalogs
            delegate: ReadCatalogRow {
                required property var modelData
                Layout.fillWidth: true
                catalog: modelData
                onOpenWork: (item) => root.navigateTo("rwork|" + item.type + "|" + item.id + "|" + item.addonUrl)
                onSeeAll: root.navigateTo("rsource|" + modelData.addonUrl)
                onMenuAsked: (w, from, x, y) => workMenu.openFor(w, from, x, y)
            }
        }

        // ---- where the works come from; what is kept to read offline ----
        GridLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(6)
            columns: root.width > Theme.dp(900) ? 2 : 1
            columnSpacing: Theme.dp(22)
            rowSpacing: Theme.dp(22)
                SideCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    ColumnLayout {
                        width: parent.width
                        spacing: Theme.dp(6)
                        Label {
                            Layout.bottomMargin: Theme.dp(4)
                            text: qsTr("Where You Read From")
                            font.family: Theme.displayFamily
                            font.pixelSize: Theme.dp(19)
                            font.weight: Font.Bold
                            color: Theme.ink
                        }
                        Repeater {
                            model: root.sources
                            delegate: SourceLine {
                                required property var modelData
                                Layout.fillWidth: true
                                text: modelData.name
                                logo: modelData.logo || ""
                                tint: Theme.addonTint({ url: modelData.url }, 1).fill
                                count: root.shelf.filter(w => w.addonUrl === modelData.url).length
                                onClicked: root.navigateTo("rsource|" + modelData.url)
                            }
                        }
                        SourceLine {
                            Layout.fillWidth: true
                            text: qsTr("Your files")
                            glyph: Icons.folder
                            tint: Theme.sections.explore.fill
                            glyphColor: Theme.sections.explore.onFill
                            count: Reader.localWorks.length
                            onClicked: root.navigateTo("rfiles")
                        }
                        Flow {
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.dp(8)
                            spacing: Theme.dp(8)
                            PillButton {
                                text: qsTr("Add an Add-on")
                                onClicked: addonsNote.open()
                            }
                            PillButton {
                                text: qsTr("Open a File…")
                                onClicked: root.openFile()
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.dp(4)
                            text: qsTr("Aris brings no works or sources of its own. What you read comes from the add-ons you add and from your own files.")
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.dp(12)
                            color: Theme.inkSoft
                        }
                    }
                }
                SideCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    ColumnLayout {
                        width: parent.width
                        spacing: Theme.dp(6)
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                text: qsTr("Offline")
                                font.family: Theme.displayFamily
                                font.pixelSize: Theme.dp(19)
                                font.weight: Font.Bold
                                color: Theme.ink
                            }
                            Item { Layout.fillWidth: true }
                            Label {
                                visible: Reader.downloadedBytes > 0
                                text: Theme.formatSize(Reader.downloadedBytes)
                                font.pixelSize: Theme.dp(12.5)
                                color: Theme.inkSoft
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            text: root.offline.length > 0 ? qsTr("Chapters downloaded: %1. They are read with no connection, without asking the add-on.").arg(root.offline.length)
                                                          : qsTr("Download chapters from a work’s page to read them with no connection.")
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.dp(13)
                            color: Theme.inkSoft
                        }
                        PillButton {
                            Layout.topMargin: Theme.dp(4)
                            text: qsTr("Files & Downloads")
                            onClicked: root.navigateTo("rfiles")
                        }
                    }
                }
            }
    }

    function openFile() {
        const key = Reader.chooseFile()
        if (key)
            root.navigateTo("rwork|" + key)
    }

    // a card of the side column
    component SideCard: SoftRect {
        default property alias content: inner.data
        implicitHeight: inner.childrenRect.height + Theme.dp(40)
        radius: Theme.dp(22)
        color: Theme.alpha(root.sec.fill, Theme.dark ? 0.16 : 0.3)
        Item {
            id: inner
            x: Theme.dp(20)
            y: Theme.dp(20)
            width: parent.width - Theme.dp(40)
        }
    }

    // a source of works: its logo, its name, how many of the shelf's are from it
    component SourceLine: T.AbstractButton {
        id: line
        property string logo: ""
        property string glyph: ""
        property color tint: root.sec.fill
        property color glyphColor: root.sec.onFill
        property int count: 0
        implicitHeight: Theme.dp(48)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: text
        background: SoftRect {
            radius: Theme.dp(12)
            color: line.hovered ? Theme.hover : "transparent"
            border.width: line.visualFocus ? Theme.dp(2) : 0
            border.color: root.sec.deep
        }
        contentItem: RowLayout {
            spacing: Theme.dp(12)
            SoftRect {
                Layout.preferredWidth: Theme.dp(36)
                Layout.preferredHeight: Theme.dp(36)
                radius: Theme.dp(11)
                color: line.tint
                RoundedImage {
                    visible: line.logo !== ""
                    anchors.fill: parent
                    radius: Theme.dp(11)
                    source: line.logo
                    fillMode: Image.PreserveAspectCrop
                }
                IconLabel {
                    visible: line.glyph !== ""
                    anchors.centerIn: parent
                    text: line.glyph
                    font.pixelSize: Theme.dp(16)
                    color: line.glyphColor
                }
            }
            Label {
                Layout.fillWidth: true
                text: line.text
                font.pixelSize: Theme.dp(14)
                font.weight: Font.Bold
                color: Theme.ink
                elide: Text.ElideRight
            }
            Label {
                visible: line.count > 0
                text: line.count === 1 ? qsTr("1 work") : qsTr("%n works", "", line.count)
                font.pixelSize: Theme.dp(12)
                color: Theme.inkSoft
            }
            IconLabel {
                text: Icons.ic_fluent_chevron_right_24
                font.pixelSize: Theme.dp(13)
                color: Theme.inkSoft
            }
        }
    }

    // a new chapter: its day on a stub, the work, what came out, Read
    component NewRow: SoftRect {
        id: nrow
        property var update: ({})
        property bool onCard: false
        implicitHeight: Theme.dp(62)
        radius: Theme.dp(14)
        color: onCard ? Theme.alpha(Theme.paper, Theme.dark ? (rowArea.containsMouse ? 0.14 : 0.08) : (rowArea.containsMouse ? 0.85 : 0.6))
                      : Theme.alpha(root.sec.fill, rowArea.containsMouse ? 0.45 : 0.3)
        Behavior on color { ColorAnimation { duration: 120 } }
        Accessible.role: Accessible.Button
        Accessible.name: (nrow.update.name || "") + ", " + root.chapterLine(nrow.update.chapter)
        // the row: the work's page (Read: the chapter at once)
        MouseArea {
            id: rowArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.navigateTo(root.workPage(nrow.update))
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.dp(12)
            anchors.rightMargin: Theme.dp(10)
            spacing: Theme.dp(12)
            Label {
                Layout.preferredWidth: Theme.dp(66)
                text: root.dayOf(nrow.update.at).toUpperCase()
                font.family: Theme.cineFamily
                font.pixelSize: Theme.dp(13)
                font.weight: Font.DemiBold
                font.letterSpacing: Theme.dp(0.8)
                color: Theme.sober ? Theme.inkSoft : Theme.sections.video.deep
                elide: Text.ElideRight
            }
            ReadTomo {
                Layout.preferredWidth: Theme.dp(32)
                Layout.preferredHeight: Theme.dp(48)
                work: ({ key: nrow.update.key, name: nrow.update.name, poster: nrow.update.poster })
                progress: -1
                fresh: 0
                enabled: false
            }
            Column {
                Layout.fillWidth: true
                spacing: Theme.dp(1)
                Label {
                    width: parent.width
                    text: nrow.update.name || ""
                    font.pixelSize: Theme.dp(14)
                    font.weight: Font.Bold
                    color: Theme.ink
                    elide: Text.ElideRight
                }
                Label {
                    width: parent.width
                    text: root.chapterLine(nrow.update.chapter)
                    font.pixelSize: Theme.dp(12.5)
                    color: Theme.inkSoft
                    elide: Text.ElideRight
                }
            }
            PillButton {
                implicitHeight: Theme.dp(34)
                text: qsTr("Read")
                onClicked: root.readUpdate(nrow.update)
            }
        }
    }

    // a work being read, beside the desk's: cover, name, where, Continue
    component AlsoRow: SoftRect {
        id: arow
        property var work: ({})
        readonly property var last: work.last || ({})
        implicitHeight: Theme.dp(62)
        radius: Theme.dp(14)
        color: Theme.alpha(Theme.paper, Theme.dark ? 0.08 : 0.6)
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.dp(12)
            anchors.rightMargin: Theme.dp(10)
            spacing: Theme.dp(12)
            ReadTomo {
                Layout.preferredWidth: Theme.dp(32)
                Layout.preferredHeight: Theme.dp(48)
                work: arow.work
                fresh: 0
                enabled: false
            }
            Column {
                Layout.fillWidth: true
                spacing: Theme.dp(1)
                Label {
                    width: parent.width
                    text: arow.work.name || ""
                    font.pixelSize: Theme.dp(14)
                    font.weight: Font.Bold
                    color: Theme.ink
                    elide: Text.ElideRight
                }
                Label {
                    width: parent.width
                    text: root.chapterLine({ number: arow.last.number, title: arow.last.title }) + " · " + root.ago(arow.work.lastAt)
                    font.pixelSize: Theme.dp(12.5)
                    color: Theme.inkSoft
                    elide: Text.ElideRight
                }
            }
            PillButton {
                implicitHeight: Theme.dp(34)
                text: qsTr("Continue")
                onClicked: root.goOn(arow.work)
            }
        }
    }

    // ---- the desk: the work being read, and what is new beside it ----
    Component {
        id: deskStage
        Item {
            id: desk
            readonly property var w: root.current
            readonly property var last: w.last || ({})
            readonly property var details: root.detailsOf(w) || ({})
            readonly property var chapters: details.chapters || []
            readonly property int at: chapters.findIndex(c => c.id === last.chapterId)
            // (the chapter left halfway first, when it is)
            readonly property var nexts: at >= 0 ? chapters.slice(at + 1, at + 4) : []
            readonly property bool wide: width > Theme.dp(1060)
            readonly property real pad: Theme.dp(6)
            readonly property real coverX: Theme.dp(12)
            readonly property real gap: Theme.dp(40)
            readonly property real leftWidth: wide ? Math.round((width - 2 * pad - gap) * 0.58) : width - 2 * pad
            readonly property var others: root.shelf.filter(x => x.key !== w.key && x.last && x.last.chapterId && !root.upToDate(x)).slice(0, 3)
            readonly property real fraction: last.pages ? (last.page + 1) / last.pages : 0
            readonly property real titleSize: Theme.dp(width > Theme.dp(1300) ? 42 : 34)

            // where it was left, open: the page and the one beside it (else
            // the cover, big), taped to the card
            readonly property var pictures: { desk.last; return desk.w.key ? Reader.deskPictures(desk.w.key) : [] }
            readonly property bool open: pictures.length > 0
            Item {
                id: coverBox
                // (clear of the section's tile, over the card's corner)
                x: desk.coverX
                // (the words beside keep room enough: the pages give it up)
                readonly property real room: desk.pad + desk.leftWidth - desk.coverX - Theme.dp(32) - Theme.dp(330)
                width: desk.open && desk.pictures.length > 1 ? Math.max(Theme.dp(230), Math.min(Theme.dp(340), room)) : Theme.dp(196)
                height: desk.open ? (desk.pictures.length > 1 ? Math.round(width * 0.81) : Theme.dp(276)) : Math.round(width * 1.5)
                anchors.verticalCenter: parent.verticalCenter
                // the open pages
                T.AbstractButton {
                    id: spread
                    visible: desk.open
                    anchors.fill: parent
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.name: qsTr("Continue Reading")
                    rotation: Theme.tilt(-1.2)
                    antialiasing: true
                    scale: pressed ? 0.98 : hovered ? 1.015 : 1
                    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    onClicked: root.goOn(desk.w)
                    background: Item {
                        Shade {
                            target: spreadPaper
                            cornerRadius: spreadPaper.radius
                            color: Theme.shadowColor
                            strength: 0.3
                            spread: Theme.dp(18)
                            offsetY: Theme.dp(10)
                        }
                        SoftRect {
                            id: spreadPaper
                            anchors.fill: parent
                            radius: Theme.dp(8)
                            color: "#EFE8D8"
                        }
                    }
                    contentItem: Item {
                        Row {
                            anchors.fill: parent
                            anchors.margins: Theme.dp(10)
                            spacing: Theme.dp(4)
                            // (right to left, the next page is on the left)
                            layoutDirection: (Reader.prefs(desk.w.key).direction || "") === "rtl" ? Qt.RightToLeft : Qt.LeftToRight
                            Repeater {
                                model: desk.pictures
                                delegate: Image {
                                    required property string modelData
                                    width: (parent.width - (desk.pictures.length - 1) * Theme.dp(4)) / desk.pictures.length
                                    height: parent.height
                                    source: modelData
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                    cache: true
                                    sourceSize.height: Math.round(coverBox.height * 1.5)
                                }
                            }
                        }
                        // the fold
                        Rectangle {
                            visible: desk.pictures.length > 1
                            x: parent.width / 2 - width / 2
                            width: Theme.dp(2)
                            height: parent.height
                            color: Theme.alpha("#000000", 0.14)
                        }
                    }
                }
                Label {
                    visible: desk.open
                    anchors.top: spread.bottom
                    anchors.topMargin: Theme.dp(10)
                    anchors.left: spread.left
                    text: (desk.pictures.length > 1 ? qsTr("Pages %1 and %2").arg(desk.last.page + 1).arg(desk.last.page + 2)
                                                    : qsTr("Page %1").arg(desk.last.page + 1)).toUpperCase()
                    font.family: Theme.cineFamily
                    font.pixelSize: Theme.dp(11.5)
                    font.weight: Font.DemiBold
                    font.letterSpacing: Theme.dp(1)
                    color: Theme.sober ? Theme.inkSoft : root.sec.deep
                }
                ReadTomo {
                    visible: !desk.open
                    anchors.fill: parent
                    work: desk.w
                    lean: -1.6
                    progress: desk.fraction > 0 ? desk.fraction : -1
                    fresh: 0
                    hasMenu: true
                    onMenuAsked: (from, x, y) => workMenu.openFor(desk.w, from, x, y)
                    onClicked: root.navigateTo(root.workPage(desk.w))
                }
                Rectangle {
                    visible: !Theme.sober
                    x: (parent.width - width) / 2
                    y: -Theme.dp(11)
                    width: Theme.dp(66)
                    height: Theme.dp(20)
                    radius: Theme.dp(3)
                    rotation: -3
                    antialiasing: true
                    color: Theme.alpha(Theme.sections.home.fill, 0.9)
                }
            }

            ColumnLayout {
                x: coverBox.x + coverBox.width + Theme.dp(32)
                width: desk.pad + desk.leftWidth - x
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(8)
                Label {
                    Layout.fillWidth: true
                    text: (qsTr("Now Reading") + (desk.w.lastAt > 0 ? " · " + root.ago(desk.w.lastAt) : "")).toUpperCase()
                    font.family: Theme.cineFamily
                    font.pixelSize: Theme.dp(14)
                    font.weight: Font.DemiBold
                    font.letterSpacing: Theme.dp(1)
                    color: Theme.sober ? Theme.inkSoft : Theme.sections.video.deep
                    elide: Text.ElideRight
                }
                Label {
                    Layout.fillWidth: true
                    text: desk.w.name || ""
                    font.family: Theme.displayFamily
                    font.pixelSize: desk.titleSize
                    font.weight: Font.ExtraBold
                    font.letterSpacing: -0.02 * desk.titleSize
                    lineHeight: 0.95
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: Theme.sober ? Theme.ink : root.sec.deep
                }
                Label {
                    Layout.fillWidth: true
                    // (a file's one chapter is named as the work: only its page)
                    text: {
                        const l = desk.last
                        const named = l.number > 0 || (l.title && l.title !== desk.w.name)
                        const ch = named ? root.chapterLine({ number: l.number, title: l.title }) : ""
                        if (!l.pages)
                            return ch
                        return ch ? ch + " · " + qsTr("page %1 of %2").arg(l.page + 1).arg(l.pages)
                                  : qsTr("Page %1 of %2").arg(l.page + 1).arg(l.pages)
                    }
                    font.pixelSize: Theme.dp(15)
                    font.weight: Font.DemiBold
                    color: Theme.sober ? Theme.inkSoft : Theme.alpha(root.sec.deep, 0.85)
                    elide: Text.ElideRight
                }
                Rectangle {
                    Layout.preferredWidth: Math.min(Theme.dp(360), parent.width)
                    Layout.preferredHeight: Theme.dp(6)
                    radius: height / 2
                    color: Theme.alpha(Theme.sober ? Theme.ink : root.sec.deep, 0.15)
                    Rectangle {
                        width: parent.width * desk.fraction
                        height: parent.height
                        radius: height / 2
                        color: Theme.sober ? Theme.ink : root.sec.deep
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(6)
                    spacing: Theme.dp(10)
                    PillButton {
                        accent: true
                        iconText: Icons.bookmark
                        text: qsTr("Continue Reading")
                        onClicked: root.goOn(desk.w)
                    }
                    PillButton {
                        text: qsTr("Chapters")
                        onClicked: root.navigateTo(root.workPage(desk.w))
                    }
                }
                // the next chapters, as tickets
                RowLayout {
                    id: nextRow
                    visible: desk.nexts.length > 0
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(10)
                    spacing: Theme.dp(10)
                    Repeater {
                        // (as many as fit with their number and title readable)
                        model: desk.nexts.slice(0, Math.max(1, Math.floor((nextRow.width + Theme.dp(10)) / Theme.dp(176))))
                        delegate: T.AbstractButton {
                            id: ticket
                            required property var modelData
                            readonly property bool isNew: root.updates.some(u => u.key === desk.w.key && u.chapter && u.chapter.id === modelData.id)
                            Layout.fillWidth: true
                            Layout.maximumWidth: Theme.dp(220)
                            implicitHeight: Theme.dp(58)
                            hoverEnabled: true
                            focusPolicy: Qt.TabFocus
                            Accessible.name: root.chapterLine(modelData)
                            scale: pressed ? 0.98 : hovered ? 1.03 : 1
                            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            onClicked: Reader.read(Object.assign({}, desk.details, desk.w), modelData, desk.chapters)
                            background: SoftRect {
                                radius: Theme.dp(14)
                                color: Theme.paper
                                border.width: ticket.visualFocus ? Theme.dp(2) : 0
                                border.color: root.sec.deep
                                // the stub's perforation
                                Column {
                                    x: parent.width - Theme.dp(58)
                                    y: Theme.dp(8)
                                    spacing: Theme.dp(4)
                                    Repeater {
                                        model: Math.floor((ticket.height - Theme.dp(16)) / Theme.dp(8))
                                        delegate: SoftRect { width: Theme.dp(2); height: Theme.dp(4); radius: 1; color: Theme.alpha(Theme.ink, 0.2) }
                                    }
                                }
                            }
                            contentItem: Item {
                                Column {
                                    x: Theme.dp(14)
                                    width: parent.width - Theme.dp(58) - Theme.dp(22)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Theme.dp(2)
                                    Label {
                                        width: parent.width
                                        text: ticket.modelData.number > 0 ? qsTr("Ch. %1").arg(ticket.modelData.number) : qsTr("Chapter")
                                        font.pixelSize: Theme.dp(13.5)
                                        font.weight: Font.ExtraBold
                                        color: Theme.ink
                                        elide: Text.ElideRight
                                    }
                                    Label {
                                        width: parent.width
                                        visible: text !== ""
                                        text: ticket.modelData.title || ""
                                        font.pixelSize: Theme.dp(12)
                                        color: Theme.inkSoft
                                        elide: Text.ElideRight
                                    }
                                }
                                Label {
                                    x: parent.width - Theme.dp(54)
                                    width: Theme.dp(50)
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPixelSize: Theme.dp(8)
                                    elide: Text.ElideNone
                                    anchors.verticalCenter: parent.verticalCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    text: (ticket.isNew ? qsTr("new") : qsTr("next")).toUpperCase()
                                    font.family: Theme.cineFamily
                                    font.pixelSize: Theme.dp(12)
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: Theme.dp(0.8)
                                    color: ticket.isNew && !Theme.sober ? Theme.sections.video.deep : Theme.inkSoft
                                }
                            }
                        }
                    }
                }
            }

            // beside it: this week, a day at a time, and what came out (or the other works being read)
            ColumnLayout {
                visible: desk.wide
                x: desk.pad + desk.leftWidth + desk.gap
                y: Theme.dp(14)
                width: desk.width - x - desk.pad
                spacing: Theme.dp(10)
                readonly property var days: {
                    const out = []
                    const first = new Date(); first.setHours(0, 0, 0, 0)
                    const back = (first.getDay() - Qt.locale().firstDayOfWeek + 7) % 7
                    first.setDate(first.getDate() - back)
                    const today = new Date(); today.setHours(0, 0, 0, 0)
                    for (let i = 0; i < 7; ++i) {
                        const d = new Date(first); d.setDate(first.getDate() + i)
                        const end = new Date(d); end.setDate(d.getDate() + 1)
                        out.push({ name: Qt.locale().dayName(d.getDay(), Locale.ShortFormat), day: d.getDate(),
                                   today: d.getTime() === today.getTime(), future: d > today,
                                   count: root.updates.filter(u => u.at >= d.getTime() && u.at < end.getTime()).length })
                    }
                    return out
                }
                readonly property int weekCount: days.reduce((n, d) => n + d.count, 0)
                RowLayout {
                    Layout.fillWidth: true
                    Label {
                        text: root.updates.length > 0 || desk.others.length === 0 ? qsTr("This Week") : qsTr("Also Reading")
                        font.family: Theme.displayFamily
                        font.pixelSize: Theme.dp(20)
                        font.weight: Font.Bold
                        color: Theme.sober ? Theme.ink : root.sec.deep
                    }
                    Item { Layout.fillWidth: true }
                    Label {
                        visible: root.updates.length > 0 || desk.others.length === 0
                        text: parent.parent.weekCount === 1 ? qsTr("1 new chapter") : qsTr("%n new chapters", "", parent.parent.weekCount)
                        font.pixelSize: Theme.dp(12.5)
                        font.weight: Font.DemiBold
                        color: Theme.sober ? Theme.inkSoft : Theme.alpha(root.sec.deep, 0.8)
                    }
                }
                // the days: a stub each, how many came out
                RowLayout {
                    visible: root.updates.length > 0 || desk.others.length === 0
                    Layout.fillWidth: true
                    spacing: Theme.dp(5)
                    Repeater {
                        model: parent.parent.days
                        delegate: SoftRect {
                            id: dayStub
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: Theme.dp(64)
                            radius: Theme.dp(14)
                            color: modelData.count > 0 ? (Theme.sober ? Theme.alpha(Theme.ink, 0.14) : root.sec.candy)
                                                       : Theme.alpha(Theme.paper, Theme.dark ? 0.06 : 0.55)
                            border.width: modelData.today ? Theme.dp(2) : 0
                            border.color: Theme.sober ? Theme.ink : root.sec.deep
                            opacity: modelData.future ? 0.6 : 1
                            Column {
                                anchors.centerIn: parent
                                spacing: Theme.dp(1)
                                Label {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: dayStub.modelData.name.toUpperCase()
                                    font.family: Theme.cineFamily
                                    font.pixelSize: Theme.dp(11)
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: Theme.dp(0.6)
                                    color: Theme.inkSoft
                                }
                                Label {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: dayStub.modelData.day
                                    font.family: Theme.cineFamily
                                    font.pixelSize: Theme.dp(19)
                                    font.weight: Font.Bold
                                    color: dayStub.modelData.count > 0 ? (Theme.sober ? Theme.ink : root.sec.deep) : Theme.inkSoft
                                }
                                Label {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: dayStub.modelData.count > 0 ? "+" + dayStub.modelData.count : "·"
                                    font.pixelSize: Theme.dp(11)
                                    font.weight: Font.ExtraBold
                                    color: dayStub.modelData.count > 0 ? (Theme.sober ? Theme.ink : root.sec.deep) : Theme.inkSoft
                                }
                            }
                        }
                    }
                }
                Repeater {
                    model: root.updates.slice(0, 2)
                    delegate: NewRow {
                        required property var modelData
                        Layout.fillWidth: true
                        update: modelData
                        onCard: true
                    }
                }
                Repeater {
                    model: root.updates.length > 0 ? [] : desk.others
                    delegate: AlsoRow {
                        required property var modelData
                        Layout.fillWidth: true
                        work: modelData
                    }
                }
                Label {
                    visible: root.updates.length === 0 && desk.others.length === 0
                    Layout.fillWidth: true
                    text: qsTr("The new chapters of the works on your shelf show up here, on the day they come out.")
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(13)
                    color: Theme.inkSoft
                }
                Label {
                    visible: root.updates.length > 2
                    Layout.fillWidth: true
                    leftPadding: Theme.dp(10)
                    text: qsTr("And %1 more, on their works’ pages and on the shelf.").arg(root.updates.length - 2)
                    font.pixelSize: Theme.dp(12.5)
                    color: Theme.inkSoft
                    elide: Text.ElideRight
                }
            }
        }
    }

    AddonsNote { id: addonsNote; reading: true }
    // a work's menu (NSFW, off the shelf), and the question before it goes
    ReadWorkMenu {
        id: workMenu
        parent: root
        onRemoveAsked: (w) => removeNote.ask(w)
    }
    ReadRemoveNote { id: removeNote }
}
