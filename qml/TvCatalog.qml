// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: all of an add-on's catalog, a grid of posters; more come as
// you go down, and LB / RB change its genre
import QtQuick
import VISIV.Core

Item {
    id: root
    // { catalog } (an entry of Addons.catalogs)
    property var spec: ({})
    signal act(string what, var item)
    signal toRail()
    // a list to choose from (the shell's sheet)
    signal choose(string title, string subtitle, var list)
    // some words to write (the shell's keyboard)
    signal write(string title, var done)
    readonly property var catalog: spec.catalog || ({})
    readonly property var genres: [""].concat(catalog.requiredGenre ? [] : (catalog.genres || []))
    property int genre: 0
    property var items: []
    property int fetched: 0
    property bool exhausted: false
    property bool loading: false
    property int request: -1
    // the order: "" as it comes, "newest", "oldest", "title"
    property string order: ""
    // (its add-on's own orders, when it has them: asked of it)
    readonly property bool sorted: (catalog.sorts || []).length > 0
    readonly property var orders: sorted ? catalog.sorts.map(s => ({ v: s.value === catalog.sortDefault ? "" : s.value, t: s.title })) : [{ v: "", t: qsTr("As It Comes") }, { v: "newest", t: qsTr("Newest First") },
                                   { v: "oldest", t: qsTr("Oldest First") }, { v: "title", t: qsTr("Title") }]
    function yearOf(i) { const y = parseInt(String((i.m && (i.m.year || i.m.releaseInfo)) || "").slice(0, 4)); return isNaN(y) ? 0 : y }
    readonly property var shown: {
        const l = items.slice()
        if (sorted) return l
        if (order === "newest") l.sort((a, b) => yearOf(b) - yearOf(a))
        else if (order === "oldest") l.sort((a, b) => (yearOf(a) || 9999) - (yearOf(b) || 9999))
        else if (order === "title") l.sort((a, b) => String(a.title).localeCompare(String(b.title)))
        return l
    }
    // (channels' logos: squares, whole)
    readonly property bool logos: items.length > 0 && !!items[0].m && items[0].m.posterShape === "square"
    onOrderChanged: { grid.currentIndex = 0; if (sorted) reload() }
    function chooseGenre() {
        if (genres.length < 2)
            return
        root.choose(qsTr("Genre"), (catalog.name || "") + " · " + typeName(catalog.type),
                    genres.map((g, i) => ({ label: g || qsTr("All"), checked: i === genre, run: () => root.genre = i })))
    }
    // the add-on's own filters, with the genre: which, and then what of it
    CatalogFilters {
        id: asked
        catalog: root.catalog.key ? root.catalog : null
        withGenre: !!root.catalog.genreCustom
        onChanged: root.reload()
    }
    readonly property string filterText: {
        const parts = genres[genre] ? [genres[genre]] : []
        for (const f of asked.filters)
            for (const v of asked.chosen(f.name))
                parts.push(asked.titleOf(f, v))
        return parts.length > 3 ? qsTr("%1 filters").arg(parts.length) : parts.join(" · ") || (filtered ? qsTr("Filter") : qsTr("All genres"))
    }
    readonly property bool filtered: asked.filters.length > 0
    function chooseFilter() {
        if (!filtered) {
            chooseGenre()
            return
        }
        const list = asked.withGenre || genres.length < 2 ? [] : [{ label: qsTr("Genre") + (genres[genre] ? " · " + genres[genre] : ""), checked: genre > 0, run: () => chooseGenre() }]
        root.choose(qsTr("Filter"), (catalog.name || "") + " · " + typeName(catalog.type), list.concat(asked.filters.map(f => {
            const c = asked.chosen(f.name)
            return { label: f.title + (c.length > 0 ? " · " + c.map(v => asked.titleOf(f, v)).join(", ") : ""), checked: c.length > 0, run: () => chooseIn(f) }
        })))
    }
    function chooseIn(f) {
        const c = asked.chosen(f.name)
        const put = (v) => {
            const same = c.indexOf(v) >= 0
            asked.pick(f.name, f.limit > 1 ? (same ? c.filter(x => x !== v) : c.concat([v]).slice(-f.limit)) : [v])
        }
        const list = [{ label: qsTr("All"), checked: c.length === 0, run: () => asked.pick(f.name, []) }]
        if (f.custom)
            list.push({ label: qsTr("Write one…"), run: () => root.write(f.title, put) })
        for (const v of c.filter(v => !f.options.some(o => o.value === v)))
            list.push({ label: v, checked: true, run: () => put(v) })
        root.choose(f.title, f.limit > 1 ? qsTr("Up to %1 at once").arg(f.limit) : "",
                    list.concat(f.options.map(o => ({ label: o.title, checked: c.indexOf(o.value) >= 0, run: () => put(o.value) }))))
    }
    function chooseOrder() {
        root.choose(qsTr("Order"), (catalog.name || "") + " · " + typeName(catalog.type),
                    orders.map(o => ({ label: o.t, checked: o.v === order, run: () => root.order = o.v })))
    }
    property int moreRequest: -1

    function typeName(type) {
        return ({ movie: qsTr("Films"), series: qsTr("Series"), channel: qsTr("Channels"), tv: qsTr("TV"),
                  anime: qsTr("Anime"), other: qsTr("Other") })[type] || type || ""
    }
    function extra() {
        const g = catalog.requiredGenre || genres[genre] || ""
        const e = g ? { genre: g } : {}
        if (sorted && order)
            e.sort = order
        return asked.extra(e)
    }
    function reload() {
        items = []
        fetched = 0
        exhausted = false
        loading = true
        moreRequest = -1
        grid.currentIndex = 0
        request = catalog.key ? Addons.catalog(catalog.key, extra()) : -1
    }
    function more() {
        if (loading || exhausted || !catalog.pageable || moreRequest >= 0)
            return
        const e = extra()
        e.skip = fetched
        moreRequest = Addons.catalog(catalog.key, e)
    }
    Connections {
        target: Addons
        function onCatalogReady(r, list, err) {
            if (r !== root.request && r !== root.moreRequest)
                return
            const add = list.map(m => ({ kind: "meta", title: m.name, picture: m.poster || "", sub: m.releaseInfo || "", m: m,
                                         fresh: !!root.freshIds[m.type + "|" + m.id] }))
            if (r === root.request) {
                root.items = add
                root.loading = false
            } else {
                // (what is already there is not added twice)
                const have = {}
                for (const i of root.items) have[i.m.id] = true
                root.items = root.items.concat(add.filter(i => !have[i.m.id]))
                root.moreRequest = -1
            }
            root.fetched += list.length
            if (list.length === 0)
                root.exhausted = true
        }
    }
    readonly property var freshIds: {
        const o = {}
        for (const m of Notices.newThisWeek)
            o[m.type + "|" + m.id] = true
        return o
    }
    Component.onCompleted: reload()
    onSpecChanged: { genre = 0; order = ""; asked.reset(); reload() }
    onGenreChanged: reload()

    readonly property int cols: Math.max(2, Math.floor((width - TvStyle.px(96)) / grid.cellWidth))
    readonly property var current: shown.length > 0 ? shown[Math.min(grid.currentIndex, shown.length - 1)] : null
    // B: back to the top first (false: there already)
    function toTop() {
        if (grid.currentIndex <= 0)
            return false
        grid.currentIndex = 0
        grid.positionViewAtBeginning()
        return true
    }
    readonly property bool atTop: grid.currentIndex < cols
    function handle(action) {
        if (action === "prev") { chooseFilter(); return true }
        if (action === "next") { chooseOrder(); return true }
        const n = shown.length
        const i = grid.currentIndex
        if (action === "left") { if (i % cols === 0) root.toRail(); else grid.currentIndex = i - 1; return true }
        if (action === "right") { if (i + 1 < n && (i + 1) % cols !== 0) grid.currentIndex = i + 1; return true }
        if (action === "up" || action === "pageUp") {
            const step = action === "up" ? cols : cols * 3
            grid.currentIndex = Math.max(i % cols, i - step)
            return true
        }
        if (action === "down" || action === "pageDown") {
            const step = action === "down" ? cols : cols * 3
            if (i + step < n) grid.currentIndex = i + step
            else if (Math.floor(i / cols) < Math.floor((n - 1) / cols)) grid.currentIndex = n - 1
            return true
        }
        if (!current)
            return false
        if (action === "accept") { root.act("open", current); return true }
        if (action === "play") { root.act("play", current); return true }
        if (action === "options") { root.act("options", current); return true }
        return false
    }

    Column {
        id: head
        x: TvStyle.px(40)
        y: TvStyle.px(44)
        spacing: TvStyle.px(18)
        Text {
            text: (catalog.name || "") + " · " + root.typeName(catalog.type)
            color: TvStyle.ink
            font.family: Theme.displayFamily
            font.pixelSize: TvStyle.px(46)
            font.weight: Font.ExtraBold
        }
        Row {
            spacing: TvStyle.px(26)
            Repeater {
                model: [{ a: "prev", t: root.filterText, on: root.genres.length > 1 || root.filtered },
                        { a: "next", t: (root.orders.find(o => o.v === root.order) || root.orders[0]).t, on: true }]
                delegate: Rectangle {
                    required property var modelData
                    visible: modelData.on
                    height: TvStyle.px(56)
                    width: chip.implicitWidth + TvStyle.px(40)
                    radius: height / 2
                    color: TvStyle.raised
                    Row {
                        id: chip
                        anchors.centerIn: parent
                        spacing: TvStyle.px(12)
                        TvGlyph { anchors.verticalCenter: parent.verticalCenter; action: modelData.a; size: TvStyle.px(32) }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.t
                            color: TvStyle.ink
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(25)
                            font.weight: Font.Bold
                        }
                        IconLabel {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Icons.chevron_down
                            color: TvStyle.soft
                            font.pixelSize: TvStyle.px(20)
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Gamepad.trigger(modelData.a)
                    }
                }
            }
        }
    }
    Text {
        visible: !root.loading && root.items.length === 0
        x: TvStyle.px(40)
        y: head.y + head.height + TvStyle.px(40)
        text: qsTr("Nothing here.")
        color: TvStyle.soft
        font.family: TvStyle.font
        font.pixelSize: TvStyle.px(30)
    }
    // (the one looked at, told at the foot)
    TvFacts { id: facts; item: !root.loading ? root.shown[grid.currentIndex] || null : null }
    Item {
        id: told
        visible: !root.logos && root.shown.length > 0
        x: TvStyle.px(44)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: TvStyle.px(10)
        width: root.width - 2 * x
        height: TvStyle.px(132)
        Shade { target: slab; cornerRadius: slab.radius; strength: 0.4; spread: TvStyle.px(24); offsetY: TvStyle.px(8) }
        SoftRect { id: slab; anchors.fill: parent; radius: TvStyle.px(26); color: TvStyle.photo }
        RoundedImage {
            id: small
            x: TvStyle.px(18)
            anchors.verticalCenter: parent.verticalCenter
            width: status === Image.Ready ? TvStyle.px(171) : 0
            height: TvStyle.px(96)
            radius: TvStyle.px(14)
            source: facts.wide
            fillMode: Image.PreserveAspectCrop
        }
        Row {
            id: named
            x: small.x + small.width + TvStyle.px(small.width > 0 ? 26 : 12)
            y: TvStyle.px(18)
            spacing: TvStyle.px(14)
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, TvStyle.px(720))
                elide: Text.ElideRight
                text: facts.title
                color: TvStyle.ink
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: TvStyle.px(32)
            }
            TvTag { anchors.verticalCenter: parent.verticalCenter; star: true; text: facts.rating }
            Text { anchors.verticalCenter: parent.verticalCenter; text: facts.line; color: TvStyle.soft; font.family: TvStyle.font; font.pixelSize: TvStyle.px(22); font.weight: Font.DemiBold }
        }
        Text {
            x: named.x
            y: named.y + named.height + TvStyle.px(4)
            width: Math.min(parent.width - x - TvStyle.px(30), TvStyle.px(1240))
            text: facts.about
            color: Theme.mix(TvStyle.soft, TvStyle.ink, 0.4)
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(21)
        }
    }
    GridView {
        id: grid
        x: TvStyle.px(26)
        y: head.y + head.height + TvStyle.px(20)
        width: root.width - TvStyle.px(26)
        height: root.height - y - (told.visible ? told.height + TvStyle.px(16) : 0)
        cellWidth: TvStyle.px(188 + 32)
        cellHeight: TvStyle.px((root.logos ? 188 : 282) + 104)
        interactive: false
        clip: true
        topMargin: TvStyle.px(20)
        leftMargin: TvStyle.px(16)
        bottomMargin: TvStyle.px(120)
        model: root.loading ? 12 : root.shown
        currentIndex: 0
        // (chosen by the mouse: the grid stays still under it)
        property bool byPointer: false
        property bool byPointerSet: false
        highlightRangeMode: byPointer ? GridView.NoHighlightRange : GridView.ApplyRange
        preferredHighlightBegin: TvStyle.px(16)
        preferredHighlightEnd: height * 0.55
        highlightMoveDuration: 240
        cacheBuffer: TvStyle.px(1400)
        onCurrentIndexChanged: { if (!byPointerSet) byPointer = false; if (currentIndex >= root.shown.length - root.cols * 2) root.more() }
        delegate: Item {
            required property int index
            readonly property bool placeholder: typeof grid.model === "number"
            width: grid.cellWidth
            height: grid.cellHeight
            TvCard {
                x: TvStyle.px(14)
                y: TvStyle.px(6)
                item: parent.placeholder ? ({}) : root.shown[parent.index]
                slot: parent.index
                shape: root.logos ? "logo" : "poster"
                opacity: parent.placeholder ? 0.35 : 1
                focused: !parent.placeholder && grid.currentIndex === parent.index
                onPointed: if (!parent.placeholder) { grid.byPointerSet = true; grid.byPointer = true; grid.currentIndex = parent.index; grid.byPointerSet = false }
                onClicked: if (!parent.placeholder) { grid.currentIndex = parent.index; root.act("open", root.shown[parent.index]) }
            }
        }
    }
}
