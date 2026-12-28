// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Movies & Shows — the films and series of the library, and beside its
// tile the add-ons kept as tabs of Video: one of them shown here is its
// catalogs (chips) and their posters, on a card of its own color
import QtQuick
import VISIV.Core

MediaGrid {
    id: root
    // what of it is kept when it is left, for the way back (SectionHost)
    readonly property var keep: ["filter", "current", "filters.kind", "filters.genre", "filters.years", "filters.order", "asked.sort", "asked.picks"]
    featureKey: inTab ? "tab|" + tab : "movies"
    signal navigateTo(string page)

    // ---- the library ----
    property int filter: 0   // all, movies, shows
    readonly property var all: { Library.revision; return Library.movies() }
    readonly property var libraryItems: filter === 0 ? all : all.filter(m => (m.kind === "show") === (filter === 2))

    // ---- an add-on's tab (its address; "" is the library) ----
    property string tab: ""
    readonly property var tabAddon: tab.length > 0 ? (Addons.tabs.find(a => a.url === tab) || null) : null
    readonly property bool inTab: tabAddon !== null
    // its new ones are seen once the tab has been on screen a moment
    Timer {
        interval: 2500
        running: root.visible && root.inTab
        onTriggered: Notices.sawDiscover(root.tabAddon.url)
    }
    readonly property var tint: inTab ? Theme.addonTint(tabAddon) : null
    // its catalogs one can browse
    readonly property var shelves: inTab ? Addons.catalogs.filter(c => c.browsable && !c.reading && c.addonUrl === tab) : []
    property int current: 0
    readonly property var shelf: shelves.length > 0 ? shelves[Math.min(current, shelves.length - 1)] : null
    readonly property string shelfKey: shelf ? shelf.key : ""
    property var shelfItems: []
    property bool loading: false
    property string error: ""
    property int request: 0

    // the filters (an add-on's genre is asked of it)
    function catalogExtra() {
        const g = filters.genre.length > 0 ? filters.genre : (shelf.requiredGenre || "")
        return asked.extra(g.length > 0 ? { genre: g } : {})
    }
    property bool _resetting: false
    Connections {
        target: filters
        function onGenreChanged() { if (!root._resetting && root.inTab) root.reload() }
    }

    function typeName(type) {
        return ({ movie: qsTr("Films"), series: qsTr("Series"), channel: qsTr("Channels"), tv: qsTr("TV"),
                  anime: qsTr("Anime"), other: qsTr("Other") })[type]
               || (type ? type.charAt(0).toUpperCase() + type.slice(1) : "")
    }
    function shelfName(s) {
        return shelves.filter(x => x.name === s.name).length > 1 ? s.name + " · " + typeName(s.type) : s.name
    }
    // the catalog's further pages, as its end comes into view
    property int fetched: 0
    property bool exhausted: true
    property int moreRequest: 0
    canLoadMore: inTab && !!(shelf && shelf.pageable) && !exhausted && !loading && shelfItems.length > 0
    // (and by hand, also once it seemed to have no more)
    offersMore: inTab && !!(shelf && shelf.pageable) && !loading && shelfItems.length > 0
    onLoadMore: {
        loadingMore = true
        const extra = catalogExtra()
        extra.skip = fetched
        moreRequest = Addons.catalog(shelf.key, extra)
    }
    function reload() {
        fetched = 0
        exhausted = true
        moreRequest = 0
        loadingMore = false
        if (!shelf) {
            shelfItems = []
            loading = false
            return
        }
        loading = true
        error = ""
        request = Addons.catalog(shelf.key, catalogExtra())
    }
    onShelfKeyChanged: {
        // (another catalog: its genre goes; the years and order stay)
        _resetting = true
        filters.genre = ""
        filters.kind = ""
        asked.reset()
        _resetting = false
        reload()
    }
    onTabChanged: {
        current = 0
        shelfItems = []
        reload()
    }
    // a tab taken away while shown: back to the library
    onTabAddonChanged: if (tab.length > 0 && !tabAddon) Qt.callLater(() => { if (root.tab.length > 0 && !root.tabAddon) root.navigateTo("movies") })
    Connections {
        target: Addons
        function onCatalogReady(r, list, err) {
            if (r === root.moreRequest) {
                root.loadingMore = false
                root.fetched += list.length
                const known = new Set(root.shelfItems.map(m => m.type + "|" + m.id))
                const fresh = list.filter(m => !known.has(m.type + "|" + m.id))
                if (fresh.length === 0) {
                    root.exhausted = true
                } else {
                    const y = root.contentY
                    root.shelfItems = root.shelfItems.concat(fresh)
                    root.contentY = y
                }
                return
            }
            if (r !== root.request)
                return
            root.loading = false
            root.error = err
            root.shelfItems = list
            root.fetched = list.length
            root.exhausted = list.length === 0
        }
    }

    sieve: inTab ? "|" + filters.yearsHere : "|"
    items: inTab ? filters.apply(shelfItems) : (arrange.group, arrange.groupOnly(filters.apply(libraryItems)))
    // the library's in groups (kept in Settings)
    groupOf: !inTab && Settings.moviesGroup.length > 0 ? (m) => arrange.groupName(m) : null
    // (the scroll bar: by the order; an add-on's catalog in its own order says nothing)
    readonly property bool _groupedHere: !inTab && Settings.moviesGroup.length > 0
    labelOf: {
        if (_groupedHere)
            return null
        switch (filters.orderHere) {
        case "newest": case "oldest": return (m) => m.year > 0 ? String(m.year) : ""
        case "added": return (m) => arrange.monthLabel(m)
        case "title": return null
        }
        return inTab ? (m) => "" : null
    }
    markOf: {
        if (_groupedHere)
            return null
        switch (filters.orderHere) {
        case "newest": case "oldest": return (m) => m.year > 0 ? String(m.year) : ""
        case "added": return (m) => arrange.yearAdded(m)
        case "title": return null
        }
        return inTab ? (m) => "" : null
    }
    aspect: inTab ? 2 / 3 : 16 / 9
    minTile: inTab ? Theme.dp(150) : Theme.dp(220)
    allowList: !inTab

    headerContent: LibraryTitle {
        title: root.inTab ? root.tabAddon.name : qsTr("Movies & Shows")
        tint: root.tint
        currentTab: root.inTab ? root.tab : ""
        featureKey: root.featureKey
        showScan: !root.inTab
        detail: {
            if (root.inTab) {
                const types = []
                for (const s of root.shelves)
                    if (types.indexOf(s.type) < 0)
                        types.push(s.type)
                return types.map(t => root.typeName(t)).join(" · ")
            }
            const shows = root.all.filter(m => m.kind === "show").length
            const movies = root.all.length - shows
            const parts = []
            if (movies > 0) parts.push(movies === 1 ? qsTr("1 movie") : qsTr("%1 movies").arg(movies))
            if (shows > 0) parts.push(shows === 1 ? qsTr("1 show") : qsTr("%1 shows").arg(shows))
            return parts.join(" · ")
        }
        // an add-on's catalogs: a few as chips, more in a menu (they filled
        // the card)
        readonly property bool catalogsInMenu: root.inTab && root.shelves.length > 3
        readonly property int shownShelf: Math.min(root.current, Math.max(0, root.shelves.length - 1))
        chips: root.inTab ? (catalogsInMenu ? [] : root.shelves.map(s => root.shelfName(s))) : [qsTr("All"), qsTr("Movies"), qsTr("Shows")]
        currentChip: root.inTab ? shownShelf : root.filter
        onChipClicked: (i) => { if (root.inTab) root.current = i; else root.filter = i }
        pageArt: root.inTab ? root.shelfItems.slice(0, 3).map(m => m.background || m.poster).filter(u => u) : null
        menus: catalogsInMenu ? [root.shelfName(root.shelves[shownShelf]), filters.offersAny ? filters.label : ""].concat(asked.menus.map(m => m.text))
               : root.inTab ? [filters.offersAny ? filters.label : ""].concat(asked.menus.map(m => m.text)) : [filters.label, arrange.label]
        readonly property int ownMenus: catalogsInMenu ? 2 : 1
        onMenuClicked: (i, chip) => root.inTab && i >= ownMenus ? asked.popup(i - ownMenus, chip)
                                    : (catalogsInMenu && i === 0 ? catalogMenu : (!root.inTab && i === 1 ? arrange : filters))
                                    .popupAt(chip, 0, chip.height + Theme.dp(6))
        plusDescription: qsTr("Add a tab or a folder")
        plus: () => tabsNote.open()
        onTabClicked: (key) => root.navigateTo(key ? "movies|" + key : "movies")
        onTabMenu: (key, tile, x, y) => {
            if (key.length === 0)
                return
            tabActions.key = key
            tabActions.popupAt(tile, x, y)
        }
    }

    titleOf: (m) => root.inTab ? m.name : m.title
    subtitleOf: (m) => root.inTab
                       ? [m.year, m.rating ? "★ " + m.rating : ""].filter(s => s).join(" · ")
                       : m.kind === "show"
                         ? (m.seasons > 1 ? qsTr("%1 seasons").arg(m.seasons) : qsTr("%1 episodes").arg(m.count))
                         : [m.year > 0 ? m.year : "", m.duration > 0 ? Theme.formatDuration(m.duration) : ""].filter(s => s).join(" · ")
    detailOf: (m) => root.inTab || m.kind === "show" ? "" : (m.duration > 0 ? Theme.formatDuration(m.duration) : "")
    // the library's: the backdrop from the web when known, else a frame
    function artOf(m) {
        Details.revision
        const d = Details.of(m.kind === "show" ? "series" : "movie", m.title, m.year || 0, m.seasonList || [])
        return d && d.background ? d.background : (d && d.poster ? d.poster : Theme.thumbnail(m.url))
    }
    imageOf: (m) => root.inTab ? m.poster : root.artOf(m)
    // the library's: watched, and NEW while just added and not yet watched
    function watchedOf_(m) {
        Library.historyRevision
        if (m.kind === "show") {
            const s = Library.show(m.show)
            for (const season of s.seasons) for (const e of season.episodes) if (!Library.isWatched(e.url)) return false
            return true
        }
        return Library.isWatched(m.url)
    }
    watchedOf: (m) => !root.inTab && root.watchedOf_(m)
    badgeOf: (m) => !root.inTab && m.added > 0 && Date.now() - m.added < 7 * 86400000 && !root.watchedOf_(m) ? qsTr("NEW") : ""
    glyphOf: (m) => root.inTab && m.type === "series" ? Icons.tv : Icons.topbar_video
    showPlayOf: (m) => !root.inTab && m.kind !== "show"
    emptyGlyph: root.inTab ? Icons.topbar_discover : Icons.topbar_video
    emptyText: root.inTab && root.loadingMore ? "" : (root.inTab && asked.active && !root.loading && root.error.length === 0) || filters.active && (root.inTab ? root.shelfItems : root.libraryItems).length > 0 ? qsTr("Nothing here with those filters.")
               : root.inTab
               ? (root.loading ? "" : root.error.length > 0 ? root.error
                  : root.shelves.length === 0 ? qsTr("“%1” has no catalogs to browse.").arg(root.tabAddon.name)
                                              : qsTr("Nothing in this catalog."))
               : Settings.folders.length === 0 ? qsTr("Add the folders with your videos in Folders. Films and series appear here.")
                                               : (Library.scanning ? "" : qsTr("No movies or shows yet. Videos longer than 40 minutes and episodes named like “Show S01E02” appear here."))
    // your films and shows: several at once (a show: all its episodes)
    pickVideos: true
    urlsOf: root.inTab ? null : (m) => {
        if (m.kind !== "show")
            return [m.url]
        const urls = []
        for (const season of Library.show(m.show).seasons) for (const e of season.episodes) urls.push(e.url)
        return urls
    }
    onActivated: (m) => {
        if (root.inTab)
            root.navigateTo("vaddon|" + m.type + "|" + m.id + "|" + m.addonUrl)
        else if (m.kind === "show")
            root.navigateTo("show|" + m.show)
        else
            root.navigateTo("film|" + m.url)
    }
    onContextRequested: (m, tile, x, y) => {
        if (root.inTab)
            return
        if (m.kind === "show") {
            const s = Library.show(m.show)
            const urls = []
            for (const season of s.seasons) for (const e of season.episodes) urls.push(e.url)
            menu.show(tile, x, y, { urls: urls, video: true, details: { kind: "series", title: m.title, year: m.year, seasons: m.seasonList } })
        } else {
            menu.show(tile, x, y, { urls: [m.url], path: m.path, video: true, details: { kind: "movie", title: m.title, year: m.year } })
        }
    }

    MediaMenu { id: menu }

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

    // the "+": an add-on as a tab, or a folder
    VideoTabsNote {
        id: tabsNote
        onShowTab: (url) => root.navigateTo("movies|" + url)
    }

    // genre, years, order (an add-on's genre is asked of it)
    // the add-on's catalogs, when there are many
    GlassMenu {
        id: catalogMenu
        parent: root
        themed: true
        width: Theme.dp(300)
        Repeater {
            model: root.inTab ? root.shelves : []
            delegate: GlassMenu.Entry {
                required property var modelData
                required property int index
                text: root.shelfName(modelData)
                checked: index === Math.min(root.current, Math.max(0, root.shelves.length - 1))
                onClicked: root.current = index
            }
        }
    }

    ArrangeMenu {
        id: arrange
        parent: root
        groups: [{ value: "", text: qsTr("None") }, { value: "kind", text: qsTr("Movies and Shows") }, { value: "year", text: qsTr("Year") },
                 { value: "folder", text: qsTr("Folder") }, { value: "month", text: qsTr("Month Added") }]
        group: Settings.moviesGroup
        onGroupPicked: (v) => Settings.moviesGroup = v
    }

    // what an add-on's catalog is asked for besides: its orders and its own filters
    CatalogFilters {
        id: asked
        catalog: root.inTab ? root.shelf : null
        withGenre: root.inTab && !!root.shelf && !!root.shelf.genreCustom
        onChanged: if (root.inTab) root.reload()
    }

    FilterMenu {
        id: filters
        parent: root
        items: root.inTab ? root.shelfItems : root.all
        genreChoices: root.inTab ? (root.shelf && !asked.withGenre ? (root.shelf.genres || []) : []) : null
        genreAsked: root.inTab
        orderAsked: asked.sorts.length > 0
        yearsAsked: root.inTab && !!root.shelf && !!root.shelf.years
        requiredGenre: root.inTab && root.shelf ? (root.shelf.requiredGenre || "") : ""
        hasAdded: !root.inTab
        offerKinds: false
    }
}
