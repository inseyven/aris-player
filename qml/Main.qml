// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS main window
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window
import VISIV.Core

Window {
    id: win

    width: Theme.dp(1280)
    height: Theme.dp(800)
    // the least the window may be in the library: the banners whole, every
    // tab of the rail (and what plays, above the foot's) without scrolling;
    // never more than the screen has
    readonly property real libraryMinWidth: Math.min(Theme.dp(820), screen ? screen.desktopAvailableWidth - Theme.dp(40) : Theme.dp(820))
    readonly property real libraryMinHeight: Math.min(Math.max(Theme.dp(480), Math.ceil(rail.neededHeight)),
                                                      screen ? screen.desktopAvailableHeight - Theme.dp(40) : Theme.dp(800))
    minimumWidth: libraryMinWidth
    minimumHeight: libraryMinHeight
    visible: false // shown once the native window is prepared (Component.onCompleted)
    title: Player.idle ? Qt.application.displayName : Player.title + " — Aris"
    // macOS: the system's window, its title bar see-through with the traffic
    // lights over the scene (the scene reaches the top)
    flags: Platform.mac ? (Qt.Window | Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint)
                        : (Qt.Window | Qt.FramelessWindowHint)

    // Windows: the video is a native child window over the scene, which is
    // kept transparent while it is shown (until its first picture the native
    // window waits, hidden, and the scene shows the stage).
    // Linux: the video item is behind the library, which is opaque.
    // On glass, the desktop shows through (blurred by the system) and the
    // scene paints the glass itself.
    // the scene's color (Linux, with round corners: drawn below the scene and
    // cut to them, the window itself transparent)
    // (macOS, HDR: the picture is in an EDR layer below the scene, as on Windows)
    readonly property color sceneColor: mode === "video" ? (Platform.windows || sceneVideo.nativeLayer ? "transparent" : "black")
                            : (Theme.desktopBlur || roundCorners ? "transparent" : Theme.ground)
    color: linuxRound ? "transparent" : sceneColor
    // Linux: the window's corners rounded by the scene, as its glass edge
    // (WindowRim), the desktop showing outside them. Windows: the system's
    LinuxCorners { id: linuxCorners; window: win; sceneColor: win.sceneColor }
    readonly property bool linuxRound: linuxCorners.active
    readonly property real linuxCorner: linuxCorners.radius
    onLinuxRoundChanged: updateBackdrop()
    // Corners rounder than the system's, drawn by the scene (transparent
    // outside, with a glass window of its own below, see
    // Platform.setWindowBackdrop): not any more. Windows 11 draws the blur
    // behind a window over its whole rectangle whatever cuts it (a region, a
    // rounded clip), so it showed as a square under them; the system's
    // corners it is, everywhere
    readonly property bool roundCorners: false
    onRoundCornersChanged: updateBackdrop()
    Binding { target: Theme; property: "mainCorner"; value: win.roundCorners ? Theme.windowCorner : 0 }

    // (only for the app's own pictures: Platform.showcase)
    Loader {
        active: String(Platform.showcase) !== ""
        anchors.fill: parent
        z: -100000
        sourceComponent: Image { source: Platform.showcase; fillMode: Image.Stretch; visible: win.mode !== "video" }
    }

    // ---- state ---------------------------------------------------------------

    // the rail as icons in a narrow window
    property bool compactRail: width < Theme.dp(980)
    onWidthChanged: {
        fitLater.restart()
        if (width < Theme.dp(970)) compactRail = true
        else if (width > Theme.dp(990)) compactRail = false
    }

    // the full screen player is shown (otherwise the library with the mini player)
    property bool playerShown: false
    property int playerTab: 1

    // (Get Info rewriting the playing file: it is gone for a moment)
    // (between two episodes, the next one on its way: still the player)
    // (the next one loaded but its tracks not told yet: a link's address
    // says nothing of what it is, so until then it is what played before)
    property bool _settling: false
    Connections {
        target: Addons
        function onContinuingChanged() {
            if (Addons.continuing) {
                win._settling = true
                settleTimeout.stop()
            } else {
                settleTimeout.restart()
            }
        }
    }
    Timer { id: settleTimeout; interval: 4000; onTriggered: win._settling = false }
    // an add-on's file, opened from outside (a double click on it): to the
    // add-ons, which install it
    Connections {
        target: NativeAddons
        function onPackageOpened() { win.navigate("addons") }
    }
    readonly property bool _between: (Addons.continuing || _settling) && (Player.idle || !Player.hasVideo)
    readonly property bool _idle: Player.idle && !Player.reloading && !Addons.continuing
    // the player on screen: the keys of the picture, the sound and the
    // subtitles are its own (in the library a letter is only a letter)
    readonly property bool inPlayer: !Theme.readerOpen && mode !== "library"
    property bool _wasVideo: false
    readonly property string mode: (_idle || !playerShown) ? "library"
                                   : (((Player.reloading || _between) ? _wasVideo : (Player.hasVideo || Player.loadingVideo)) ? "video" : "audio")
    Connections {
        target: Player
        function onTracksChanged() {
            if (Player.reloading || Player.idle)
                return
            // (its tracks are known: what it is now decides)
            if (!Addons.continuing && (Player.hasVideo || Player.audioTracks.length > 0))
                win._settling = false
            win._wasVideo = Player.hasVideo || (win._settling && win._wasVideo)
        }
    }

    property string page: "home"
    // the rail folded (or narrow): the open section's pages are bookmarks
    // on its card, by its tile (HeaderCard reads these)
    readonly property bool railCompact: rail.compact
    // (Home tells it, as it scrolls)
    property bool homeAtDiscover: false
    readonly property var sectionSubPages: rail.subPages
    function isSubCurrent(entry) { return rail.subCurrent(entry) }
    // the sidebar section of the page ("folders|C:/Videos" is in "folders")
    readonly property string section: {
        const head = page.split("|")[0]
        const parents = { album: "albums", artist: "artists", genre: "genres", show: "movies", film: "movies", playlist: "playlists", search: "", addon: "discover" }
        return parents[head] !== undefined ? parents[head] : head
    }
    // ---- the way back ----
    // No history of everything seen: each section keeps the few pages above
    // the one it shows (where it was opened from), and a page with nowhere
    // to go back to in it goes up to its natural parent (an album to Albums,
    // a folder to the one above). The toolbar's single back button and the
    // mouse's back button go there; the rail's pages have nothing above.
    property var trails: ({})
    readonly property var trail: trails[currentSection] || []
    readonly property int trailLimit: 8
    function setTrail(sec, list) {
        const t = Object.assign({}, trails)
        t[sec] = list.slice(-trailLimit)
        trails = t
    }
    function kindOf(p) { return (p || "").split("|")[0] }
    function argOf(p) { const i = (p || "").indexOf("|"); return i >= 0 ? p.substring(i + 1) : "" }
    // a folder page above another (the root above every folder of its kind)
    function folderAbove(a, b) {
        const k = kindOf(a)
        if (k !== kindOf(b) || (k !== "folders" && k !== "network"))
            return false
        const pa = argOf(a), pb = argOf(b)
        return pb !== "" && (pa === "" || pb.startsWith(pa.endsWith("/") ? pa : pa + "/"))
    }
    function folderParent(kind, path) {
        const roots = kind === "network" ? Settings.networkFolders : Settings.folders
        let best = ""
        for (const f of roots)
            if ((path === f || path.startsWith(f.endsWith("/") ? f : f + "/")) && f.length > best.length)
                best = f
        const crumbs = Folders.crumbs(path).filter(c => c.path.length >= best.length)
        return crumbs.length >= 2 ? kind + "|" + crumbs[crumbs.length - 2].path : kind
    }
    // where a page goes up to when it was not opened from anywhere ("" none)
    function naturalParent(p) {
        const kind = kindOf(p), arg = argOf(p)
        switch (kind) {
        case "album": return "albums"
        case "artist": return "artists"
        case "genre": return "genres"
        case "show": case "film": return "movies"
        case "addon": return "discover"
        case "discover": return arg === "" ? "" : "discover"
        case "vaddon": return "movies|" + arg.split("|").slice(2).join("|")
        // (a page inside an add-on's own tab: its tab)
        case "apage": return "movies|" + arg.split("|")[0]
        case "folders": case "network": return arg === "" ? "" : folderParent(kind, arg)
        case "rwork": case "rsource": case "rfiles": return "read"
        case "aset": return "addons"
        }
        return ""
    }
    readonly property string backTarget: trail.length > 0 ? trail[trail.length - 1] : naturalParent(page)
    function pageTitle(p) {
        const kind = kindOf(p), arg = argOf(p)
        switch (kind) {
        case "home": return qsTr("Home")
        case "recents": return qsTr("Recents")
        case "calendar": return qsTr("Calendar")
        case "addons": return qsTr("Add-ons")
        case "settings": return qsTr("Settings")
        case "person": return arg.split("|")[0]
        case "aset": { const a = Addons.installed.find(x => x.url === arg); return a ? a.name : qsTr("Add-ons") }
        case "albums": return qsTr("Albums")
        case "album": { const a = Library.album(arg); return (a && a.title) || qsTr("Album") }
        case "artists": return qsTr("Artists")
        case "songs": return qsTr("Songs")
        case "genres": return qsTr("Genres")
        case "artist": case "genre": case "show": case "playlist": return arg
        case "film": { const f = Library.info(arg); return (f && f.title) || qsTr("Film") }
        case "movies": {
            const t = arg ? Addons.tabs.find(a => a.url === arg) : null
            return t ? t.name : qsTr("Movies & Shows")
        }
        case "apage": {
            const parts = arg.split("|")
            const t = Addons.tabs.find(a => a.url === parts[0])
            return decodeURIComponent(parts[2] || "") || (t ? t.name : qsTr("Back"))
        }
        case "clips": return qsTr("Clips")
        case "downloads": return qsTr("Downloads")
        case "explore": return qsTr("Explore")
        case "discover": {
            const c = arg ? Addons.catalogs.find(x => x.key === arg) : null
            return c ? c.name : qsTr("Discover")
        }
        case "streams": return qsTr("Streams")
        case "playlists": return qsTr("Playlists")
        case "folders": case "network": {
            if (!arg)
                return kind === "network" ? qsTr("Local Network") : qsTr("Folders")
            const c = Folders.crumbs(arg)
            return c.length > 0 ? c[c.length - 1].name : arg
        }
        case "search": return "“" + arg + "”"
        case "read": return qsTr("Read")
        case "rfiles": return qsTr("Files & Downloads")
        case "rsource": { const s = Addons.readingSources.find(x => x.url === arg); return s ? s.name : qsTr("Read") }
        case "rwork": {
            const parts = arg.split("|")
            const w = Reader.work(Reader.keyOf(parts[0], parts[1], parts.slice(2).join("|")))
            return (w && w.name) || qsTr("Back")
        }
        }
        return qsTr("Back")
    }

    // 1 going forward (the new page comes from the right), -1 going back
    property int navDirection: 1
    // a page's own link (an album in a grid, a folder, a film): one step down
    // the page being left, as it is (its filters, its scroll): for the way back
    function rememberPage() {
        const h = sectionRepeater.itemAt(Theme.sectionOrder.indexOf(currentSection))
        if (h)
            h.remember()
    }
    function navigate(target) {
        // a manga or a comic, wherever it was found (a search, a row): read,
        // not played — its page in Leer
        if (target.startsWith("addon|") || target.startsWith("vaddon|")) {
            const parts = target.split("|")
            if (Addons.reading(parts[1]))
                target = "rwork|" + parts.slice(1).join("|")
        }
        // an add-on's film or series is online's, never Video's (your files)
        if (target.startsWith("vaddon|"))
            target = "addon|" + target.slice("vaddon|".length)
        if (target === page)
            return
        rememberPage()
        const from = page
        const sec = Theme.sectionOf(target)
        let t = sec === currentSection ? trail.slice() : []
        const i = t.indexOf(target)
        if (i >= 0) {                       // back up to a page on the way
            t = t.slice(0, i)
            navDirection = -1
        } else if (folderAbove(target, from)) {   // up the folders
            t = t.filter(p => p !== target && !folderAbove(target, p))
            navDirection = -1
        } else if (kindOf(from) === "movies" && kindOf(target) === "movies") {
            navDirection = 1                // another tab of Video: beside it
        } else {
            t.push(from)                    // (from another section: only that)
            navDirection = 1
        }
        setTrail(sec, t)
        page = target
    }
    // a page of the rail: nothing above it
    function navigateRoot(target) {
        rememberPage()
        setTrail(Theme.sectionOf(target), [])
        if (target === page) {
            // (Home or Discover again, scrolled away: back to it)
            const h = sectionRepeater.itemAt(Theme.sectionOrder.indexOf(currentSection))
            if (h && (target === "home" || target === "discover"))
                h.rescroll(target)
            return
        }
        navDirection = 1
        page = target
    }
    function goBack() {
        const target = backTarget
        if (target === "")
            return
        rememberPage()
        navDirection = -1
        setTrail(currentSection, trail.slice(0, -1))
        _goingBack = true
        page = target
        _goingBack = false
    }
    // the mouse's back button: in the player or the reader, back to the
    // library; in the library, the way back
    function mouseBack() {
        if (win.pip)
            return
        // (reading: out of the reader, as out of a video — not the page under it)
        if (reader && reader.visible) {
            if (win.visibility === Window.FullScreen && !win.tvMode)
                win.showNormal()
            reader.close()
            return
        }
        if (win.mode !== "library") {
            if (win.visibility === Window.FullScreen && !win.tvMode)
                win.showNormal()
            win.playerShown = false
        } else if (backTarget !== "") {
            win.goBack()
        } else {
            // (at a section's first page: on by where one came from, as in a
            // browser; at last, Home)
            while (visited.length > 0 && visited[visited.length - 1] === page)
                visited.pop()
            const target = visited.pop() || (kindOf(page) === "home" ? "" : "home")
            if (target === "")
                return
            _goingBack = true
            rememberPage()
            navDirection = -1
            page = target
            _goingBack = false
        }
    }
    // the pages seen, one after another (for the mouse's back button)
    property var visited: []
    property string _lastPage: ""
    property bool _goingBack: false
    function noteVisited() {
        if (_lastPage !== "" && !_goingBack && !_lastPage.startsWith("search|")) {
            visited.push(_lastPage)
            if (visited.length > 40)
                visited.shift()
        }
        _lastPage = page
    }
    // the new page glides in (typing in the search keeps its page still)
    onPageChanged: {
        noteVisited()
        followSide()
        // (the settings: the category looked at, for the next time)
        if (page.startsWith("settings|"))
            settingsCategory = Math.max(0, Math.min(10, parseInt(page.substring(9)) || 0))
        // (away from the results: the search is done)
        if (!page.startsWith("search|") && !toolbar.searching && toolbar.searchText !== "")
            toolbar.searchText = ""
        const pages = Object.assign({}, sectionPages)
        pages[Theme.sectionOf(page)] = page
        sectionPages = pages
    }
    // ---- the library going to a player, and coming back ----
    // Into a video it grows a little and fades (into the picture, which the
    // stage then holds); under the music it sinks back as the player rises
    // out of the mini player. Back, the reverse; and when ARIS opens, it
    // settles in. (The mini player's video waits for it to settle: the
    // native video window cannot follow it frame by frame.)
    property string _libraryAway: "audio"
    property bool _opened: false
    readonly property bool _libraryWanted: mode === "library" && _opened && !_leavingVideo
    // (moved on by each frame drawn, never by more than one frame's worth: a
    // moment the system takes for itself makes it wait there, not jump)
    property real libraryShown: 0
    property real _libraryFrom: 0
    on_LibraryWantedChanged: {
        // (into a video already drawn, on Windows: its window covers the
        // library at once, and the going would only take from the player's
        // own coming)
        if (!_libraryWanted && Platform.windows && mode === "video" && Player.pictureReady && !Player.listenOnly) {
            libraryMove.stop()
            libraryShown = 0
            return
        }
        _libraryFrom = libraryShown
        libraryMove.at = 0
        libraryMove.restart()
    }
    FrameAnimation {
        id: libraryMove
        property real at: 0
        onTriggered: {
            const to = win._libraryWanted ? 1 : 0
            at = Math.min(1, at + Math.min(frameTime, 0.034) / (to ? 0.36 : 0.26))
            // (coming: quick, then settling; going: from rest to rest)
            const eased = to ? 1 - Math.pow(1 - at, 3) : at < 0.5 ? 2 * at * at : 1 - 2 * (1 - at) * (1 - at)
            win.libraryShown = at >= 1 ? to : win._libraryFrom + (to - win._libraryFrom) * eased
            if (at >= 1)
                stop()
        }
    }
    readonly property bool librarySettled: libraryShown >= 1
    // grown (going into a video) or sunk (under the music, and when opening)
    readonly property real libraryScale: _libraryAway === "video" ? 1 + 0.035 * (1 - libraryShown)
                                                                  : 0.965 + 0.035 * libraryShown
    Timer { id: openSettle; interval: 60; onTriggered: win._opened = true }

    // ---- feedback & tools ---------------------------------------------------

    // a new version: a note says so when the app opens (once per run; the
    // toolbar keeps its button)
    property bool _updateNoted: false
    UpdateNote { id: updateNote }
    // opened in safe mode: said once, over the library
    SafeModeNote {
        id: safeModeNote
        onShowAddons: win.navigate("addons")
    }
    Timer {
        interval: 1400
        running: SafeMode.active
        onTriggered: if (NativeAddons.paused.length > 0 && !win.tvMode) { whatsNew.close(); safeModeNote.open() }
    }
    // a website's video and no yt-dlp here: offered (Hosts)
    HostsNote { id: hostsNote }
    // a list of YouTube's, kept as a playlist
    ListNote {
        id: listNote
        onMade: (name) => { if (win.mode === "library") win.navigate("playlist|" + name); else win.osd(qsTr("Playlist made: %1").arg(name)) }
    }
    // (with the reader open, it says so itself)
    Connections {
        target: Rooms
        enabled: !Theme.readerOpen
        function onInstalled(key, name) { win.osd(qsTr("“%1” is in the reader, among its places").arg(name)) }
        function onFailed(why) { win.osd(why) }
    }
    // the address of a work on a website, opened with the add-on that knows it:
    // its page here, or the reader at the chapter (and page) it says
    QtObject {
        id: addonLink
        property int request: -1
        property int details: -1
        property var item: null
        function open(link, addonUrl) { item = null; details = -1; request = Addons.openLink(link, addonUrl || "") }
        // a link of those: opened, and true
        function take(link) {
            if (Addons.linkAddons(link).length === 0)
                return false
            open(link)
            return true
        }
    }
    Connections {
        target: Addons
        function onLinkReady(request, item, error) {
            if (request !== addonLink.request)
                return
            if (error || !item.id) {
                win.osd(error)
                return
            }
            const key = item.type + "|" + item.id + "|" + item.addonUrl
            const reads = Addons.reading(item.type)
            win.navigate((reads ? "rwork|" : "addon|") + key)
            if (reads && item.chapter) {
                addonLink.item = item
                addonLink.details = Addons.meta(item.type, item.id, item.addonUrl)
            }
        }
        function onMetaReady(request, meta, error) {
            const item = addonLink.item
            if (request !== addonLink.details || !item)
                return
            addonLink.item = null
            const chapters = (meta && meta.chapters) || []
            const c = chapters.find(x => x.id === item.chapter)
            if (!c) {
                win.osd(qsTr("That chapter is not among this work's."))
                return
            }
            Reader.read(Object.assign({}, meta, { key: Reader.keyOf(item.type, item.id, item.addonUrl), type: item.type, id: item.id, addonUrl: item.addonUrl, local: false }),
                        item.page > 0 ? Object.assign({}, c, { atPage: item.page }) : c, chapters)
        }
    }
    // a website an add-on reads asks for a person's check (Pages)
    PageCheck {}
    Connections {
        target: Hosts
        function onListWanted(url) { listNote.openFor(url) }
        function onPageWanted(url) {
            if (Hosts.isWebPage(url) && !Hosts.helperReady)
                hostsNote.offerUrl(url)
            else
                Player.openUrl(url)
        }
    }
    Connections {
        target: Player
        function onOpenFailed(why) { win.osd(why) }
        function onNotice(text) { win.osd(text) }
    }
    // a new version's changes, once, when it first opens (before the note
    // of a newer one; never over a video or the introduction)
    WhatsNew {
        id: whatsNew
        onClosed: win.noteUpdate()
    }
    function noteWhatsNew() { whatsNew.maybeShow(win.mode === "library" && !intro.opened && !settingsWindow.visible && !win.tvMode && !tvPrompt.opened) }
    // (as ARIS opens, with the library settling in: not a while after, over what was being reached for)
    Timer { interval: 1; running: win._opened; onTriggered: win.noteWhatsNew() }
    Connections {
        target: win
        function onModeChanged() { if (win.mode === "library") win.noteWhatsNew() }
        // (opened in TV mode: when it is left)
        function onTvModeChanged() { if (!win.tvMode) win.noteWhatsNew() }
    }
    NotesPanel {
        id: notesPanel
        onNavigateTo: (target) => win.navigate(target)
        onSettingsRequested: settingsWindow.open(0)
    }
    function noteUpdate() {
        // (not over a video: when one leaves it)
        if (_updateNoted || Updater.state !== "available" || mode === "video" || intro.opened || !Settings.introSeen || whatsNew.opened)
            return
        _updateNoted = true
        // (looked for from the settings, or found while they are open: they
        // say so themselves, with its button; the note would lie under them)
        if (settingsWindow.visible)
            return
        updateNote.open()
    }
    Connections {
        target: Updater
        function onChanged() { win.noteUpdate() }
    }

    // Escape leaves the player (the window, full screen or picture in
    // picture) for the library: a torrent stops (nothing of it goes on
    // downloading), anything else goes on playing in the mini player.
    // A torrent still opening is let go.
    // Escape pressed again quickly: the second time the video stops for good
    // (also one left in the mini player), the third time ARIS quits
    property real _escAt: 0
    property int _escCount: 0
    function escapePressed() {
        const now = Date.now()
        _escCount = now - _escAt < 700 ? _escCount + 1 : 1
        _escAt = now
        if (_escCount >= 3) {
            Platform.requestExit()
            return false
        }
        if (_escCount === 2) {
            if (!Player.idle && (Player.hasVideo || Player.loadingVideo || String(Player.path).startsWith("visiv-torrent:")))
                Player.stop()
            escapeVideo()
            osd(qsTr("Press Esc again to quit Aris"))
            return false
        }
        return true
    }
    function escapeVideo() {
        if (Torrents.opening)
            Torrents.cancelOpen()
        if (!win.pip && win.visibility !== Window.FullScreen && !win.playerShown)
            return
        if (win.pip)
            win.togglePip()
        if (win.visibility === Window.FullScreen && !win.tvMode)
            win.showNormal()
        if (!Player.idle && String(Player.path).startsWith("visiv-torrent:"))
            Player.stop()
        win.playerShown = false
    }

    readonly property Item activeControls: Platform.windows ? videoControls.item : sceneControls.item

    // what is not in sight is made once ARIS has opened, one thing after
    // another (0 while it opens)
    property int warmed: 0
    Timer {
        interval: win.warmed === 0 ? 2500 : 300
        repeat: true
        running: win._opened && win.warmed < 16
        onTriggered: win.warmed += 1
    }
    function osd(text) {
        if (mode !== "video")
            libraryOsd.show(text)
        else if (activeControls)
            activeControls.showOsd(text)
    }
    // for values mpv reports back asynchronously (delays, A-B loop)
    function osdLater(textFn) { Qt.callLater(() => osdTimer.show(textFn)) }
    Timer {
        id: osdTimer
        property var fn: null
        interval: 60
        function show(f) { fn = f; restart() }
        onTriggered: if (fn) win.osd(fn())
    }
    function fmtDelay(v) {
        const ms = Math.round((Number(v) || 0) * 1000)
        return (ms > 0 ? "+" : "") + ms + " ms"
    }
    function cycleAspect() {
        const order = ["no", "16:9", "4:3", "21:9", "1:1"]
        const a = Number(Player.tuning.aspect)
        const known = { "16:9": 16 / 9, "4:3": 4 / 3, "21:9": 64 / 27, "1:1": 1 }
        let cur = "no"
        for (const k in known) if (a > 0 && Math.abs(known[k] - a) < 0.01) cur = k
        const next = order[(order.indexOf(cur) + 1) % order.length]
        Player.setOption("video-aspect-override", next)
        osd(qsTr("Aspect ratio: %1").arg(next === "no" ? qsTr("Auto") : next))
    }

    // picture in picture: a small video window above the others, bottom right
    property bool pip: false
    property rect _pipSaved
    property bool _pipWasOnTop: false
    function togglePip() {
        if (!pip) {
            if (visibility === Window.FullScreen)
                showNormal()
            else if (visibility === Window.Maximized)
                Platform.setMaximized(win, false)
            _pipSaved = Qt.rect(x, y, width, height)
            _pipWasOnTop = Platform.onTop
            const avail = Qt.rect(screen.virtualX, screen.virtualY, screen.width, screen.height)
            const w = Math.max(Theme.dp(360), Math.round(avail.width * 0.24))
            // listening only: a strip with the sound's controls, not a 16:9 window
            const h = Player.listenOnly ? pipStripHeight : Math.round(w * 9 / 16)
            minimumWidth = Theme.dp(320)
            minimumHeight = Player.listenOnly ? pipStripHeight : Theme.dp(180)
            width = w
            height = h
            x = avail.x + avail.width - w - Theme.dp(24)
            y = avail.y + avail.height - h - Theme.dp(72)
            pip = true
            Platform.onTop = true
            // (from the library, listening: the strip plays what it hears)
            playerShown = true
        } else {
            pip = false
            Platform.onTop = _pipWasOnTop
            // listening only, the window comes back to the library
            if (Player.listenOnly)
                playerShown = false
            minimumWidth = Qt.binding(() => win.libraryMinWidth)
            minimumHeight = Qt.binding(() => win.libraryMinHeight)
            x = _pipSaved.x; y = _pipSaved.y; width = _pipSaved.width; height = _pipSaved.height
        }
    }

    function openFolderToPlay() {
        const f = Platform.pickFolder(qsTr("Play a folder"))
        if (f !== "") {
            const urls = Folders.mediaIn(f)
            if (urls.length > 0) Player.open(urls)
            else osd(qsTr("No videos or music in that folder"))
        }
    }

    function openFiles() {
        const urls = Platform.pickMedia(qsTr("Open media"))
        if (urls.length > 0)
            Player.openExternal(urls)
    }

    // a mood that came in a file: worn at once, when it is of the style that is on
    function takeMood(m) {
        if (m.error) {
            osd(m.error)
            return
        }
        const key = Theme.takeMood(m), name = Theme.moods[key].name
        if (!!m.sober === Theme.sober) {
            Theme.wear(key)
            osd(qsTr("“%1” is among your moods, and on").arg(name))
        } else {
            osd(m.sober ? qsTr("“%1” is among the moods of the sober style").arg(name) : qsTr("“%1” is among the moods of the cozy style").arg(name))
        }
    }
    Connections {
        target: Platform
        function onMoodOpened(path) { win.takeMood(Platform.readMood(path)) }
    }
    // a file's path, out of its address
    function pathOf(url) { return decodeURIComponent(url.replace(/^file:\/\/(?=\/)/, "")).replace(/^\/(?=[A-Za-z]:)/, "") }
    // dropped files: subtitles join the video that is playing, the rest plays
    function openDropped(urls) {
        const subtitle = /\.(srt|ass|ssa|vtt|sub|sup|idx|smi|sbv|ttml|lrc)$/i
        const list = Array.from(urls).map(u => u.toString())
        if (Player.hasVideo && list.length > 0 && list.every(u => subtitle.test(u))) {
            for (const u of list)
                Player.addSubtitle(u)
            osd(list.length === 1 ? qsTr("Subtitles added") : qsTr("%1 subtitles added").arg(list.length))
            return
        }
        // (moods others made)
        if (list.length > 0 && list.every(u => /^file:.*\.arismood$/i.test(u))) {
            list.forEach(u => takeMood(Platform.readMood(pathOf(u))))
            return
        }
        // (a background for the reader)
        if (list.length > 0 && list.every(u => /^file:.*\.arisroom$/i.test(u))) {
            list.forEach(u => Rooms.install(u))
            return
        }
        // (an add-on's file: to Add-ons, on the stall it was let go over)
        const pack = list.find(u => /^file:.*\.arise$/i.test(u))
        if (pack) {
            NativeAddons.openPackage(decodeURIComponent(pack.replace(/^file:\/\/(?=\/)|^file:\/\/\/(?=[A-Za-z]:)/, "")).replace(/^\/(?=[A-Za-z]:)/, ""))
            return
        }
        // (a comic: to the reader)
        if (list.length > 0 && /\.(cbz|zip)$/i.test(list[0]) && Reader.openComic(decodeURIComponent(list[0].replace(/^file:\/\/(?=\/)|^file:\/\/\/(?=[A-Za-z]:)/, ""))))
            return
        // (a page of a website an add-on knows)
        if (list.length === 1 && addonLink.take(list[0]))
            return
        Player.openExternal(list)
    }

    // listening to a video, like a podcast: the picture rests (mpv stops
    // decoding it), the sound goes on, and the library comes back
    function listenOnly(on) {
        if (!Player.hasVideo)
            return
        // picture in picture: the small window turns into the strip and back
        if (pip) {
            Player.listenOnly = on
            return
        }
        if (on) {
            if (visibility === Window.FullScreen)
                showNormal()
            Player.listenOnly = true
            playerShown = false
        } else {
            Player.listenOnly = false
        }
    }

    // picture in picture while listening only: a strip as high as its controls
    readonly property real pipStripHeight: Theme.dp(146)
    function fitPip() {
        if (!pip)
            return
        const h = Player.listenOnly ? pipStripHeight : Math.round(width * 9 / 16)
        if (h === height)
            return
        const bottom = y + height
        minimumHeight = Math.min(h, Theme.dp(180))
        height = h
        y = bottom - h
        if (!Player.listenOnly)
            minimumHeight = Theme.dp(180)
    }
    Connections {
        target: Player
        function onListenOnlyChanged() { win.fitPip() }
    }

    // ---- TV mode: full screen, the night, everything with a controller ----
    property bool tvMode: false
    property int _tvWas: Window.Windowed
    property real _tvVolume: -1
    function enterTv() {
        if (tvMode)
            return
        _tvWas = win.visibility === Window.FullScreen ? Window.FullScreen
               : win.visibility === Window.Maximized ? Window.Maximized : Window.Windowed
        if (settingsWindow.visible)
            settingsWindow.close()
        if (pip)
            togglePip()
        // (no desktop note over the TV)
        whatsNew.close()
        if (intro.item) intro.item.close()
        updateNote.close()
        // (the TV's own volume rules: ARIS at full, and no volume control)
        _tvVolume = Player.volume
        Player.volume = 1
        Player.muted = false
        tvMode = true
        if (win.visibility !== Window.FullScreen)
            win.showFullScreen()
    }
    function exitTv() {
        if (!tvMode)
            return
        tvMode = false
        tvSheet.close()
        if (_tvVolume >= 0)
            Player.volume = _tvVolume
        if (_tvWas === Window.Maximized) win.showMaximized()
        else if (_tvWas === Window.Windowed) win.showNormal()
    }
    onTvModeChanged: {
        Gamepad.tvMode = tvMode
        Theme.forceNight = tvMode
    }
    Connections {
        target: Gamepad
        function onArrived(name, model) {
            if (win.tvMode || !Settings.tvAsk || Settings.tvNeverAsk.indexOf(model) >= 0)
                return
            whatsNew.close()  // (the question goes first: nothing over it)
            tvPrompt.open(name, model)
        }
        function onAction(name, text) {
            // (B held long: back to the desktop, from anywhere)
            if (name === "leaveTv") { win.exitTv(); return }
            if (tvPrompt.handle(name) || tvMotionPrompt.handle(name))
                return
            if (!win.tvMode) {
                // (out of TV mode, the controller's way back: ≡)
                if (name === "menu") win.enterTv()
                else if (Gamepad.connected && name !== "char") win.osd(qsTr("Press %1 for TV mode").arg(TvStyle.glyph("menu")))
                return
            }
            if (tvSheet.handle(name))
                return
            // (the reader open: the pages turn)
            if (reader && reader.visible) { reader.handle(name); return }
            if (win.mode === "video") tvPlayer.handle(name)
            else if (win.mode === "audio") { if (tvMusic.item) tvMusic.item.handle(name) }
            else tvShell.handle(name, text)
        }
    }
    // audio and subtitles, on a sheet over the video
    function tvTracks() {
        _tvSrcShown = false; _tvSubsShown = false
        const list = []
        for (const t of Player.audioTracks)
            list.push({ label: qsTr("Audio: %1").arg(t.title), checked: t.selected, run: () => Player.setAudioTrack(t.id) })
        list.push({ label: qsTr("No subtitles"), checked: !Player.subtitleTracks.some(t => t.selected), run: () => Player.setSubtitleTrack(0) })
        for (const t of Player.subtitleTracks)
            list.push({ label: qsTr("Subtitles: %1").arg(t.title), checked: t.selected, run: () => Player.setSubtitleTrack(t.id) })
        list.push({ label: qsTr("Search subtitles online…"), run: () => win.tvOnlineSubs() })
        tvSheet.open(qsTr("Audio and subtitles"), Player.title, list, "")
    }
    // the audio wanted is not in this link: say so once, and where others are
    property string _noAudioWarned: ""
    Connections {
        target: Player
        function onTracksChanged() {
            if (!Player.wantedAudioMissing || !Addons.itemPlaying || !Player.hasVideo)
                return
            const u = Player.url.toString()
            if (u === win._noAudioWarned)
                return
            win._noAudioWarned = u
            const lang = (Player.describeLanguages(Settings.audioLanguage) || "").split(/,|→/)[0].trim()
            if (!lang)
                return
            if (win.tvMode)
                tvPlayer.say(qsTr("No %1 audio in this link: Options › Sources has others").arg(lang), true)
            else
                win.osd(qsTr("No %1 audio in this link: another source may have it").arg(lang))
        }
    }
    // the upscalers and RTX HDR, from the player (the sheet stays, showing the change)
    function tvPicture(at) {
        _tvSrcShown = false; _tvSubsShown = false
        const again = (i) => Qt.callLater(() => win.tvPicture(i))
        const list = []
        if (Platform.mac && Platform.enhancementsSupported) {
            list.push({ label: qsTr("Super Resolution (MetalFX)"), checked: Settings.superResolution,
                        run: () => { Settings.superResolution = !Settings.superResolution; again(0) } })
            list.push({ label: qsTr("Smooth motion"), checked: Settings.frameInterpolation,
                        run: () => { Settings.frameInterpolation = !Settings.frameInterpolation; again(1) } })
        }
        if (Platform.windows) {
            list.push({ label: qsTr("Super Resolution"), checked: Settings.superResolution,
                        run: () => { Settings.superResolution = !Settings.superResolution; again(0) } })
            list.push({ label: qsTr("RTX Video HDR"), checked: Settings.rtxHdr,
                        run: () => { Settings.rtxHdr = !Settings.rtxHdr; again(1) } })
            // (on, without RIFE here: its best quality offered, as in the
            // desktop's player)
            list.push({ label: qsTr("Smooth motion"), checked: Settings.frameInterpolation,
                        run: () => {
                            Settings.frameInterpolation = !Settings.frameInterpolation
                            again(2)
                            if (Settings.frameInterpolation && Motion.supported && Motion.state !== "ready"
                                    && Motion.state !== "installing" && (Settings.motionAi || !Settings.motionAiOffered))
                                tvMotionPrompt.open()
                        } })
        }
        const names = [[qsTr("Upscaling: automatic"), 0], [qsTr("Upscaling: FSR"), 1], [qsTr("Upscaling: ArtCNN"), 2],
                       [qsTr("Upscaling: Anime4K"), 3]]
        const first = list.length
        names.forEach((n, i) => list.push({ label: n[0], checked: Settings.superResolution && Settings.upscaler === n[1],
                                            run: () => { Settings.upscaler = n[1]; Settings.superResolution = true; again(first + i) } }))
        tvSheet.open(qsTr("Picture quality"), Player.enhancementStatus || "", list, "")
        tvSheet.index = Math.max(0, Math.min(at, list.length - 1))
    }
    // L3 in the player: the audio, to choose
    function tvAudio() {
        _tvSrcShown = false; _tvSubsShown = false
        const list = Player.audioTracks.map(t => ({ label: t.title, checked: t.selected, run: () => Player.setAudioTrack(t.id) }))
        const it = Addons.itemPlaying ? Addons.current : null
        if (it && it.type)
            list.push({ label: qsTr("Other sources (other languages)…"), run: () => win.tvSources(it) })
        if (list.length === 0)
            list.push({ label: qsTr("No audio") })
        // (and which language is looked for: none set, the video's own)
        const want = Player.describeLanguages(Settings.audioLanguage)
        tvSheet.open(qsTr("Audio"), want ? qsTr("Your language: %1").arg(want) : qsTr("No language chosen: the video’s own plays (Settings › Audio language)"), list, "")
    }
    // R3 in the player: the subtitles, to choose (or none, or online)
    function tvSubtitles() {
        _tvSrcShown = false; _tvSubsShown = false
        const list = [{ label: qsTr("No subtitles"), checked: !Player.subtitleTracks.some(t => t.selected), run: () => Player.setSubtitleTrack(0) }]
            .concat(Player.subtitleTracks.map(t => ({ label: t.title, checked: t.selected, run: () => Player.setSubtitleTrack(t.id) })))
        list.push({ label: qsTr("Search subtitles online…"), run: () => win.tvOnlineSubs() })
        tvSheet.open(qsTr("Subtitles"), Player.title, list, "")
    }
    // Y in the player: what can be done with the video
    function tvPlayerOptions() {
        _tvSrcShown = false; _tvSubsShown = false
        const it = Addons.itemPlaying ? Addons.current : null
        const list = [{ label: qsTr("Audio and subtitles…"), run: () => win.tvTracks() },
                      { label: qsTr("Search subtitles online…"), run: () => win.tvOnlineSubs() }]
        if (it && it.type)
            list.push({ label: qsTr("Sources…"), run: () => win.tvSources(it) })
        list.push({ label: qsTr("Picture quality…"), run: () => win.tvPicture(0) })
        if (Addons.nextEpisode && Addons.nextEpisode.videoId)
            list.push({ label: qsTr("Next episode"), run: () => Addons.playNextEpisode() })
        list.push({ label: qsTr("Close the video"), run: () => tvPlayer.close() })
        tvSheet.open(Player.title, "", list, "")
    }
    // the links the add-ons have for a film or an episode, the best first
    // (the sheet follows them as they come)
    property var _tvSrcItem: null
    property var _tvSrcList: []
    property bool _tvSrcDone: false
    property int _tvSrcRequest: -1
    property bool _tvSrcShown: false
    function tvSources(item) {
        _tvSubsShown = false
        _tvSrcItem = item
        _tvSrcList = []
        _tvSrcDone = false
        _tvSrcRequest = Addons.streams(item.type, item.videoId || item.id)
        tvShowSources(false)
    }
    function tvShowSources(keep) {
        const list = []
        const now = Addons.currentStream
        for (const s of _tvSrcList.filter(x => x.kind !== "external").slice(0, 60))
            list.push({ label: [s.provider].concat(s.chips || []).concat(s.facts || []).filter(x => x).join(" · "),
                        checked: !!now && !!now.url && now.url === s.url,
                        run: () => { const it = win._tvSrcItem; win._tvSrcRequest = -1; win._tvSrcShown = false; Addons.play(s, it) } })
        if (!_tvSrcDone)
            list.push({ label: qsTr("Looking for more…") })
        else if (list.length === 0)
            list.push({ label: qsTr("Your add-ons have no links for it.") })
        const at = keep ? tvSheet.index : 0
        _tvSrcShown = true
        tvSheet.open(qsTr("Sources"), (_tvSrcItem && (_tvSrcItem.title || _tvSrcItem.name)) || "", list, "")
        tvSheet.index = Math.max(0, Math.min(at, list.length - 1))
    }
    Connections {
        target: Addons
        function onStreamsReady(r, list, finished) {
            if (r !== win._tvSrcRequest)
                return
            win._tvSrcList = list
            win._tvSrcDone = finished
            if (tvSheet.opened && win._tvSrcShown) win.tvShowSources(true)
        }
    }
    // subtitles found online, on the sheet (it follows the search as it goes)
    property bool _tvSubsShown: false
    function tvOnlineSubs(keep) {
        _tvSrcShown = false
        if (!keep && Subtitles.results.length === 0 && !Subtitles.searching)
            Subtitles.search()
        const list = []
        if (Subtitles.searching && Subtitles.results.length === 0)
            list.push({ label: qsTr("Looking…") })
        for (const r of Subtitles.results.slice(0, 40)) {
            const tags = [r.hashMatch ? qsTr("Matches") : "", r.hearingImpaired ? "SDH" : "", r.machine ? qsTr("Machine") : ""].filter(t => t)
            list.push({ label: [r.language].concat(tags).join(" · ") + "  —  " + r.name,
                        checked: Subtitles.downloading === r.index,
                        run: () => { win._tvSubsShown = false; Subtitles.choose(r.index); tvPlayer.say(qsTr("Downloading subtitles…")) } })
        }
        if (!Subtitles.searching && Subtitles.results.length === 0)
            list.push({ label: Subtitles.status || qsTr("No subtitles found"), run: () => win.tvTracks() })
        const at = keep ? tvSheet.index : 0
        tvSheet.open(qsTr("Subtitles online"), Subtitles.lookedFor || Player.title, list, "")
        tvSheet.index = Math.min(at, list.length - 1)
        win._tvSubsShown = true
    }
    Connections {
        target: Subtitles
        function onChanged() { if (win.tvMode && win._tvSubsShown && tvSheet.opened) win.tvOnlineSubs(true) }
        function onAdded(language) { if (win.tvMode) tvPlayer.say(qsTr("%1 subtitles on").arg(language)) }
        function onFailed(why) { if (win.tvMode) tvPlayer.say(why) }
    }

    function showPlayer(tab) {
        if (tab !== undefined && tab >= 0)
            playerTab = tab
        playerShown = true
    }

    // ARIS Estrenos: a checkout under way, a code typed in, a screener's or
    // Studio's link confirmed
    EstrenosDialogs {
        id: estrenosDialogs
        onMessage: (text) => win.osd(text)
        onPlayNow: (addonUrl, film, item) => Estrenos.play(addonUrl, film, item)
        onOpenFilm: (addonUrl, film) => win.navigate("addon|movie|" + film + "|" + addonUrl)
        onOpenStudio: win.openSection("studio")
    }
    Connections {
        target: Estrenos
        function onOpening(title) { win.osd(qsTr("Opening “%1”…").arg(title)) }
        function onPlayFailed(error) { win.osd(error) }
    }
    Connections {
        target: Addons
        function onLooking(title) { win.osd(qsTr("Looking for a source…")) }
        function onPlayFailed(error) { win.osd(error) }
        function onQueued(title, next) { win.osd(next ? qsTr("“%1” plays next").arg(title) : qsTr("“%1” added to Up Next").arg(title)) }
        // (on the video, where the next one opens)
        function onRetrying() { if (win.activeControls) win.activeControls.showOsd(qsTr("That link did not open: trying the next one…")) }
        function onHelperWanted(stream, item) { hostsNote.offerStream(stream, item) }
    }
    Connections {
        target: Addons
        // the next episode did not come: back to the library
        function onContinuingChanged() {
            if (!Addons.continuing && Player.idle && !Player.reloading) {
                win.playerShown = false
                if (win.visibility === Window.FullScreen && !win.tvMode)
                    win.showNormal()
            }
        }
    }
    Connections {
        target: Torrents
        // its video opens at once (it shows its progress while it comes)
        function onReady() { win.playerShown = true }
    }
    Connections {
        target: Player
        // (listening only, the queue goes on without the picture)
        function onFileLoaded() { if (!Player.listenOnly) win.playerShown = true }
        function onIdleChanged() {
            // (the next episode on its way: the player stays)
            if (Player.idle && !Player.reloading && !Addons.continuing) {
                win.playerShown = false
                if (win.visibility === Window.FullScreen && !win.tvMode)
                    win.showNormal()
            }
        }
    }

    // ---- window material -----------------------------------------------------

    // macOS: the system's menu bar
    Loader {
        active: Platform.mac
        source: "qrc:/qt/qml/VISIV/MacMenuBar.qml"
        onLoaded: { item.win = win; item.settingsWindow = settingsWindow }
    }

    // macOS: where the traffic lights are, for what lines up with them (the
    // rail's name, the toolbar, the player's top row). Empty: none (full screen)
    property rect lights: Qt.rect(0, 0, 0, 0)
    readonly property real lightsMiddle: lights.height > 0 ? lights.y + lights.height / 2 : 0
    readonly property real lightsEnd: lights.width > 0 ? lights.x + lights.width : 0
    function updateLights() { if (Platform.mac) lights = Platform.trafficLights(win) }
    // (once the system has laid out the title bar again: leaving full screen)
    Timer { id: lightsLater; interval: 600; onTriggered: win.updateLights() }

    // macOS: the traffic lights fade with the player's controls
    readonly property bool trafficLights: !(win.mode === "video" && !sceneControls.shown) && !(reader && reader.visible && !reader.chrome)
    onTrafficLightsChanged: if (Platform.mac) Platform.setWindowButtonsShown(win, trafficLights)

    function updateBackdrop() {
        Platform.setWindowBackdrop(win, Theme.desktopBlur && mode !== "video", Theme.dark, Theme.blurStyle,
                                   roundCorners ? Theme.windowCorner : linuxCorner)
    }
    // ---- as it was left: its place and size, maximized or full screen ----
    property rect normalRect: Qt.rect(0, 0, 0, 0)
    function keepNormalRect() {
        if (win.visible && win.visibility === Window.Windowed && win.pip !== true && !restoreAfterFull.running)
            normalRect = Qt.rect(win.x, win.y, win.width, win.height)
    }
    Connections {
        target: win
        function onXChanged() { keepRect.restart() }
        function onYChanged() { keepRect.restart() }
        function onWidthChanged() { keepRect.restart() }
        function onHeightChanged() { keepRect.restart() }
    }
    Timer { id: keepRect; interval: 400; onTriggered: win.keepNormalRect() }
    Connections {
        target: Platform
        function onAboutToExit() { win.saveWindow() }
    }
    // (on any way out: closed, Ctrl+Q, Quit; once, while it is still shown)
    function saveWindow() {
        if (!win.visible)
            return
        keepNormalRect()
        Settings.windowState = win.visibility === Window.FullScreen ? 2 : win.visibility === Window.Maximized ? 1 : 0
        if (normalRect.width > 0)
            Settings.windowGeometry = [normalRect.x, normalRect.y, normalRect.width, normalRect.height].map(Math.round).join(",")
    }
    // (a place on none of the screens any more: the middle of this one)
    function restoreWindow() {
        const g = String(Settings.windowGeometry).split(",").map(Number)
        if (g.length !== 4 || g.some(isNaN) || g[2] < minimumWidth || g[3] < minimumHeight)
            return false
        const cx = g[0] + g[2] / 2, cy = g[1] + g[3] / 2
        const screens = Qt.application.screens
        let on = false
        for (let i = 0; i < screens.length; ++i) {
            const sc = screens[i]
            if (cx >= sc.virtualX && cx < sc.virtualX + sc.width && cy >= sc.virtualY && cy < sc.virtualY + sc.height)
                on = true
        }
        if (!on)
            return false
        x = g[0]; y = g[1]; width = g[2]; height = g[3]
        return true
    }
    Component.onCompleted: {
        const restored = restoreWindow()
        if (!restored)
            Platform.centerWindow(win)
        Platform.prepareWindow(win, true)
        Platform.setTallTitleBar(win)
        updateLights()
        updateBackdrop()
        // (shown at once as it was left: shown first and maximized after,
        // the pages kept the window's first size until it was resized)
        // (and with the screen's size before it is shown: its first picture
        // is then the whole screen, not its first size, for seconds, while it
        // starts; the size it was left at is kept for when it is made smaller)
        if (Settings.windowState === 2 || Settings.windowState === 1) {
            // (macOS keeps the window's size from before itself)
            if (!Platform.mac)
                win.startRect = Qt.rect(x, y, width, height)
            Platform.fitToScreen(win, Settings.windowState === 2)
        }
        if (Settings.windowState === 2)
            win.showFullScreen()
        else if (Settings.windowState === 1)
            win.showMaximized()
        else
            visible = true
        openSettle.start()
    }
    // the size it was left at, given back when it first leaves full screen or maximized
    property rect startRect: Qt.rect(0, 0, 0, 0)
    Connections {
        target: win
        function onVisibilityChanged() {
            if (win.visibility !== Window.Windowed || win.startRect.width <= 0)
                return
            const r = win.startRect
            win.startRect = Qt.rect(0, 0, 0, 0)
            Qt.callLater(() => { win.x = r.x; win.y = r.y; win.width = r.width; win.height = r.height })
        }
    }
    // closing the main window leaves the app; the close itself is cancelled so
    // the native video window is never destroyed under mpv (see main.cpp)
    onClosing: (close) => {
        win.saveWindow()
        close.accepted = false
        win.visible = false
        Platform.requestExit()
    }

    // no rounded corners when the window fills the screen
    // never larger than its screen as a window of its own (a size left behind
    // by full screen or a maximize, which would not fit it any more)
    function fitScreen() {
        if (visibility !== Window.Windowed || pip || !screen)
            return
        const sw = screen.width, sh = screen.height
        if (width <= sw + 2 && height <= sh + 2)
            return
        const w = Math.min(width, Math.round(sw * 0.85)), h = Math.min(height, Math.round(sh * 0.85))
        width = w
        height = h
        x = screen.virtualX + Math.round((sw - w) / 2)
        y = screen.virtualY + Math.round((sh - h) / 2)
    }
    Timer { id: fitLater; interval: 300; onTriggered: win.fitScreen() }
    onHeightChanged: fitLater.restart()
    // macOS: leaving full screen the system gives the window back at its
    // smallest; it goes back to the size (or the zoom) it had before
    property int _beforeFull: Window.Windowed
    property int _lastVisibility: Window.Windowed
    Timer {
        id: restoreAfterFull
        interval: 1200
        onTriggered: {
            // (only when the system left it too small: its own animation over)
            if (win.visibility !== Window.Windowed || win.width >= win.minimumWidth)
                return
            if (win._beforeFull === Window.Maximized)
                win.showMaximized()
            else if (win.normalRect.width >= win.minimumWidth)
                win.setGeometry(win.normalRect.x, win.normalRect.y, win.normalRect.width, win.normalRect.height)
            else
                Platform.centerWindow(win)
        }
    }
    onVisibilityChanged: {
        if (Platform.mac) {
            if (visibility === Window.FullScreen && _lastVisibility !== Window.FullScreen)
                _beforeFull = _lastVisibility
            else if (_lastVisibility === Window.FullScreen && visibility === Window.Windowed)
                restoreAfterFull.restart()
            if (visibility !== Window.Hidden && visibility !== Window.Minimized)
                _lastVisibility = visibility
        }
        Qt.callLater(updateLights)
        lightsLater.restart()
        fitLater.restart()
        Platform.setWindowRounded(win, win.visibility === Window.Windowed)
        Platform.setWindowCorners(overlay, win.visibility === Window.Windowed, false)
        // (and its own corners after the system's, whichever comes first)
        updateBackdrop()
    }
    onModeChanged: {
        if (mode !== "video")
            Qt.callLater(noteUpdate)
        updateBackdrop()
        // the ground goes only into a video (Linux: the picture is under it;
        // Windows: it stays, under the stage and the video's own window, so
        // that nothing ever shows the desktop as they come and go); coming
        // back it is there at once
        // (known before one leaves: the video's window never blinks)
        if (mode !== "library")
            _fromVideo = mode === "video"
        if (mode === "video") {
            if (!Platform.windows)
                groundAway.restart()
        } else {
            groundAway.stop()
            groundShown = 1
            if (_modeBefore === "video" && Platform.windows) {
                _leavingFrames = 0
                _leavingVideo = true
                leavingVideo.restart()
                win.update()
            }
        }
        _modeBefore = mode
        // the player shows the picture again (picture in picture keeps the strip)
        if (mode === "video" && !pip && Player.listenOnly)
            Player.listenOnly = false
        if (pip && mode !== "video")
            togglePip()
        if (mode !== "library")
            _libraryAway = mode
    }
    Connections {
        target: Theme
        function onDesktopBlurChanged() { win.updateBackdrop() }
        function onDarkChanged() { win.updateBackdrop() }
    }
    Connections {
        target: Settings
        function onGlassBlurChanged() { win.updateBackdrop() }
    }

    // the window's glass edge (the overlay draws its own over a video)
    WindowRim {
        window: win
        visible: window.visibility === Window.Windowed && !Settings.reduceTransparency && !(Platform.windows && win.mode === "video")
                 && !Platform.mac
        cornerRadius: win.roundCorners ? Theme.windowCorner : (Platform.windows ? 8 : Theme.windowRadius)
    }

    // the pointer, for the glass light of menus and buttons (Theme.pointer)
    Item {
        anchors.fill: parent
        z: -100
        HoverHandler {
            onPointChanged: Theme.trackPointer(win, point.scenePosition)
            onHoveredChanged: if (!hovered) Theme.leavePointer(win)
        }
    }
    // while a button is held (dragging a slider), hover stops: the light keeps
    // following the pointer through a passive watcher on top of everything
    Item {
        anchors.fill: parent
        z: 100000
        PointHandler {
            acceptedButtons: Qt.AllButtons
            onPointChanged: if (active) Theme.trackPointer(win, point.scenePosition)
        }
    }

    // ---- video ---------------------------------------------------------------

    // in the library a playing video keeps running in the mini player artwork
    // (listening only there is no picture to show)
    // what stands for what plays in the page: the ticket, or its foot 
    readonly property Item playerNote: playerFoot
    readonly property bool videoInMiniPlayer: mode === "library" && Player.hasVideo && !Player.listenOnly && playerNote.visible && !tvMode && !Theme.readerOpen
                                              && !_noteOver
    // (on Windows the video is above everything in the window: a menu or a
    // note open over the page would be under it; the ticket keeps a still)
    readonly property bool _noteOver: Theme.openDialogs > 0
    readonly property rect miniVideoRect: {
        // dependencies of the mapping below
        win.width; win.height; playerNote.x; playerNote.y; playerNote.width; sheet.width; sheet.height; rail.width
        playerNote.artworkGeometry
        // (the library still coming back, grown or sunk: where it will be)
        if (!videoInMiniPlayer || !win.librarySettled)
            return Qt.rect(0, 0, 0, 0)
        const a = playerNote.artworkItem
        if (!a)
            return Qt.rect(0, 0, 0, 0)
        const p = a.mapToItem(null, 0, 0)
        const q = a.mapToItem(null, a.width, a.height)
        return Qt.rect(Math.round(p.x), Math.round(p.y), Math.round(q.x - p.x), Math.round(q.y - p.y))
    }

    // the note's small window (round in the narrow rail) filled by the
    // picture, cropped as a cover is, without bands; the player's own fit
    // again in the card and in the player
    // (a menu opened over it, or only listening: as it was)
    readonly property bool videoSmall: mode === "library" && librarySettled && Player.hasVideo && playerNote.visible && !tvMode
    property real _panscanBefore: 0
    onVideoSmallChanged: {
        if (videoSmall) {
            _panscanBefore = Number(Player.tuning.panscan) || 0
            Player.setOption("panscan", 1.0)
        } else {
            Player.setOption("panscan", _panscanBefore)
        }
    }
    readonly property rect videoRect: mode === "video" || _videoStays ? Qt.rect(0, 0, width, height) : miniVideoRect

    Binding {
        target: VideoSurface
        property: "visible"
        // (listening only, there is no picture: the strip is in its place.
        // Windows: not until the first picture either — the native window
        // over the scene would show nothing, not even the stage, while a
        // torrent finds its peers)
        value: (((win.mode === "video" || win._videoStays) && !Player.listenOnly) || (win.videoInMiniPlayer && win.librarySettled))
               && (Player.pictureReady || !Platform.windows)
    }
    onVideoRectChanged: {
        if (videoRect.width > 0)
            // square: window regions are not anti-aliased (rounded ones look jagged)
            VideoSurface.setRect(videoRect.x, videoRect.y, videoRect.width, videoRect.height)
    }

    // The controls float in a transparent window above the native video window
    Window {
        id: overlay

        transientParent: win
        flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
        color: "transparent"

        x: win.x
        y: win.y
        width: win.width
        height: win.height
        visible: Platform.windows && win.mode === "video" && win.visible && win.visibility !== Window.Minimized

        onVisibleChanged: {
            if (visible)
                requestActivate()
            win.reownWindows()
        }
        // the controls window follows the main window's rounded corners
        Component.onCompleted: {
            Platform.prepareWindow(overlay, false)
            Platform.setWindowCorners(overlay, win.visibility === Window.Windowed, false)
            Platform.followWindow(overlay, win)
        }

        // (made at the first video, or once ARIS has opened)
        Later {
            id: videoControls
            anchors.fill: parent
            focus: true
            warm: Platform.windows && win.warmed >= 1
            readonly property bool wanted: Platform.windows && win.mode === "video"
            onWantedChanged: if (wanted) now()
            readonly property bool menuOpen: item !== null && item.menuOpen
            sourceComponent: VideoControls {
                onSettingsRequested: (page) => settingsWindow.open(page)
                visible: !win.tvMode
                // (they come as the library goes)
                opacity: 1 - win.libraryShown
                window: win
                pip: win.pip
                onPictureInPictureRequested: win.togglePip()
                onListenOnlyRequested: win.listenOnly(true)
                onCastRequested: castSheet.now().open()
                focus: true
                onBackRequested: {
                    if (win.visibility === Window.FullScreen && !win.tvMode)
                        win.showNormal()
                    win.playerShown = false
                }
                onCloseRequested: {
                    if (win.visibility === Window.FullScreen && !win.tvMode)
                        win.showNormal()
                    win.playerShown = false
                    Player.stop()
                }
                onMoreRequested: (button) => moreMenu.popupFrom(button, overlay.contentItem)
                MouseArea {
                    anchors.fill: parent
                    z: 1000
                    acceptedButtons: Qt.BackButton
                    // (once it is let go: going back hides this window, and a button let
                // go over a hidden one stayed down for good)
                onReleased: win.mouseBack()
                }
            }
        }

        ResizeHandles { window: win }

        DropArea {
            anchors.fill: parent
            function told(drag) {
                const its = drag.hasUrls && Array.from(drag.urls).some(u => /\.arise$/i.test(u.toString()))
                Theme.fileOver = its ? mapToItem(null, drag.x, drag.y) : null
            }
            onEntered: (drag) => told(drag)
            onPositionChanged: (drag) => told(drag)
            onExited: Theme.fileOver = null
            onDropped: (drop) => {
                Theme.fileDrop = Theme.fileOver
                Theme.fileOver = null
                if (drop.hasUrls)
                    win.openDropped(drop.urls)
            }
        }
    }

    // ---- in-scene video (Linux, macOS: libmpv render API) ----------------------

    MpvVideo {
        id: sceneVideo
        // the size it is shown at (Windows: the video's own window tells it)
        readonly property size shownSize: Qt.size(width * Screen.devicePixelRatio, height * Screen.devicePixelRatio)
        function reportSize() {
            if (!Platform.windows && visible && !win.videoInMiniPlayer)
                Player.setDisplaySize(shownSize.width, shownSize.height)
        }
        onShownSizeChanged: reportSize()
        onVisibleChanged: reportSize()
        // full window behind the controls, or the mini player artwork above the library
        x: win.videoInMiniPlayer ? win.miniVideoRect.x : 0
        y: win.videoInMiniPlayer ? win.miniVideoRect.y : 0
        width: win.videoInMiniPlayer ? win.miniVideoRect.width : win.width
        height: win.videoInMiniPlayer ? win.miniVideoRect.height : win.height
        visible: !Platform.windows && !Player.listenOnly
                 && (win.mode === "video" || (win.videoInMiniPlayer && win.librarySettled))
        z: win.videoInMiniPlayer ? 10 : -1
        // small, it has the corners of the artwork it sits in
        layer.enabled: win.videoInMiniPlayer
        layer.smooth: true
        layer.effect: ShaderEffect {
            readonly property size size: Qt.size(sceneVideo.width, sceneVideo.height)
            readonly property real radius: 0
            readonly property real exponent: 4.6
            readonly property real inset: 0
            fragmentShader: "qrc:/qt/qml/VISIV/shaders/squircleclip.frag.qsb"
        }
    }

    // ---- the subtitles in bubbles (Settings › Subtitles): drawn by ARIS ----------
    // (over the picture, under the controls; a track that keeps a look of its
    // own, ASS, is drawn by mpv, and so are the signs of any)
    SubtitleBubble {
        id: subtitleBubble
        // (on Windows the picture is a window of its own over this one: the
        // bubble goes on the controls')
        parent: win.popupHost
        z: parent === win.contentItem ? 0.5 : 1
        readonly property bool wanted: Settings.subtitleStyle === "bubble" && !(Player.subStyled && Settings.subtitleOwnLook)
                                       && win.mode === "video" && !Player.listenOnly && Player.tuning.subVisible !== false
        text: wanted ? Player.subText : ""
        frameHeight: win.height
        size: (Number(Player.tuning.subScale) || 1) * Settings.subtitleSize / 100
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        // (the controls in sight: over them, not behind)
        anchors.bottomMargin: Math.max(win.activeControls && win.activeControls.shown ? win.activeControls.barRoom : 0, win.height * (0.07 + 0.93 * Math.min(80, Settings.subtitleRise) / 100))
        Behavior on anchors.bottomMargin { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    }

    // ---- while a video opens: the stage ----------------------------------------
    // Until its first picture is drawn (a torrent can take a while to find its
    // peers) the player is the app's own ground, with the picture of what
    // opens in it, faint: not a see-through window, nor a black one.
    Item {
        id: stage
        anchors.fill: parent
        z: -0.5
        readonly property bool wanted: win.mode === "video" && !Player.listenOnly && !Player.pictureReady
        // (at once when it opens; it fades as the picture comes, a moment
        // after it: the video's window may take a frame or two to show it)
        opacity: 0
        visible: opacity > 0
        onWantedChanged: {
            if (wanted) {
                stageAway.stop()
                opacity = 1
            } else {
                stageAway.restart()
            }
        }
        SequentialAnimation {
            id: stageAway
            PauseAnimation { duration: Platform.windows ? 120 : 0 }
            NumberAnimation { target: stage; property: "opacity"; to: 0; duration: 420; easing.type: Easing.InOutSine }
        }
        readonly property color ground: Theme.dark ? Theme.ground : Theme.night
        readonly property string art: Player.url.toString().startsWith("file:") ? Theme.thumbnail(Player.url) : Addons.playingArt

        Rectangle { anchors.fill: parent; color: stage.ground }
        Image {
            id: stageArt
            anchors.fill: parent
            source: stage.visible ? stage.art : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            opacity: status === Image.Ready ? 0.3 : 0
            Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.OutCubic } }
            // (barely moving, while it waits)
            NumberAnimation on scale { from: 1.0; to: 1.06; duration: 40000; running: stage.visible; easing.type: Easing.OutSine }
        }
        // its edges into the ground, under the title and the controls
        Scrim {
            anchors.fill: parent
            visible: stageArt.opacity > 0
            overVideo: false
            color: stage.ground
            topAlpha: 0.75
            middleAlpha: 0.15
            middleAt: 0.45
            bottomAlpha: 0.9
        }
    }


    // (Linux and macOS: the picture is in the window's own scene)
    Later {
        id: sceneControls
        anchors.fill: parent
        z: 1
        warm: !Platform.windows && win.warmed >= 1
        readonly property bool wanted: !Platform.windows && win.mode === "video"
        onWantedChanged: if (wanted) now()
        readonly property bool menuOpen: item !== null && item.menuOpen
        readonly property bool shown: item === null || item.shown
        sourceComponent: VideoControls {
            onSettingsRequested: (page) => settingsWindow.open(page)
            pip: win.pip
            onPictureInPictureRequested: win.togglePip()
            onListenOnlyRequested: win.listenOnly(true)
            onCastRequested: castSheet.now().open()
            visible: !Platform.windows && win.mode === "video" && !win.tvMode
            // (they come as the library goes)
            opacity: 1 - win.libraryShown
            window: win
            onBackRequested: {
                if (win.visibility === Window.FullScreen && !win.tvMode)
                    win.showNormal()
                win.playerShown = false
            }
            // (as the Windows player's: it was missing here, so Close did nothing)
            onCloseRequested: {
                if (win.visibility === Window.FullScreen && !win.tvMode)
                    win.showNormal()
                win.playerShown = false
                Player.stop()
            }
            onMoreRequested: (button) => moreMenu.popupFrom(button, win.contentItem)
            MouseArea {
                anchors.fill: parent
                z: 1000
                acceptedButtons: Qt.BackButton
                // (once it is let go: going back hides this window, and a button let
                // go over a hidden one stayed down for good)
                onReleased: win.mouseBack()
            }
        }
    }

    // ---- library -------------------------------------------------------------

    // the page each section shows (the last one opened in it)
    property var sectionPages: ({ home: "home", music: "albums", video: "", read: "read", explore: "explore", lists: "playlists", studio: "studio",
                                  addons: "addons", calendar: "calendar", settings: "settings|1" })
    // a section's first page
    function firstPage(key) {
        return ({ home: "home", music: "albums", video: "movies", read: "read", explore: "explore", lists: "playlists", studio: "studio",
                  addons: "addons", calendar: "calendar", settings: "settings|" + settingsCategory })[key] || "home"
    }
    // ---- the rail's two sides ----
    // The player (your files) and online (Discover, Read, the add-ons, the
    // calendar). A page of the other side (from a search, a link) turns the
    // rail to it; Home is on both (Discover is Home's, below it).
    // the switch: that side's Home, each time (its overview, at the top)
    function openMode(mode) {
        if (mode !== Settings.navMode)
            Settings.navMode = mode
        navigateRoot("home")
    }
    // a rail tab: Discover scrolls Home to it, the others open their section
    function openRailTab(key) {
        // (Home on the player's side: its overview, never a page of online's)
        if (key === "settings")
            openSettings()
        else if (key === "discover" || (key === "home" && (Settings.navMode !== "online" || String(sectionPages.home).startsWith("discover"))))
            navigateRoot(key)
        else
            openSection(key)
    }
    function followSide() {
        // (Home's own pages are on both sides; an add-on's film, series or
        // pages and Discover are online's. From the page itself: the section
        // bound to it may not have followed yet)
        const sec = Theme.sectionOf(page)
        const kind = kindOf(page)
        const side = kind === "addon" || kind === "vaddon" || kind === "apage" || kind === "discover"
                     || (kind === "movies" && argOf(page) !== "") ? "online" : Theme.modeOf(sec)
        if (side === "")
            return
        if (Settings.navMode !== side)
            Settings.navMode = side
    }
    // Studio gone (this device unlinked, or hidden) while it was open: Home;
    // the example left on one of its films: Studio's first page
    Connections {
        target: Studio
        function onShownChanged() {
            if (!Studio.visible && win.currentSection === "studio")
                win.openSection("home")
            else if (!Studio.linked && !Studio.demo && win.currentSection === "studio" && win.page !== "studio")
                win.navigateRoot("studio")
            if (!Studio.linked && !Studio.demo && String(win.sectionPages.studio).startsWith("sfilm"))
                win.sectionPages = Object.assign({}, win.sectionPages, { studio: "studio" })
        }
    }
    readonly property string currentSection: Theme.sectionOf(page)
    // sections change vertically: a lower tab brings its page up from below,
    // a higher one brings it down
    property string shownSection: currentSection
    property string leavingSection: ""
    property int sectionDirection: 1
    property real sectionProgress: 1
    onCurrentSectionChanged: {
        if (currentSection === shownSection)
            return
        const order = Theme.sectionOrder
        sectionDirection = order.indexOf(currentSection) > order.indexOf(shownSection) ? 1 : -1
        leavingSection = shownSection
        shownSection = currentSection
        sectionSlide.restart()
    }
    NumberAnimation {
        id: sectionSlide
        target: win
        property: "sectionProgress"
        from: 0
        to: 1
        duration: 660
        easing.type: Easing.OutQuint
        onFinished: win.leavingSection = ""
    }
    function openSection(key) {
        // the open tab again: back to the section's first page
        if (key === currentSection) {
            navigateRoot(firstPage(key))
        } else {
            navDirection = 1
            page = sectionPages[key] || firstPage(key)
        }
    }
    function openMagnet() {
        urlPopup.magnet = true
        urlPopup.open()
    }

    // the ground the sheet lies on: the mood's paper, or the window's glass
    // with its grid. It stays while ARIS opens and the library settles on
    // it, and while the music player rises over it and sinks back; back
    // from a video it is there at once: the library settles on it, never on
    // the desktop seen through the window. (Under the stage, which covers it
    // while a video opens.)
    property real groundShown: 1
    // what was watched meanwhile is told to the lists as one comes back (under
    // the video's last picture), not while it plays
    Binding { target: Addons; property: "held"; value: win.mode === "video" }
    Binding { target: Library; property: "held"; value: win.mode === "video" }
    property string _modeBefore: "library"
    NumberAnimation { id: groundAway; target: win; property: "groundShown"; to: 0; duration: 300; easing.type: Easing.InOutQuad }
    // Windows: the video's own window stays a moment as it goes, until the
    // library has been laid out and drawn under it: what that takes happens
    // behind the last picture, and the library's coming is all movement
    property bool _leavingVideo: false
    property int _leavingFrames: 0
    // (and until a frame with the library in it is on the screen, so there is
    // never an empty page)
    property bool _fromVideo: false
    readonly property bool _videoStays: _leavingVideo || (_fromVideo && mode === "library")
    onLibrarySettledChanged: if (librarySettled) _fromVideo = false
    Timer { id: leavingVideo; interval: 300; onTriggered: win._leavingVideo = false }
    Connections {
        target: win
        enabled: win._videoStays
        function onFrameSwapped() {
            if (!win._leavingVideo) {
                if (win.libraryShown > 0.2)
                    win._fromVideo = false
            } else if (++win._leavingFrames < 3) {
                win.update()
            } else {
                leavingVideo.stop()
                win._leavingVideo = false
            }
        }
    }
    GlassPane {
        anchors.fill: parent
        z: -0.75
        // (under the music player once it has risen, nothing to see)
        visible: win.groundShown > 0.001 && nowPlaying.reveal < 1
        opacity: win.groundShown
        color: Theme.groundFill
        patternStrength: Theme.groundPattern
        cornerRadius: win.roundCorners ? Theme.windowCorner : 0
    }

    Item {
        id: library
        anchors.fill: parent
        // also while the player glides open or closed over it
        visible: win.libraryShown > 0.001 || win._leavingVideo || (nowPlaying.reveal > 0 && nowPlaying.reveal < 1)
        // (a trace of it while the video stays over it: drawn, and ready)
        opacity: win._leavingVideo ? 0.004 : win.libraryShown
        transform: Scale {
            origin.x: library.width / 2
            origin.y: library.height / 2
            xScale: win.libraryScale
            yScale: win.libraryScale
        }
        // (while it comes and goes: as one picture, so what lies on what does
        // not show through as it fades)
        layer.enabled: win._leavingVideo || (win.libraryShown > 0.001 && win.libraryShown < 1)


        Rail {
            id: rail
            window: win
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            // (always folded: the sections as bookmarks at the sheet's edge, the
            // rest as icons above and below them)
            compact: true
            folded: true
            homeAtDiscover: win.homeAtDiscover
            width: implicitWidth
            z: 5
            current: win.currentSection
            page: win.page
            mode: Settings.navMode
            onSectionClicked: (key) => win.openRailTab(key)
            onNavigate: (target) => win.navigateRoot(target)
            onSettingsRequested: settingsWindow.open()
            onTvRequested: win.enterTv()
            onOpenPlayer: (tab) => win.showPlayer(tab)
            notesOpen: notesPanel.opened
            onOpenNotes: (note) => notesPanel.opened ? notesPanel.close() : notesPanel.openFrom(note, false)
        }

        // the window's frame above the sheet: back and forward, the menus,
        // the window's buttons (outside the content)
        Toolbar {
            id: toolbar
            // (above the sheet: what the search finds hangs over it)
            z: 30
            anchors { top: parent.top; left: rail.right; right: parent.right }
            window: win
            leadingInset: Platform.mac && win.lightsEnd > 0 ? Math.max(0, win.lightsEnd + Theme.dp(14) - rail.width) : 0
            backTitle: win.mode === "library" && win.backTarget !== "" ? win.pageTitle(win.backTarget) : ""
            showViewMode: ["folders", "network", "albums", "artists", "genres", "movies", "clips", "playlists"].indexOf(win.page) >= 0
                          || win.page.startsWith("folders|") || win.page.startsWith("network|")
            onOpenAddonLink: (link, addonUrl) => addonLink.open(link, addonUrl)
            onBack: win.goBack()
            onToggleQueue: win.showPlayer(1)
            onOpenMenu: (button) => moreMenu.popupFrom(button, win.contentItem)
            notesOpen: notesPanel.opened
            onOpenNotes: (note) => notesPanel.opened ? notesPanel.close() : notesPanel.openFrom(note, true)
            // the search and the way in, above the sheet where its pages begin
            contentLeft: Theme.pageMargin
            showOpen: Settings.navMode !== "online"
            mode: Settings.navMode
            onModeClicked: (mode) => win.openMode(mode)
            onOpenFiles: win.openFiles()
            onOpenFolderToPlay: win.openFolderToPlay()
            onOpenUrl: { urlPopup.magnet = false; urlPopup.open() }
            onOpenMagnet: win.openMagnet()
            onNavigate: (target) => win.navigate(target)
            onSearchCleared: if (win.page.startsWith("search|") && !toolbar.searching) win.goBack()
            onSearchAll: (query) => {
                if (win.page.startsWith("search|"))
                    win.page = "search|" + query
                else
                    win.navigate("search|" + query)
            }
        }

        // a note that comes while ARIS is open, at the top of the sheet
        NoticeBanner {
            anchors.top: toolbar.bottom
            anchors.right: parent.right
            anchors.topMargin: Theme.dp(18)
            anchors.rightMargin: Theme.dp(34)
            width: Math.min(Theme.dp(372), parent.width - rail.width - Theme.dp(48))
            z: 40
            held: win.mode !== "library" || Qt.application.state !== Qt.ApplicationActive || notesPanel.opened
            onNavigateTo: (target) => win.navigate(target)
        }

        // the sheet: the sections, one under the other
        Item {
            id: sheet
            x: rail.width
            y: Theme.toolbarHeight
            width: library.width - x - Theme.dp(16)
            height: library.height - y - Theme.dp(16)

            // paper, or milky glass with the window's grid going on through it
            GlassPane {
                id: sheetFace
                anchors.fill: parent
                cornerRadius: Theme.dp(28)
                color: Theme.sheetFill
                patternStrength: Theme.sheetPattern
                rimStrength: Theme.glass ? 1 : 0
                origin: Qt.point(sheet.x, sheet.y)
            }

            Item {
                id: pages
                anchors.fill: parent
                clip: true
                // on glass the corners cannot be painted over: the pages are cut
                // to the sheet's round corners
                layer.enabled: Theme.glass
                layer.effect: ShaderEffect {
                    readonly property size size: Qt.size(pages.width, pages.height)
                    readonly property real radius: Theme.dp(28)
                    readonly property real exponent: 2
                    readonly property real inset: 0
                    fragmentShader: "qrc:/qt/qml/VISIV/shaders/squircleclip.frag.qsb"
                }
                Repeater {
                    id: sectionRepeater
                    model: Theme.sectionOrder
                    delegate: SectionHost {
                        required property string modelData
                        arisSection: modelData
                        page: win.sectionPages[modelData] || win.firstPage(modelData)
                        trail: win.trails[modelData] || []
                        navDirection: win.navDirection
                        width: pages.width
                        height: pages.height
                        readonly property bool shown: modelData === win.shownSection
                        readonly property bool leaving: modelData === win.leavingSection
                        visible: shown || leaving
                        // (once shown, it stays)
                        property bool seen: false
                        awake: shown || seen
                        readonly property bool early: win.warmed > 2 + index
                        required property int index
                        onEarlyChanged: if (early) warm()
                        onShownChanged: if (shown) { seen = true; stickerSheet.page = stickers }
                        Component.onCompleted: if (shown) { seen = true; stickerSheet.page = stickers }
                        y: shown ? win.sectionDirection * pages.height * (1 - win.sectionProgress)
                                 : (leaving ? -win.sectionDirection * pages.height * win.sectionProgress : 0)
                        onNavigate: (target) => win.navigate(target)
                        onOpenFiles: win.openFiles()
                        onOpenUrl: { urlPopup.magnet = false; urlPopup.open() }
                        onOpenMagnet: win.openMagnet()
                        onOpenFolderToPlay: win.openFolderToPlay()
                        onSettingsRequested: (page) => settingsWindow.open(page)
                        onIntroRequested: intro.now().open()
                        onTvRequested: win.enterTv()
                    }
                }
                // the holiday: a web (snowflakes, a blossoming branch) in the sheet's corner
                Image {
                    // (under what the page has there, not over its words)
                    z: -1
                    visible: Theme.festiveOn
                    anchors.right: parent.right
                    anchors.top: parent.top
                    width: Theme.dp(150)
                    height: width
                    mirror: true
                    source: "qrc:/stickers/" + Theme.festiveSet.corner + (Theme.dark ? ".png" : "-ink.png")
                    sourceSize: Qt.size(256, 256)
                    opacity: Theme.dark ? 0.28 : 0.4
                    smooth: true
                    asynchronous: true
                    Accessible.ignored: true
                }
            }

            // the sheet of stickers, over the pages while it is out
            StickerSheet {
                id: stickerSheet
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.dp(24)
                z: 20
            }
            Connections {
                target: Theme
                function onStickingChanged() {
                    if (!Theme.sticking)
                        return
                    if (settingsWindow.visible)
                        settingsWindow.close()
                    if (win.shownSection === "settings")
                        win.navigate("home")
                }
            }

            // the sheet's corners, over its pages (paper)
            SquircleCorners {
                visible: !Theme.glass
                anchors.fill: parent
                cornerRadius: Theme.corner(Theme.dp(28))
                smoothness: Theme.cornerSmoothness
                fillColor: Theme.ground
            }
            // its shadow over them (the corners are flat ground color: under
            // the shadow they showed as a lighter square); clear inside
            Shade {
                target: sheetFace
                hollow: true
                cornerRadius: Theme.dp(28)
                strength: 0.18
                spread: Theme.dp(34)
                offsetY: Theme.dp(18)
            }

            // a torrent opening, or why it could not
            TorrentPill {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.dp(28) + Theme.playerRoom
                z: 21
            }

            OsdPill {
                id: libraryOsd
                themed: true
                anchors.horizontalCenter: parent.horizontalCenter
                y: Theme.dp(16)
                z: 20
            }
        }


        // (the foot of the page in its place)
        PlayerFoot {
            id: playerFoot
            readonly property bool wanted: (!Player.idle || Player.reloading)
            onWantedChanged: if (wanted) appear()
            visible: wanted
            x: sheet.x
            y: sheet.y + sheet.height - height
            width: sheet.width
            z: 19
            page: win.page
            showsVideo: win.videoInMiniPlayer
            onOpenPlayer: (tab) => win.showPlayer(tab)
            onCloseRequested: Player.stop()
        }
        Binding {
            target: Theme
            property: "playerRoom"
            value: playerFoot.wanted ? playerFoot.room + Theme.dp(8) : 0
        }


        DropArea {
            anchors.fill: parent
            function told(drag) {
                const its = drag.hasUrls && Array.from(drag.urls).some(u => /\.arise$/i.test(u.toString()))
                Theme.fileOver = its ? mapToItem(null, drag.x, drag.y) : null
            }
            onEntered: (drag) => told(drag)
            onPositionChanged: (drag) => told(drag)
            onExited: Theme.fileOver = null
            onDropped: (drop) => {
                Theme.fileDrop = Theme.fileOver
                Theme.fileOver = null
                if (drop.hasUrls)
                    win.openDropped(drop.urls)
            }
        }
    }

    // ---- audio player --------------------------------------------------------

    NowPlaying {
        id: nowPlaying
        anchors.fill: parent
        // rises from the mini player and settles; closing, it sinks back
        property real reveal: win.mode === "audio" ? 1 : 0
        Behavior on reveal { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
        // (TV mode has its own)
        visible: reveal > 0 && !win.tvMode
        opacity: Math.min(1, reveal * 1.6)
        // (it grows out of the mini player, or rises from below without one)
        readonly property point from: {
            playerNote.x; playerNote.y; playerNote.width; playerNote.height; rail.height; win.width; win.height
            // (playerNote.visible is false while the library is away: what it is shown by)
            const note = !Player.idle || Player.reloading
            return note ? playerNote.mapToItem(win.contentItem, playerNote.width / 2, playerNote.height / 2)
                        : Qt.point(win.width / 2, win.height)
        }
        transform: [
            Scale { origin.x: nowPlaying.from.x; origin.y: nowPlaying.from.y; xScale: 0.9 + 0.1 * nowPlaying.reveal; yScale: xScale },
            Translate { y: (1 - nowPlaying.reveal) * Theme.dp(!Player.idle ? 24 : 80) }
        ]
        focus: win.mode === "audio"
        window: win
        tab: win.playerTab
        // (the window's round corners: the room cut to them)
        layer.enabled: win.roundCorners && visible
        layer.effect: ShaderEffect {
            readonly property size size: Qt.size(nowPlaying.width, nowPlaying.height)
            readonly property real radius: Theme.windowCorner
            readonly property real exponent: 2
            readonly property real inset: 0
            fragmentShader: "qrc:/qt/qml/VISIV/shaders/squircleclip.frag.qsb"
        }
        onTabChanged: win.playerTab = tab
        onCloseRequested: win.playerShown = false
        onMoreRequested: (button) => moreMenu.popupFrom(button, win.contentItem)
    }

    // Leer: the reader, over everything (the rail, the player, TV mode)
    readonly property Item reader: readerLater.item
    Later {
        id: readerLater
        anchors.fill: parent
        z: 99000
        warm: win.warmed >= 14
        sourceComponent: ReaderView { tv: win.tvMode }
    }
    Connections {
        target: Reader
        function onReadRequested(work, chapter, chapters) { readerLater.now().open(work, chapter, chapters) }
        function onDownloadFinished(name, error) {
            win.osd(error ? qsTr("“%1” could not be downloaded").arg(name) : qsTr("“%1” is ready to read offline").arg(name))
        }
    }

    // (above everything, the mouse's back button area too: the edges are theirs)
    ResizeHandles { window: win; z: 100002 }

    Shortcuts { }

    // Get Info (from any page's menu, the player's and the video's)
    // ---- TV mode's screens ----
    // the music in TV mode, for the controller
    Loader {
        id: tvMusic
        anchors.fill: parent
        active: win.tvMode
        visible: win.tvMode && win.mode === "audio"
        z: 41
        sourceComponent: TvMusic {
            onClosed: win.playerShown = false
        }
    }
    // (made only for TV mode: nothing of it works for the desktop)
    Loader {
        id: tvShell
        anchors.fill: parent
        active: win.tvMode
        visible: win.tvMode && win.mode === "library"
        z: 40
        function handle(name, text) { return item ? item.handle(name, text) : false }
        // (1 unit = 1 px of a 1080-line screen)
        onHeightChanged: TvStyle.u = Math.max(0.5, height / 1080)
        Component.onCompleted: TvStyle.u = Math.max(0.5, height / 1080)
        sourceComponent: TvShell {
            onExitTv: win.exitTv()
            onShowPlayer: win.showPlayer(-1)
            onSourcesFor: (item) => win.tvSources(item)
        }
    }
    Item {
        parent: win.popupHost
        anchors.fill: parent
        z: 90
        Loader {
            id: tvPlayer
            anchors.fill: parent
            active: win.tvMode
            function say(...words) { if (item) item.say(...words) }
            function handle(name) { if (item) item.handle(name) }
            function close() { if (item) item.close() }
            sourceComponent: TvPlayer {
            visible: win.tvMode && win.mode === "video"
            onClosed: win.playerShown = false
            onTracksRequested: win.tvTracks()
            onOptionsRequested: win.tvPlayerOptions()
            onAudioRequested: win.tvAudio()
            onSubtitlesRequested: win.tvSubtitles()
            }
        }
        TvSheet { id: tvSheet }
        // B held: how long until the desktop
        Rectangle {
            id: holdPill
            visible: opacity > 0
            opacity: win.tvMode && Gamepad.holdingBack ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
            z: 60
            anchors.horizontalCenter: parent.horizontalCenter
            y: TvStyle.px(44)
            height: TvStyle.px(64)
            width: holdRow.implicitWidth + TvStyle.px(56)
            radius: height / 2
            color: TvStyle.note
            // (filling, inside its round ends, exactly as long as B has to stay
            // down: it went down a quarter of a second before this shows)
            Rectangle {
                id: holdFill
                anchors.verticalCenter: parent.verticalCenter
                x: TvStyle.px(3)
                height: parent.height - TvStyle.px(6)
                radius: height / 2
                color: Theme.alpha(TvStyle.ink, 0.2)
                width: 0
                visible: width > 0
            }
            SoftRect {
                anchors.fill: parent
                radius: parent.radius
                color: "transparent"
                border.width: Math.max(1, TvStyle.px(2))
                border.color: Theme.alpha(TvStyle.ink, 0.14)
            }
            NumberAnimation {
                id: holdFillAnim
                target: holdFill; property: "width"
                duration: Gamepad.holdBackTime - 250
                // (the pill full is the moment it leaves: not a moment after)
                onFinished: if (Gamepad.holdingBack) win.exitTv()
            }
            Connections {
                target: Gamepad
                function onHoldingBackChanged() {
                    holdFillAnim.stop()
                    if (Gamepad.holdingBack) {
                        const full = holdPill.width - TvStyle.px(6)
                        holdFill.width = Math.max(holdFill.height, full * 250 / Gamepad.holdBackTime)
                        holdFillAnim.from = holdFill.width
                        holdFillAnim.to = full
                        holdFillAnim.start()
                    } else {
                        holdFill.width = 0
                    }
                }
            }
            Row {
                id: holdRow
                anchors.centerIn: parent
                spacing: TvStyle.px(12)
                TvGlyph { anchors.verticalCenter: parent.verticalCenter; action: "back"; size: TvStyle.px(34) }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Keep holding to go back to the desktop")
                    color: TvStyle.ink
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(22)
                    font.weight: Font.Bold
                }
            }
        }
        TvPrompt {
            id: tvPrompt
            onAccepted: win.enterTv()
            // (answered no: what waited behind the question)
            onOpenedChanged: if (!opened) Qt.callLater(win.noteWhatsNew)
        }
        TvMotionPrompt { id: tvMotionPrompt }
    }

    Later {
        id: getInfoLater
        sourceComponent: GetInfoWindow {
            transientParent: win
            onVisibleChanged: if (visible) win.reownWindows()
        }
    }

    // Windows: the settings and Get Info belong to the video controls' window
    // while it is shown (above it, and their clicks theirs), else to this one
    function reownWindows() {
        if (!Platform.windows)
            return
        const owner = overlay.visible ? overlay : win
        for (const w of [settingsWindow, getInfoLater.item])
            if (w && w.visible)
                Platform.setOwner(w, owner)
    }
    Connections {
        target: Tags
        function onEditorRequested(urls) { if (urls.length > 0) getInfoLater.now().edit(urls) }
    }

    // ---- menus and dialogs ---------------------------------------------------

    GlassMenu {
        id: moreMenu
        themed: win.mode !== "video"
        width: Theme.dp(240)
        parent: (win.mode === "video" && Platform.windows) ? overlay.contentItem : win.contentItem

        // below the button when it fits, otherwise above it, and never out
        // of the window (the menu scrolls if neither side has room)
        property Item _button: null
        property Item _container: null
        function popupFrom(button, container) {
            _button = button
            _container = container
            placeFrom()
            open()
            Qt.callLater(placeFrom)   // the entries are laid out once it shows
        }
        onFullHeightChanged: if (visible && _button) placeFrom()
        onClosed: _button = null
        function placeFrom() {
            const button = _button, container = _container
            if (!button || !container)
                return
            const gap = Theme.dp(6), m = Theme.dp(8)
            const top = button.mapToItem(container, 0, 0)
            const below = top.y + button.height + gap
            const h = fullHeight
            x = Math.max(m, Math.min(container.width - width - m, top.x + button.width - width))
            anchorPoint = Qt.point(-1, -1)
            anchorBottom = -1
            if (below + h + m <= container.height) {
                maxHeight = container.height - below - m
                y = below
                growFrom = Qt.point(top.x + button.width / 2 - x, 0)
            } else if (top.y - gap - h >= m) {
                maxHeight = top.y - gap - m
                growFrom = Qt.point(top.x + button.width / 2 - x, h)
                anchorBottom = top.y - gap   // stays put while the menu settles
                y = anchorBottom - h
            } else if (h + 2 * m <= container.height) {
                // neither side has room: the whole menu, as low as it fits
                maxHeight = container.height - 2 * m
                y = container.height - h - m
                growFrom = Qt.point(top.x + button.width / 2 - x, Math.max(0, Math.min(h, top.y - y)))
            } else {
                // taller than the window: all of it, scrolling
                maxHeight = container.height - 2 * m
                y = m
                growFrom = Qt.point(top.x + button.width / 2 - x, 0)
            }
        }

        GlassMenu.Entry { text: qsTr("Open File…"); trailingText: "Ctrl+O"; onClicked: win.openFiles() }
        GlassMenu.Entry { text: qsTr("Open URL…"); trailingText: "Ctrl+U"; onClicked: { urlPopup.magnet = false; urlPopup.open() } }
        GlassMenu.Entry { text: qsTr("Open Folder…"); trailingText: "Ctrl+Shift+O"; onClicked: win.openFolderToPlay() }
        GlassMenu.Entry { visible: !Theme.sober && win.mode === "library"; text: qsTr("Stickers…"); onClicked: Theme.sticking = true }
        GlassMenu.Separator { }
        GlassMenu.Entry {
            text: qsTr("Stop")
            enabled: !Player.idle
            onClicked: Player.stop()
        }
        GlassMenu.Entry {
            visible: Player.hasVideo
            text: Player.listenOnly ? qsTr("Show the Picture") : qsTr("Listen Only")
            trailingText: "B"
            onClicked: win.listenOnly(!Player.listenOnly)
        }
        GlassMenu.Entry {
            visible: !Player.idle && Player.url.toString().startsWith("file:")
            text: qsTr("Get Info…")
            trailingText: "Ctrl+Shift+I"
            onClicked: Tags.openEditor([Player.url.toString()])
        }
        GlassMenu.Entry {
            visible: !Player.idle
            text: qsTr("Sound and Equalizer…")
            trailingText: Settings.equalizer ? qsTr("EQ on") : ""
            onClicked: settingsWindow.open(3)
        }
        GlassMenu.Entry { text: qsTr("Play on a TV…"); onClicked: castSheet.now().open() }
        GlassMenu.Entry {
            // (the player's: VS is for what plays)
            visible: Settings.labsVersus && (Mirror.available || Mirror.active) && win.mode === "video"
            text: Mirror.active ? qsTr("End VS Mode") : qsTr("VS Mode: Also on the Other Monitor")
            onClicked: Mirror.toggle(win)
        }
        GlassMenu.Entry { text: qsTr("Search Everything…"); trailingText: "Ctrl+K"; onClicked: quickSearch.open() }
        GlassMenu.Entry { text: qsTr("Keyboard Shortcuts"); trailingText: "?"; onClicked: shortcutsSheet.now().open() }
        GlassMenu.Entry { text: qsTr("Settings"); trailingText: "Ctrl+,"; onClicked: settingsWindow.open() }
        GlassMenu.Separator { }
        GlassMenu.Entry { text: qsTr("Quit"); trailingText: "Ctrl+Q"; onClicked: Platform.requestExit() }
    }

    // open a link (or a magnet link): a printed note in Explore's ink
    T.Popup {
        id: urlPopup
        onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))
        property bool magnet: false
        onClosed: magnet = false
        readonly property var sec: Theme.sections.explore
        readonly property bool looksMagnet: magnet || urlInput.text.trim().toLowerCase().startsWith("magnet:")
        parent: win.contentItem
        anchors.centerIn: parent
        width: Math.min(Theme.dp(520), win.width - Theme.dp(48))
        padding: Theme.dp(28)
        topPadding: Theme.dp(26)
        implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
        modal: true
        focus: true
        closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside

        onOpened: { urlInput.text = ""; urlInput.forceActiveFocus() }
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160; easing.type: Easing.OutQuad }
            NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120; easing.type: Easing.InQuad }
            NumberAnimation { property: "scale"; from: 1; to: 0.97; duration: 120; easing.type: Easing.InQuad }
        }

        T.Overlay.modal: SoftRect {
            radius: Theme.mainCorner
            color: Qt.rgba(0.12, 0.09, 0.08, 0.32)
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }

        background: PaperNote { printColor: urlPopup.sec.deep }

        contentItem: ColumnLayout {
            spacing: 0
            Label {
                Layout.fillWidth: true
                text: urlPopup.magnet ? qsTr("Torrent") : qsTr("Play from a link")
                font.pixelSize: Theme.dp(12)
                font.weight: Font.Bold
                font.letterSpacing: Theme.dp(12) * 0.14
                font.capitalization: Font.AllUppercase
                color: urlPopup.sec.deep
            }
            Label {
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(4)
                text: urlPopup.magnet ? qsTr("Open a Magnet Link") : qsTr("Open URL")
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(28)
                font.weight: Font.Bold
                font.letterSpacing: -0.025 * Theme.dp(28)
                color: Theme.ink
                Accessible.role: Accessible.Heading
            }
            SoftRect {
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(18)
                implicitHeight: Theme.dp(50)
                radius: Theme.dp(17)
                color: Theme.alpha(urlPopup.sec.soft, 0.7)
                border.width: urlInput.activeFocus ? Theme.dp(2) : Math.max(1, Theme.dp(1.5))
                border.color: urlInput.activeFocus ? urlPopup.sec.deep : Theme.alpha(urlPopup.sec.deep, 0.3)
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.dp(16)
                    anchors.rightMargin: Theme.dp(14)
                    spacing: Theme.dp(12)
                    Item {
                        Layout.preferredWidth: Theme.dp(20)
                        Layout.preferredHeight: Theme.dp(20)
                        IconLabel {
                            anchors.centerIn: parent
                            visible: !urlPopup.looksMagnet
                            text: Icons.stream
                            font.pixelSize: Theme.dp(19)
                            color: urlPopup.sec.deep
                        }
                        MagnetGlyph {
                            anchors.centerIn: parent
                            visible: urlPopup.looksMagnet
                            color: urlPopup.sec.deep
                            size: Theme.dp(19)
                        }
                    }
                    TextInput {
                        id: urlInput
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.dp(15)
                        color: Theme.ink
                        selectionColor: Theme.alpha(urlPopup.sec.fill, 0.9)
                        selectedTextColor: Theme.ink
                        selectByMouse: true
                        Accessible.role: Accessible.EditableText
                        Accessible.name: urlPopup.magnet ? qsTr("Magnet link") : qsTr("Link")
                        onAccepted: openButton.clicked()
                        Keys.onEscapePressed: urlPopup.close()
                        Label {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            visible: urlInput.text.length === 0
                            text: urlPopup.magnet ? "magnet:?xt=urn:btih:…" : qsTr("https://… or a magnet link")
                            color: Theme.inkSoft
                            font.pixelSize: Theme.dp(15)
                        }
                    }
                }
            }
            // what will happen with it
            Label {
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(10)
                Layout.leftMargin: Theme.dp(4)
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(13)
                color: Theme.inkSoft
                text: urlPopup.looksMagnet
                      ? (Settings.torrentStorage === 0
                         ? (Settings.torrentCacheLimit > 0 ? qsTr("Plays while it downloads, through a %1 GB cache emptied when Aris closes.").arg(Settings.torrentCacheLimit)
                                                           : qsTr("Plays while it downloads, through a cache emptied when Aris closes."))
                         : qsTr("Plays while it downloads into your folder."))
                        + (Settings.torrentNoSharing ? " " + qsTr("Nothing is shared.") : "")
                      : qsTr("Videos, music, radio and live streams. YouTube and other sites play through yt-dlp when it is installed.").replace("yt-dlp", "yt-\u2060dlp")
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(22)
                spacing: Theme.dp(10)
                Label {
                    visible: urlPopup.looksMagnet
                    text: qsTr("Torrent settings")
                    font.pixelSize: Theme.dp(13)
                    font.weight: Font.DemiBold
                    font.underline: true
                    color: urlPopup.sec.deep
                    Accessible.role: Accessible.Link
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -Theme.dp(6)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { urlPopup.close(); settingsWindow.open(7) }
                    }
                }
                Item { Layout.fillWidth: true }
                PillButton {
                    visible: Hosts.listAddress(urlInput.text).length > 0
                    text: qsTr("Make a Playlist")
                    onClicked: { const u = urlInput.text.trim(); urlPopup.close(); Hosts.openList(u) }
                }
                PillButton { text: qsTr("Cancel"); onClicked: urlPopup.close() }
                PillButton {
                    id: openButton
                    accent: true
                    text: qsTr("Open")
                    enabled: urlInput.text.trim().length > 0
                    opacity: enabled ? 1 : 0.45
                    onClicked: {
                        const link = urlInput.text.trim()
                        if (!addonLink.take(link))
                            Player.openUrl(link)
                        urlPopup.close()
                    }
                }
            }
        }
    }

    // The settings are a page (SettingsPage, "settings|<category>"), a tab at
    // the rail's foot. What used to open their window opens the page.
    QtObject {
        id: settingsWindow
        readonly property bool visible: false
        readonly property bool active: false
        function open(page) { win.openSettings(page) }
        function close() {}
    }
    // the category last looked at
    property int settingsCategory: 1
    function openSettings(category) {
        if (category !== undefined && category !== null && category >= 0)
            settingsCategory = Math.min(10, category)
        // (from the player: the library, what plays going on)
        if (win.mode !== "library")
            win.playerShown = false
        navigateRoot("settings|" + settingsCategory)
    }

    // the popups over everything: in the player (Windows), the overlay's
    // window (the video's own window would cover them)
    readonly property Item popupHost: (win.mode === "video" && Platform.windows) ? overlay.contentItem : win.contentItem
    // every shortcut (? or F1)
    Later { id: shortcutsSheet; readonly property bool opened: item !== null && item.opened; sourceComponent: ShortcutsSheet { parent: win.popupHost } }
    // Play on a TV
    Later { id: castSheet; sourceComponent: CastSheet { parent: win.popupHost } }
    Connections {
        target: Cast
        function onMessage(text) { win.osd(text) }
    }
    // Ctrl+K: search everything, run a command
    QuickSearch {
        id: quickSearch
        parent: win.popupHost
        commands: [
            { id: "open-file", title: qsTr("Open File…"), keys: "Ctrl+O", words: "play" , glyph: Icons.add },
            { id: "open-url", title: qsTr("Open URL…"), keys: "Ctrl+U", words: "link stream web" , glyph: Icons.stream },
            { id: "open-folder", title: qsTr("Play a Folder…"), keys: "Ctrl+Shift+O", words: "open" , glyph: Icons.folder },
            { id: "night", title: Settings.nightMode ? qsTr("Turn Night Mode Off") : qsTr("Turn Night Mode On"), keys: "D", words: "audio volume dialogue loud compressor" , glyph: Icons.volume_medium },
            { id: "crop", title: Settings.autoCrop ? qsTr("Show the Whole Frame") : qsTr("Crop Black Bars"), keys: "C", words: "letterbox ultrawide crop zoom picture" , glyph: Icons.aspect_ratio },
            { id: "cast", title: qsTr("Play on a TV…"), keys: "", words: "cast chromecast dlna television tv send", glyph: Icons.renderer },
            { id: "shortcuts", title: qsTr("Keyboard Shortcuts"), keys: "?", words: "keys help" , glyph: Icons.info },
            { id: "stickers", title: qsTr("Your sheet of stickers"), keys: "", words: "stickers decorate decoration holiday", glyph: Icons.sparkle },
            { id: "settings", title: qsTr("Settings"), keys: "Ctrl+,", words: "preferences options" , glyph: Icons.settings },
            { id: "intro", title: qsTr("Show the Introduction"), keys: "", words: "help welcome tour" , glyph: Icons.sparkle },
            { id: "go|home", title: qsTr("Go to Home"), keys: "", words: "page" , glyph: Icons.home },
            { id: "go|discover", title: qsTr("Go to Discover"), keys: "", words: "page add-ons addons catalogs" , glyph: Icons.topbar_discover },
            { id: "go|movies", title: qsTr("Go to Movies & Shows"), keys: "", words: "page films series" , glyph: Icons.topbar_video },
            { id: "go|albums", title: qsTr("Go to Albums"), keys: "", words: "page music" , glyph: Icons.album_cover },
            { id: "go|artists", title: qsTr("Go to Artists"), keys: "", words: "page music" , glyph: Icons.artist },
            { id: "go|songs", title: qsTr("Go to Songs"), keys: "", words: "page music" , glyph: Icons.topbar_music },
            { id: "go|playlists", title: qsTr("Go to Playlists"), keys: "", words: "page music" , glyph: Icons.playlist },
            { id: "go|recents", title: qsTr("Go to Recents"), keys: "", words: "page history" , glyph: Icons.time },
            { id: "go|addons", title: qsTr("Go to Add-ons"), keys: "", words: "page addons extensions catalogs manifest", glyph: Icons.stream },
            { id: "go|calendar", title: qsTr("Go to Calendar"), keys: "", words: "page episodes series dates week month" , glyph: Icons.calendar },
            { id: "go|folders", title: qsTr("Go to Folders"), keys: "", words: "page files" , glyph: Icons.folder },
        ]
        onNavigateRequested: (target) => {
            win.playerShown = false
            win.navigate(target)
        }
        onCommandRequested: (id) => win.runCommand(id)
    }
    function runCommand(id) {
        // (for testing: the player opened and left again, eight times)
        // (several, one after another: "tv;pad:down,right")
        if (id.indexOf(";") >= 0) {
            const parts = id.split(";")
            cmdQueue.rest = parts.slice(1)
            cmdQueue.start()
            id = parts[0]
        }
        if (id === "tv") { win.enterTv(); return }
        if (id.startsWith("pad:")) { Gamepad.inject(id.slice(4)); return }
        if (id.startsWith("prompt")) { whatsNew.close(); tvPrompt.open("Xbox Wireless Controller", "test"); return }
        if (id.startsWith("settings:")) {
            settingsWindow.open(parseInt(id.slice(9)))
            return
        }
        // (for testing: what comics are translated with, got; VS mode, on)
        if (id.startsWith("lens:")) { Lens.install(id.slice(5).split(",")); return }
        if (id === "vs") { Mirror.toggle(win); return }
        if (id === "vsnext") { Mirror.chooseNext(win); return }
        if (id === "cycle") {
            cycleTimer.left = 8
            cycleTimer.start()
            return
        }
        // (for testing: what a note does when it is clicked)
        if (id.startsWith("nav|")) {
            win.playerShown = false
            win.navigate(id.slice(4))
            return
        }
        if (id.startsWith("go|")) {
            win.playerShown = false
            win.navigateRoot(id.slice(3))
            return
        }
        switch (id) {
        case "open-file": win.openFiles(); break
        case "stickers": Theme.sticking = true; break
        case "open-url": urlPopup.open(); break
        case "open-folder": win.openFolderToPlay(); break
        case "night":
            Settings.nightMode = !Settings.nightMode
            win.osd(Settings.nightMode ? qsTr("Night mode: quiet dialogue louder, loud scenes softer") : qsTr("Night mode off"))
            break
        case "crop":
            Settings.autoCrop = !Settings.autoCrop
            win.osd(Settings.autoCrop ? qsTr("Black bars are cropped when the picture has them") : qsTr("The whole frame is shown"))
            break
        case "cast": castSheet.now().open(); break
        case "shortcuts": shortcutsSheet.now().open(); break
        case "settings": settingsWindow.open(); break
        case "intro": intro.now().open(); break
        }
    }

    // (measuring, with --trace: each change between the library and the player,
    // how long its handlers take and when the first frames after it come)
    Item {
        id: traceMode
        readonly property bool on: Qt.application.arguments.indexOf("--trace") >= 0
        // the interface stopped: a timer that comes late says for how long
        property real lastTick: 0
        Timer {
            interval: 16; repeat: true; running: traceMode.on
            onTriggered: {
                const now = Date.now()
                if (traceMode.lastTick > 0 && now - traceMode.lastTick > 80)
                    console.warn("trace interface stopped " + (now - traceMode.lastTick) + " ms (" + win.mode + ")")
                traceMode.lastTick = now
            }
        }
        property real t0: 0
        property int frames: 3
        property string what: ""
        Connections {
            target: win
            enabled: traceMode.on
            function onModeChanged() {
                traceMode.what = win.mode
                traceMode.frames = 0
                traceMode.t0 = Date.now()
                Qt.callLater(() => console.warn("trace to " + traceMode.what + ": handlers " + (Date.now() - traceMode.t0) + " ms"))
            }
            function onFrameSwapped() {
                if (traceMode.frames >= 3)
                    return
                traceMode.frames++
                console.warn("trace to " + traceMode.what + ": frame " + traceMode.frames + " at " + (Date.now() - traceMode.t0) + " ms")
            }
        }
    }

    Timer {
        id: cmdQueue
        property var rest: []
        interval: 2500
        repeat: true
        onTriggered: {
            if (rest.length === 0) { stop(); return }
            const next = rest[0]
            rest = rest.slice(1)
            win.runCommand(next)
        }
    }
    Timer {
        id: cycleTimer
        property int left: 0
        interval: 2500; repeat: true
        onTriggered: {
            if (left-- <= 0) { stop(); return }
            win.playerShown = !win.playerShown
        }
    }
    // (--cycle, with something playing: by itself, 8 s after it opens)
    Timer {
        interval: 8000
        running: Qt.application.arguments.indexOf("--cycle") >= 0
        onTriggered: { cycleTimer.left = 8; cycleTimer.start() }
    }

    // the introduction: the first time, once the window has settled
    Later { id: intro; readonly property bool opened: item !== null && item.opened; sourceComponent: Intro { } }
    Timer {
        interval: 900
        running: !Settings.introSeen
        onTriggered: if (!Settings.introSeen && win.mode === "library") intro.now().open()
    }

    // ---- shortcuts -----------------------------------------------------------

    component Shortcuts: Item {
        // (playing on a TV: the TV's)
        Shortcut { sequence: "Space"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle); onActivated: Cast.device !== "" ? Cast.togglePause() : Player.togglePause() }
        Shortcut { sequence: "K"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle); onActivated: Cast.device !== "" ? Cast.togglePause() : Player.togglePause() }
        Shortcut { sequence: "Left"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle); onActivated: Cast.device !== "" ? Cast.seekRelative(-10) : Player.seekRelative(-10) }
        Shortcut { sequence: "Right"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle); onActivated: Cast.device !== "" ? Cast.seekRelative(10) : Player.seekRelative(10) }
        Shortcut { sequence: "Shift+Left"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle); onActivated: { Player.seekRelative(-60); win.osd("−1:00") } }
        Shortcut { sequence: "Shift+Right"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle); onActivated: { Player.seekRelative(60); win.osd("+1:00") } }
        Shortcut { sequence: "Up"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle); onActivated: { Player.volume = Math.min(Player.maxVolume, Player.volume + 0.05); win.osd(qsTr("Volume %1 %").arg(Math.round(Player.volume * 100))) } }
        Shortcut { sequence: "Down"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle); onActivated: { Player.volume = Math.max(0, Player.volume - 0.05); win.osd(qsTr("Volume %1 %").arg(Math.round(Player.volume * 100))) } }
        Shortcut { sequence: "M"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && !Player.idle; onActivated: { Player.muted = !Player.muted; win.osd(Player.muted ? qsTr("Muted") : qsTr("Sound on")) } }
        Shortcut { sequence: "PgDown"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (Player.chapters.length > 0); onActivated: Player.nextChapter() }
        Shortcut { sequence: "PgUp"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (Player.chapters.length > 0); onActivated: Player.previousChapter() }
        Shortcut { sequence: "N"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle); onActivated: Player.next() }
        Shortcut { sequence: "P"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle); onActivated: Player.previous() }
        // speed
        Shortcut { sequence: "]"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (!Player.idle); onActivated: { Player.speed = Math.round((Player.speed + 0.1) * 100) / 100; win.osd(qsTr("Speed %1×").arg(+Player.speed.toFixed(2))) } }
        Shortcut { sequence: "["; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (!Player.idle); onActivated: { Player.speed = Math.max(0.25, Math.round((Player.speed - 0.1) * 100) / 100); win.osd(qsTr("Speed %1×").arg(+Player.speed.toFixed(2))) } }
        Shortcut { sequence: "Backspace"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (!Player.idle && Player.speed !== 1); onActivated: { Player.speed = 1; win.osd(qsTr("Speed 1×")) } }
        // frame by frame (pauses)
        Shortcut { sequence: "."; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (Player.hasVideo); onActivated: Player.frameStep(false) }
        Shortcut { sequence: ","; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (Player.hasVideo); onActivated: Player.frameStep(true) }
        // delays (VLC keys)
        Shortcut { sequence: "G"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (!Player.idle); onActivated: { Player.adjust("sub-delay", -0.1); win.osdLater(() => qsTr("Subtitle delay %1").arg(win.fmtDelay(Player.tuning.subDelay))) } }
        Shortcut { sequence: "H"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (!Player.idle); onActivated: { Player.adjust("sub-delay", 0.1); win.osdLater(() => qsTr("Subtitle delay %1").arg(win.fmtDelay(Player.tuning.subDelay))) } }
        Shortcut { sequence: "J"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (!Player.idle); onActivated: { Player.adjust("audio-delay", -0.05); win.osdLater(() => qsTr("Audio delay %1").arg(win.fmtDelay(Player.tuning.audioDelay))) } }
        Shortcut { sequence: "Shift+J"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (!Player.idle); onActivated: { Player.adjust("audio-delay", 0.05); win.osdLater(() => qsTr("Audio delay %1").arg(win.fmtDelay(Player.tuning.audioDelay))) } }
        Shortcut { sequence: "V"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (Player.subtitleTracks.length > 0); onActivated: { Player.setOption("sub-visibility", !Player.tuning.subVisible); win.osd(!Player.tuning.subVisible ? qsTr("Subtitles shown") : qsTr("Subtitles hidden")) } }
        // picture
        Shortcut { sequence: "S"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (Player.hasVideo); onActivated: { if (Player.screenshot(true)) win.osd(qsTr("Screenshot saved to Pictures/ARIS")) } }
        Shortcut { sequence: "Shift+S"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (Player.hasVideo); onActivated: { if (Player.screenshot(false)) win.osd(qsTr("Screenshot (no subtitles) saved")) } }
        Shortcut { sequence: "A"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (Player.hasVideo); onActivated: win.cycleAspect() }
        Shortcut { sequence: "Z"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (Player.hasVideo); onActivated: { const fill = !(Number(Player.tuning.panscan) > 0.5); Player.setOption("panscan", fill ? 1.0 : 0.0); win.osd(fill ? qsTr("Fill the window") : qsTr("Fit in the window")) } }
        Shortcut { sequence: "R"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (Player.hasVideo); onActivated: win.osd(Player.rotateTo(String(((Number(Player.tuning.rotation) || 0) + 90) % 360))) }
        Shortcut { sequence: "L"; context: Qt.ApplicationShortcut; enabled: win.inPlayer && (!Player.idle); onActivated: { Player.cycleAbLoop(); win.osdLater(() => Number(Player.tuning.abB) >= 0 ? qsTr("A-B loop on") : (Number(Player.tuning.abA) >= 0 ? qsTr("Loop start (A) set") : qsTr("A-B loop off"))) } }
        Shortcut { sequence: "Ctrl+T"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (Player.seekable && win.mode === "video"); onActivated: if (win.activeControls) win.activeControls.showJump() }
        Shortcut { sequence: "Ctrl+Shift+I"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle && Player.url.toString().startsWith("file:")); onActivated: Tags.openEditor([Player.url.toString()]) }
        Shortcut { sequence: "Ctrl+I"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Player.idle && win.mode === "video"); onActivated: if (win.activeControls) win.activeControls.showMediaInfo() }
        Shortcut { sequence: "Ctrl+Shift+P"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (Player.hasVideo); onActivated: win.togglePip() }
        Shortcut { sequence: "B"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (Player.hasVideo); onActivated: win.listenOnly(!Player.listenOnly) }
        Shortcut { sequence: "D"; context: Qt.ApplicationShortcut; enabled: win.inPlayer; onActivated: win.runCommand("night") }
        Shortcut { sequence: "C"; context: Qt.ApplicationShortcut; enabled: win.inPlayer; onActivated: win.runCommand("crop") }
        Shortcut { sequences: ["?", "Shift+?", "F1"]; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!shortcutsSheet.opened); onActivated: shortcutsSheet.now().open() }
        // (in Settings, its own search)
        Shortcut { sequences: ["Ctrl+K", StandardKey.Find]; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!quickSearch.opened && !(settingsWindow.visible && settingsWindow.active)); onActivated: quickSearch.open() }
        // 1…9: 10 % … 90 %, 0: start
        Repeater {
            model: 10
            delegate: Item {
                required property int index
                Shortcut {
                    sequence: String(index)
                    context: Qt.ApplicationShortcut
                    enabled: win.inPlayer && Player.seekable
                    onActivated: Player.seekToPosition(index / 10, true)
                }
            }
        }
        Shortcut {
            sequence: "F"
            context: Qt.ApplicationShortcut
            enabled: !Theme.readerOpen && win.mode === "video"
            onActivated: win.visibility === Window.FullScreen ? win.showNormal() : win.showFullScreen()
        }
        Shortcut {
            sequence: "Esc"
            context: Qt.ApplicationShortcut
            // an open menu takes Escape for itself
            // (nor in Settings: its own closes it; both at once would be
            // ambiguous, and neither would run)
            enabled: !Theme.readerOpen && !videoControls.menuOpen && !sceneControls.menuOpen && !moreMenu.opened && Theme.openDialogs === 0
                     && !(settingsWindow.visible && settingsWindow.active)
            // (visible too: closed while in use, Windows leaves it "active"
            // when the keyboard goes to the video's controls, and this one
            // stayed off)
            onActivated: {
                if (Theme.pickingViews > 0 && win.mode !== "video") {
                    Theme.clearPicksRequested()
                    return
                }
                if (!win.escapePressed())
                    return
                if (toolbar.searching) {
                    toolbar.endSearch()
                    return
                }
                win.escapeVideo()
            }
        }
        // (macOS: the menu bar's, MacMenuBar.qml)
        Shortcut { sequence: StandardKey.Open; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Platform.mac); onActivated: win.openFiles() }
        // (in Leer, a link pasted anywhere: a field with the keys takes it first)
        Shortcut {
            sequences: [StandardKey.Paste]
            context: Qt.ApplicationShortcut
            enabled: !Theme.readerOpen && win.mode === "library" && win.section === "read" && !(win.activeFocusItem && win.activeFocusItem.selectedText !== undefined)
            onActivated: {
                const link = Platform.clipboardText.trim()
                if (/^https?:\/\/\S+$/i.test(link) && !addonLink.take(link))
                    win.osd(qsTr("None of your add-ons opens this link."))
            }
        }
        Shortcut { sequence: "Ctrl+U"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen; onActivated: urlPopup.open() }
        Shortcut { sequence: "Ctrl+Shift+O"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen; onActivated: win.openFolderToPlay() }
        Shortcut { sequence: "Ctrl+,"; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen && (!Platform.mac); onActivated: settingsWindow.open() }
        Shortcut { sequences: ["Ctrl+Q", StandardKey.Quit]; context: Qt.ApplicationShortcut; enabled: !Theme.readerOpen; onActivated: Platform.requestExit() }
    }

    // a press outside the search field lets go of it (seen first, taken from
    // no one: the press still does what it does where it lands)
    Item {
        anchors.fill: parent
        z: 100000
        PointHandler {
            enabled: toolbar.searching
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onActiveChanged: if (active) toolbar.dismissSearch(point.scenePosition)
        }
    }

    // the mouse's back and forward buttons, wherever the pointer is
    MouseArea {
        anchors.fill: parent
        anchors.margins: Theme.dp(10)
        z: 100001
        acceptedButtons: Qt.BackButton
        // (once it is let go: going back hides this window, and a button let
                // go over a hidden one stayed down for good)
                onReleased: win.mouseBack()
    }

}
