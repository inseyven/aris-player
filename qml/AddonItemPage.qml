// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a film or a series from an add-on — a film's page (FilmSheet: its
// poster, its ticket, its clapperboard, its versions, trailers and credits);
// a series' card, what it is about, its seasons and episodes
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

ListView {
    id: root
    // what of it is kept when it is left, for the way back (SectionHost)
    readonly property var keep: ["season", "part"]
    // "<type>|<id>|<the add-on it came from>"
    property string key
    property real bottomInset: 0
    signal navigateTo(string page)

    readonly property string type: key.split("|")[0] || ""
    readonly property string itemId: key.split("|")[1] || ""
    readonly property string addonUrl: key.split("|").slice(2).join("|")
    readonly property bool isSeries: type === "series" || (meta.videos || []).length > 1
    // a film: its own page; a series: the same page, its episodes under it
    readonly property bool isFilm: !isSeries && type !== "tv" && type !== "channel"
    readonly property bool seriesSheet: isSeries && type !== "tv" && type !== "channel"
    // opened from a tab of Video: printed on that tab's note
    property bool inTab: false
    readonly property var tabAddon: inTab ? (Addons.tabs.find(a => a.url === addonUrl) || null) : null
    readonly property var pal: !inTab ? Theme.sections.explore : tabAddon ? Theme.addonTint(tabAddon) : Theme.sections.video

    property var meta: ({})
    property bool loading: false
    property string error: ""
    property int request: 0
    property int season: 1
    readonly property var seasons: meta.seasons || []
    readonly property var seasonEpisodes: (meta.videos || []).filter(v => v.season === season)
    // a long season (anime) in parts: 1–50, 51–100…
    readonly property int partSize: seasonEpisodes.length > 500 ? 100 : 50
    readonly property int parts: Math.ceil(seasonEpisodes.length / partSize)
    property int part: 0
    readonly property var episodes: parts > 1 ? seasonEpisodes.slice(part * partSize, (part + 1) * partSize) : seasonEpisodes
    onSeasonChanged: part = partOf(nextEpisode())
    function partOf(v) {
        if (!v || v.season !== season)
            return 0
        const i = seasonEpisodes.findIndex(x => x.id === v.id)
        return i < 0 ? 0 : Math.floor(i / partSize)
    }
    // squares or a list: the library's switch (Settings), here beside the seasons
    readonly property bool gridMode: Settings.gridView
    readonly property real content: width - 2 * Theme.pageMargin
    readonly property real stillWidth: Theme.dp(232)
    readonly property real gridGap: Theme.dp(22)
    readonly property int columns: Math.max(1, Math.floor((content + gridGap) / (stillWidth + gridGap)))
    // (the stills stretched to the line's end)
    readonly property real cellWidth: (content - gridGap * (columns - 1)) / columns
    // "Up next" only once something of it was seen (not on a series never begun)
    readonly property bool anySeen: { progressRevision; return (meta.videos || []).some(v => { const p = Addons.progressOf(v.id); return !!p.watched || (p.position || 0) > 30 }) }
    // the grid: rows of episodes
    readonly property var gridRows: {
        const rows = []
        for (let i = 0; i < episodes.length; i += columns)
            rows.push(episodes.slice(i, i + columns))
        return rows
    }
    // re-read when something plays to its end or stops
    property int progressRevision: 0
    Connections { target: Addons; function onProgressChanged() { root.progressRevision++ } }

    onKeyChanged: load()
    function load() {
        // (read from the key itself: the properties made from it may not
        // have caught up yet when this runs)
        const parts = key.split("|")
        meta = ({})
        error = ""
        if ((parts[1] || "").length === 0)
            return
        loading = true
        request = Addons.meta(parts[0], parts[1], parts.slice(2).join("|"))
    }
    Connections {
        target: Addons
        function onMetaReady(r, m, err) {
            if (r !== root.request)
                return
            root.loading = false
            root.error = err
            root.meta = m
            // the season of the episode left halfway, or the first
            const left = Addons.continueWatching.find(c => c.metaId === root.itemId)
            const all = m.seasons || []
            root.season = left && all.indexOf(left.season) >= 0 ? left.season : (all.length > 0 ? all[0] : 1)
            root.part = root.partOf(root.nextEpisode())
            root.settle()
            // a film: its versions, asked at once (its page shows them)
            root.streams = []
            root.streamsDone = false
            if (root.isFilm && err.length === 0 && m.name !== undefined)
                root.streamsRequest = Addons.streams(root.type, root.itemFor(null).videoId)
        }
        function onStreamsReady(r, list, finished) {
            if (r !== root.streamsRequest)
                return
            root.streams = list
            root.streamsDone = finished
        }
    }
    // a film's links (its versions)
    property var streams: []
    property bool streamsDone: true
    property int streamsRequest: -1
    readonly property var playable: streams.filter(s => s.kind !== "external")

    // what to play: the film, or an episode
    function itemFor(video) {
        const base = { type: type, id: itemId, name: meta.name || "", poster: meta.poster || "",
                       background: meta.background || "", addonUrl: addonUrl }
        if (!video)
            return Object.assign(base, { videoId: (meta.videos || []).length === 1 ? meta.videos[0].id : itemId, title: meta.name || "" })
        const line = qsTr("S%1 · E%2").arg(video.season).arg(video.episode)
        return Object.assign(base, { videoId: video.id, season: video.season, episode: video.episode,
                                     episodeTitle: video.title || "", title: (meta.name || "") + " · " + line + (video.title ? " · " + video.title : "") })
    }
    // the series' next: the episode left halfway, else the first not seen
    function nextEpisode() {
        progressRevision
        const all = meta.videos || []
        const left = Addons.continueWatching.find(c => c.metaId === itemId)
        if (left) {
            const v = all.find(x => x.id === left.videoId)
            if (v) return v
        }
        return all.find(v => !Addons.progressOf(v.id).watched) || all[0] || null
    }
    readonly property var progress: { progressRevision; return isSeries ? ({}) : Addons.progressOf(itemFor(null).videoId) }
    // downloaded to watch offline (or coming): the film's; an episode's, by its id
    readonly property var filmOffline: { Downloads.revision; return isFilm && !box ? Downloads.stateOf(itemFor(null).videoId) : ({}) }
    function offlineOf(videoId) { Downloads.revision; return Downloads.stateOf(videoId) }
    // a version's download button: "download" (none downloaded yet, and this
    // one can be), the state when it is this one, else none
    // (what of it the versions show: changes as it is downloaded, not with
    // every byte, so that the tickets are not made again each second)
    readonly property string filmOfflineKey: [filmOffline.state || "", filmOffline.link || "", filmOffline.infoHash || ""].join("\n")
    function versionOffline(s) {
        const k = filmOfflineKey.split("\n")
        const d = { state: k[0], link: k[1], infoHash: k[2] }
        if (!d.state)
            return Downloads.canDownload(s) ? "download" : ""
        const same = (s.url && s.url === d.link) || (!!s.infoHash && s.infoHash.toLowerCase() === d.infoHash)
        if (!same)
            return ""
        return d.state === "done" ? "done" : d.state === "failed" ? "failed" : d.state === "paused" ? "paused" : "coming"
    }
    // out already (not one still to come out)
    function isOut(v) { return !v.released || String(v.released).slice(0, 10) <= Qt.formatDate(new Date(), "yyyy-MM-dd") }

    // ---- a film sold here (ARIS Estrenos): its box office, what one has of it ----
    readonly property var box: isFilm && meta.boxOffice ? meta.boxOffice : null
    readonly property var own: { Estrenos.revision; return box ? Estrenos.ownership(addonUrl, itemId) : ({ owned: false }) }
    readonly property bool canWatch: !!box && (own.state === "ready" || (box.offers || []).some(o => o.kind === "free"))
    // the offer the poster's ticket buys: the first on sale
    readonly property var mainOffer: box ? ((box.offers || []).find(o => o.kind !== "free" && o.onSale) || null) : null
    // the tip chosen (cents), added to the next ticket
    property int tip: 0
    function money(cents, brief) { return Estrenos.money(cents, box ? box.currency : "EUR", !!brief) }
    function dayText(ms) { return new Date(ms).toLocaleDateString(Qt.locale(Language.current), "ddd d MMM") }
    function timeText(ms) { return new Date(ms).toLocaleTimeString(Qt.locale(Language.current), Locale.ShortFormat) }
    function stubDate(ms) {
        const d = new Date(ms), l = Qt.locale(Language.current)
        return l.dayName(d.getDay(), Locale.ShortFormat).replace(".", "").toUpperCase() + "\n" + d.getDate()
    }
    function offerTicket(o) {
        const mine = own.owned && own.offer === o.kind && own.state !== "expired"
        const yours = mine ? [qsTr("Yours")] : []
        const blue = Theme.sections.settings
        if (o.kind === "premiere")
            return { date: o.showtime || 0, stub: "★", paper: true, kicker: qsTr("Premiere ticket"),
                     title: (o.showtime ? qsTr("%1 showing").arg(timeText(o.showtime)) : qsTr("Premiere")) + " · " + money(o.amount),
                     meta: o.until ? (o.together ? qsTr("Everyone starts together · until %1").arg(dayText(o.until) + " " + timeText(o.until))
                                                 : qsTr("Watch it until %1").arg(dayText(o.until) + " " + timeText(o.until)))
                                   : (o.together ? qsTr("Everyone starts together") : ""),
                     chips: yours }
        if (o.kind === "rental")
            return { stub: qsTr("%1 H").arg(o.hours || 48), pal: blue, title: qsTr("Rent · %1").arg(money(o.amount)),
                     meta: qsTr("%1 hours from when you press play").arg(o.hours || 48),
                     chips: !o.onSale && o.from ? [qsTr("From %1").arg(dayText(o.from))] : yours }
        if (o.kind === "purchase")
            return { stub: "∞", pal: blue, title: qsTr("Buy · %1").arg(money(o.amount)),
                     meta: qsTr("Yours to watch whenever you like"),
                     chips: !o.onSale && o.from ? [qsTr("From %1").arg(dayText(o.from))] : yours }
        return { stub: "▶", title: qsTr("Free to watch"), meta: box.seller || "", chips: [] }
    }
    function buy(o) { Estrenos.buy(addonUrl, itemId, o.id, tip, itemFor(null)) }
    function playOwned() { Estrenos.play(addonUrl, itemId, itemFor(null)) }

    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // the header grows as the details come in: a view at its top stays there
    // (only then: while one scrolls, nothing pulls the page back)
    property real _top: 0
    property bool _settling: false
    function settle() { _settling = true; settleTimer.restart() }
    Timer { id: settleTimer; interval: 1200; onTriggered: root._settling = false }
    onOriginYChanged: {
        if (_settling && contentY <= _top + 2)
            contentY = originY
        _top = originY
    }
    model: !isSeries ? [] : (gridMode ? gridRows : episodes)
    delegate: gridMode ? gridRowDelegate : episodeDelegate
    spacing: gridMode ? Theme.dp(26) : Theme.dp(6)
    // a little more per turn of the wheel than the default
    flickDeceleration: Theme.dp(2400)
    maximumFlickVelocity: Theme.dp(5200)

    header: isFilm ? filmHeader : listHeader

    // ---- a film's page ----
    Component {
        id: filmHeader
        Item {
            width: root.width
            height: sheet.implicitHeight + Theme.dp(64)
            readonly property bool resuming: (root.progress.position || 0) > 30 && !root.progress.watched
            FilmSheet {
                id: sheet
                x: Theme.pageMargin
                y: Theme.dp(36)
                width: root.width - 2 * Theme.pageMargin
                pal: root.pal
                loading: root.loading
                error: root.error
                title: root.meta.name || ""
                poster: root.meta.poster || ""
                kicker: [(root.meta.genres || [])[0], root.meta.year, root.tabAddon ? root.tabAddon.name : ""].filter(s => s).join(" · ")
                tagline: root.meta.tagline || ""
                year: String(root.meta.year || root.meta.releaseInfo || "")
                description: root.meta.description || ""
                slate: root.meta.name !== undefined ? sheet.slateOf(root.meta) : []
                playText: {
                    if (!root.box)
                        return parent.resuming ? qsTr("Resume") : qsTr("Play")
                    if (root.canWatch)
                        return parent.resuming ? qsTr("Resume") : qsTr("Play")
                    if (root.own.state === "not_yet")
                        return qsTr("Your ticket")
                    const o = root.mainOffer
                    if (!o)
                        return qsTr("Coming soon")
                    return o.kind === "premiere" ? qsTr("Buy a ticket") : o.kind === "rental" ? qsTr("Rent") : qsTr("Buy")
                }
                playDetail: {
                    const p = root.progress
                    if (root.box && !root.canWatch) {
                        if (root.own.state === "not_yet")
                            return qsTr("Plays from %1 · %2").arg(root.dayText(root.own.validFrom)).arg(root.timeText(root.own.validFrom))
                        const o = root.mainOffer
                        if (!o)
                            return root.own.state === "expired" ? qsTr("Your ticket has ended") : ""
                        const t = root.offerTicket(o)
                        return root.money(o.amount) + " · " + t.meta
                    }
                    if (root.box && root.own.owned && root.own.offer === "rental") {
                        if (!root.own.started)
                            return qsTr("%1 hours from when you press play").arg(root.own.hours || 48)
                        if (root.own.validUntil > 0)
                            return qsTr("%1 left").arg(Theme.formatDuration(Math.max(0, (root.own.validUntil - Date.now()) / 1000)))
                    }
                    if (parent.resuming && p.duration > 0)
                        return qsTr("%1 left").arg(Theme.formatDuration(p.duration - p.position))
                    const length = sheet.runtimeText(root.meta.runtime)
                    return length ? qsTr("From the start · %1").arg(length) : ""
                }
                playStub: {
                    if (!root.box) {
                        // (downloaded: the version that plays, the one here)
                        const here = root.filmOfflineKey.startsWith("done\n")
                                     ? root.playable.find(s => root.versionOffline(s) === "done") : null
                        return sheet.stubOf(here || root.playable[0])
                    }
                    const o = root.canWatch ? null : root.mainOffer
                    if (root.own.state === "not_yet")
                        return root.stubDate(root.own.validFrom)
                    if (!o)
                        return root.own.owned && root.own.offer === "rental" ? qsTr("%1 H").arg(root.own.hours || 48) : ""
                    return o.kind === "premiere" && o.showtime ? root.stubDate(o.showtime) : root.offerTicket(o).stub
                }
                progress: parent.resuming && (!root.box || root.canWatch) ? (root.progress.progress || 0) : -1
                canPlay: root.meta.name !== undefined && (!root.box || root.canWatch || root.own.state === "not_yet" || !!root.mainOffer)
                onPlay: {
                    if (!root.box)
                        Addons.playBest(root.itemFor(null))
                    else if (root.canWatch || root.own.state === "not_yet")
                        root.playOwned()
                    else if (root.mainOffer)
                        root.buy(root.mainOffer)
                }
                // (downloading it to watch offline: not one sold by its box
                // office, which plays from its seller only)
                actions: {
                    if (root.meta.name === undefined)
                        return []
                    const watched = { key: "watched", text: root.progress.watched ? qsTr("Mark as Unwatched") : qsTr("Mark as Watched"),
                                      glyph: root.progress.watched ? Icons.close : Icons.check }
                    if (root.box)
                        return root.canWatch ? [watched] : []
                    const out = [{ key: "sources", text: qsTr("Sources"), glyph: Icons.list }]
                    // (not when none of its links can be: only streams)
                    if (!root.filmOffline.state && (!root.streamsDone || root.streams.some(s => Downloads.canDownload(s))))
                        out.push({ key: "download", text: qsTr("Download"), glyph: Icons.ic_fluent_arrow_download_24_regular })
                    out.push(watched)
                    return out
                }
                onAction: (i) => {
                    const key = (actions[i] || {}).key
                    if (key === "sources")
                        sourcesNote.openFor(root.itemFor(null))
                    else if (key === "download")
                        Downloads.add(root.itemFor(null))
                    else
                        Addons.setWatched(root.itemFor(null), !root.progress.watched)
                }
                offline: root.box ? null : root.filmOffline
                onOfflineMenu: (from, x, y) => downloadMenu.openFor(root.itemFor(null), from, x, y)
                // (on a big window, beside it all: more of them; a film on
                // one shows as many as fit its column, Sources last)
                readonly property int versionCount: sheet.cinema ? 16 : sheet.ultra ? 8 : 4
                versionsTitle: root.box ? qsTr("Box office") : qsTr("Versions")
                versionsNote: !root.box ? ""
                              : root.box.test ? qsTr("Sold by %1 · a test checkout, no real money").arg(root.box.seller)
                              : root.box.platform ? qsTr("Sold by %1 · checkout by %2").arg(root.box.seller).arg(root.box.platform)
                              : qsTr("Sold by %1").arg(root.box.seller)
                versionsFoot: root.box ? boxOfficeFoot : null
                versions: root.box ? (root.box.offers || []).map(o => root.offerTicket(o))
                                   : root.playable.slice(0, versionCount).map(s => Object.assign(sheet.versionOf(s), { offline: root.versionOffline(s) }))
                versionsLoading: !root.box && !root.streamsDone && root.playable.length === 0
                versionsTotal: root.box ? (root.box.offers || []).length : root.streams.length
                whereNote: root.streams.length === 1 ? qsTr("1 link") : root.streams.length > 1 ? qsTr("%1 links").arg(root.streams.length) : ""
                moreVersions: !root.box && root.streams.length > (sheet.cinema ? 0 : versionCount) ? qsTr("All Sources (%1)").arg(root.streams.length) : ""
                onVersion: (i) => {
                    if (!root.box) {
                        Addons.play(root.playable[i], root.itemFor(null))
                        return
                    }
                    const o = root.box.offers[i]
                    if (o.kind === "free" || (root.own.owned && root.own.offer === o.kind && root.own.state !== "expired"))
                        root.playOwned()
                    else
                        root.buy(o)
                }
                onAllVersions: sourcesNote.openFor(root.itemFor(null))
                // a version downloaded: this one; already one of them: its menu
                onVersionOffline: (i, from) => {
                    if (!root.filmOffline.state)
                        Downloads.addWith(root.playable[i], root.itemFor(null))
                    else
                        downloadMenu.openFor(root.itemFor(null), from, 0, from.height + Theme.dp(4))
                }
                trailers: (root.meta.trailers || []).map(t => ({ title: t.title || qsTr("Trailer"), subtitle: "YouTube", image: t.image }))
                onTrailer: (i) => Hosts.openPage("https://www.youtube.com/watch?v=" + root.meta.trailers[i].ytId)
                credits: sheet.creditsOf(root.meta.credits, root.meta.cast, root.meta.director, root.meta.writer)
                people: sheet.peopleOf(root.meta)
                onPerson: (name) => root.navigateTo("person|" + name)
                onOpenPage: (page) => root.navigateTo(page)
            }
        }
    }

    // the box office's foot: a tip, a code bought elsewhere, how one pays
    Component {
        id: boxOfficeFoot
        ColumnLayout {
            id: foot
            spacing: Theme.dp(12)
            readonly property var tips: root.box && root.box.tips ? root.box.tips : null
            readonly property bool freeFilm: !!root.box && (root.box.offers || []).some(o => o.kind === "free")
            SoftRect {
                visible: !!foot.tips && (foot.tips.suggested || []).length > 0
                Layout.fillWidth: true
                implicitHeight: tipColumn.implicitHeight + Theme.dp(28)
                radius: Theme.dp(16)
                color: Theme.alpha(root.pal.soft, Theme.dark ? 0.9 : 1)
                ColumnLayout {
                    id: tipColumn
                    x: Theme.dp(16)
                    y: Theme.dp(14)
                    width: parent.width - Theme.dp(32)
                    spacing: Theme.dp(10)
                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Add a tip for %1").arg(root.box ? root.box.seller : "")
                            elide: Text.ElideRight
                            font.pixelSize: Theme.dp(15)
                            font.weight: Font.Bold
                            color: Theme.ink
                        }
                        Label {
                            text: foot.freeFilm ? "" : qsTr("Paid with your ticket")
                            font.pixelSize: Theme.dp(13)
                            color: Theme.inkSoft
                        }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: Theme.dp(8)
                        Repeater {
                            model: foot.tips ? foot.tips.suggested : []
                            delegate: PillButton {
                                required property var modelData
                                implicitHeight: Theme.dp(34)
                                text: root.money(modelData, true)
                                accent: root.tip === modelData
                                onClicked: root.tip = root.tip === modelData ? 0 : modelData
                            }
                        }
                        PillButton {
                            visible: foot.freeFilm && root.tip > 0
                            implicitHeight: Theme.dp(34)
                            iconText: Icons.favorite_filled
                            text: qsTr("Send %1").arg(root.money(root.tip, true))
                            onClicked: Estrenos.buy(root.addonUrl, root.itemId, "tip", root.tip, root.itemFor(null))
                        }
                    }
                }
            }
            SoftRect {
                Layout.fillWidth: true
                implicitHeight: codeRow.implicitHeight + Theme.dp(22)
                radius: Theme.dp(16)
                color: "transparent"
                border.width: Math.max(1, Theme.dp(1.5))
                border.color: Theme.alpha(Theme.ink, 0.18)
                RowLayout {
                    id: codeRow
                    x: Theme.dp(16)
                    y: Theme.dp(11)
                    width: parent.width - Theme.dp(28)
                    spacing: Theme.dp(10)
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Bought it on another device?")
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(14)
                        color: Theme.inkSoft
                    }
                    PillButton {
                        implicitHeight: Theme.dp(34)
                        text: qsTr("Enter your code")
                        onClicked: Estrenos.askCode(root.addonUrl)
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(10)
                Label {
                    Layout.fillWidth: true
                    text: qsTr("You pay the seller in your browser and come straight back. Aris never sees your card.")
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(13)
                    lineHeight: 1.2
                    color: Theme.inkSoft
                }
                T.AbstractButton {
                    id: recoverLink
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    implicitWidth: implicitContentWidth
                    implicitHeight: implicitContentHeight
                    onClicked: Estrenos.askRecover(root.addonUrl)
                    contentItem: Label {
                        text: qsTr("Recover my purchases")
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.Bold
                        font.underline: recoverLink.hovered || recoverLink.visualFocus
                        color: root.pal.deep
                    }
                }
            }
        }
    }

    // ---- a series' (and a channel's) card ----
    Component {
        id: listHeader
        ColumnLayout {
            x: Theme.pageMargin
            width: root.width - 2 * Theme.pageMargin
            spacing: Theme.dp(16)

            Item { Layout.preferredHeight: Theme.dp(10) }
            // a series: a film's page, its next episode on the ticket
            FilmSheet {
                id: seriesTop
                visible: root.seriesSheet
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(16)
                Layout.bottomMargin: Theme.dp(18)
                showBottom: false
                readonly property var next: { root.progressRevision; return root.nextEpisode() }
                readonly property var nextProgress: { root.progressRevision; return next ? Addons.progressOf(next.id) : ({}) }
                readonly property bool resuming: (nextProgress.position || 0) > 30 && !nextProgress.watched
                readonly property bool started: { root.progressRevision; return (root.meta.videos || []).some(v => !!Addons.progressOf(v.id).watched) }
                pal: root.pal
                loading: root.loading
                error: root.error
                title: root.meta.name || ""
                poster: root.meta.poster || ""
                kicker: [(root.meta.genres || [])[0], root.meta.year, root.tabAddon ? root.tabAddon.name : ""].filter(s => s).join(" · ")
                tagline: root.meta.tagline || ""
                description: root.meta.description || ""
                slate: root.meta.name === undefined ? []
                       : seriesTop.slateOf({ director: root.meta.director, year: root.meta.year, runtime: root.meta.runtime,
                                             seasons: root.seasons.filter(x => x > 0).length, episodes: (root.meta.videos || []).length,
                                             language: root.meta.language, ageRating: root.meta.ageRating,
                                             rating: root.meta.rating, country: root.meta.country })
                playText: resuming ? qsTr("Resume") : started ? qsTr("Continue") : qsTr("Play")
                playDetail: {
                    if (!next)
                        return ""
                    if (resuming && nextProgress.duration > 0)
                        return qsTr("%1 left").arg(Theme.formatDuration(nextProgress.duration - nextProgress.position))
                    return [qsTr("S%1 · E%2").arg(next.season).arg(next.episode), next.title].filter(x => x).join(" · ")
                }
                // (the episode on the stub)
                playStub: next ? qsTr("S%1 · E%2").arg(next.season).arg(next.episode).replace(" · ", "\n") : ""
                progress: resuming ? (nextProgress.progress || 0) : -1
                canPlay: root.meta.name !== undefined && !!next
                onPlay: Addons.playBest(root.itemFor(next))
                actions: root.meta.name === undefined || !next ? [] : [{ text: qsTr("Sources"), glyph: Icons.list }]
                onAction: sourcesNote.openFor(root.itemFor(next))
                // (that episode's sources, on a note beside it)
                readonly property bool asks: !ultra && root.seriesSheet && !!next && root.isOut(next)
                readonly property string askedFor: asks ? next.id : ""
                onAskedForChanged: Qt.callLater(ask)
                function ask() {
                    root.streams = []
                    root.streamsDone = askedFor === ""
                    root.streamsRequest = askedFor === "" ? -1 : Addons.streams(root.type, askedFor)
                }
                whereNote: next ? qsTr("Episode %1").arg(next.episode) + (root.streams.length > 1 ? " · " + qsTr("%1 links").arg(root.streams.length) : "") : ""
                versions: asks ? root.playable.slice(0, 4).map(s => seriesTop.versionOf(s)) : []
                versionsLoading: asks && !root.streamsDone && root.playable.length === 0
                versionsTotal: asks ? root.streams.length : 0
                onVersion: (i) => Addons.play(root.playable[i], root.itemFor(next))
                onAllVersions: sourcesNote.openFor(root.itemFor(next))
                year: String(root.meta.year || root.meta.releaseInfo || "")
                // its next episode, large, and the ones after it (a big window)
                readonly property string today: new Date().toISOString().slice(0, 10)
                readonly property int nextAt: next ? (root.meta.videos || []).findIndex(v => v.id === next.id) : -1
                upNext: !next ? null : ({
                    image: next.thumbnail || "",
                    title: qsTr("S%1 · E%2").arg(next.season).arg(next.episode) + (next.title ? " · " + next.title : ""),
                    detail: [next.released,
                             resuming && nextProgress.duration > 0 ? qsTr("%1 left").arg(Theme.formatDuration(nextProgress.duration - nextProgress.position)) : ""]
                            .filter(s => s).join(" · "),
                    overview: next.overview || "",
                    progress: resuming ? (nextProgress.progress || 0) : -1
                })
                onUpNextPlay: Addons.playBest(root.itemFor(next))
                after: nextAt < 0 ? [] : (root.meta.videos || []).slice(nextAt + 1, nextAt + 13).map(v => ({
                    image: v.thumbnail || "",
                    // (another season's: said)
                    title: (v.season !== next.season ? qsTr("S%1 · E%2").arg(v.season).arg(v.episode) : qsTr("E%1").arg(v.episode))
                           + (v.title ? " · " + v.title : ""),
                    detail: v.released || "",
                    soon: !!v.released && v.released > today
                }))
                onAfterPlay: (i) => Addons.playBest(root.itemFor((root.meta.videos || [])[nextAt + 1 + i]))
                trailers: (root.meta.trailers || []).map(t => ({ title: t.title || qsTr("Trailer"), subtitle: "YouTube", image: t.image }))
                onTrailer: (i) => Hosts.openPage("https://www.youtube.com/watch?v=" + root.meta.trailers[i].ytId)
                credits: seriesTop.creditsOf(root.meta.credits, root.meta.cast, [], root.meta.writer)
                onPerson: (name) => root.navigateTo("person|" + name)
                onOpenPage: (page) => root.navigateTo(page)
            }
            CollectionHeader {
                visible: !root.seriesSheet
                Layout.fillWidth: true
                tint: root.inTab ? root.pal : null
                tileLogo: root.tabAddon ? root.tabAddon.logo : ""
                kind: root.type === "tv" ? qsTr("TV channel") : root.type === "channel" ? qsTr("Channel")
                      : root.isSeries ? qsTr("Series") : qsTr("Film")
                title: root.meta.name || (root.loading ? "" : root.error)
                subtitle: (root.meta.genres || []).slice(0, 3).join(" · ")
                subtitleLink: false
                meta: [root.meta.year, root.meta.runtime, root.meta.rating ? "★ " + root.meta.rating : "",
                       root.isSeries && root.seasons.length > 0 ? (root.seasons.length === 1 ? qsTr("1 season") : qsTr("%1 seasons").arg(root.seasons.filter(s => s > 0).length)) : ""]
                      .filter(s => s).join(" · ")
                cover: root.meta.poster || ""
                glyph: root.isSeries || root.type === "tv" ? Icons.tv : Icons.topbar_video
                canPlay: root.meta.name !== undefined
                playText: {
                    if (root.isSeries) {
                        const n = root.nextEpisode()
                        return n ? qsTr("Play S%1 · E%2").arg(n.season).arg(n.episode) : qsTr("Play")
                    }
                    return (root.progress.position || 0) > 30 && !root.progress.watched ? qsTr("Resume") : qsTr("Play")
                }
                shuffleText: qsTr("Sources")
                shuffleGlyph: Icons.list
                onPlay: Addons.playBest(root.itemFor(root.isSeries ? root.nextEpisode() : null))
                onShuffle: sourcesNote.openFor(root.itemFor(root.isSeries ? root.nextEpisode() : null))
            }
            LoadingDots {
                visible: root.loading && !root.seriesSheet
                running: visible
                color: root.pal.deep
                Layout.alignment: Qt.AlignHCenter
            }
            Label {
                visible: text.length > 0 && !root.seriesSheet
                Layout.fillWidth: true
                Layout.maximumWidth: Theme.dp(760)
                text: root.meta.description || ""
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(15)
                lineHeight: 1.15
                color: Theme.ink
            }
            Label {
                visible: text.length > 0 && !root.seriesSheet
                Layout.fillWidth: true
                text: [(root.meta.director || []).length > 0 ? qsTr("Directed by %1").arg(root.meta.director.join(", ")) : "",
                       (root.meta.cast || []).length > 0 ? qsTr("With %1").arg(root.meta.cast.slice(0, 5).join(", ")) : ""]
                      .filter(s => s).join("  ·  ")
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(13)
                color: Theme.inkSoft
            }

            // a series: its seasons, its parts, and squares or a list
            RowLayout {
                visible: root.isSeries && root.seasonEpisodes.length > 0
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(6)
                spacing: Theme.dp(12)
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.dp(8)
                    Repeater {
                        model: root.seasons.length > 1 ? root.seasons : []
                        delegate: Chip {
                            pal: root.pal
                            required property int modelData
                            text: modelData === 0 ? qsTr("Specials") : qsTr("Season %1").arg(modelData)
                            selected: root.season === modelData
                            onClicked: root.season = modelData
                        }
                    }
                    Label {
                        visible: root.seasons.length <= 1
                        text: root.seasonEpisodes.length === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(root.seasonEpisodes.length)
                        font.pixelSize: Theme.fontTitle2
                        font.weight: Font.Bold
                    }
                }
                // the season (what is out of it) seen, or not, at once
                PillButton {
                    id: seasonMark
                    Layout.alignment: Qt.AlignTop
                    readonly property var out: {
                        const today = Qt.formatDate(new Date(), "yyyy-MM-dd")
                        return root.seasonEpisodes.filter(v => !v.released || String(v.released).slice(0, 10) <= today)
                    }
                    readonly property bool allSeen: { root.progressRevision; return out.length > 0 && out.every(v => !!Addons.progressOf(v.id).watched) }
                    visible: out.length > 0
                    iconText: allSeen ? Icons.close : Icons.check
                    text: root.seasons.length > 1 ? (allSeen ? qsTr("Mark Season Unwatched") : qsTr("Mark Season Watched"))
                                                  : (allSeen ? qsTr("Mark All Unwatched") : qsTr("Mark All Watched"))
                    onClicked: Addons.setWatchedAll(out.map(v => root.itemFor(v)), !allSeen)
                }
                // the season (what is out of it) downloaded to watch offline:
                // the rest of it at once; all of it here (or coming), how much
                PillButton {
                    id: seasonOffline
                    Layout.alignment: Qt.AlignTop
                    readonly property var out: seasonMark.out
                    readonly property var count: { Downloads.revision; return Downloads.countOf(out.map(v => v.id)) }
                    readonly property bool all: out.length > 0 && count.ready + count.coming >= out.length
                    readonly property bool allReady: out.length > 0 && count.ready >= out.length
                    visible: out.length > 0
                    iconText: allReady ? Icons.check : Icons.ic_fluent_arrow_download_24_regular
                    text: allReady ? (root.seasons.length > 1 ? qsTr("Season Offline") : qsTr("All Offline"))
                          : all ? qsTr("Downloading · %1 of %2").arg(count.ready).arg(out.length)
                          : count.ready + count.coming > 0 ? qsTr("Download the Rest (%1)").arg(out.length - count.ready - count.coming)
                          : root.seasons.length > 1 ? qsTr("Download Season") : qsTr("Download All")
                    onClicked: {
                        if (all)
                            root.navigateTo("downloads")
                        else
                            Downloads.addAll(out.filter(v => { const st = root.offlineOf(v.id).state; return !st || st === "failed" })
                                               .map(v => root.itemFor(v)))
                    }
                }
                // grid or list: a pill, the chosen one a circle in it
                SoftRect {
                    Layout.alignment: Qt.AlignTop
                    implicitWidth: viewRow.implicitWidth + Theme.dp(6)
                    implicitHeight: Theme.dp(36)
                    radius: Theme.pill(height)
                    color: Theme.field
                    Row {
                        id: viewRow
                        anchors.centerIn: parent
                        ToolButton {
                            size: Theme.dp(30); radius: size / 2
                            iconText: Icons.list; iconSize: Theme.dp(16)
                            iconColor: checked ? Theme.text : Theme.secondary
                            checked: !Settings.gridView
                            description: qsTr("List")
                            onClicked: Settings.gridView = false
                        }
                        ToolButton {
                            size: Theme.dp(30); radius: size / 2
                            iconText: Icons.grid; iconSize: Theme.dp(16)
                            iconColor: checked ? Theme.text : Theme.secondary
                            checked: Settings.gridView
                            description: qsTr("Stills")
                            onClicked: Settings.gridView = true
                        }
                    }
                }
            }
            Flow {
                visible: root.isSeries && root.parts > 1
                Layout.fillWidth: true
                spacing: Theme.dp(6)
                Repeater {
                    model: root.parts
                    delegate: Chip {
                            pal: root.pal
                        required property int index
                        small: true
                        readonly property var first: root.seasonEpisodes[index * root.partSize]
                        readonly property var last: root.seasonEpisodes[Math.min(root.seasonEpisodes.length, (index + 1) * root.partSize) - 1]
                        text: (first ? first.episode : "") + "–" + (last ? last.episode : "")
                        selected: root.part === index
                        onClicked: root.part = index
                    }
                }
            }
            Item { Layout.preferredHeight: Theme.dp(2) }
        }
    }

    component Chip: T.AbstractButton {
        id: chip
        property bool selected: false
        property bool small: false
        property var pal: Theme.sections.explore
        implicitWidth: chipLabel.implicitWidth + (small ? Theme.dp(20) : Theme.dp(28))
        implicitHeight: small ? Theme.dp(28) : Theme.dp(34)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        background: SoftRect {
            radius: Theme.pill(height)
            color: chip.selected ? chip.pal.deep
                   : Theme.alpha(chip.pal.fill, chip.hovered ? 0.55 : 0.32)
            border.width: chip.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.ink
        }
        contentItem: Label {
            id: chipLabel
            text: chip.text
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: chip.small ? Theme.dp(12.5) : Theme.dp(14)
            font.weight: Font.DemiBold
            color: chip.selected ? chip.pal.card : chip.pal.deep
        }
    }

    // an episode's still with how far it was seen
    component Still: Item {
        id: still
        property var video
        property var p: ({})
        property var pal: Theme.sections.explore
        SoftRect {
            anchors.fill: parent
            radius: Theme.dp(14)
            color: still.pal.card
            IconLabel {
                anchors.centerIn: parent
                visible: stillImage.status !== Image.Ready
                text: Icons.topbar_video
                font.pixelSize: Theme.dp(22)
                color: Theme.alpha(still.pal.deep, 0.6)
            }
        }
        RoundedImage {
            id: stillImage
            anchors.fill: parent
            source: still.video ? still.video.thumbnail : ""
            radius: Theme.dp(14)
            fillMode: Image.PreserveAspectCrop
            decodeSize: Qt.size(480, 270)
            visible: status === Image.Ready
        }
        Rectangle {
            visible: (still.p.progress || 0) > 0.02 || !!still.p.watched
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.dp(8)
            height: Theme.dp(4)
            radius: height / 2
            color: Theme.alpha(Theme.cream, 0.4)
            SoftRect {
                width: parent.width * Math.min(1, still.p.watched ? 1 : (still.p.progress || 0))
                height: parent.height
                radius: parent.radius
                color: Theme.cream
            }
        }
    }

    // an episode: its still, how far, what happens in it (the row sits in a
    // full-width slot: ListView places its delegates at x = 0, Qt 6.5+)
    Component {
        id: episodeDelegate
        Item {
            id: slot
            required property var modelData
            required property int index
            width: ListView.view ? ListView.view.width : 0
            height: row.height
            T.AbstractButton {
                id: row
                readonly property var video: slot.modelData
                readonly property var p: { root.progressRevision; return Addons.progressOf(video.id) }
                readonly property var offline: root.offlineOf(video.id)
                x: Theme.pageMargin - Theme.dp(10)
                width: Math.min(root.content + Theme.dp(20), Theme.dp(1180))
                height: Theme.dp(100)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: video.title
                onClicked: Addons.playBest(root.itemFor(video))
                // (a MouseArea: the right button kept from the button, which would also "click")
                MouseArea {
                    anchors.fill: parent
                    z: 10
                    acceptedButtons: Qt.RightButton
                    onClicked: (mouse) => episodeMenu.openFor(root.itemFor(row.video), row, mouse.x, mouse.y)
                }
                background: SoftRect {
                    radius: Theme.dp(20)
                    color: row.hovered ? Theme.alpha(root.pal.fill, 0.28) : "transparent"
                    border.width: row.visualFocus ? Theme.dp(2) : 0
                    border.color: root.pal.deep
                }
                contentItem: RowLayout {
                    spacing: Theme.dp(16)
                    Still {
                        pal: root.pal
                        Layout.leftMargin: Theme.dp(10)
                        Layout.preferredWidth: Theme.dp(144)
                        Layout.preferredHeight: Theme.dp(81)
                        video: row.video
                        p: row.p
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(3)
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("E%1").arg(row.video.episode) + (row.video.title ? " · " + row.video.title : "")
                            font.pixelSize: Theme.dp(15)
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: text.length > 0
                            text: row.video.overview
                            font.pixelSize: Theme.dp(13)
                            color: Theme.inkSoft
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        Label {
                            visible: text.length > 0
                            text: [row.video.released, row.p.watched ? qsTr("Seen") : ""].filter(s => s).join(" · ")
                            font.pixelSize: Theme.dp(12)
                            color: Theme.inkSoft
                        }
                    }
                    // downloaded to watch offline (or coming); else, out
                    // already, download it
                    OfflineBadge {
                        id: rowOffline
                        visible: !!row.offline.state
                        pal: root.pal
                        onPicture: false
                        download: row.offline
                        onMenu: (x, y) => downloadMenu.openFor(root.itemFor(row.video), rowOffline, x, y)
                    }
                    ToolButton {
                        visible: !row.offline.state && root.isOut(row.video)
                        size: Theme.dp(36)
                        radius: size / 2
                        iconText: Icons.ic_fluent_arrow_download_24_regular
                        iconSize: Theme.dp(16)
                        iconColor: root.pal.deep
                        description: qsTr("Download")
                        onClicked: Downloads.add(root.itemFor(row.video))
                    }
                    ToolButton {
                        Layout.rightMargin: Theme.dp(6)
                        size: Theme.dp(36)
                        radius: size / 2
                        iconText: Icons.list
                        iconSize: Theme.dp(16)
                        iconColor: root.pal.deep
                        description: qsTr("Sources")
                        onClicked: sourcesNote.openFor(root.itemFor(row.video))
                    }
                }
            }
        }
    }

    // the stills: a row of the grid
    Component {
        id: gridRowDelegate
        Item {
            id: gridSlot
            required property var modelData
            required property int index
            width: ListView.view ? ListView.view.width : 0
            height: tiles.height
            Row {
                id: tiles
                x: Theme.pageMargin
                spacing: root.gridGap
                Repeater {
                    model: gridSlot.modelData
                    delegate: EpisodeStill {
                        id: tile
                        required property var modelData
                        required property int index
                        readonly property var p: { root.progressRevision; return Addons.progressOf(modelData.id) }
                        width: root.cellWidth
                        pal: root.pal
                        place: gridSlot.index * root.columns + index
                        image: modelData.thumbnail || ""
                        title: qsTr("E%1").arg(modelData.episode) + (modelData.title ? " · " + modelData.title : "")
                        detail: [modelData.released,
                                 p.watched ? qsTr("Seen")
                                           : (p.position || 0) > 30 && p.duration > 0 ? qsTr("%1 left").arg(Theme.formatDuration(p.duration - p.position)) : ""]
                                .filter(s => s).join(" · ")
                        progress: p.progress || 0
                        watched: !!p.watched
                        upNext: { const n = root.nextEpisode(); return root.anySeen && !!n && n.id === modelData.id }
                        sourcesButton: true
                        offline: root.offlineOf(modelData.id)
                        downloadButton: root.isOut(modelData)
                        onClicked: Addons.playBest(root.itemFor(modelData))
                        onSources: sourcesNote.openFor(root.itemFor(modelData))
                        onDownload: Downloads.add(root.itemFor(modelData))
                        onOfflineMenu: (from, x, y) => downloadMenu.openFor(root.itemFor(tile.modelData), from, x, y)
                        onContextMenu: (x, y) => episodeMenu.openFor(root.itemFor(tile.modelData), tile, x, y)
                    }
                }
            }
        }
    }

    // a series' foot: its trailers, its cast and crew (after its episodes)
    footer: Item {
        width: root.width
        height: (seriesTail.there ? seriesTail.implicitHeight + Theme.dp(64) : 0) + root.bottomInset + Theme.dp(28) + land.room
        FilmSheet {
            id: seriesTail
            readonly property bool there: root.seriesSheet && (trailers.length > 0 || credits.length > 0 || people.length > 0)
            visible: there
            x: Theme.pageMargin
            y: Theme.dp(64)
            width: root.width - 2 * Theme.pageMargin
            showTop: false
            pal: root.pal
            // (what the sheet at the top could not show: on a big window its
            // trailers are there, and its end titles too when they fit)
            readonly property var allCredits: seriesTail.creditsOf(root.meta.credits, root.meta.cast, [], root.meta.writer)
            readonly property var head: seriesTail.plan(width, !!root.nextEpisode(), allCredits.length)
            trailers: head.ultra ? [] : (root.meta.trailers || []).map(t => ({ title: t.title || qsTr("Trailer"), subtitle: "YouTube", image: t.image }))
            onTrailer: (i) => Hosts.openPage("https://www.youtube.com/watch?v=" + root.meta.trailers[i].ytId)
            credits: head.creditsBeside ? [] : allCredits
            people: seriesTail.peopleOf(root.meta)
            onPerson: (name) => root.navigateTo("person|" + name)
            onOpenPage: (page) => root.navigateTo(page)
        }
    }

    SourcesNote { id: sourcesNote; sec: root.pal }
    DownloadMenu { id: downloadMenu; parent: root; onOpenPage: root.navigateTo("downloads") }

    // an episode's: play it, or put it in the queue
    GlassMenu {
        id: episodeMenu
        themed: true
        width: Theme.dp(220)
        property var item: null
        // what was seen of it (seen; or left halfway, which can be undone too)
        readonly property var p: { root.progressRevision; return episodeMenu.item ? Addons.progressOf(episodeMenu.item.videoId) : ({}) }
        function openFor(item, from, x, y) { episodeMenu.item = item; popupAt(from, x, y) }
        GlassMenu.Entry { text: qsTr("Play"); onClicked: Addons.playBest(episodeMenu.item) }
        GlassMenu.Entry { text: qsTr("Play Next"); onClicked: Addons.queueBest(episodeMenu.item, true) }
        GlassMenu.Entry { text: qsTr("Add to Queue"); onClicked: Addons.queueBest(episodeMenu.item, false) }
        GlassMenu.Separator { }
        GlassMenu.Entry {
            visible: !episodeMenu.p.watched
            text: qsTr("Mark as Watched")
            onClicked: Addons.setWatched(episodeMenu.item, true)
        }
        // this one and every one before it (the specials aside)
        readonly property var upTo: {
            const it = episodeMenu.item
            if (!it || !(it.episode > 0))
                return []
            const before = (v) => v.season > 0 && (v.season < it.season || (v.season === it.season && v.episode <= it.episode))
            return (root.meta.videos || []).filter(v => before(v) || v.id === it.videoId)
        }
        GlassMenu.Entry {
            visible: episodeMenu.upTo.length > 1
            text: qsTr("Mark Watched Up to Here")
            onClicked: Addons.setWatchedAll(episodeMenu.upTo.map(v => root.itemFor(v)), true)
        }
        GlassMenu.Entry {
            visible: !!episodeMenu.p.watched || (episodeMenu.p.position || 0) > 0
            text: qsTr("Mark as Unwatched")
            onClicked: Addons.setWatched(episodeMenu.item, false)
        }
        GlassMenu.Entry { text: qsTr("Sources…"); onClicked: sourcesNote.openFor(episodeMenu.item) }
        // downloaded to watch offline: download it; else, what can be done with it
        readonly property var offline: { Downloads.revision; return episodeMenu.item ? Downloads.stateOf(episodeMenu.item.videoId) : ({}) }
        GlassMenu.Separator { }
        GlassMenu.Entry {
            visible: !episodeMenu.offline.state
            text: qsTr("Download")
            onClicked: Downloads.add(episodeMenu.item)
        }
        GlassMenu.Entry {
            visible: episodeMenu.offline.state === "downloading" || episodeMenu.offline.state === "queued" || episodeMenu.offline.state === "looking"
            text: qsTr("Pause Download")
            onClicked: Downloads.pause(episodeMenu.item.videoId)
        }
        GlassMenu.Entry {
            visible: episodeMenu.offline.state === "paused"
            text: qsTr("Resume Download")
            onClicked: Downloads.resume(episodeMenu.item.videoId)
        }
        GlassMenu.Entry {
            visible: episodeMenu.offline.state === "failed"
            text: qsTr("Try Again")
            onClicked: Downloads.retry(episodeMenu.item.videoId)
        }
        GlassMenu.Entry {
            visible: !!episodeMenu.offline.state
            text: episodeMenu.offline.state === "done" || episodeMenu.offline.state === "failed" ? qsTr("Remove Download") : qsTr("Cancel Download")
            onClicked: Downloads.remove(episodeMenu.item.videoId)
        }
    }

    // back to the top, once well down
    ValleyFoot { id: land; view: root }
    BackToTop {
        view: root
        bottomMargin: Theme.dp(20)
    }
}
