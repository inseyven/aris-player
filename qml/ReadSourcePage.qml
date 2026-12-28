// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — one add-on's works: its catalogs (a genre to pick, more pages
// as you scroll) and a search, when it has one
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    property real bottomInset: 0
    signal navigateTo(string page)
    signal settingsRequested(int page)
    readonly property var keep: ["catalogIndex", "genres", "query"]

    // the add-on's address
    property string source: ""
    readonly property var info: Addons.readingSources.find(s => s.url === source) || ({})
    readonly property var catalogs: Addons.catalogs.filter(c => c.addonUrl === source && c.reading)
    readonly property var browsable: catalogs.filter(c => c.browsable)
    readonly property var searchable: catalogs.filter(c => c.searchable)
    property int catalogIndex: 0
    readonly property var catalog: browsable[Math.min(catalogIndex, browsable.length - 1)] || null
    // the genres to narrow it by ([] none): as many as the catalog takes go
    // to the add-on, the others are matched here, on the works' own genres
    property var genres: []
    // (more than ten: a menu with a field, instead of a chip each)
    readonly property bool manyGenres: !!catalog && (catalog.genres || []).length > 10
    readonly property bool writesGenre: !!catalog && !!catalog.genreCustom
    function sameGenre(a, b) { return String(a).toLowerCase() === String(b).toLowerCase() }
    // (where one can write one, no more than the add-on takes: there is
    // nothing here to tell the others by)
    function kept(list) { return writesGenre ? list.slice(-Math.max(1, catalog.genreLimit || 1)) : list }
    function setGenres(list) {
        genres = list
        load(false)
    }
    property string query: ""

    property var items: []
    // what the grid shows: the same works, a page added at a time
    ListModel { id: works }
    property bool loading: false
    property bool more: false
    // what the add-on's pages brought, repeats too: where the next page starts
    property int fetched: 0
    // (the catalog says it has pages: a button at the end, also once they seem to stop)
    readonly property bool pageable: {
        const c = query ? searchable[0] : catalog
        return !!(c && c.pageable)
    }
    property string error: ""
    property int request: -1

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + bottomInset + Theme.dp(72)
    function toTop() { contentY = 0 }

    // what is asked: the genres picked, or the one the catalog requires
    readonly property var picked: genres.length > 0 ? genres : (catalog && catalog.requiredGenre ? [catalog.requiredGenre] : [])
    // the genres the add-on is not asked for: the works are matched on them here
    readonly property var matchedHere: query ? [] : picked.slice(catalog ? Math.max(1, catalog.genreLimit || 1) : 1)
    function load(append) {
        const c = query ? searchable[0] : catalog
        if (!c) {
            items = []
            works.clear()
            return
        }
        // (its order and filters; a search takes only its order)
        const extra = query ? {} : asked.extra({})
        if (query && asked.sort)
            extra.sort = asked.sort
        if (query)
            extra.search = query
        else if (picked.length > 0)
            extra.genre = (c.genreLimit || 1) > 1 ? picked.slice(0, c.genreLimit) : picked[0]
        if (append) {
            extra.skip = String(fetched)
        } else {
            items = []
            works.clear()
            fetched = 0
        }
        error = ""
        loading = true
        request = Addons.catalog(c.key, extra)
    }
    // (after the bindings that hang on them have followed)
    onSourceChanged: { catalogIndex = 0; genres = []; query = ""; asked.reset(); Qt.callLater(load, false) }
    onCatalogIndexChanged: { genres = []; asked.reset(); Qt.callLater(load, false) }
    Connections {
        target: Addons
        function onCatalogReady(request, items, error) {
            if (request !== root.request)
                return
            root.loading = false
            root.error = error
            const known = {}
            for (const i of root.items)
                known[i.id] = true
            // (the other genres picked: a work that says its genres has them all)
            const rest = root.matchedHere
            const fresh = items.filter(i => !known[i.id]
                                       && (rest.length === 0 || !(i.genres && i.genres.length)
                                           || rest.every(g => i.genres.some(x => root.sameGenre(x, g)))))
            root.fetched += items.length
            root.items = root.items.concat(fresh)
            // (added at the end: the covers there stay as they are, nothing is drawn again)
            for (const i of fresh)
                works.append({ type: i.type || "", workId: i.id || "", name: i.name || "", poster: i.poster || "", addonUrl: i.addonUrl || "" })
            // (a page all left out still says there may be more)
            root.more = root.pageable && items.length > 0
            // (a page that does not fill the window can't be scrolled to its end: the next one now)
            Qt.callLater(root.nearEnd)
        }
    }
    // more as the end comes near, or while the pages don't fill the window
    function nearEnd() {
        if (more && !loading && contentY + height > contentHeight - Theme.dp(600))
            load(true)
    }
    onContentYChanged: nearEnd()
    onHeightChanged: Qt.callLater(nearEnd)
    onWidthChanged: Qt.callLater(nearEnd)

    readonly property real tile: Theme.dp(width > Theme.dp(1200) ? 140 : 124)

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: Theme.dp(22)

        LibraryTitle {
            Layout.fillWidth: true
            title: root.info.name || qsTr("Read")
            showScan: false
            showPlus: false
            windowKind: "none"
            detail: root.info.description || ""
            chips: root.query ? [] : root.browsable.map(c => c.name)
            currentChip: root.catalogIndex
            onChipClicked: (i) => root.catalogIndex = i

            Row {
                spacing: Theme.dp(10)
                visible: root.searchable.length > 0
                Rectangle {
                    width: Theme.dp(280)
                    height: Theme.dp(38)
                    radius: height / 2
                    color: Theme.field
                    border.width: field.activeFocus ? Theme.dp(2) : 0
                    border.color: Theme.accent
                    IconLabel {
                        x: Theme.dp(14)
                        anchors.verticalCenter: parent.verticalCenter
                        text: Icons.search
                        font.pixelSize: Theme.dp(15)
                        color: Theme.inkSoft
                    }
                    TextInput {
                        id: field
                        x: Theme.dp(38)
                        width: parent.width - x - Theme.dp(14)
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.dp(14)
                        color: Theme.ink
                        selectionColor: Theme.alpha(Theme.section("read").fill, 0.9)
                        clip: true
                        text: root.query
                        Accessible.name: qsTr("Search %1").arg(root.info.name || "")
                        onAccepted: { root.query = text.trim(); root.load(false) }
                        Label {
                            visible: field.text.length === 0 && !field.activeFocus
                            text: qsTr("Search %1").arg(root.info.name || "")
                            font.pixelSize: Theme.dp(14)
                            color: Theme.inkSoft
                        }
                    }
                }
                PillButton {
                    visible: root.query.length > 0
                    text: qsTr("Clear")
                    onClicked: { field.text = ""; root.query = ""; root.load(false) }
                }
            }
        }

        // genres to narrow it: a chip each (some at once), or a menu when they are many
        Flow {
            id: genreBar
            readonly property bool offersGenres: !root.query && !!root.catalog && ((root.catalog.genres || []).length > 0 || root.writesGenre)
            visible: offersGenres || askedChips.count > 0
            Layout.fillWidth: true
            spacing: Theme.dp(6)
            // its order, and the filters of its own
            Repeater {
                id: askedChips
                model: root.query ? asked.menus.filter(m => m.filter < 0) : asked.menus
                delegate: NoteChip {
                    id: askedChip
                    required property var modelData
                    required property int index
                    outlined: true
                    menu: true
                    text: modelData.text
                    selected: modelData.on
                    onClicked: asked.popup(index, askedChip)
                }
            }
            NoteChip {
                visible: genreBar.offersGenres && (!root.catalog || !root.catalog.requiredGenre) && (root.catalog.genres || []).length > 0
                text: qsTr("All")
                selected: root.genres.length === 0
                onClicked: root.setGenres([])
            }
            NoteChip {
                id: genrePick
                visible: genreBar.offersGenres && (root.manyGenres || root.writesGenre)
                outlined: true
                menu: true
                text: !root.manyGenres && (root.catalog.genres || []).length > 0 ? qsTr("Write One…")
                      : root.genres.length === 0 ? qsTr("Genres")
                      : root.genres.length === 1 ? root.genres[0] : qsTr("%n genres", "", root.genres.length)
                selected: root.manyGenres && root.genres.length > 0
                onClicked: genreMenu.popupAt(genrePick, 0, genrePick.height + Theme.dp(6))
            }
            // (many: the ones picked, each with its ×, beside the menu)
            Repeater {
                model: !genreBar.offersGenres ? [] : root.manyGenres ? root.genres
                       : (root.catalog.genres || []).concat(root.genres.filter(g => !(root.catalog.genres || []).some(x => root.sameGenre(x, g))))
                delegate: NoteChip {
                    required property string modelData
                    readonly property bool on: root.picked.some(g => root.sameGenre(g, modelData))
                    readonly property bool out: root.manyGenres || !(root.catalog.genres || []).some(x => root.sameGenre(x, modelData))
                    text: out ? modelData + "  ×" : modelData
                    selected: on
                    Accessible.name: out ? qsTr("Remove %1").arg(modelData) : modelData
                    onClicked: {
                        const others = root.genres.filter(g => !root.sameGenre(g, modelData))
                        root.setGenres(on && root.genres.length > 0 ? others : root.kept(root.genres.concat([modelData])))
                    }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: Theme.dp(22)
            Repeater {
                model: works
                delegate: Column {
                    required property int index
                    required property string type
                    required property string workId
                    required property string name
                    required property string poster
                    required property string addonUrl
                    // (marked NSFW: out, unless shown)
                    visible: Reader.showNsfw || Reader.nsfwKeys.indexOf(Reader.keyOf(type, workId, addonUrl)) < 0
                    width: root.tile
                    spacing: Theme.dp(10)
                    ReadTomo {
                        width: parent.width
                        height: Math.round(width * 1.5)
                        lean: [0, -0.8, 0, 0.6, 0][index % 5]
                        work: ({ type: type, id: workId, addonUrl: addonUrl, name: name, poster: poster })
                        progress: -1
                        fresh: 0
                        hasMenu: true
                        onMenuAsked: (from, x, y) => workMenu.openFor(work, from, x, y)
                        onClicked: root.navigateTo("rwork|" + type + "|" + workId + "|" + addonUrl)
                    }
                    Label {
                        width: parent.width
                        text: name
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.Bold
                        color: Theme.ink
                    }
                }
            }
        }

        LoadingDots {
            visible: root.loading
            Layout.alignment: Qt.AlignHCenter
            color: Theme.inkSoft
        }
        // (by hand too: when a page brought nothing new, the add-on may still have more)
        PillButton {
            visible: root.pageable && !root.loading && root.items.length > 0 && !root.error
            Layout.alignment: Qt.AlignHCenter
            text: qsTr("Load More")
            onClicked: root.load(true)
        }
        Label {
            visible: !root.loading && root.items.length === 0
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(30)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.error ? root.error
                  : root.catalogs.length === 0 ? qsTr("This add-on has no catalogs to browse.")
                  : root.query ? qsTr("Nothing found for “%1”.").arg(root.query) : qsTr("Nothing here yet.")
            font.pixelSize: Theme.dp(14)
            color: Theme.inkSoft
        }
    }

    // the genres, when they are many: some at once, with a field to look for one
    PickerMenu {
        id: genreMenu
        parent: T.Overlay.overlay
        multi: true
        genreGroups: true
        custom: root.writesGenre
        limit: root.writesGenre ? Math.max(1, root.catalog.genreLimit || 1) : 0
        allText: qsTr("All Genres")
        chosen: root.genres
        items: root.catalog ? (root.catalog.genres || []).map(g => ({ key: g, text: g })) : []
        onChanged: (keys) => root.setGenres(keys)
    }

    CatalogFilters {
        id: asked
        catalog: root.query ? root.searchable[0] || null : root.catalog
        onChanged: root.load(false)
    }

    // a work's menu (NSFW, off the shelf), and the question before it goes
    ReadWorkMenu {
        id: workMenu
        parent: root
        onRemoveAsked: (w) => removeNote.ask(w)
    }
    ReadRemoveNote { id: removeNote }
}
