// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: one catalog of the add-ons (or Newest) in full: Discover's See all
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

MediaGrid {
    id: root
    // what of it is kept when it is left, for the way back (SectionHost)
    readonly property var keep: ["addonFilter", "pick", "filters.kind", "filters.genre", "filters.years", "filters.order", "asked.sort", "asked.picks"]
    featureKey: "discover"
    signal navigateTo(string page)

    // the add-on whose catalogs are shown ("" all of them)
    property string addonFilter: ""
    // (only films and series: an add-on of manga or comics is Read's)
    readonly property var catalogAddons: Addons.installed.filter(a => a.enabled && a.hasCatalogs && Addons.nsfwHidden.indexOf(a.url) < 0
                                                                 && Addons.catalogs.some(c => c.addonUrl === a.url && !c.reading))
    readonly property var filterAddon: addonFilter.length > 0 ? (catalogAddons.find(a => a.url === addonFilter) || null) : null
    // (taken away or turned off meanwhile: all of them again)
    onFilterAddonChanged: if (addonFilter.length > 0 && !filterAddon) addonFilter = ""
    // the catalogs one can browse (some are only for searching)
    readonly property var shelves: Addons.catalogs.filter(c => c.browsable && !c.reading && Addons.nsfwHidden.indexOf(c.addonUrl) < 0 && (!filterAddon || c.addonUrl === addonFilter))
    // "Newest", first: the newest of all those catalogs together
    readonly property bool hasNewest: shelves.length > 1
    // what is shown: "newest", or a catalog's key ("" the first catalog);
    // `key` is the page's ("discover|<key>": See all of one of Discover's rows)
    property string key: ""
    property string pick: key
    onKeyChanged: pick = key
    readonly property bool newest: hasNewest && pick === "newest"
    readonly property var shelf: newest || shelves.length === 0 ? null
                                 : (shelves.find(s => s.key === pick) || shelves[0])
    readonly property string viewKey: newest ? "newest|" + addonFilter : (shelf ? shelf.key : "")
    readonly property string viewName: newest ? (filterAddon ? qsTr("Newest · %1").arg(filterAddon.name) : qsTr("Newest"))
                                              : (shelf ? shelfName(shelf) : "")
    property bool loading: false
    property string error: ""
    property int request: 0

    // ---- what came (catalog pages, or Newest), and the filters over it ----
    property var raw: []
    items: filters.apply(raw)
    sieve: filters.kind + "|" + filters.yearsHere
    function catalogExtra() {
        const g = filters.genre.length > 0 ? filters.genre : (shelf.requiredGenre || "")
        return asked.extra(g.length > 0 ? { genre: g } : {})
    }
    property bool _resetting: false
    // (a catalog's genre is asked of its add-on; Newest's are only filtered)
    Connections {
        target: filters
        function onGenreChanged() { if (!root._resetting && !root.newest) root.reload() }
    }

    // links-only add-ons play what an add-on with catalogs lists
    readonly property string noCatalogsText: {
        const links = Addons.installed.filter(a => a.enabled && a.linksOnly).map(a => "“" + a.name + "”")
        if (links.length > 0 && links.length === Addons.installed.filter(a => a.enabled).length)
            return qsTr("%1 gives links to play, not films and series to browse. Add an add-on with catalogs and details of films and series next to it: you browse and search with that one, and the links come from both.").arg(links.join(", "))
        return qsTr("Your add-ons have no catalogs to browse: search for something instead.")
    }
    function typeName(type) {
        return ({ movie: qsTr("Films"), series: qsTr("Series"), channel: qsTr("Channels"), tv: qsTr("TV"),
                  anime: qsTr("Anime"), other: qsTr("Other") })[type]
               || (type ? type.charAt(0).toUpperCase() + type.slice(1) : "")
    }
    // "Popular · Films" (the add-on's name too when two have the same)
    function shelfName(s) {
        const same = shelves.filter(x => x.name === s.name && x.type === s.type).length > 1
        return s.name + " · " + typeName(s.type) + (same ? " · " + s.addon : "")
    }
    // a catalog's further pages, as its end comes into view
    property int fetched: 0         // what its pages brought so far
    property bool exhausted: true
    property int moreRequest: 0
    canLoadMore: !newest && !!(shelf && shelf.pageable) && !exhausted && !loading && raw.length > 0
    // (and by hand, also once it seemed to have no more)
    offersMore: !newest && !!(shelf && shelf.pageable) && !loading && raw.length > 0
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
        if (newest) {
            loading = true
            error = ""
            request = Addons.latest(addonFilter)
            return
        }
        if (!shelf) {
            raw = []
            loading = false
            return
        }
        loading = true
        error = ""
        request = Addons.catalog(shelf.key, catalogExtra())
    }
    onViewKeyChanged: {
        // (another catalog: its genre and kind go; the years and order stay)
        _resetting = true
        filters.genre = ""
        filters.kind = ""
        asked.reset()
        _resetting = false
        reload()
    }
    Component.onCompleted: reload()
    Connections {
        target: Addons
        function onCatalogReady(r, list, err) {
            if (r === root.moreRequest) {
                root.loadingMore = false
                root.fetched += list.length
                // (the same ones again: an add-on that does not page after all)
                const known = new Set(root.raw.map(m => m.type + "|" + m.id))
                const fresh = list.filter(m => !known.has(m.type + "|" + m.id))
                if (fresh.length === 0) {
                    root.exhausted = true
                } else {
                    const y = root.contentY
                    root.raw = root.raw.concat(fresh)
                    root.contentY = y
                }
                return
            }
            if (r !== root.request)
                return
            root.loading = false
            root.error = err
            root.raw = list
            root.fetched = list.length
            root.exhausted = list.length === 0
        }
    }

    // (channels' logos: squares)
    aspect: root.raw.length > 0 && root.raw[0].posterShape === "square" ? 1 : 2 / 3
    minTile: Theme.dp(150)
    allowList: false
    titleOf: (m) => m.name
    subtitleOf: (m) => [m.year, m.rating ? "★ " + m.rating : ""].filter(s => s).join(" · ")
    imageOf: (m) => m.poster
    glyphOf: (m) => m.type === "series" || m.type === "tv" ? Icons.tv : Icons.topbar_video
    showPlayOf: (m) => false
    emptyGlyph: Icons.topbar_discover
    emptyText: Addons.installed.length === 0
               ? qsTr("Add-ons bring catalogs of films and series, and where they play, from web services. Add one with the +.")
               : root.loading || root.loadingMore ? "" : (root.error.length > 0 ? root.error
                                     : root.shelves.length === 0 ? root.noCatalogsText
                                                                  : (root.raw.length > 0 && filters.active) || asked.active ? qsTr("Nothing here with those filters.")
                                                                  : root.newest ? qsTr("Nothing new in these catalogs.")
                                                                                : qsTr("Nothing in this catalog."))
    onActivated: (m) => root.navigateTo("addon|" + m.type + "|" + m.id + "|" + m.addonUrl)

    headerContent: ColumnLayout {
        spacing: Theme.dp(18)

        LibraryTitle {
            Layout.fillWidth: true
            title: root.viewName.length > 0 ? root.viewName : qsTr("Discover")
            showScan: false
            detail: Addons.installed.length === 0 ? qsTr("No add-ons yet")
                    : Addons.installed.length === 1 ? qsTr("1 add-on · %1").arg(Addons.installed[0].name)
                                                    : qsTr("%1 add-ons").arg(Addons.installed.length)
            // a few menus, however many add-ons: which add-ons, which
            // catalog, the genre, the order, and the rest of the filters
            menus: [root.catalogAddons.length > 1 ? (root.filterAddon ? root.filterAddon.name : qsTr("All Add-ons")) : "",
                    root.shelves.length > 0 ? (root.newest ? qsTr("Newest") : root.viewName) : "",
                    root.shelves.length > 0 && filters.genres.length > 0 && !asked.withGenre ? (filters.genreShown.length > 0 ? filters.genreShown : qsTr("Genre")) : "",
                    root.shelves.length > 0 && asked.sorts.length === 0 ? (filters.orderShown.length > 0 ? filters.orderShown : qsTr("Order")) : "",
                    root.shelves.length > 0 && filters.offersAny ? filters.label : ""].concat(asked.menus.map(m => m.text))
            onMenuClicked: (i, chip) => i > 4 ? asked.popup(i - 5, chip) : [addonMenu, catalogMenu, genreMenu, orderMenu, filters][i].popupAt(chip, 0, chip.height + Theme.dp(6))
            plusDescription: qsTr("Add-ons")
            plus: () => addonsNote.open()
            // the card's windows: a chosen poster, or the first backgrounds
            art: featuredImage.length > 0 ? [featuredImage]
                 : root.items.slice(0, 3).map(m => m.background || m.poster).filter(u => u)
            PillButton {
                visible: Addons.installed.length === 0
                accent: true
                iconText: Icons.add
                text: qsTr("Add an Add-on…")
                onClicked: addonsNote.open()
            }
        }

        Item { Layout.preferredHeight: Theme.dp(2) }
    }

    AddonsNote { id: addonsNote }

    // the add-ons to show the catalogs of
    // (a field to look for one when they are more than ten)
    PickerMenu {
        id: addonMenu
        parent: root
        allText: qsTr("All Add-ons")
        current: root.addonFilter
        items: root.catalogAddons.map(a => ({ key: a.url, text: a.name }))
        onPicked: (key) => {
            // (Newest stays Newest; a catalog becomes the add-on's first)
            if (key && root.pick !== "newest")
                root.pick = ""
            root.addonFilter = key
        }
    }

    // which catalog: Newest, or one of them (its add-on beside it)
    GlassMenu {
        id: catalogMenu
        parent: root
        themed: true
        width: Theme.dp(340)
        GlassMenu.Entry {
            visible: root.hasNewest
            text: qsTr("Newest")
            trailingText: root.filterAddon ? root.filterAddon.name : qsTr("All Add-ons")
            checked: root.newest
            onClicked: root.pick = "newest"
        }
        GlassMenu.Separator { visible: root.hasNewest }
        Repeater {
            model: root.shelves
            delegate: GlassMenu.Entry {
                required property var modelData
                text: modelData.name + " · " + root.typeName(modelData.type)
                trailingText: root.filterAddon ? "" : modelData.addon
                checked: !root.newest && root.shelf !== null && root.shelf.key === modelData.key
                onClicked: root.pick = modelData.key
            }
        }
    }
    // the genre (a catalog's own, asked of its add-on)
    GlassMenu {
        id: genreMenu
        parent: root
        themed: true
        width: Theme.dp(240)
        GlassMenu.Entry {
            visible: filters.requiredGenre.length === 0
            text: qsTr("All Genres")
            checked: filters.genre.length === 0
            onClicked: filters.genre = ""
        }
        Repeater {
            model: filters.genres
            delegate: GlassMenu.Entry {
                required property string modelData
                text: modelData
                checked: filters.genreShown === modelData
                onClicked: filters.genre = modelData
            }
        }
    }
    // the order
    GlassMenu {
        id: orderMenu
        parent: root
        themed: true
        width: Theme.dp(220)
        Repeater {
            model: filters.orderChoices
            delegate: GlassMenu.Entry {
                required property var modelData
                text: modelData.text
                checked: filters.order === modelData.value
                onClicked: filters.order = modelData.value
            }
        }
    }

    // what the catalog is asked for besides: its orders and its own filters
    CatalogFilters {
        id: asked
        catalog: root.newest ? null : root.shelf
        withGenre: !root.newest && !!root.shelf && !!root.shelf.genreCustom
        onChanged: root.reload()
    }

    // films or series, and the years (genre and order have their own menus)
    FilterMenu {
        id: filters
        parent: root
        sections: ["kind", "years"]
        items: root.raw
        // a catalog's own genres (asked of its add-on); Newest: those it brought
        genreChoices: root.newest ? null : (root.shelf ? (root.shelf.genres || []) : [])
        genreAsked: !root.newest
        orderAsked: asked.sorts.length > 0
        yearsAsked: !root.newest && !!root.shelf && !!root.shelf.years
        requiredGenre: !root.newest && root.shelf ? (root.shelf.requiredGenre || "") : ""
    }
}
