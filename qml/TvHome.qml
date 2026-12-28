// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode, Home: what plays or what to go on with, big, on top; then a
// row each for what to go on with, your series, your films, your music and
// each catalog of your add-ons. Up and down change row, the page follows.
import QtQuick
import VISIV.Core

Item {
    id: root
    // what to do with something (the shell): "open" (its page), "play", "options"
    signal act(string what, var item)
    signal toRail()
    // (the focus is here, not on the rail)
    property bool lit: true

    // ---- what the rows hold ------------------------------------------------

    readonly property var recents: { Library.historyRevision; return Library.recents() }
    // Local (your files) or Online (your add-ons), as on the desktop
    readonly property bool online: Settings.navMode === "online"
    // out of Continue Watching (a film of yours): until it is played further
    function filmKey(url, left) { return "film|" + url + "|" + Math.round(left / 60) }
    function hide(key) {
        const l = Settings.continueHidden.filter(k => k !== key)
        l.push(key)
        Settings.continueHidden = l.slice(-300)
    }
    function filmArt(name, year) {
        Details.revision
        if (!name)
            return ""
        const d = Details.of("movie", name, year || 0)
        return d && d.background ? d.background : (d && d.poster ? d.poster : "")
    }
    // to go on with: the add-ons' series with an episode waiting, your own
    // series' next episodes, the films left halfway (as Home has them)
    readonly property var going: {
        Library.revision; Library.historyRevision; Details.revision
        const out = []
        for (const d of (online ? Addons.seriesUpdates : [])) {
            if (!d.next)
                continue
            out.push({ kind: "addonSeries", title: d.name, picture: d.background || d.poster || "",
                       sub: qsTr("S%1 · E%2").arg(d.next.season).arg(d.next.episode) + (d.next.title ? " · " + d.next.title : ""), d: d })
        }
        for (const m of (online ? [] : Library.movies())) {
            if (m.kind !== "show")
                continue
            const s = Library.show(m.show)
            const eps = []
            for (const season of s.seasons) for (const e of season.episodes) eps.push(e)
            let last = -1
            for (let i = 0; i < eps.length; ++i)
                if (Library.isWatched(eps[i].url))
                    last = i
            if (last < 0)
                continue
            let next = null
            for (let i = last + 1; i < eps.length; ++i)
                if (!Library.isWatched(eps[i].url)) { next = eps[i]; break }
            if (!next || Settings.continueHidden.indexOf("next|" + next.url) >= 0)
                continue
            const d = Details.episode(m.show, m.year || 0, next.season, next.episode)
            const show = Details.of("series", m.show, m.year || 0, m.seasonList || [])
            out.push({ kind: "next", title: m.show, show: m.show,
                       sub: qsTr("S%1 · E%2").arg(next.season).arg(next.episode) + (d.title || next.title ? " · " + (d.title || next.title) : ""),
                       picture: d.thumbnail || (show && show.background) || Theme.thumbnail(next.url),
                       urls: eps.map(e => e.url), index: eps.indexOf(next), url: next.url })
        }
        const listed = {}
        for (const p of (online ? Addons.continueWatching : [])) {
            if (p.type !== "movie" || p.progress >= 0.92)
                continue
            listed[String(p.name).toLowerCase()] = true
            out.push({ kind: "film", addon: true, title: p.name, picture: p.background || p.poster || filmArt(p.name, 0),
                       progress: p.progress, sub: root.leftText(p.duration - p.position), item: p })
        }
        for (const e of (online ? [] : recents)) {
            if (e.media !== "video" || e.show || (e.name && listed[String(e.name).toLowerCase()]))
                continue
            if (!(e.duration >= 2400 && e.position > 30 && e.position / e.duration < 0.95) || Library.isWatched(e.url))
                continue
            const hideKey = filmKey(e.url, e.duration - e.position)
            if (Settings.continueHidden.indexOf(hideKey) >= 0)
                continue
            out.push({ kind: "film", addon: false, title: e.title, name: e.name || "", year: e.year || 0, url: e.url, progress: e.position / e.duration, hideKey: hideKey,
                       picture: filmArt(e.name, e.year) || Theme.thumbnail(e.url), sub: root.leftText(e.duration - e.position) })
        }
        return out.slice(0, 20)
    }
    function leftText(seconds) {
        const m = Math.max(1, Math.round(seconds / 60))
        return m >= 60 ? qsTr("%1 h %2 min left").arg(Math.floor(m / 60)).arg(m % 60) : qsTr("%1 min left").arg(m)
    }
    // ---- more of what there is ---------------------------------
    function isoDay(ms) { const d = new Date(ms); return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0") }
    // "today", "tomorrow", "Saturday"… (and "yesterday", for what is new)
    function dayName(released) {
        const d = new Date(String(released).slice(0, 10) + "T12:00:00"), t = new Date()
        t.setHours(12, 0, 0, 0)
        const n = Math.round((d - t) / 86400000)
        return n === 0 ? qsTr("today") : n === 1 ? qsTr("tomorrow") : n === -1 ? qsTr("yesterday")
             : n > -7 && n < 7 ? Qt.locale().dayName(d.getDay(), Locale.LongFormat) : Qt.locale().toString(d, "d MMM")
    }
    // the days ahead of the series followed (and yesterday's, if not seen)
    readonly property var week: {
        if (!online)
            return []
        const now = Date.now(), from = isoDay(now - 86400000), to = isoDay(now + 7 * 86400000), today = isoDay(now)
        return Addons.calendar.filter(e => e.released >= from && e.released <= to && !e.watched && Addons.nsfwHidden.indexOf(e.addonUrl) < 0)
            .slice(0, 24).map(e => ({ kind: "episode", title: e.name, e: e, later: e.released > today, tape: dayName(e.released), today: e.released === today, poster: e.poster || "", wide: e.thumbnail || e.background || "",
                sub: qsTr("S%1 · E%2").arg(e.season).arg(e.episode) + (e.title ? " · " + e.title : ""),
                picture: e.thumbnail || e.background || e.poster || "" }))
    }
    readonly property var arrived: !online ? [] : Notices.newThisWeek
        .filter(m => Settings.discoverHidden.indexOf(m.addonUrl) < 0 && Addons.nsfwHidden.indexOf(m.addonUrl) < 0)
        .slice(0, 20).map(m => ({ kind: "meta", title: m.name, m: m, picture: m.background || m.poster || "", poster: m.poster || "", wide: m.background || "", tape: m.released ? dayName(m.released) : "",
            sub: [m.type === "series" ? qsTr("Series") : m.type === "movie" ? qsTr("Film") : "", m.year || m.releaseInfo, (m.genres || [])[0]].filter(t => t).join(" · ") }))
    readonly property var reading: Reader.shelf
        .filter(w => w.last && w.last.chapterId && (Reader.showNsfw || Reader.nsfwKeys.indexOf(w.key) < 0))
        .slice(0, 20).map(w => ({ kind: "work", key: w.key, title: w.name || "", picture: w.poster || "",
            sub: w.last.number > 0 ? qsTr("Ch. %1").arg(w.last.number) : (w.last.title || ""),
            progress: w.last.pages ? (w.last.page + 1) / w.last.pages : 0 }))
    readonly property var played: {
        Library.revision
        if (online)
            return []
        const have = {}
        for (const g of going) have[g.url || ""] = true
        return recents.filter(e => e.media === "video" && !have[e.url]).slice(0, 20)
            .map(e => ({ kind: "movie", title: e.title, url: e.url, sub: e.show || "", picture: Theme.thumbnail(e.url),
                         progress: e.duration > 0 && e.position > 30 ? e.position / e.duration : 0 }))
    }
    readonly property var series: {
        Library.revision; Details.revision
        if (online)
            return []
        return Library.movies().filter(m => m.kind === "show").map(m => {
            const d = Details.of("series", m.show, m.year || 0, m.seasonList || [])
            return { kind: "show", title: m.show, show: m.show, sub: qsTr("%n seasons", "", m.seasons),
                     picture: (d && d.poster) || Theme.thumbnail(m.url), wide: (d && d.background) || Theme.thumbnail(m.url) }
        })
    }
    readonly property var films: {
        Library.revision; Details.revision
        if (online)
            return []
        return Library.movies().filter(m => m.kind !== "show").map(m => {
            const d = Details.of("movie", m.title, m.year || 0)
            const p = Library.progress(m.url)
            return { kind: "movie", title: m.title, url: m.url, sub: m.year > 0 ? String(m.year) : "",
                     progress: p.duration > 0 && p.position > 30 ? p.position / p.duration : 0,
                     year: m.year || 0, picture: (d && d.poster) || Theme.thumbnail(m.url), wide: (d && d.background) || Theme.thumbnail(m.url) }
        })
    }
    readonly property var albums: {
        Library.revision
        if (online)
            return []
        return Library.albums().slice().sort((a, b) => (b.added || 0) - (a.added || 0)).slice(0, 40).map(a => ({
            kind: "album", title: a.title, sub: a.artist || a.albumArtist || "", key: a.key, picture: Theme.thumbnail(a.cover) }))
    }
    // the add-ons' catalogs, a row each (asked for as they come near)
    // what is new this week (taped down, as on the desktop)
    readonly property var freshIds: {
        const o = {}
        for (const m of Notices.newThisWeek)
            o[m.type + "|" + m.id] = true
        return o
    }
    readonly property var catalogs: online ? Addons.catalogs.filter(c => c.browsable && !c.reading && Settings.discoverHidden.indexOf(c.addonUrl) < 0 && Settings.catalogsHidden.indexOf(c.key) < 0 && Addons.nsfwHidden.indexOf(c.addonUrl) < 0) : []
    // the catalog whose first ten are numbered: what is most seen, if one says so
    readonly property string tenKey: {
        // (one with fewer than that, no)
        const l = catalogs.slice(0, 8).filter(c => (c.type === "movie" || c.type === "series" || c.type === "anime") && !(catalogItems[c.key] && catalogItems[c.key].length < 8))
        const c = l.find(c => /top|popular|trend|tendenc|más vist|mas vist|beliebt|populaire|popolar/i.test(c.key + " " + (c.name || ""))) || l[0]
        return c ? c.key : ""
    }
    property var catalogItems: ({})
    property var catalogAsked: ({})
    property var catalogRequests: ({})
    function typeName(type) {
        return ({ movie: qsTr("Films"), series: qsTr("Series"), channel: qsTr("Channels"), tv: qsTr("TV"),
                  anime: qsTr("Anime"), other: qsTr("Other") })[type] || type
    }
    function askCatalog(c) {
        if (catalogAsked[c.key])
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
            o[key] = list.map(m => ({ kind: "meta", title: m.name, picture: m.poster || "", sub: m.releaseInfo || "", m: m,
                                      fresh: !!root.freshIds[m.type + "|" + m.id] }))
            root.catalogItems = o
        }
    }

    // the rows, in order (empty ones left out; a catalog still coming shows its place)
    // (a long row ends in a way back to its start)
    function ended(list) { return list.length > 5 ? list.concat([{ kind: "toStart", toStart: true, title: qsTr("Back to the start") }]) : list }
    readonly property var rows: {
        const out = []
        if (going.length > 0) out.push({ key: "going", title: qsTr("Continue Watching"), items: ended(going), shape: "wide" })
        if (week.length > 0) out.push({ key: "week", title: qsTr("This week"), items: ended(week), shape: "wide", look: "shelf" })
        if (arrived.length > 0) out.push({ key: "arrived", title: qsTr("New this week"), items: ended(arrived), shape: "wide", look: "shelf" })
        if (reading.length > 0) out.push({ key: "reading", title: qsTr("Continue Reading"), items: ended(reading), shape: "poster" })
        if (series.length > 0) out.push({ key: "series", title: qsTr("Your series"), items: ended(series), shape: "poster", look: "shelf" })
        if (films.length > 0) out.push({ key: "films", title: qsTr("Your films"), items: ended(films), shape: "poster", look: "shelf" })
        if (played.length > 0) out.push({ key: "played", title: qsTr("Recently played"), items: ended(played), shape: "wide" })
        if (albums.length > 0) out.push({ key: "music", title: qsTr("Music"), items: ended(albums), shape: "square" })
        // (a row each for the first catalogs; the rest, many at times, as one
        // row of their names: every row at once stalled the whole app)
        const kRows = 8
        const several = catalogs.some(x => x.addonUrl !== catalogs[0].addonUrl)
        const nameOf = c => {
            const kindName = typeName(c.type)
            // ("TV channels", not "TV channels · TV")
            return !c.name ? kindName : c.name.toLowerCase().indexOf(kindName.toLowerCase()) >= 0 ? c.name : c.name + " · " + kindName
        }
        for (const c of catalogs.slice(0, kRows)) {
            const items = catalogItems[c.key]
            if (items && items.length === 0)
                continue
            // (its name, what it holds, and whose when there are several add-ons)
            const name = nameOf(c)
            // (one step left of its first: the whole catalog)
            const all = items ? ended([{ kind: "seeAll", more: true, title: qsTr("See all"), sub: name, catalog: c }].concat(items)) : []
            // (channels' logos: squares, whole)
            const logos = !!items && items.length > 0 && items[0].m.posterShape === "square"
            // (one of them as its first ten, numbered)
            if (c.key === tenKey && !logos && (!items || items.length >= 8)) {
                out.push({ key: "cat|" + c.key, catalog: c, title: qsTr("The first ten of %1").arg(name + (several ? " · " + c.addon : "")), look: "ten", loading: !items,
                           items: items ? items.slice(0, 10).map(i => Object.assign({}, i, { fresh: false })).concat([{ kind: "seeAll", more: true, title: qsTr("See all"), sub: name, catalog: c }]) : [] })
                continue
            }
            out.push({ key: "cat|" + c.key, catalog: c, look: !logos ? "shelf" : "", title: name + (several ? " · " + c.addon : ""),
                       items: all, loading: !items, shape: logos ? "logo" : "poster", start: 1 })
        }
        if (catalogs.length > kRows)
            out.push({ key: "moreCatalogs", title: qsTr("More catalogs"), shape: "poster",
                       items: ended(catalogs.slice(kRows).map(c => ({ kind: "seeAll", more: true, label: nameOf(c),
                                                                      title: nameOf(c), sub: several ? c.addon : "", catalog: c }))) })
        return out
    }

    // ---- the focus: row 0 is the big card's buttons, then the rows ---------

    readonly property string greeting: {
        const h = new Date().getHours()
        return h < 6 ? qsTr("Good night") : h < 13 ? qsTr("Good morning") : h < 20 ? qsTr("Good afternoon") : qsTr("Good evening")
    }
    property int row: 0
    property int heroButton: 0
    readonly property bool playing: !Player.idle
    // (the one of the first row looked at last)
    property int pick: 0
    readonly property var lead: {
        const first = rows.length > 0 && !rows[0].look && rows[0].key !== "music" ? rows[0].items : going.length > 0 ? going : rows.length > 0 ? rows[0].items : []
        const i = first[Math.min(pick, first.length - 1)]
        return i && !i.toStart && !i.more ? i : first.find(x => !x.toStart && !x.more) || null
    }
    readonly property var heroButtons: playing
        ? [{ t: Player.hasVideo && !Player.listenOnly ? qsTr("Back to the video") : qsTr("Now Playing"), a: "player", g: "accept" },
           { t: Player.paused ? qsTr("Resume") : qsTr("Pause"), a: "pause", g: "play" }]
        : lead ? [{ t: ["addonSeries", "next", "film"].indexOf(lead.kind) >= 0 ? qsTr("Continue") : qsTr("Play"), a: "lead", g: "accept" }, { t: qsTr("Details"), a: "leadOpen", g: "" }]
               : [{ t: qsTr("Search"), a: "search", g: "search" }]
    signal heroAction(string what)

    readonly property bool atTop: row === 0
    readonly property bool atPicture: cinema.item ? cinema.item.up : false
    function rowItem(i) { return cinema.item ? cinema.item.rowItem(i) : null }
    // B: back to the top first (false: there already)
    function toTop() {
        if (row === 0 && heroButton === 0)
            return false
        row = 0
        heroButton = 0
        follow()
        return true
    }
    function handle(action) {
        const n = rows.length
        if (action === "up" || action === "down" || action === "pageUp" || action === "pageDown") {
            const step = action === "up" ? -1 : action === "down" ? 1 : action === "pageUp" ? -3 : 3
            row = Math.max(0, Math.min(n, row + step))
            follow()
            return true
        }
        if (row === 0) {
            if (action === "left") {
                if (heroButton > 0) heroButton--
                else root.toRail()
            } else if (action === "right") {
                heroButton = Math.min(heroButtons.length - 1, heroButton + 1)
            } else if (action === "accept") {
                root.heroAction(heroButtons[heroButton].a)
            } else if (action === "play") {
                root.heroAction(playing ? "pause" : "lead")
            } else if (action === "options" && lead && !playing) {
                root.act("options", lead)
            } else {
                return false
            }
            return true
        }
        const r = rowItem(row)
        if (!r)
            return false
        if (action === "left") { if (!r.move(-1)) root.toRail(); return true }
        if (action === "right") { r.move(1); return true }
        if (!r.current)
            return false
        if (r.current.toStart) {
            if (action === "accept" || action === "play") r.goStart()
            return action === "accept" || action === "play" || action === "options"
        }
        if (action === "accept") { root.act("open", r.current); return true }
        if (action === "play") { root.act("play", r.current); return true }
        if (action === "options") { root.act("options", r.current); return true }
        return false
    }
    onRowChanged: { rowKey = row > 0 && rows[row - 1] ? rows[row - 1].key : ""; askNear() }
    // (rows that arrive above: the focus stays on its own)
    property string rowKey: ""
    onRowsChanged: {
        const at = rowKey ? rows.findIndex(r => r.key === rowKey) : -1
        if (at >= 0 && at + 1 !== row) { row = at + 1; Qt.callLater(follow) }
        else if (row > rows.length) row = rows.length
        askNear()
    }
    function askNear() {
        for (let i = Math.max(0, row - 1); i < Math.min(rows.length, row + 3); ++i)
            if (rows[i].catalog)
                askCatalog(rows[i].catalog)
    }
    Component.onCompleted: { askNear(); if (Addons.calendar.length === 0) Addons.checkSeries() }

    // the focused row at a third of the screen (the top: the big card)
    function follow() {
        if (cinema.item)
            cinema.item.follow()
    }

    Loader {
        id: cinema
        anchors.fill: parent
        sourceComponent: TvCinema { home: root }
    }
}
