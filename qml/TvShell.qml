// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: the rail (Home, Search, leave TV mode) and the pages over the
// sheet, all driven by the controller's actions (and the keyboard's)
import QtQuick
import VISIV.Core

Rectangle {
    id: root
    color: TvStyle.sheet
    signal exitTv()
    // something began to play that has its own screen (music)
    signal showPlayer()
    signal sourcesFor(var item)

    // the pages over Home: [{ kind: "detail" | "search", spec }]
    property var stack: []
    readonly property var topPage: stack.length > 0 ? stack[stack.length - 1] : null
    property bool railFocused: false
    property int railIndex: 0
    readonly property var railEntries: [
        { key: "home", name: qsTr("Home"), glyph: Icons.home, note: "home" },
        { key: "search", name: qsTr("Search"), glyph: Icons.search, note: "explore" },
        { key: "calendar", name: qsTr("Calendar"), glyph: Icons.calendar, note: "video" },
        { key: "read", name: qsTr("Read"), glyph: Icons.bookmark, note: "read" }
    ].concat(appEntries, [
        { key: "settings", name: qsTr("Settings"), glyph: Icons.settings, note: "settings" },
        { key: "exit", name: qsTr("Back to the desktop"), glyph: Icons.defullscreen, note: "lists" }
    ])
    // the add-ons kept as tabs that have a tab of their own, in their colors
    readonly property var appEntries: Addons.tabs.filter(a => NativeAddons.packages.some(p => p.url === a.url && p.tab))
        .map(a => ({ key: "app|" + a.url, url: a.url, name: a.name, glyph: Icons.tv, note: "video", tint: Theme.addonTint(a) }))
    readonly property string pageKey: topPage ? topPage.kind : "home"
    // the rail's entry of what is shown (an add-on's tab: its own)
    readonly property string railKey: pageKey === "app" ? "app|" + topPage.spec.url
                                    : pageKey === "readWork" || pageKey === "readSearch" ? "read" : pageKey

    function push(kind, spec) {
        stack = stack.concat([{ kind: kind, spec: spec || ({}) }])
        railFocused = false
    }
    function pop() {
        if (stack.length > 0)
            stack = stack.slice(0, -1)
    }
    function goHome() { stack = []; railFocused = false }
    function openSearch() {
        // (in Read: manga and comics)
        const reading = pageKey === "read" || pageKey === "readWork" || pageKey === "readSearch"
        const kind = reading ? "readSearch" : "search"
        if (pageKey === kind) { railFocused = false; return }
        stack = stack.filter(p => p.kind !== kind).concat([{ kind: kind, spec: ({}) }])
        railFocused = false
    }
    // Local (your files) or Online (the add-ons), as the desktop's switch
    readonly property bool online: Settings.navMode === "online"
    function setOnline(on) {
        Settings.navMode = on ? "online" : "player"
        home.toTop()
    }
    function railChoose(i) {
        const k = railEntries[i].key
        if (k === "home") goHome()
        else if (k === "search") openSearch()
        else if (k === "settings" || k === "calendar" || k === "read") { stack = stack.filter(p => p.kind !== k).concat([{ kind: k, spec: ({}) }]); railFocused = false }
        else if (k.startsWith("app|")) { stack = [{ kind: "app", spec: { url: railEntries[i].url } }]; railFocused = false }
        else root.exitTv()
    }

    // ---- what is done with a thing ----
    function detailOf(item) {
        switch (item.kind) {
        case "addonSeries": return { type: "series", id: item.d.metaId, addonUrl: item.d.addonUrl, name: item.d.name,
                                     poster: item.d.poster, background: item.d.background }
        case "film": return item.addon ? { type: "movie", id: item.item.metaId, addonUrl: item.item.addonUrl, name: item.item.name,
                                           poster: item.item.poster, background: item.item.background } : null
        case "meta": return { type: item.m.type, id: item.m.id, addonUrl: item.m.addonUrl, name: item.m.name,
                              poster: item.m.poster, background: item.m.background || "" }
        case "episode": return { type: "series", id: item.e.metaId, addonUrl: item.e.addonUrl, name: item.e.name,
                                 poster: item.e.poster, background: item.e.background }
        case "next": case "show": return { show: item.show }
        default: return null
        }
    }
    function playAlbum(key, shuffle) {
        const a = Library.album(key)
        const urls = (a.songs || []).map(s => s.url)
        if (urls.length === 0)
            return
        Player.setShuffle(!!shuffle)
        Player.openAt(urls, 0)
        root.showPlayer()
    }
    function play(item) {
        // (a work to read: its page, where reading starts)
        const rk = readingKey(item)
        if (rk) { openWork(rk); return }
        switch (item.kind) {
        case "addonSeries": {
            const m = item.d, next = m.next
            Addons.playBest({ type: "series", id: m.metaId, videoId: next.videoId, name: m.name,
                              title: m.name + " · " + qsTr("S%1 · E%2").arg(next.season).arg(next.episode) + (next.title ? " · " + next.title : ""),
                              poster: m.poster, background: m.background, season: next.season,
                              episode: next.episode, episodeTitle: next.title, addonUrl: m.addonUrl })
            break
        }
        case "episode": {
            // (not out yet: its series)
            const e = item.e
            if (item.later) { push("detail", detailOf(item)); break }
            Addons.playBest({ type: "series", id: e.metaId, videoId: e.videoId, name: e.name,
                              title: e.name + " · " + qsTr("S%1 · E%2").arg(e.season).arg(e.episode) + (e.title ? " · " + e.title : ""),
                              poster: e.poster, background: e.background, season: e.season,
                              episode: e.episode, episodeTitle: e.title, addonUrl: e.addonUrl })
            break
        }
        case "next": Player.openAt(item.urls, item.index); break
        case "film":
            if (item.addon) {
                const p = item.item
                Addons.playBest({ type: "movie", id: p.metaId, videoId: p.videoId, name: p.name, title: p.name,
                                  poster: p.poster, background: p.background, addonUrl: p.addonUrl })
            } else {
                Player.openUrl(item.url)
            }
            break
        case "movie": Player.openUrl(item.url); break
        case "album": playAlbum(item.key, false); break
        case "meta":
            if (item.m.type === "movie")
                Addons.playBest({ type: "movie", id: item.m.id, videoId: item.m.id, name: item.m.name, title: item.m.name,
                                  poster: item.m.poster, background: item.m.background || "", addonUrl: item.m.addonUrl })
            else
                push("detail", detailOf(item))
            break
        case "show": push("detail", detailOf(item)); break
        }
    }
    // a manga or a comic (from a catalog, a search): its work's page in Leer
    function readingKey(item) {
        if (item.kind === "work")
            return item.key
        if (item.kind === "meta" && item.m && Addons.reading(item.m.type))
            return Reader.keyOf(item.m.type, item.m.id, item.m.addonUrl || "")
        return ""
    }
    function openWork(key) { push("readWork", { key: key }) }
    function open(item) {
        if (item.kind === "seeAll") { push("catalog", { catalog: item.catalog }); return }
        const rk = readingKey(item)
        if (rk) { openWork(rk); return }
        const d = detailOf(item)
        if (d && item.kind !== "next") push("detail", d)
        else play(item)
    }
    function options(item) {
        const rk = readingKey(item)
        if (rk) {
            const m = item.m || item
            sheet.open(item.title || "", "", [
                { label: qsTr("Open"), run: () => root.openWork(rk) },
                Reader.onShelf(rk) ? { label: qsTr("Remove From the Shelf"), run: () => Reader.removeFromShelf(rk) }
                                   : { label: qsTr("Keep on the Shelf"), run: () => Reader.keep(Object.assign({ key: rk }, m), true) }
            ], item.picture || "", "poster")
            return
        }
        const list = item.later ? [] : [{ label: qsTr("Play"), run: () => root.play(item) }]
        const d = detailOf(item)
        if (d)
            list.push({ label: qsTr("Details"), run: () => root.push("detail", d) })
        if (item.kind === "album") {
            list.push({ label: qsTr("Shuffle"), run: () => root.playAlbum(item.key, true) })
            list.push({ label: qsTr("Add to the queue"), run: () => Player.enqueue((Library.album(item.key).songs || []).map(s => s.url)) })
        }
        if (item.kind === "next")
            list.push({ label: qsTr("Remove from Continue Watching"), run: () => {
                const l = Settings.continueHidden.filter(k => k !== "next|" + item.url); l.push("next|" + item.url)
                Settings.continueHidden = l.slice(-300) } })
        if (item.kind === "film" && item.addon)
            list.push({ label: qsTr("Remove from Continue Watching"), run: () => Addons.forget(item.item.videoId) })
        // (a film of yours: until it is played further)
        if (item.kind === "film" && !item.addon && item.hideKey)
            list.push({ label: qsTr("Remove from Continue Watching"), run: () => home.hide(item.hideKey) })
        // (a series: it comes back when one of its episodes plays)
        if (item.kind === "addonSeries")
            list.push({ label: qsTr("Remove from Continue Watching"), run: () => Addons.unfollow(item.d.metaId) })
        const shape = item.kind === "album" ? "square" : (item.kind === "meta" || item.kind === "show" || item.kind === "movie") ? "poster" : "wide"
        sheet.open(item.title || "", item.sub || "", list, item.picture || "", shape)
    }
    function act(what, item) {
        if (!item) return
        if (item.kind === "seeAll") { open(item); return }
        if (what === "open") open(item)
        else if (what === "play") play(item)
        else options(item)
    }
    function hero(what) {
        if (what === "player") root.showPlayer()
        else if (what === "pause") Player.togglePause()
        else if (what === "lead" && home.lead) play(home.lead)
        else if (what === "leadOpen" && home.lead) open(home.lead)
        else if (what === "search") openSearch()
    }

    // NSFW shown or hidden (R3, or S): one switch, the desktop's; only when
    // there is some, an add-on of it or a work marked so
    readonly property bool nsfwHere: Addons.hasNsfw || Reader.nsfwKeys.length > 0
    function toggleNsfw() { Addons.showNsfw = !Addons.showNsfw }

    // ---- the actions ----
    function handle(action, text) {
        if (typing.handle(action, text) || sheet.handle(action))
            return true
        if (action === "search") { openSearch(); return true }
        if (action === "sections") { railFocused = !railFocused; railIndex = Math.max(0, railEntries.findIndex(e => e.key === railKey)); return true }
        if (action === "menu") {
            sheet.open(qsTr("TV mode"), "", [
                { label: qsTr("Home"), run: () => root.goHome() },
                { label: qsTr("Search"), run: () => root.openSearch() },
                { label: root.online ? qsTr("Switch to Local (your files)") : qsTr("Switch to Online (your add-ons)"),
                  run: () => { root.goHome(); root.setOnline(!root.online) } }
            ].concat(root.nsfwHere ? [{ label: Addons.showNsfw ? qsTr("Hide NSFW") : qsTr("Show NSFW"), run: () => root.toggleNsfw() }] : [])
             .concat([{ label: qsTr("Leave TV mode"), run: () => root.exitTv() }]))
            return true
        }
        if (railFocused) {
            const n = railEntries.length
            if (action === "left") railIndex = Math.max(0, railIndex - 1)
            else if (action === "right") railIndex = Math.min(n - 1, railIndex + 1)
            else if (action === "down") railFocused = false
            else if (action === "back") { if (railIndex === n - 1) railFocused = false; else railIndex = n - 1 }
            else if (action === "accept") railChoose(railIndex)
            else if ((action === "prev" || action === "next") && pageKey === "home") setOnline(action === "next")
            else if (action === "extra" && nsfwHere) toggleNsfw()
            return true
        }
        if (railFocused) {
            if (action === "up") railIndex = Math.max(0, railIndex - 1)
            else if (action === "down") railIndex = Math.min(railEntries.length - 1, railIndex + 1)
            else if (action === "right") railFocused = false
            // (B on the rail: to the way back to the desktop; there, back to the page)
            else if (action === "back") { if (railIndex === railEntries.length - 1) railFocused = false; else railIndex = railEntries.length - 1 }
            else if (action === "accept") railChoose(railIndex)
            return true
        }
        const page = pageKey === "home" ? home : pages.item
        // (up from the top of a page, the sections)
        if (action === "up" && page && page.atTop) {
            railFocused = true
            railIndex = Math.max(0, railEntries.findIndex(e => e.key === railKey))
            return true
        }
        if (page && page.handle(action, text))
            return true
        if (action === "extra" && nsfwHere && ["home", "catalog", "read"].indexOf(pageKey) >= 0) {
            toggleNsfw()
            return true
        }
        // (Home: LB and RB, Local and Online)
        if (pageKey === "home" && (action === "prev" || action === "next")) {
            setOnline(action === "next")
            return true
        }
        if (action === "back") {
            // (down a page: back to its top first, then the page before)
            if (page && page.toTop && page.toTop())
                return true
            if (stack.length > 0) pop()
            else { railFocused = true; railIndex = 0 }
            return true
        }
        return false
    }

    // the ground: the desktop's grid on it, as the glass has it
    // (the grid chosen, whatever the window's material; none when sober)
    readonly property int grid: Theme.sober ? 0 : Theme.festiveGridOn ? Theme.pattern : Theme.chosenPattern
    GlassPane {
        anchors.fill: parent
        color: TvStyle.sheet
        patternKind: root.grid
        patternColor: Theme.patternColor
        patternStrength: 0.2
        cellSize: TvStyle.px(32)
    }

    // (the mouse moves nothing in TV mode: not the window, nothing under)
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onWheel: (wheel) => wheel.accepted = true
    }

    // (over the pages with no picture of their own, their place in
    // the valley, by night, melting into the page)
    Item {
        id: place
        visible: !sheetGround.full
        width: parent.width
        height: TvStyle.px(430)
        Loader {
            anchors.fill: parent
            sourceComponent: Valley {
                radius: 0
                words: width * 0.5
                place: ({ calendar: "calendar", read: "read", readSearch: "read", search: "discover", settings: "settings" })[root.pageKey] || "video"
            }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.alpha(TvStyle.sheet, 0.36) }
                GradientStop { position: 0.5; color: Theme.alpha(TvStyle.sheet, 0.52) }
                GradientStop { position: 1; color: TvStyle.sheet }
            }
        }
    }

    // (the sections across the top, on glass; what the other
    // buttons do, and the time, on the right)
    Item {
        id: nav
        visible: !sheet.opened && !typing.opened
        z: 6
        width: parent.width
        height: TvStyle.px(120)
        Image {
            visible: Theme.festiveOn && !Theme.sober && sheetGround.full
            width: parent.width
            height: TvStyle.px(56)
            source: visible && width > 0 ? "image://valley/lights-" + Theme.festive : ""
            sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
        }
        ArisMark { x: TvStyle.px(80); y: TvStyle.px(44); size: TvStyle.px(58) }
        SoftRect {
            anchors.horizontalCenter: parent.horizontalCenter
            y: TvStyle.px(40)
            width: entries.width + TvStyle.px(16)
            height: TvStyle.px(68)
            radius: TvStyle.px(27)
            color: Theme.sober ? Qt.rgba(0.14, 0.145, 0.16, 0.8) : Theme.alpha(Theme.mix(TvStyle.ground, "#5A4C8C", 0.16), 0.82)
            border.width: Math.max(1, TvStyle.px(1.5))
            border.color: Qt.rgba(1, 1, 1, 0.13)
            Row {
                id: entries
                anchors.centerIn: parent
                spacing: TvStyle.px(4)
                Repeater {
                    model: root.railEntries
                    delegate: Item {
                        id: entry
                        required property var modelData
                        required property int index
                        readonly property bool current: root.railKey === modelData.key
                        readonly property bool focused: root.railFocused && root.railIndex === index
                        // (the search, the settings and the way out: their signs, named when chosen)
                        readonly property bool bare: ["search", "settings", "exit"].indexOf(modelData.key) >= 0
                        readonly property bool named: !bare || focused || current
                        width: inner.implicitWidth + TvStyle.px(bare && !named ? 34 : 48)
                        height: TvStyle.px(52)
                        Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        SoftRect {
                            anchors.fill: parent
                            radius: TvStyle.px(21)
                            color: entry.current ? TvStyle.primary : entry.focused ? Qt.rgba(1, 1, 1, 0.16) : "transparent"
                            border.width: entry.focused ? TvStyle.px(4) : 0
                            border.color: TvStyle.ink
                            Behavior on color { ColorAnimation { duration: 160 } }
                        }
                        // (sewn, as the desktop's bookmarks)
                        SoftRect {
                            visible: entry.current && !Theme.sober && !entry.focused
                            anchors.fill: parent
                            anchors.margins: TvStyle.px(5)
                            radius: TvStyle.px(17)
                            color: "transparent"
                            border.width: Math.max(1, TvStyle.px(1.6))
                            border.color: Theme.alpha(TvStyle.primaryInk, 0.34)
                        }
                        Row {
                            id: inner
                            anchors.centerIn: parent
                            spacing: TvStyle.px(10)
                            IconLabel {
                                visible: entry.bare
                                anchors.verticalCenter: parent.verticalCenter
                                text: entry.modelData.glyph
                                color: entry.current ? TvStyle.primaryInk : TvStyle.ink
                                font.pixelSize: TvStyle.px(24)
                            }
                            Text {
                                visible: entry.named
                                anchors.verticalCenter: parent.verticalCenter
                                text: entry.modelData.name
                                color: entry.current ? TvStyle.primaryInk : TvStyle.ink
                                font.family: TvStyle.font
                                font.pixelSize: TvStyle.px(23)
                                font.weight: Font.Bold
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: if (Gamepad.pointer) { root.railFocused = true; root.railIndex = entry.index }
                            onClicked: root.railChoose(entry.index)
                        }
                    }
                }
            }
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: TvStyle.px(80)
            y: TvStyle.px(40)
            height: TvStyle.px(68)
            spacing: TvStyle.px(16)
            component Turn: Item {
                id: turn
                property string action: "extra"
                property string text: ""
                property bool lit: false
                width: turned.implicitWidth + TvStyle.px(16)
                height: parent.height
                SoftRect { anchors.fill: parent; anchors.topMargin: TvStyle.px(14); anchors.bottomMargin: TvStyle.px(14); radius: TvStyle.px(15); color: Qt.rgba(1, 1, 1, turn.lit ? 0.22 : pointed.containsMouse ? 0.1 : 0) }
                Row {
                    id: turned
                    anchors.centerIn: parent
                    spacing: TvStyle.px(8)
                    TvGlyph { anchors.verticalCenter: parent.verticalCenter; action: turn.action; size: TvStyle.px(27); filled: false; ink: turn.lit ? TvStyle.ink : TvStyle.soft }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: turn.text; color: turn.lit ? TvStyle.ink : TvStyle.soft; font.family: TvStyle.font; font.pixelSize: TvStyle.px(21); font.weight: Font.DemiBold }
                }
                MouseArea { id: pointed; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Gamepad.trigger(turn.action) }
            }
            Turn { visible: root.pageKey === "home"; action: root.online ? "prev" : "next"; text: root.online ? qsTr("Online") : qsTr("Local") }
            Turn { visible: root.nsfwHere && ["home", "catalog", "read"].indexOf(root.pageKey) >= 0; action: "extra"; text: "NSFW"; lit: Addons.showNsfw }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Qt.locale().toString(clock.now, "HH:mm")
                color: TvStyle.ink
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: TvStyle.px(32)
            }
        }
    }

    // ---- the sheet the pages lie on ----
    SoftRect {
        id: sheetGround
        // (the whole screen; the pages with no picture of their own
        // start under the sections)
        readonly property bool full: ["home", "detail", "readWork"].indexOf(root.pageKey) >= 0
        x: (full ? 0 : TvStyle.px(36))
        y: (full ? 0 : TvStyle.px(112))
        width: root.width - x - (x)
        // (what the buttons do has its own line, under the sheet)
        height: root.height - y - ((full ? 0 : TvStyle.px(66)))
        radius: 0
        color: "transparent"
        clip: true
        // (the mouse over the pages: off the rail)
        HoverHandler {
            onHoveredChanged: if (hovered && Gamepad.pointer) root.railFocused = false
        }
        TvHome {
            id: home
            anchors.fill: parent
            lit: !root.railFocused
            visible: root.pageKey === "home"
            opacity: visible ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            onAct: (what, item) => root.act(what, item)
            onToRail: { return }
            onHeroAction: (what) => root.hero(what)
        }
        Loader {
            id: pages
            anchors.fill: parent
            active: root.topPage !== null
            sourceComponent: root.pageKey === "detail" ? detailPage : root.pageKey === "search" ? searchPage
                           : root.pageKey === "catalog" ? catalogPage : root.pageKey === "settings" ? settingsPage
                           : root.pageKey === "calendar" ? calendarPage : root.pageKey === "app" ? appPage
                           : root.pageKey === "read" ? readPage : root.pageKey === "readWork" ? readWorkPage
                           : root.pageKey === "readSearch" ? readSearchPage : null
            // (each page comes in from a little to the right)
            onLoaded: { item.opacity = 0; item.x = TvStyle.px(40); enter.restart() }
            ParallelAnimation {
                id: enter
                NumberAnimation { target: pages.item; property: "opacity"; to: 1; duration: 260; easing.type: Easing.OutCubic }
                NumberAnimation { target: pages.item; property: "x"; to: 0; duration: 320; easing.type: Easing.OutCubic }
            }
        }
    }
    Component {
        id: detailPage
        TvDetail {
            spec: root.topPage ? root.topPage.spec : ({})
            onToRail: { return }
            onOptions: (title, subtitle, list, picture) => sheet.open(title, subtitle, list, picture)
            onSourcesFor: (item) => root.sourcesFor(item)
        }
    }
    Component {
        id: settingsPage
        TvSettings {
            onToRail: { return }
            onChoose: (title, subtitle, list) => sheet.open(title, subtitle, list)
        }
    }
    Component {
        id: calendarPage
        TvCalendar {
            onToRail: { return }
            onOpenSeries: (spec) => root.push("detail", spec)
            onOptions: (title, subtitle, list, picture) => sheet.open(title, subtitle, list, picture, "wide")
        }
    }
    Component {
        id: readPage
        TvRead {
            onToRail: { return }
            onOptions: (title, subtitle, list, picture) => sheet.open(title, subtitle, list, picture, "poster")
            onOpenWork: (key) => root.openWork(key)
            onSeeAll: (catalog) => root.push("catalog", { catalog: catalog })
            onSearch: root.openSearch()
        }
    }
    Component {
        id: readWorkPage
        TvReadWork {
            spec: root.topPage ? root.topPage.spec : ({})
            onToRail: { return }
            onOptions: (title, subtitle, list, picture) => sheet.open(title, subtitle, list, picture, "poster")
        }
    }
    Component {
        id: readSearchPage
        TvSearch {
            reading: true
            onAct: (what, item) => root.act(what, item)
            onToRail: { return }
        }
    }
    Component {
        id: appPage
        TvAddonApp {
            spec: root.topPage ? root.topPage.spec : ({})
            onToRail: { return }
            onOptions: (title, subtitle, list, picture) => sheet.open(title, subtitle, list, picture, "square")
            onOpenDetail: (spec) => root.push("detail", spec)
        }
    }
    Component {
        id: catalogPage
        TvCatalog {
            spec: root.topPage ? root.topPage.spec : ({})
            onChoose: (title, subtitle, list) => sheet.open(title, subtitle, list)
            onWrite: (title, done) => typing.open(title, done)
            onAct: (what, item) => root.act(what, item)
            onToRail: { return }
        }
    }
    Component {
        id: searchPage
        TvSearch {
            onAct: (what, item) => root.act(what, item)
            onToRail: { return }
        }
    }

    // ---- what the buttons do here ----
    Rectangle {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: TvStyle.px(54)
        anchors.bottomMargin: TvStyle.px(13)
        // (not over a picture that fills the screen)
        visible: !sheet.opened && !typing.opened && (!sheetGround.full || (root.pageKey === "home" && !home.atPicture && !root.railFocused))
        z: 6
        height: TvStyle.px(62)
        width: hints.implicitWidth + TvStyle.px(52)
        radius: height / 2
        color: "transparent"
        Row {
            id: hints
            anchors.centerIn: parent
            spacing: TvStyle.px(30)
            Repeater {
                model: (root.railFocused ? [{ a: "accept", t: qsTr("Open") }, { a: "back", t: qsTr("Back") }]
                     : root.pageKey === "search" || root.pageKey === "readSearch"
                       ? [{ a: "accept", t: qsTr("Type") }, { a: "options", t: qsTr("Erase") }, { a: "back", t: qsTr("Back") }]
                     : root.pageKey === "read" ? [{ a: "accept", t: qsTr("Open") }, { a: "play", t: qsTr("Continue Reading") },
                                                  { a: "options", t: qsTr("Options") }, { a: "search", t: qsTr("Search") }, { a: "back", t: qsTr("Back") }]
                     : root.pageKey === "readWork" ? [{ a: "accept", t: qsTr("Read") }, { a: "options", t: qsTr("Options") },
                                                      { a: "prev", b: "next", t: qsTr("Ten chapters") }, { a: "back", t: qsTr("Back") }]
                     : root.pageKey === "detail" ? [{ a: "accept", t: qsTr("Play") }, { a: "options", t: qsTr("Options") }, { a: "back", t: qsTr("Back") }]
                     : root.pageKey === "catalog" ? [{ a: "accept", t: qsTr("Open") }, { a: "options", t: qsTr("Options") }, { a: "prev", t: qsTr("Filter") }, { a: "next", t: qsTr("Order") }, { a: "back", t: qsTr("Back") }]
                     : root.pageKey === "settings" ? [{ a: "accept", t: qsTr("Change") }, { a: "back", t: qsTr("Back") }]
                     : root.pageKey === "app" ? [{ a: "accept", t: qsTr("Open") }, { a: "options", t: qsTr("Options") },
                                                 { a: "back", t: qsTr("Back") }]
                     : root.pageKey === "calendar" ? [{ a: "accept", t: pages.item && pages.item.acceptText ? pages.item.acceptText : qsTr("Open") },
                                                      { a: "options", t: qsTr("Options") }, { a: "next", t: qsTr("Another Week") }, { a: "back", t: qsTr("Back") }]
                     : [{ a: "accept", t: qsTr("Open") }, { a: "play", t: qsTr("Play") }, { a: "options", t: qsTr("Options") },
                        { a: "back", t: qsTr("Back to the top") }])
                       .concat([])
                // (each one does what it says when clicked)
                delegate: Item {
                    required property var modelData
                    implicitWidth: hintRow.implicitWidth
                    implicitHeight: hintRow.implicitHeight
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -TvStyle.px(8)
                        radius: height / 2
                        color: Theme.alpha(TvStyle.ink, modelData.on ? 0.22 : 0.1)
                        visible: hintMouse.containsMouse || !!modelData.on
                    }
                    Row {
                        id: hintRow
                        spacing: TvStyle.px(10)
                        TvGlyph { anchors.verticalCenter: parent.verticalCenter; action: modelData.a; size: TvStyle.px(32) }
                        TvGlyph { anchors.verticalCenter: parent.verticalCenter; visible: !!modelData.b; action: modelData.b || "accept"; size: TvStyle.px(32) }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.t
                            color: hintMouse.containsMouse || modelData.on ? TvStyle.ink : TvStyle.soft
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(22)
                            font.weight: Font.DemiBold
                        }
                    }
                    MouseArea {
                        id: hintMouse
                        anchors.fill: parent
                        anchors.margins: -TvStyle.px(8)
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Gamepad.trigger(modelData.a)
                    }
                }
            }
        }
    }

    // the time, on the same line 
    Text {
        visible: !sheet.opened && !typing.opened && !sheetGround.full
        x: TvStyle.px(80)
        y: root.height - TvStyle.px(13 + 31) - height / 2
        text: Qt.locale().toString(clock.now, "dddd, d MMMM")
        color: TvStyle.soft
        font.family: TvStyle.font
        font.pixelSize: TvStyle.px(22)
        font.weight: Font.DemiBold
        Timer { id: clock; property date now: new Date(); interval: 10000; repeat: true; running: root.visible; triggeredOnStart: true; onTriggered: now = new Date() }
    }

    TvSheet { id: sheet }
    TvType { id: typing }
}
