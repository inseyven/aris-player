// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: one section of the sheet — the page it shows (its last one), which
// glides in sideways when it changes inside the section; and the pages on
// its way back, kept as they were left (their filters, what they had loaded,
// where they were scrolled) until it goes back to them
import QtQuick
import VISIV.Core

Item {
    id: host

    property string arisSection: "home"
    property string page: "home"
    property int navDirection: 1
    // its page is made when the section is first shown; the others', a little
    // at a time once ARIS has opened (warm())
    property bool awake: true
    onAwakeChanged: if (awake) show()
    // the pages above the one shown, in this section (Main's way back)
    property var trail: []
    signal navigate(string page)
    signal openFiles()
    signal openUrl()
    signal openMagnet()
    signal openFolderToPlay()
    signal settingsRequested(int page)
    signal introRequested()
    signal tvRequested()

    // the stickers put on its page, which go with it as it scrolls
    readonly property StickerLayer stickers: stickerLayer
    StickerLayer {
        id: stickerLayer
        parent: host.current ? (host.current.contentItem || host.current) : host
        page: host.page
    }

    readonly property string kind: page.split("|")[0]
    readonly property string arisPage: kind
    readonly property string arg: page.indexOf("|") >= 0 ? page.substring(page.indexOf("|") + 1) : ""
    readonly property var components: ({
        home: "HomePage.qml", explore: "ExplorePage.qml", folders: "FoldersPage.qml", network: "FoldersPage.qml",
        recents: "RecentsPage.qml", calendar: "CalendarPage.qml", albums: "AlbumsPage.qml", album: "AlbumPage.qml",
        artists: "ArtistsPage.qml", artist: "ArtistPage.qml", songs: "SongsPage.qml",
        genres: "GenresPage.qml", genre: "GenrePage.qml", movies: "MoviesPage.qml",
        show: "ShowPage.qml", film: "FilmPage.qml", clips: "ClipsPage.qml", downloads: "DownloadsPage.qml", streams: "StreamsPage.qml",
        playlists: "PlaylistsPage.qml", playlist: "PlaylistPage.qml", search: "SearchPage.qml",
        discover: "DiscoverPage.qml", addon: "AddonItemPage.qml", vaddon: "AddonItemPage.qml",
        apage: "AddonAppPage.qml", addons: "AddonsPage.qml", settings: "SettingsPage.qml", person: "PersonPage.qml", aset: "AddonSetupPage.qml",
        studio: "StudioPage.qml", sfilm: "StudioFilmPage.qml", ssetup: "StudioSetupPage.qml",
        read: "ReadPage.qml", rwork: "ReadWorkPage.qml", rsource: "ReadSourcePage.qml", rfiles: "ReadFilesPage.qml"
    })

    // Discover is on Home, below (scrolled to); "discover|<key>" one of its
    // rows in full
    function fileOf(kind, arg) {
        if (kind === "discover" && arg === "")
            return "HomePage.qml"
        // an add-on with a tab of its own: its page
        if (kind === "movies" && arg !== "" && NativeAddons.packages.some(p => p.url === arg && p.tab))
            return "AddonAppPage.qml"
        return components[kind] || ""
    }

    // the page's argument goes to the page made for it. Everything is read
    // from `page` itself: when it changes, the bindings derived from it (kind,
    // arg) are updated in no set order, and the old page must not get the
    // new argument (nor the new page a stale one).
    function configure() {
        const i = host.current
        const p = host.page
        // (not yet its page; or one come back as it was: nothing to set)
        if (!i || host.currentKey !== p || host._restored === p)
            return
        const bar = p.indexOf("|")
        const kind = bar >= 0 ? p.substring(0, bar) : p
        const arg = bar >= 0 ? p.substring(bar + 1) : ""
        switch (kind) {
        case "folders":
        case "network":
            i.network = kind === "network"
            i.path = arg
            break
        case "album": case "film": case "sfilm":
            i.key = arg
            break
        case "addon":
        case "vaddon":
            // (from a tab of Video: on that tab's note)
            i.inTab = kind === "vaddon"
            i.key = arg
            break
        case "movies":
            i.tab = arg
            if (i.path !== undefined) {
                i.path = ""
                i.pathTitle = ""
            }
            break
        case "apage": {
            // "apage|<its address>|<the page's path>|<its title>"
            const parts = arg.split("|")
            i.tab = parts[0]
            i.path = decodeURIComponent(parts[1] || "")
            i.pathTitle = decodeURIComponent(parts[2] || "")
            break
        }
        case "home":
            i.discoverFirst = false
            break
        case "discover":
            // (Home, at Discover; or See all of one of its rows)
            if (arg !== "")
                i.key = arg
            else
                i.discoverFirst = true
            break
        case "artist": case "genre": case "show": case "playlist":
            i.name = arg
            break
        case "search":
            i.query = arg
            break
        case "rwork":
            // "rwork|<type>|<id>|<add-on>" (a local work: "rwork|local|<path>|")
            i.key = arg
            break
        case "rsource":
            i.source = arg
            break
        case "person":
            i.name = arg
            break
        case "aset":
            i.url = arg
            break
        case "settings":
            // "settings|<category>"
            i.category = Math.max(0, parseInt(arg) || 0)
            break
        }
        if (i.bottomInset !== undefined)
            // (what plays lies over the page's foot: it ends above it)
            i.bottomInset = Qt.binding(() => Theme.playerRoom)
        // a new page (or the same with other contents) starts at its top,
        // once its header has taken the height of what it shows; going back,
        // the page as it was left: its filters and where it was scrolled to
        if (p !== _configured) {
            _configured = p
            const left = host.navDirection < 0 ? memory[p] : undefined
            if (left) {
                restoreProps(i, left.props)
                toTop.stop()
                backTo.y = left.y
                backTo.set = -1
                backTo.left = 30
                backTo.restart()
            } else {
                backTo.stop()
                toTop.left = 3
                toTop.restart()
            }
        }
    }
    property string _configured
    function rescroll(target) {
        const i = host.current
        // (Home and Discover are one page: which of them, said again — the
        // arrow up in Discover had left it at Home's top)
        if (i && i.discoverFirst !== undefined && (target === "home" || target === "discover"))
            i.discoverFirst = target === "discover"
        if (i && typeof i.toTop === "function")
            i.toTop()
    }

    // ---- the pages left behind (for the way back) ----
    // Those still on the way back are kept whole (below). Of the others, and
    // of any that had to go, what the page names (`keep: ["addonFilter",
    // "filters.genre"]`) and its scroll: taken just before the section's
    // page changes (Main calls remember()).
    property var memory: ({})
    function valueAt(item, path) {
        let o = item
        for (const k of path.split(".")) {
            if (o === null || o === undefined)
                return undefined
            o = o[k]
        }
        return o
    }
    function remember() {
        const i = host.current
        if (!i || _configured !== host.page)
            return
        const m = { y: i.contentY !== undefined ? i.contentY - (i.originY || 0) : 0, props: [] }
        for (const k of (i.keep || [])) {
            const v = valueAt(i, k)
            if (v !== undefined && typeof v !== "function")
                m.props.push([k, v])
        }
        memory[host.page] = m
    }
    function restoreProps(item, props) {
        for (const [k, v] of (props || [])) {
            const parts = k.split(".")
            const last = parts.pop()
            const o = parts.length > 0 ? valueAt(item, parts.join(".")) : item
            if (o && o[last] !== undefined && o[last] !== v)
                o[last] = v
        }
    }
    // (the page fills in as it loads: tried a few times, until it is tall
    // enough or the user scrolls)
    Timer {
        id: backTo
        property real y: 0
        property int left: 0
        property real set: -1
        interval: 60
        onTriggered: {
            const i = host.current
            if (!i || i.contentY === undefined)
                return
            // (the user scrolled meanwhile: theirs)
            if (i.moving || i.dragging || (set >= 0 && Math.abs(i.contentY - set) > 2 && i.contentY !== (i.originY || 0)))
                return
            const most = Math.max(0, (i.contentHeight || 0) - i.height)
            set = (i.originY || 0) + Math.min(y, most)
            i.contentY = set
            if (--left > 0)
                restart()
            else
                set = -1
        }
    }
    Timer {
        id: toTop
        property int left: 0
        interval: 40
        onTriggered: {
            const i = host.current
            if (i && typeof i.toTop === "function")
                i.toTop()
            else if (i && i.originY !== undefined && i.contentY !== undefined && !i.moving)
                i.contentY = i.originY
            if (--left > 0)
                restart()
        }
    }

    // a new page of the section glides in
    property string _shown: page
    onPageChanged: {
        const typing = page.startsWith("search|") && _shown.startsWith("search|")
        // another tab of the same page: its tiles move, the page stays
        const tabbing = page.split("|")[0] === "movies" && _shown.split("|")[0] === "movies"
        // (Home and Discover are one page: it scrolls)
        const homeDiscover = (page === "home" || page === "discover") && (_shown === "home" || _shown === "discover")
        _shown = page
        show()
        if (!typing && !tabbing && !homeDiscover && visible)
            enter.restart()
    }

    // ---- its pages ----
    // The one shown, and those on the way back, hidden: going back to one,
    // it is shown again as it was. Going on from a page keeps it while it is
    // on the way back (the last few); another page of the same kind not on
    // it (a tab of Video, the search being typed) is the same page told its
    // new contents.
    property Item current: null
    property string currentKey: ""
    property string currentFile: ""
    readonly property int keptLimit: 5
    property var kept: ({})              // page → { item, file }
    // Home, kept aside while another page of its section is shown
    property var rootKept: null
    function isRoot(key) { return key === "home" || key === "discover" }
    property var _components: ({})
    property string _restored: ""
    // (the file a page is shown with can change: an add-on given a tab)
    readonly property string wantedFile: fileOf(kind, arg)
    onWantedFileChanged: if (current && wantedFile !== currentFile) show()

    function componentOf(file) {
        let c = _components[file]
        if (!c) {
            c = Qt.createComponent(file)
            if (c.status === Component.Error)
                console.warn("ARIS: page", file, c.errorString())
            _components[file] = c
        }
        return c
    }
    function dropKept(key) {
        const k = kept[key]
        if (k) {
            k.item.destroy()
            delete kept[key]
        }
    }
    // made ahead, between one frame and the next
    property var _ahead: null            // { key, file, incubator }
    function warm() {
        if (awake || _ahead)
            return
        const file = fileOf(kind, arg)
        const c = file !== "" ? componentOf(file) : null
        if (!c || c.status !== Component.Ready)
            return
        _ahead = { file: file, incubator: c.incubateObject(stage, { visible: false, width: stage.width, height: stage.height }, Qt.Asynchronous) }
    }
    // the page made ahead (finished now, if it was half made), or none
    function takeAhead(file) {
        const a = _ahead
        _ahead = null
        if (!a || !a.incubator)
            return null
        if (a.incubator.status === Component.Loading)
            a.incubator.forceCompletion()
        const made = a.incubator.object
        if (made && a.file !== file) {
            made.destroy()
            return null
        }
        if (made)
            made.visible = true
        return made
    }
    function show() {
        if (!awake)
            return
        const p = host.page
        const bar = p.indexOf("|")
        const file = fileOf(bar >= 0 ? p.substring(0, bar) : p, bar >= 0 ? p.substring(bar + 1) : "")
        if (current && p === currentKey && file === currentFile)
            return
        _restored = ""
        // the page come back to, as it was left
        const back = navDirection < 0 && kept[p] && kept[p].file === file ? kept[p] : null
        if (back)
            delete kept[p]
        // the page left: kept while it is on the way back; else gone, or (the
        // same kind of page) told its new contents. Home (and Discover, the
        // same page) is kept aside whenever another page of its section is
        // shown: it comes back at once, not made again.
        let reuse = false
        if (current) {
            const onTrail = trail.indexOf(currentKey) >= 0 && currentKey !== p
            if (isRoot(currentKey) && file !== currentFile && !back) {
                if (rootKept && rootKept.item !== current)
                    rootKept.item.destroy()
                current.visible = false
                rootKept = { item: current, file: currentFile }
                current = null
            } else if (onTrail) {
                dropKept(currentKey)
                // (and where it was: hidden, a page can lose some height for
                // a moment, and with it its place at the end)
                const y = current.contentY !== undefined ? current.contentY - (current.originY || 0) : -1
                current.visible = false
                kept[currentKey] = { item: current, file: currentFile, y: y }
                current = null
            } else if (back || file !== currentFile) {
                current.destroy()
                current = null
            } else {
                reuse = true
            }
        }
        // (only those on the way back, the last few)
        for (const k of Object.keys(kept))
            if (trail.indexOf(k) < 0 || k === p)
                dropKept(k)
        const order = Object.keys(kept).sort((a, b) => trail.indexOf(a) - trail.indexOf(b))
        while (order.length > keptLimit)
            dropKept(order.shift())

        currentKey = p
        // Home again: the one kept aside
        if (!back && isRoot(p) && rootKept && rootKept.file === file && !current) {
            current = rootKept.item
            currentFile = rootKept.file
            rootKept = null
            current.visible = true
            _restored = ""
            configure()
            return
        }
        if (back) {
            current = back.item
            currentFile = back.file
            current.visible = true
            _restored = p
            _configured = p
            toTop.stop()
            backTo.stop()
            if (back.y >= 0) {
                backTo.y = back.y
                backTo.set = -1
                backTo.left = 4
                backTo.triggered()
            }
            return
        }
        if (!reuse) {
            currentFile = file
            if (file !== "") {
                const made = takeAhead(file) || componentOf(file).createObject(stage)
                if (made) {
                    made.anchors.fill = stage
                    current = made
                } else {
                    console.warn("ARIS: page", file, "could not be made")
                }
            }
        }
        configure()
    }
    Component.onCompleted: show()

    Item {
        id: stage
        anchors.fill: parent
        transform: [
            Scale { id: settle; origin.x: stage.width / 2; origin.y: 0; xScale: 1; yScale: xScale },
            Translate { id: shift }
        ]
    }
    // the page's scroll bar, down the sheet's right edge
    ScrollRail {
        view: host.current
        sec: Theme.section(host.arisSection)
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
    }
    // (sideways, and settling like a sheet of paper laid down)
    ParallelAnimation {
        id: enter
        NumberAnimation { target: stage; property: "opacity"; from: 0; to: 1; duration: 240; easing.type: Easing.OutQuad }
        NumberAnimation { target: shift; property: "x"; from: host.navDirection * Theme.dp(26); to: 0; duration: 380; easing.type: Easing.OutCubic }
        NumberAnimation { target: settle; property: "xScale"; from: 0.985; to: 1; duration: 420; easing.type: Easing.OutCubic }
    }

    Connections {
        target: host.current
        ignoreUnknownSignals: true
        function onNavigateTo(page) { host.navigate(page) }
        function onOpenFolder(path) { host.navigate(path === "" ? host.kind : host.kind + "|" + path) }
        function onOpenFiles() { host.openFiles() }
        function onOpenUrl() { host.openUrl() }
        function onOpenMagnet() { host.openMagnet() }
        function onOpenFolderToPlay() { host.openFolderToPlay() }
        function onSettingsRequested(page) { host.settingsRequested(page) }
        function onIntroRequested() { host.introRequested() }
        function onTvRequested() { host.tvRequested() }
    }
}
