// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: Leer — what to go on reading, the shelf, and a row for each
// catalog of the add-ons that have works to read. A opens a work's page, X
// reads on (the next chapter not read), Y its options, L3 searches
import QtQuick
import VISIV.Core

Item {
    id: root
    signal toRail()
    signal options(string title, string subtitle, var list, string picture)
    signal openWork(string key)
    signal seeAll(var catalog)
    signal search()

    // (the works marked NSFW out, unless shown)
    readonly property var hidden: Reader.showNsfw ? [] : Reader.nsfwKeys
    readonly property var shelf: Reader.shelf.filter(w => hidden.indexOf(w.key) < 0)
    readonly property var current: Reader.current.key !== undefined && hidden.indexOf(Reader.current.key) >= 0
                                   ? (shelf.find(w => w.last && w.last.chapterId && w.lastAt > 0) || ({})) : Reader.current
    readonly property bool hasCurrent: current.key !== undefined

    // ---- the add-ons' catalogs to read, a row each (asked for as they come near) ----
    readonly property var catalogs: Addons.catalogs.filter(c => c.reading && c.browsable && Addons.nsfwHidden.indexOf(c.addonUrl) < 0)
    property var catalogItems: ({})
    property var catalogAsked: ({})
    property var catalogRequests: ({})
    function askCatalog(c) {
        if (!c || catalogAsked[c.key])
            return
        const asked = Object.assign({}, catalogAsked); asked[c.key] = true; catalogAsked = asked
        const r = Addons.catalog(c.key, c.requiredGenre ? { genre: c.requiredGenre } : {})
        const reqs = Object.assign({}, catalogRequests); reqs[r] = c.key; catalogRequests = reqs
    }
    Connections {
        target: Addons
        function onCatalogReady(r, list, err) {
            const key = root.catalogRequests[r]
            if (key === undefined)
                return
            const o = Object.assign({}, root.catalogItems)
            o[key] = list.filter(m => root.hidden.indexOf(Reader.keyOf(m.type, m.id, m.addonUrl || "")) < 0)
                .map(m => ({ kind: "meta", title: m.name, picture: m.poster || "", sub: m.releaseInfo || "", m: m }))
            root.catalogItems = o
        }
    }
    // (a long row ends in a way back to its start)
    function ended(list) { return list.length > 5 ? list.concat([{ kind: "toStart", toStart: true, title: qsTr("Back to the start") }]) : list }
    readonly property var rows: {
        const out = []
        const several = catalogs.some(x => x.addonUrl !== (catalogs[0] || {}).addonUrl)
        for (const c of catalogs.slice(0, 10)) {
            const items = catalogItems[c.key]
            if (items && items.length === 0)
                continue
            const all = items ? ended([{ kind: "seeAll", more: true, title: qsTr("See all"), sub: c.name || "", catalog: c }].concat(items)) : []
            out.push({ key: c.key, catalog: c, title: (c.name || qsTr("Catalog")) + (several ? " · " + c.addon : ""),
                       items: all, loading: !items, start: 1 })
        }
        return out
    }

    // ---- the focus: 0 the card, 1 the shelf, then the catalogs' rows ----
    readonly property int firstRow: hasCurrent ? 0 : (shelf.length > 0 ? 1 : 2)
    property int row: firstRow
    property int col: 0
    readonly property int lastRow: 1 + rows.length
    readonly property var focused: row === 0 ? current : row === 1 ? (shelf[col] || null) : null
    function rowOk(r) { return r === 0 ? hasCurrent : r === 1 ? shelf.length > 0 : r - 2 < rows.length }
    function catalogRow(r) { return r >= 2 ? rowsRepeater.itemAt(r - 2) : null }
    onRowChanged: { askNear(); follow() }
    onRowsChanged: { if (row > lastRow) row = Math.max(firstRow, lastRow); askNear() }
    function askNear() {
        for (let i = Math.max(0, row - 3); i < Math.min(rows.length, row + 1); ++i)
            askCatalog(rows[i].catalog)
    }
    Component.onCompleted: { for (const c of catalogs.slice(0, 2)) askCatalog(c) }

    // B: back to the top first (false: there already)
    function toTop() {
        if (row === firstRow && col === 0)
            return false
        row = firstRow
        col = 0
        return true
    }

    function chapterLine(n, title) {
        const c = n > 0 ? qsTr("Ch. %1").arg(n) : ""
        return c && title ? c + " · " + title : (c || title || "")
    }
    function detailsOf(w) { return w.local ? Reader.localDetails(w.key) : Reader.work(w.key) }
    function goOn(w, fromStart) {
        const d = detailsOf(w)
        const chapters = (d && d.chapters) || []
        const last = w.last || {}
        let c = fromStart ? chapters[0] : chapters.find(x => x.id === last.chapterId)
        if (!fromStart && c && last.page >= last.pages - 1) {
            const i = chapters.indexOf(c)
            if (i + 1 < chapters.length)
                c = chapters[i + 1]
        }
        if (!c)
            c = chapters.find(x => !(Reader.readMap(w.key)[x.id])) || chapters[0]
        // (nothing known of its chapters yet: its page asks for them)
        if (c)
            Reader.read(Object.assign({}, d, w), c, chapters)
        else
            root.openWork(w.key)
    }
    function workOptions(w) {
        root.options(w.name || "", w.author || "", [
            { label: qsTr("Continue Reading"), run: () => root.goOn(w, false) },
            { label: qsTr("Read From the Start"), run: () => root.goOn(w, true) },
            { label: qsTr("Chapters"), run: () => root.openWork(w.key) },
            { label: Reader.nsfwKeys.indexOf(w.key) >= 0 ? qsTr("Not NSFW") : qsTr("Mark as NSFW"),
              run: () => Reader.setNsfw(w, Reader.nsfwKeys.indexOf(w.key) < 0) },
            { label: qsTr("Remove From the Shelf"), run: () => Reader.removeFromShelf(w.key) }
        ], w.poster || "")
    }
    function metaKey(m) { return Reader.keyOf(m.type, m.id, m.addonUrl || "") }
    readonly property bool atTop: row === firstRow
    function handle(action) {
        if (action === "search") { root.search(); return true }
        if (action === "up" || action === "down") {
            let r = row
            do { r += action === "up" ? -1 : 1 } while (r >= 0 && r <= lastRow && !rowOk(r))
            if (r >= 0 && r <= lastRow)
                row = r
            return true
        }
        // a catalog's row
        if (row >= 2) {
            const it = catalogRow(row)
            if (!it)
                return false
            if (action === "left") { if (!it.move(-1)) root.toRail(); return true }
            if (action === "right") { it.move(1); return true }
            const item = it.current
            if (!item)
                return false
            if (item.toStart) { if (action === "accept") it.goStart(); return action === "accept" }
            if (item.kind === "seeAll") { if (action === "accept") root.seeAll(item.catalog); return action === "accept" }
            const key = metaKey(item.m)
            if (action === "accept" || action === "play") { root.openWork(key); return true }
            if (action === "options") {
                root.options(item.title, "", [
                    { label: qsTr("Open"), run: () => root.openWork(key) },
                    Reader.onShelf(key) ? { label: qsTr("Remove From the Shelf"), run: () => Reader.removeFromShelf(key) }
                                        : { label: qsTr("Keep on the Shelf"), run: () => Reader.keep(Object.assign({ key: key }, item.m), true) }
                ], item.picture)
                return true
            }
            return false
        }
        if (action === "left") {
            if (row === 1 && col > 0) col -= 1
            else root.toRail()
            return true
        }
        if (action === "right") { if (row === 1) col = Math.min(shelf.length - 1, col + 1); return true }
        if (!focused)
            return false
        if (action === "accept") { root.openWork(focused.key); return true }
        if (action === "play") { goOn(focused, false); return true }
        if (action === "options") { workOptions(focused); return true }
        return false
    }

    // the focused row at a third of the screen (the top: the card)
    function follow() {
        const it = row === 0 ? goCard : row === 1 ? shelfBlock : catalogRow(row)
        const y = !it || row <= root.firstRow ? 0
                : Math.max(0, Math.min(it.y + column.y - root.height * 0.3, flick.contentHeight - flick.height))
        glide.to = y
        glide.restart()
    }
    NumberAnimation { id: glide; target: flick; property: "contentY"; duration: 320; easing.type: Easing.OutCubic }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.y + column.height + TvStyle.px(200)
        interactive: false
        clip: true

        Column {
            id: column
            x: TvStyle.px(56)
            y: TvStyle.px(44)
            width: root.width - 2 * x
            spacing: TvStyle.px(28)

            Item {
                width: parent.width
                height: headColumn.height
                Column {
                    id: headColumn
                    spacing: TvStyle.px(8)
                    Text {
                        text: (qsTr("Read") + " · " + qsTr("Shelf")).toUpperCase()
                        color: Theme.section("read").deep
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(20)
                        font.weight: Font.ExtraBold
                        font.letterSpacing: TvStyle.px(2.4)
                    }
                    Text {
                        text: qsTr("Your Shelf")
                        color: TvStyle.ink
                        font.family: Theme.displayFamily
                        font.pixelSize: TvStyle.px(64)
                        font.weight: Font.ExtraBold
                    }
                }
                // search (L3, or a click)
                Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: TvStyle.px(64)
                    width: searchRow.implicitWidth + TvStyle.px(44)
                    radius: height / 2
                    color: Theme.alpha(Theme.section("read").deep, searchMouse.containsMouse ? 0.2 : 0.12)
                    Row {
                        id: searchRow
                        anchors.centerIn: parent
                        spacing: TvStyle.px(12)
                        TvGlyph { anchors.verticalCenter: parent.verticalCenter; action: "search"; size: TvStyle.px(32) }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Search manga and comics")
                            color: TvStyle.ink
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(22)
                            font.weight: Font.Bold
                        }
                    }
                    MouseArea {
                        id: searchMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.search()
                    }
                }
            }

            // what to go on reading
            SoftRect {
                id: goCard
                visible: root.hasCurrent
                width: parent.width
                height: TvStyle.px(196)
                radius: TvStyle.px(40)
                color: Theme.section("read").card
                border.width: root.row === 0 ? TvStyle.px(5) : 0
                border.color: TvStyle.ink
                ReadTomo {
                    id: goTomo
                    x: TvStyle.px(36)
                    anchors.verticalCenter: parent.verticalCenter
                    width: TvStyle.px(106)
                    height: TvStyle.px(159)
                    tv: true
                    work: root.current
                    progress: root.current.last && root.current.last.pages ? (root.current.last.page + 1) / root.current.last.pages : -1
                    fresh: 0
                    enabled: false
                }
                Column {
                    x: goTomo.x + goTomo.width + TvStyle.px(36)
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - TvStyle.px(36)
                    spacing: TvStyle.px(10)
                    Text {
                        text: qsTr("Continue Reading").toUpperCase() + (root.current.last && root.current.last.pages
                              ? " · " + qsTr("page %1 of %2").arg(root.current.last.page + 1).arg(root.current.last.pages).toUpperCase() : "")
                        color: Theme.section("read").deep
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(18)
                        font.weight: Font.ExtraBold
                        font.letterSpacing: TvStyle.px(2.2)
                    }
                    Text {
                        width: parent.width
                        text: (root.current.name || "") + (root.current.last && root.current.last.number > 0 ? " · " + root.chapterLine(root.current.last.number, "") : "")
                        color: TvStyle.ink
                        elide: Text.ElideRight
                        font.family: Theme.displayFamily
                        font.pixelSize: TvStyle.px(44)
                        font.weight: Font.ExtraBold
                    }
                    Text {
                        width: parent.width
                        text: root.current.last ? (root.current.last.title || "") : ""
                        color: TvStyle.soft
                        elide: Text.ElideRight
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(22)
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { root.row = 0; root.goOn(root.current, false) }
                }
            }

            // the shelf
            Item {
                id: shelfBlock
                width: parent.width
                height: TvStyle.px(180) * 1.5 + TvStyle.px(110)
                visible: root.shelf.length > 0
                ListView {
                    id: shelfRow
                    anchors.fill: parent
                    orientation: ListView.Horizontal
                    spacing: TvStyle.px(34)
                    topMargin: TvStyle.px(20)
                    leftMargin: TvStyle.px(14)
                    interactive: false
                    model: root.shelf
                    currentIndex: root.col
                    highlightMoveDuration: 220
                    preferredHighlightBegin: TvStyle.px(14)
                    preferredHighlightEnd: width - TvStyle.px(260)
                    highlightRangeMode: ListView.ApplyRange
                    delegate: Column {
                        required property var modelData
                        required property int index
                        width: TvStyle.px(180)
                        spacing: TvStyle.px(16)
                        ReadTomo {
                            width: parent.width
                            height: Math.round(width * 1.5)
                            tv: true
                            work: modelData
                            focus: root.row === 1 && root.col === index
                            scale: focus ? 1.06 : 1
                            onClicked: { root.row = 1; root.col = index; root.openWork(modelData.key) }
                        }
                        Text {
                            width: parent.width
                            text: modelData.name || ""
                            color: TvStyle.ink
                            elide: Text.ElideRight
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(22)
                            font.weight: Font.ExtraBold
                        }
                        Text {
                            width: parent.width
                            text: {
                                const n = modelData.chapterCount || 0, r = modelData.readCount || 0
                                return n > 0 ? qsTr("%1 of %2 read").arg(r).arg(n) : ""
                            }
                            color: TvStyle.soft
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(18)
                        }
                    }
                }
            }

            Text {
                visible: root.shelf.length === 0
                width: parent.width * 0.6
                wrapMode: Text.Wrap
                text: root.catalogs.length > 0
                      ? qsTr("The works you read show up here. Find them below, in your add-ons’ catalogs, or search.")
                      : qsTr("The works you read show up here. Add them from the desktop, in Read: from your add-ons or your own files.")
                color: TvStyle.soft
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(26)
            }

            // the add-ons' catalogs
            Repeater {
                id: rowsRepeater
                model: root.rows.length
                delegate: TvRow {
                    required property int index
                    readonly property var spec: root.rows[index] || ({})
                    width: column.width + TvStyle.px(56)
                    title: spec.title || ""
                    items: spec.items || []
                    shape: "poster"
                    loading: !!spec.loading
                    startIndex: spec.start || 0
                    focused: root.row === index + 2
                    onPointed: root.row = index + 2
                    onActivated: (item, i) => {
                        root.row = index + 2
                        if (item.toStart) goStart()
                        else if (item.kind === "seeAll") root.seeAll(item.catalog)
                        else root.openWork(root.metaKey(item.m))
                    }
                }
            }
        }
    }
}
