// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Home, one page from yours to what is new: what was left halfway on
// the section's card, everything to go on with in one row, what played
// lately, and Discover below (the add-ons' films and series)
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    // what of it is kept when it is left, for the way back (SectionHost)
    readonly property var keep: ["slideIndex", "goingKind", "feed.addonFilter", "feed.kind"]

    signal openFiles()
    signal openUrl()
    // something of yours, picked for you
    function surprise() {
        const pool = newVideos.map(v => v.kind === "show" ? "show|" + v.show : "film|" + v.url)
                         .concat(listenAlbums.map(a => "album|" + a.key))
        if (pool.length > 0)
            navigateTo(pool[Math.floor(Math.random() * pool.length)])
    }
    signal openMagnet()
    signal openFolderToPlay()
    signal navigateTo(string page)

    property real bottomInset: 0

    contentHeight: column.implicitHeight + Theme.dp(40) + bottomInset
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    // the rail's side: the player's Home is yours alone (your files, your
    // series, what you played); online, the add-ons' (what you watch from
    // them, what is new, and Discover below)
    readonly property bool online: Settings.navMode === "online"
    // the player's, with nothing in the library yet: three steps to fill it
    readonly property bool emptyLibrary: {
        Library.playlistRevision
        return !online && Library.songCount + Library.videoCount === 0 && Library.playlists().length === 0 && recents.length === 0 && hero === null
    }
    // ---- to listen (the player's Home): your albums ----
    // lately: the albums of what you played last, then the rest of yours;
    // shuffle: a handful at random (again, another handful)
    property string listenOrder: "lately"
    property int shuffleSeed: 0
    readonly property var listenAlbums: {
        if (root.online)
            return []
        Library.revision; Library.historyRevision
        const all = Library.albums()
        if (all.length === 0)
            return []
        const byKey = {}
        for (const a of all)
            byKey[a.key] = a
        if (listenOrder === "shuffle") {
            shuffleSeed
            const pool = all.slice()
            for (let i = pool.length - 1; i > 0; i--) {
                const j = Math.floor(Math.random() * (i + 1))
                const t = pool[i]; pool[i] = pool[j]; pool[j] = t
            }
            return pool.slice(0, 16)
        }
        const out = [], seen = {}
        for (const e of Library.recents()) {
            if (e.media !== "audio" || out.length >= 16)
                continue
            const key = Library.info(e.url).albumKey
            if (!key || seen[key])
                continue
            const a = byKey[key]
            if (!a)
                continue
            seen[key] = true
            out.push(a)
        }
        for (const a of all) {
            if (out.length >= 16)
                break
            if (!seen[a.key]) {
                seen[a.key] = true
                out.push(a)
            }
        }
        return out
    }
    // what came into your folders last (films, and shows by their latest episode)
    readonly property var newVideos: {
        if (root.online)
            return []
        Library.revision
        return Library.movies().slice().sort((a, b) => (b.added || 0) - (a.added || 0)).slice(0, 12)
    }
    readonly property var recents: {
        Library.historyRevision
        const on = root.online
        return Library.recents().filter(e => (e.kind === "stream") === on)
    }
    // the most recent video left halfway
    readonly property var resume: {
        for (const e of recents) {
            if (e.kind !== (root.online ? "stream" : "video"))
                continue
            if (e.duration > 0 && e.position > 30 && e.position / e.duration < 0.95)
                return e
        }
        return null
    }
    // films left halfway: the add-ons' and the library's (long videos)
    readonly property var films: {
        Library.historyRevision; Details.revision
        const out = []
        const listed = {}
        const hidden = Settings.continueHidden
        for (const p of (root.online ? Addons.continueWatching : [])) {
            // (seen to the credits: done)
            if (p.type !== "movie" || p.progress >= 0.92)
                continue
            if (p.url)
                listed[p.url] = true
            listed[String(p.name).toLowerCase()] = true
            out.push({ addon: true, title: p.name, picture: p.background || p.poster || root.filmArt(p.name, 0),
                       progress: p.progress, left: p.duration - p.position, item: p, when: p.updated || 0 })
        }
        // the library's, a torrent's or a link's: long videos that are not episodes
        for (const e of (root.online ? [] : recents)) {
            if (e.media !== "video" || e.show || listed[e.url] || (e.name && listed[String(e.name).toLowerCase()]))
                continue
            if (!(e.duration >= 2400 && e.position > 30 && e.position / e.duration < 0.95) || Library.isWatched(e.url))
                continue
            listed[e.url] = true
            if (hidden.indexOf(root.filmKey(e.url, e.duration - e.position)) >= 0)
                continue
            out.push({ addon: false, title: e.title, picture: root.filmArt(e.name, e.year) || Theme.thumbnail(e.url),
                       progress: e.position / e.duration, left: e.duration - e.position, url: e.url,
                       when: e.time ? e.time.getTime() : 0 })
        }
        return out.slice(0, 12)
    }
    // out of Continue Watching (a film of the library, a series' next
    // episode): until it is played further, or the next episode is another
    function filmKey(url, left) { return "film|" + url + "|" + Math.round(left / 60) }
    function hideFromContinue(key) {
        const list = Settings.continueHidden.filter(k => k !== key)
        list.push(key)
        // (the newest few hundred are enough)
        Settings.continueHidden = list.slice(-300)
    }
    // a film's backdrop (or poster) from the web, when known
    function filmArt(name, year) {
        Details.revision
        if (!name)
            return ""
        const d = Details.of("movie", name, year || 0)
        return d && d.background ? d.background : (d && d.poster ? d.poster : "")
    }
    // up next: your own series with episodes watched and the next one waiting
    readonly property var upNext: {
        Library.revision; Library.historyRevision; Details.revision
        const out = []
        if (root.online)
            return out
        const played = {}
        for (const e of recents)
            if (e.time)
                played[e.url] = Math.max(played[e.url] || 0, e.time.getTime())
        for (const m of Library.movies()) {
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
            out.push({ show: m.show, episode: next, title: d.title || next.title,
                       picture: d.thumbnail || (show && show.background) || Theme.thumbnail(next.url),
                       left: eps.length - last - 1, urls: eps.map(e => e.url), index: eps.indexOf(next),
                       when: eps.reduce((t, e) => Math.max(t, played[e.url] || 0), 0) })
        }
        return out.slice(0, 12)
    }
    // everything to go on with, in one row, the latest first: when it played
    // last, or when its new episode came out (an add-on's series: an episode
    // left halfway, or the next one; your own series' next episodes; the
    // films left halfway)
    readonly property var going: {
        const out = []
        // (one per series: its latest)
        const halfway = {}
        const on = root.online
        for (const p of (on ? Addons.continueWatching : []))
            if (p.type === "series" && p.progress < 0.92)
                halfway[p.metaId] = p
        const listed = {}
        for (const s of (on ? Addons.seriesUpdates : [])) {
            listed[s.metaId] = true
            // (halfway, unless one of its episodes played since)
            const h = halfway[s.metaId]
            const half = h && !((s.watched || 0) > (h.updated || 0) + 60000) ? h : null
            // (up to date: it comes back with its next episode)
            if (!s.next && !half)
                continue
            const out1 = s.next && s.next.fresh ? root.dateMs(s.next.released) : 0
            const seen = half ? (half.updated || 0) : (s.watched || 0)
            out.push({ k: "series", d: half ? Object.assign({}, s, { halfway: half }) : s,
                       when: Math.max(seen, out1), fresh: !half && out1 > seen, out: out1 })
        }
        // (halfway through one with nothing new to tell, up to date; not one
        // you stopped following)
        for (const id in halfway) {
            const p = halfway[id]
            if (!listed[id] && p.metaId && Addons.isFollowed(p.metaId))
                out.push({ k: "series", d: { metaId: p.metaId, addonUrl: p.addonUrl, name: p.name, poster: p.poster,
                                             background: p.background, toWatch: 0, halfway: p },
                           when: p.updated || 0 })
        }
        for (const d of upNext)
            out.push({ k: "next", d: d, when: d.when })
        for (const d of films)
            out.push({ k: "film", d: d, when: d.when })
        out.sort((a, b) => b.when - a.when)
        return oneOfEach(out)
    }
    // a series or a film watched from two add-ons is one here: the latest
    // played, with the other's picture when it has none
    function nameKey(n) { return String(n || "").toLowerCase().replace(/[\s\-–—_:;,.!?'"’“”()\[\]·~]+/g, "") }
    // (a series of an add-on: the same under its two names)
    function seriesKey(d) { return Addons.groups >= 0 && d.metaId ? nameKey(Addons.seriesGroup(d.metaId, d.name || d.show || "")) : nameKey(d.name || d.show) }
    function oneOfEach(list) {
        const at = {}, out = []
        for (const g of list) {
            const key = g.k === "film" ? "f|" + nameKey(g.d.title) : "s|" + seriesKey(g.d)
            if (key.length < 3 || g.k === "next" || at[key] === undefined) {
                if (key.length >= 3) at[key] = out.length
                out.push(g)
                continue
            }
            const kept = out[at[key]]
            if (kept.k === "series" && g.k === "series" && !kept.d.background && (g.d.background || !kept.d.poster))
                out[at[key]] = Object.assign({}, kept, { d: Object.assign({}, kept.d, { background: g.d.background || "", poster: kept.d.poster || g.d.poster || "" }) })
            else if (kept.k === "film" && !kept.d.picture && g.d.picture)
                out[at[key]] = Object.assign({}, kept, { d: Object.assign({}, kept.d, { picture: g.d.picture }) })
        }
        return out
    }
    // what each is, to tell the same twice
    function goingKey(g) {
        if (!g)
            return ""
        if (g.k === "series")
            return "s|" + g.d.metaId
        if (g.k === "next")
            return "n|" + g.d.show
        if (g.k === "film")
            return "f|" + (g.d.url || (g.d.item && (g.d.item.url || g.d.item.videoId)) || g.d.title)
        // (a stream of an add-on's series: that series)
        if (g.d.kind === "stream") {
            const p = Addons.playedFrom(g.d.url)
            if (p.type === "series" && p.metaId)
                return "s|" + p.metaId
        }
        return g.d.show ? "n|" + g.d.show : "f|" + g.d.url
    }
    // on the card's first ticket, what was left last: the row's latest, or
    // anything else that played later and was left halfway (a clip, a link)
    readonly property var hero: {
        const first = going.length > 0 ? going[0] : null
        if (!resume)
            return first
        const r = { k: "video", d: resume, when: resume.time ? resume.time.getTime() : 0 }
        if (!first || (goingKey(r) !== goingKey(first) && r.when > first.when))
            return r
        return first
    }
    // the row's chips: everything, the series, the films
    property string goingKind: "all"
    readonly property bool goingMixed: going.some(g => g.k === "film") && going.some(g => g.k !== "film")
    readonly property var goingShown: {
        const kind = goingMixed && !accordion ? goingKind : "all"
        const left = goingKey(hero)
        return going.filter(g => goingKey(g) !== left
                                 && (kind === "all" || (kind === "films") === (g.k === "film")))
    }
    // ms of an add-on's date ("2026-12-14", or with its time)
    function dateMs(text) {
        if (!text)
            return 0
        const t = Date.parse(String(text).length <= 10 ? text + "T12:00:00" : text)
        return isNaN(t) ? 0 : t
    }
    // when it was: "2 h ago", "Yesterday", "Tuesday", "3 Dec" (only the day:
    // "Today")
    function ago(ms, dayOnly) {
        if (!(ms > 0))
            return ""
        const d = new Date(ms)
        const today = new Date(); today.setHours(0, 0, 0, 0)
        const then = new Date(ms); then.setHours(0, 0, 0, 0)
        const days = Math.round((today - then) / 86400000)
        if (days <= 0) {
            if (dayOnly)
                return qsTr("Today")
            const mins = Math.floor((Date.now() - ms) / 60000)
            return mins < 1 ? qsTr("Just now") : mins < 60 ? qsTr("%n min ago", "", mins) : qsTr("%n h ago", "", Math.floor(mins / 60))
        }
        if (days === 1)
            return qsTr("Yesterday")
        if (days < 7)
            return Qt.locale().dayName(d.getDay(), Locale.LongFormat)
        return Qt.locale().toString(d, "d MMM")
    }
    // a card's tape: when (a new episode: the day it came out, and so)
    function tapeOf(g) {
        return g.fresh ? qsTr("%1 · new").arg(ago(g.out, true)) : ago(g.when)
    }
    // its color: a new episode pink, today's gold, the rest lilac
    function tapePal(g) {
        if (g.fresh)
            return Theme.sections.lists
        const today = new Date(); today.setHours(0, 0, 0, 0)
        return g.when >= today.getTime() ? Theme.sections.home : Theme.sections.music
    }
    // how much is left, on a stub: a word, the number, its unit
    function leftStub(seconds) {
        const m = Math.max(1, Math.round(seconds / 60))
        return m < 60 ? [qsTr("LEFT"), String(m), qsTr("MIN")]
                      : [qsTr("LEFT"), Math.floor(m / 60) + ":" + String(m % 60).padStart(2, "0"), qsTr("H")]
    }
    function leftText(seconds) {
        return seconds < 60 ? qsTr("Less than a minute left") : qsTr("%1 left").arg(Theme.formatDuration(seconds))
    }
    // an add-on series' episode, played
    function playEpisode(m, ep) {
        const se = qsTr("S%1 · E%2").arg(ep.season).arg(ep.episode)
        Addons.playBest({ type: "series", id: m.metaId, videoId: ep.videoId, name: m.name,
                          title: m.name + " · " + se + (ep.title ? " · " + ep.title : ""),
                          poster: m.poster, background: m.background, season: ep.season,
                          episode: ep.episode, episodeTitle: ep.title, addonUrl: m.addonUrl })
    }
    function halfwayEpisode(p) {
        return { videoId: p.videoId, season: p.season, episode: p.episode, title: p.episodeTitle }
    }
    function playFilm(m) {
        if (m.addon) {
            const p = m.item
            Addons.playBest({ type: "movie", id: p.metaId, videoId: p.videoId, name: p.name, title: p.name,
                              poster: p.poster, background: p.background, addonUrl: p.addonUrl })
        } else {
            Player.openUrl(m.url)
        }
    }
    // Discover: where it starts on the page (the rail's Discover comes here)
    property bool discoverFirst: false
    // (just past where its bar sticks: it arrives stuck, with its arrow up)
    readonly property var feed: feedLoader.item
    readonly property real discoverY: column.y + feedLoader.y - Theme.dp(24)
    function toTop() {
        const y = discoverFirst && feed ? Math.min(discoverY, Math.max(0, contentHeight - height)) : originY
        if (Math.abs(contentY - y) < 1 || (glide.running && glide.to === y))
            return
        if (moving)
            return
        if (visible && contentHeight > height) {
            glide.to = y
            glide.restart()
        } else {
            contentY = y
        }
    }
    NumberAnimation { id: glide; target: root; property: "contentY"; duration: 420; easing.type: Easing.OutCubic }
    // (the rail's and the card's bookmarks follow where it is)
    readonly property real lowestY: originY + Math.max(0, contentHeight - height)
    readonly property bool atDiscover: !!feed && lowestY - originY > Theme.dp(10) && contentY - originY > Theme.dp(4) && contentY >= Math.min(discoverY - height / 3, lowestY - 2)
    function tellWindow() { if (visible && Window.window && Window.window.homeAtDiscover !== undefined) Window.window.homeAtDiscover = atDiscover }
    onAtDiscoverChanged: tellWindow()
    onVisibleChanged: tellWindow()

    // on the card's second ticket, in turn: what is new this week on the
    // add-ons (those with a picture)
    readonly property var slides: {
        const out = []
        for (const m of (root.online ? Notices.newThisWeek : [])) {
            if (out.length >= (14))
                break
            if (m.background && Settings.discoverHidden.indexOf(m.addonUrl) < 0 && Addons.nsfwHidden.indexOf(m.addonUrl) < 0)
                out.push(m)
        }
        return out
    }
    // (a very wide window: what is new goes up beside what is being
    // read and what comes out, instead of at the top of Discover)
    readonly property bool veryWide: width >= Theme.dp(1720)
    // (few new ones, or none: the row goes on with some of the add-ons'
    // catalogs, others each day)
    readonly property bool weekAbove: (veryWide || accordion && slides.length <= 5) && online && weekList.length > 0
    readonly property var weekList: {
        if (!veryWide)
            return slides
        const have = {}
        for (const m of slides) have[nameKey(m.name)] = true
        for (const g of going) have[nameKey(g.d.name || g.d.title || g.d.show)] = true
        const out = slides.slice()
        for (const m of picks) {
            if (out.length >= 14) break
            const k = nameKey(m.name)
            if (have[k] || !m.poster && !m.background) continue
            have[k] = true
            out.push(m)
        }
        // (one with a wide picture stands first)
        const wide = slides.length > 0 ? 0 : out.findIndex(m => !!m.background)
        if (wide > 0)
            out.unshift(out.splice(wide, 1)[0])
        return out
    }
    property var picks: []
    property var _pickRequests: ({})
    readonly property bool wantsPicks: veryWide && online && visible && slides.length < 12
    readonly property var pickFrom: !wantsPicks ? [] : Addons.catalogs.filter(c => c.browsable && !c.reading && (c.type === "movie" || c.type === "series" || c.type === "anime")
                                                    && Settings.discoverHidden.indexOf(c.addonUrl) < 0 && Settings.catalogsHidden.indexOf(c.key) < 0
                                                    && Addons.nsfwHidden.indexOf(c.addonUrl) < 0).map(c => c.key).slice(0, 4)
    readonly property string pickKey: pickFrom.join("\n")
    onPickKeyChanged: pickLater.restart()
    Timer {
        id: pickLater
        interval: 700
        onTriggered: {
            const asked = {}
            root.picks = []
            for (const key of root.pickFrom) {
                const c = Addons.catalogs.find(x => x.key === key)
                asked[Addons.catalog(key, c && c.requiredGenre ? { genre: c.requiredGenre } : {})] = true
            }
            root._pickRequests = asked
        }
    }
    Connections {
        target: Addons
        enabled: root.wantsPicks
        function onCatalogReady(r, list, err) {
            if (!root._pickRequests[r])
                return
            // (a few of each, starting further on each day)
            const from = list.length > 12 ? (new Date().getDate() * 5) % (list.length - 8) : 0
            root.picks = root.picks.concat(list.slice(from, from + 8))
        }
    }
    property int slideIndex: 0
    readonly property int shown: slides.length > 0 ? Math.min(slideIndex, slides.length - 1) : -1
    readonly property var newItem: shown >= 0 ? slides[shown] : null
    function showSlide(i) {
        const n = slides.length
        if (n === 0)
            return
        slideIndex = ((i % n) + n) % n
        cycle = 0
    }
    // the next one in turn, unless the pointer is on the card: `cycle` goes
    // from 0 to 1 meanwhile (a line under the shown one's miniature)
    property real cycle: 0
    // (in steps: as an animation it had the whole window drawn again at the
    // screen's own pace for as long as the page was open)
    Timer {
        id: turnClock
        interval: 150
        repeat: true
        running: root.visible && root.slides.length > 1 && Qt.application.state === Qt.ApplicationActive && !cardHover.hovered
        onTriggered: {
            root.cycle = Math.min(1, root.cycle + interval / 9000)
            if (root.cycle >= 1)
                root.showSlide(root.slideIndex + 1)
        }
    }
    function addonName(url) {
        const a = Addons.installed.find(x => x.url === url)
        return a ? a.name : ""
    }
    function openItem(m) { root.navigateTo("addon|" + m.type + "|" + m.id + "|" + m.addonUrl) }

    readonly property var freshIds: {
        const o = {}
        for (const m of Notices.newThisWeek)
            o[m.type + "|" + m.id] = true
        return o
    }

    readonly property bool accordion: Theme.sober && !emptyLibrary
    readonly property string greeting: {
        const h = new Date().getHours()
        return h < 6 ? qsTr("Good night") : h < 13 ? qsTr("Good morning") : h < 20 ? qsTr("Good afternoon") : qsTr("Good evening")
    }

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: 0

        // (sober: no card; its pages, the ways in, and under them the
        // accordion at the top of the rows)
        RowLayout {
            visible: root.accordion
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(26)
            Layout.bottomMargin: Theme.dp(20)
            spacing: Theme.dp(6)
            NoteChip { text: qsTr("Overview"); selected: true; Accessible.role: Accessible.PageTab }
            NoteChip { text: qsTr("Recents"); Accessible.role: Accessible.PageTab; onClicked: root.navigateTo("recents") }
            Item { Layout.fillWidth: true }
            HomeGlance { page: root }
        }

        // the card: what is new this week across it, its picture; pinned on
        // it, what to go on with (nothing new: the greeting, the ticket beside
        // it; nothing at all: the greeting alone). As tall at any width: a
        // wider card shows more of the picture
        HeaderCard {
            id: homeCard
            visible: !root.accordion
            Layout.fillWidth: true
            section: "home"
            showPlus: false
            compact: true
            windowKind: "none"
            titleSize: Theme.dp(36)
            readonly property real ticketHeight: Theme.dp(134)
            // (the valley across it, what to go on with below)
            plain: Theme.sober && !root.emptyLibrary
            cardHeight: Theme.dp(178)
            eyebrow: ""
            title: root.emptyLibrary ? qsTr("Let’s Start with Yours") : root.greeting
            // (the player's: what there is of yours)
            subtitle: {
                if (root.emptyLibrary)
                    return qsTr("Aris looks in the folders you give it and sorts what it finds: music by album, videos and series by folder.")
                // (once there is something going: the day it is)
                if (root.online && (Addons.seriesUpdates.length > 0 || Reader.shelf.length > 0)) {
                    const day = Qt.locale().toString(new Date(), "dddd, d MMMM")
                    return day.charAt(0).toUpperCase() + day.slice(1)
                }
                if (root.online || Library.songCount + Library.videoCount === 0)
                    return qsTr("Videos, music, links and torrents. Or drop them anywhere.")
                const parts = []
                if (Library.songCount > 0)
                    parts.push(Theme.songs(Library.songCount))
                if (Library.videoCount > 0)
                    parts.push(Library.videoCount === 1 ? qsTr("1 video") : qsTr("%1 videos").arg(Library.videoCount))
                return qsTr("Your videos, your music, your folders: %1 in your library.").arg(parts.join(qsTr(" and ")))
            }
            // (something of yours, picked for you)
            PillButton {
                visible: !Theme.sober && !root.online && root.newVideos.length + root.listenAlbums.length > 1
                iconText: Icons.shuffle
                text: qsTr("Surprise me")
                onClicked: root.surprise()
            }
            HoverHandler { id: cardHover }
            aside: [
                // (nothing to go on with yet: where it will be)
                SoftRect {
                    visible: root.emptyLibrary
                    width: Math.min(Theme.dp(380), (homeCard.width - Theme.dp(78)) / 2)
                    height: Theme.dp(112)
                    radius: Theme.dp(16)
                    rotation: Theme.tilt(1.5)
                    antialiasing: true
                    color: Theme.alpha(Theme.notePaper, 0.12)
                    border.width: Theme.dp(2)
                    border.color: Theme.alpha(Theme.sections.home.fill, 0.45)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.dp(20)
                        anchors.rightMargin: Theme.dp(20)
                        spacing: Theme.dp(16)
                        Label {
                            Layout.preferredWidth: Theme.dp(70)
                            text: qsTr("Your first ticket").toUpperCase()
                            wrapMode: Text.Wrap
                            font.family: Theme.cineFamily
                            font.pixelSize: Theme.dp(12)
                            font.weight: Font.DemiBold
                            font.letterSpacing: Theme.dp(1.2)
                            color: Theme.sections.home.deep
                        }
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.dp(13.5)
                            color: Theme.ink
                            text: qsTr("What you start watching or listening to stays here, to go on with in one click.")
                        }
                    }
                }
            ]
        }

        // (everything under the valley, as photographs)
        Loader {
            active: !root.emptyLibrary
            visible: active
            Layout.fillWidth: true
            // (a very wide window: today's and what is being read, down its right)
            sourceComponent: RowLayout {
                spacing: Theme.dp(36)
                HomeRows {
                    id: homeRows
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    page: root
                    mediaMenu: menu
                    onGoingMenu: (entry, from, x, y) => { seriesMenu.entry = entry; seriesMenu.popupAt(from, x, y) }
                }
                Loader {
                    // (sober tells it in the card above)
                    active: root.veryWide && !Theme.sober
                    visible: active && item && item.any
                    Layout.preferredWidth: item && item.pair ? Theme.dp(664) : Theme.dp(380)
                    Layout.alignment: Qt.AlignTop
                    sourceComponent: HomeSide { page: root; tall: homeRows.implicitHeight }
                }
            }
        }

        // ---- nothing yet (the player's): three steps to fill it ----
        Label {
            visible: root.emptyLibrary
            Layout.topMargin: Theme.dp(10)
            text: qsTr("Three Steps to Fill It")
            font.family: Theme.displayFamily
            font.weight: Font.Bold
            font.pixelSize: Theme.dp(22)
            font.letterSpacing: -0.02 * Theme.dp(22)
        }
        GridLayout {
            visible: root.emptyLibrary
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(22)
            columns: width > Theme.dp(1000) ? 3 : 1
            columnSpacing: Theme.dp(22)
            rowSpacing: Theme.dp(26)
            StepTicket {
                number: "01"
                sec: Theme.sections.music
                glyph: Icons.topbar_music
                title: qsTr("Your Music")
                body: qsTr("Pick the folder where you keep your songs. The albums and their covers come from the files themselves.")
                actionText: qsTr("Add a Music Folder")
                tilt: -1
                onActivated: { const f = Platform.pickFolder(qsTr("Add a folder to %1").arg(Theme.appName)); if (f !== "") Settings.addFolder(f) }
            }
            StepTicket {
                number: "02"
                sec: Theme.sections.video
                glyph: Icons.topbar_video
                title: qsTr("Your Films and Series")
                body: qsTr("A folder with videos: Aris knows series by their names and sorts them by season.")
                actionText: qsTr("Add a Video Folder")
                tilt: 1
                onActivated: { const f = Platform.pickFolder(qsTr("Add a folder to %1").arg(Theme.appName)); if (f !== "") Settings.addFolder(f) }
            }
            StepTicket {
                number: "03"
                sec: Theme.sections.explore
                glyph: Icons.folder
                title: qsTr("On Your Network")
                body: qsTr("A NAS, or a computer with shared folders? Aris finds them on your home network.")
                actionText: qsTr("Look on the Network")
                tilt: -0.5
                onActivated: root.navigateTo("network")
            }
        }
        // a place to drop, or to pick, a file or a folder
        T.AbstractButton {
            id: dropZone
            visible: root.emptyLibrary
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(30)
            implicitHeight: Theme.dp(160)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: qsTr("Or drop a file or a folder here")
            onClicked: root.openFiles()
            background: SoftRect {
                radius: Theme.dp(24)
                color: Theme.alpha(Theme.ink, dropZone.hovered ? 0.05 : 0.02)
                border.width: Theme.dp(2.5)
                border.color: Theme.alpha(Theme.sections.music.deep, dropZone.hovered || dropZone.visualFocus ? 0.55 : 0.28)
            }
            contentItem: Item {
                RowLayout {
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width - Theme.dp(40))
                    spacing: Theme.dp(22)
                    SoftRect {
                        Layout.preferredWidth: Theme.dp(70)
                        Layout.preferredHeight: Theme.dp(70)
                        radius: Theme.dp(22)
                        color: Theme.alpha(Theme.sections.music.fill, 0.18)
                        IconLabel {
                            anchors.centerIn: parent
                            text: Icons.ic_fluent_arrow_download_24_regular
                            font.pixelSize: Theme.dp(28)
                            color: Theme.sections.music.deep
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(4)
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Or drop a file or a folder here")
                            font.pixelSize: Theme.dp(19)
                            font.weight: Font.Bold
                            wrapMode: Text.Wrap
                        }
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("It plays at once. Or click to pick one.")
                            font.pixelSize: Theme.dp(13.5)
                            color: Theme.inkSoft
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }






        Label {
            Layout.topMargin: Theme.dp(40)
            Layout.alignment: Qt.AlignHCenter
            visible: !root.emptyLibrary && root.recents.length === 0 && Settings.homeRecents && root.listenAlbums.length === 0 && root.newVideos.length === 0
            text: qsTr("What you play shows up here.")
            color: Theme.inkSoft
            font.pixelSize: Theme.dp(15)
        }

        // ---- Discover, below (online) ----
        Loader {
            id: feedLoader
            active: root.online
            visible: active
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(44)
            sourceComponent: DiscoverFeed {
                width: feedLoader.width
                view: root
                startY: column.y + feedLoader.y
                sideRoom: column.x
                onNavigateTo: (page) => root.navigateTo(page)
                onBackToTop: { root.discoverFirst = false; glide.to = root.originY; glide.restart() }
            }
        }
    }

    // the card's first ticket: what was left last
    function playHero() {
        const g = hero
        if (!g)
            return
        if (g.k === "film")
            playFilm(g.d)
        else if (g.k === "video")
            Player.openUrl(g.d.url)
        else if (g.k === "next")
            Player.openUrl(g.d.episode.url)
        else if (g.d.halfway)
            playEpisode(g.d, halfwayEpisode(g.d.halfway))
        else if (g.d.next)
            playEpisode(g.d, g.d.next)
    }
    // a video's own page: the add-on's film or series it played from, the
    // show of an episode of yours, a film of your folders; "" for a clip
    function videoPage(d) {
        if (!d)
            return ""
        if (d.kind === "stream") {
            Addons.continueWatching
            const p = Addons.playedFrom(d.url)
            return p.metaId && p.addonUrl ? "addon|" + (p.type || "movie") + "|" + p.metaId + "|" + p.addonUrl : ""
        }
        if (d.show)
            return "show|" + d.show
        return d.path && Library.info(d.url).title ? "film|" + d.url : ""
    }
    function filmPage(d) {
        if (!d)
            return ""
        if (d.addon)
            return "addon|movie|" + d.item.metaId + "|" + d.item.addonUrl
        return d.url && Library.info(d.url).title ? "film|" + d.url : ""
    }
    function openHero() {
        const g = hero
        if (!g)
            return
        if (g.k === "video" && videoPage(g.d))
            navigateTo(videoPage(g.d))
        else if (g.k === "film" && filmPage(g.d))
            navigateTo(filmPage(g.d))
        else if (g.k === "series")
            navigateTo("addon|series|" + g.d.metaId + "|" + g.d.addonUrl)
        else if (g.k === "next")
            navigateTo("show|" + g.d.show)
        else
            playHero()
    }


    MediaMenu { id: menu }

    // room around the rows of cards (their tilt, tape and stickers)
    // (room for the cards' shadows, which fall 28 px below them and 18 px
    // to the sides, tilted and grown a little under the pointer)
    readonly property real cardRoom: Theme.dp(40)

    // "Fri 24 Oct", "Tomorrow"…
    function dayName(released) {
        if (!released)
            return ""
        const d = new Date(released + "T12:00:00")
        const today = new Date()
        today.setHours(12, 0, 0, 0)
        const days = Math.round((d - today) / 86400000)
        if (days === 0) return qsTr("today")
        if (days === 1) return qsTr("tomorrow")
        if (days > 1 && days < 7) return Qt.locale().dayName(d.getDay(), Locale.LongFormat)
        return Qt.locale().toString(d, "d MMM")
    }

    // "SAT", "TODAY"…
    function dayShort(released) {
        if (!released)
            return ""
        const d = new Date(released + "T12:00:00")
        const today = new Date()
        today.setHours(12, 0, 0, 0)
        const days = Math.round((d - today) / 86400000)
        if (days === 0) return qsTr("TODAY")
        if (days > 0 && days < 7) return Qt.locale().dayName(d.getDay(), Locale.ShortFormat).toUpperCase()
        return Qt.locale().toString(d, "d MMM").toUpperCase()
    }





    GlassMenu {
        id: seriesMenu
        property var entry: null
        parent: root
        themed: true
        width: Theme.dp(220)
        // (a click opens its page: here, its next episode at once)
        GlassMenu.Entry {
            visible: !!seriesMenu.entry && !!seriesMenu.entry.halfway
            text: qsTr("Resume")
            onClicked: if (seriesMenu.entry && seriesMenu.entry.halfway) root.playEpisode(seriesMenu.entry, root.halfwayEpisode(seriesMenu.entry.halfway))
        }
        GlassMenu.Entry {
            visible: !!seriesMenu.entry && !seriesMenu.entry.halfway && !!seriesMenu.entry.next
            text: qsTr("Play the Next Episode")
            onClicked: if (seriesMenu.entry && seriesMenu.entry.next) root.playEpisode(seriesMenu.entry, seriesMenu.entry.next)
        }
        GlassMenu.Entry {
            text: qsTr("Stop Following")
            onClicked: if (seriesMenu.entry) Addons.unfollow(seriesMenu.entry.metaId)
        }
    }

    // back to the top, once well down
    BackToTop {
        view: root
        bottomMargin: Theme.dp(20)
    }

    // one step of an empty library: a ticket, its number on the stub
    component StepTicket: T.AbstractButton {
        id: step
        property string number
        property var sec
        property string glyph
        property string title
        property string body
        property string actionText
        property real tilt: 0
        signal activated()
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: Math.max(Theme.dp(190), stepColumn.implicitHeight + Theme.dp(40))
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: title + ". " + actionText
        rotation: Theme.tilt(tilt)
        antialiasing: true
        onClicked: step.activated()
        background: Item {
            Shade {
                target: stepPaper
                cornerRadius: stepPaper.radius
                color: Theme.shadowColor
                strength: 0.22
                spread: Theme.dp(16)
                offsetY: Theme.dp(8)
            }
            SoftRect {
                id: stepPaper
                anchors.fill: parent
                radius: Theme.dp(18)
                color: "#F6EFDC"
                clip: true
                border.width: step.visualFocus ? Theme.dp(2) : 0
                border.color: step.sec.deep
                Rectangle {
                    width: Theme.dp(84)
                    height: parent.height
                    color: step.sec.fill
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: Theme.dp(6)
                        IconLabel {
                            Layout.alignment: Qt.AlignHCenter
                            text: step.glyph
                            font.pixelSize: Theme.dp(22)
                            color: step.sec.onFill
                        }
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: step.number
                            font.family: Theme.cineFamily
                            font.pixelSize: Theme.dp(32)
                            font.weight: Font.Bold
                            color: step.sec.onFill
                        }
                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("Step").toUpperCase()
                            font.family: Theme.cineFamily
                            font.pixelSize: Theme.dp(10.5)
                            font.letterSpacing: Theme.dp(1.2)
                            color: step.sec.onFill
                        }
                    }
                }
            }
            // its tape
            Rectangle {
                x: parent.width / 2 - Theme.dp(30)
                y: -Theme.dp(8)
                width: Theme.dp(62)
                height: Theme.dp(17)
                radius: Theme.dp(3)
                rotation: step.tilt < 0 ? -3 : 3
                antialiasing: true
                color: Theme.alpha(step.sec.fill, 0.92)
            }
        }
        contentItem: Item {
            ColumnLayout {
                id: stepColumn
                x: Theme.dp(84) + Theme.dp(20)
                y: Theme.dp(20)
                width: parent.width - x - Theme.dp(20)
                height: parent.height - Theme.dp(40)
                spacing: Theme.dp(8)
                Label {
                    Layout.fillWidth: true
                    text: step.title
                    font.pixelSize: Theme.dp(17)
                    font.weight: Font.Bold
                    color: "#1B1622"
                    wrapMode: Text.Wrap
                }
                Label {
                    Layout.fillWidth: true
                    text: step.body
                    font.pixelSize: Theme.dp(13.5)
                    lineHeight: 1.12
                    color: Theme.alpha("#1B1622", 0.72)
                    wrapMode: Text.Wrap
                }
                Item { Layout.fillHeight: true }
                SoftRect {
                    implicitWidth: stepAction.implicitWidth + Theme.dp(30)
                    implicitHeight: Theme.dp(34)
                    radius: Theme.pill(height)
                    color: step.hovered ? Theme.alpha("#1B1622", 0.85) : "#1B1622"
                    Label {
                        id: stepAction
                        anchors.centerIn: parent
                        text: "+  " + step.actionText
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.Bold
                        color: "#F6EFDC"
                    }
                }
            }
        }
    }
}
