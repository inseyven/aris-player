// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// grid of library tiles with a page header on top (albums, artists, movies…)
import QtQuick
import VISIV.Core

GridView {
    id: grid

    property var items: []
    property Component headerContent: null
    property real aspect: 1
    property bool round: false
    property real minTile: Theme.dp(160)
    property real bottomInset: 0
    property string emptyText: ""
    property string emptyGlyph: Icons.album_cover
    property var titleOf: (m) => m.title || ""
    property var subtitleOf: (m) => ""
    property var imageOf: (m) => ""
    property var glyphOf: (m) => Icons.topbar_music
    property var showPlayOf: (m) => true
    property var badgeOf: (m) => ""
    property var watchedOf: (m) => false
    property var detailOf: (m) => ""
    // in groups (a function giving an item's group, by name; null: none).
    // The items come already in their groups' order: the grid starts each
    // group on a row of its own, its name above it (a row of its own in the
    // list)
    property var groupOf: null
    readonly property bool grouped: groupOf !== null && groupOf !== undefined
    readonly property real groupSpace: grouped && !listMode ? Theme.dp(46) : 0
    // ARIS: the page whose card the tiles' "show in the card" button sets
    property string featureKey: ""
    // squares or a list (the toolbar's switch, for every library grid)
    property bool allowList: true
    readonly property bool listMode: allowList && !Settings.gridView
    signal activated(var item, int index)
    signal contextRequested(var item, Item tile, real x, real y)

    // several picked at once (Ctrl+click one more, Shift+click a run of them;
    // once some are picked, a click picks or unpicks): played, queued, marked
    // watched all together from the bar that shows. `urlsOf` gives an item's
    // files (null: nothing here can be picked); videos can be marked watched.
    property var urlsOf: null
    property bool pickVideos: false
    property var picked: []
    property int _anchor: -1
    readonly property bool picking: picked.length > 0
    function isPicked(i) { return picked.indexOf(i) >= 0 }
    function pickedUrls() {
        let out = []
        for (const i of picked.slice().sort((a, b) => a - b))
            if (_shown[i] !== undefined && !_shown[i].__filler && _shown[i].__group === undefined)
                out = out.concat(urlsOf(_shown[i]) || [])
        return out
    }
    function clearPicked() { picked = []; _anchor = -1 }
    // ---- for the scroll bar (ScrollRail): what is where ----
    // an item's place in a few words (shown by the bar while it is held) and
    // coarser marks down the bar (a year, a letter, a group); null: the
    // group's name, or else the title's first letter
    property var labelOf: null
    property var markOf: null
    readonly property int _perRow: listMode ? 1 : columns
    function _letter(m) {
        const c = String(titleOf(m) || "").trim().normalize("NFD").charAt(0).toUpperCase()
        return /[A-Z]/.test(c) ? c : "#"
    }
    function _labelFor(m) { return labelOf ? labelOf(m) : (grouped ? String(groupOf(m) || "") : _letter(m)) }
    function _markFor(m) { return markOf ? markOf(m) : (grouped ? String(groupOf(m) || "") : _letter(m)) }
    // (the first item from that cell on: fillers and group rows have none)
    function _itemFrom(i) {
        for (let k = Math.max(0, i); k < _shown.length && k <= i + _perRow; ++k) {
            const m = _shown[k]
            if (m && !m.__filler && m.__group === undefined)
                return m
        }
        return null
    }
    // what is at `y` in the content (a view's contentY: its top)
    function scrollLabel(y) {
        if (_shown.length === 0 || cellHeight <= 0)
            return ""
        const row = Math.max(0, Math.floor(y / cellHeight))
        const m = _itemFrom(Math.min(_shown.length - 1, row * _perRow))
        return m ? String(_labelFor(m)) : ""
    }
    // where each mark starts: [{ y, text }]
    readonly property var scrollMarks: {
        const out = []
        if (_shown.length < 24 || cellHeight <= 0)
            return out
        let last
        for (let i = 0; i < _shown.length; ++i) {
            const m = _shown[i]
            if (!m || m.__filler || m.__group !== undefined)
                continue
            const key = String(_markFor(m))
            if (key !== last) {
                if (key.length > 0)
                    out.push({ y: Math.floor(i / _perRow) * cellHeight, text: key })
                last = key
            }
        }
        return out
    }

    // the item's place in `items` (the cells count the groups' fillers too)
    function itemIndex(i) { return _itemIndex.length > 0 ? _itemIndex[i] : i }
    function clickCell(m, i) {
        if (!urlsOf) {
            activated(m, itemIndex(i))
            return
        }
        const mods = Platform.keyboardModifiers()
        if ((mods & Qt.ShiftModifier) && _anchor >= 0) {
            const from = Math.min(_anchor, i), to = Math.max(_anchor, i)
            const next = picked.slice()
            for (let k = from; k <= to; ++k)
                if (next.indexOf(k) < 0 && _itemIndex[k] !== -1) next.push(k)
            picked = next
            return
        }
        if ((mods & Qt.ControlModifier) || picking) {
            const at = picked.indexOf(i)
            picked = at >= 0 ? picked.filter(k => k !== i) : picked.concat([i])
            _anchor = i
            return
        }
        activated(m, itemIndex(i))
    }
    function contextCell(m, tile, x, y, i) {
        if (picking && isPicked(i)) {
            pickMenu.show(tile, x, y, { urls: pickedUrls(), video: pickVideos })
            return
        }
        contextRequested(m, tile, x, y)
    }

    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // the header grows as the page's data comes in: a view at its top stays
    // there (only then: while one scrolls, nothing pulls the page back)
    property real _top: 0
    property bool _settling: true
    onItemsChanged: { _settling = true; settleTimer.restart(); _sync() }
    Timer { id: settleTimer; interval: 1200; running: true; onTriggered: grid._settling = false }
    onOriginYChanged: {
        if (_settling && contentY <= _top + 2)
            contentY = originY
        _top = originY
    }
    // The view's rows: one per item, the items themselves in _shown. A page
    // of a catalog more is added to them (rows inserted: the tiles already
    // there stay as they are), anything else starts them over. (The items as
    // the model, every new page made the view start over: all the covers
    // came in again, flickering.)
    model: _rows
    ListModel { id: _rows }
    property var _shown: []
    // (grouped: each cell's item in `items`, -1 a filler or a group's name;
    // and the names over the first row of each group, by cell)
    property var _itemIndex: []
    property var _groupNames: ({})
    function _syncGroups() {
        const now = items || []
        const shown = [], index = [], names = {}
        let last
        for (let k = 0; k < now.length; ++k) {
            const g = String(groupOf(now[k]) || "")
            if (g !== last) {
                if (listMode) {
                    index.push(-1)
                    shown.push({ __group: g })
                } else {
                    while (shown.length % columns !== 0) {
                        shown.push({ __filler: true })
                        index.push(-1)
                    }
                    names[shown.length] = g
                }
                last = g
            }
            shown.push(now[k])
            index.push(k)
        }
        _rows.clear()
        clearPicked()
        _shown = shown
        _itemIndex = index
        _groupNames = names
        if (shown.length > 0)
            _rows.append(shown.map(() => ({ row: 0 })))
    }
    onColumnsChanged: if (grouped) Qt.callLater(_sync)
    onListModeChanged: if (grouped) Qt.callLater(_sync)
    onGroupOfChanged: Qt.callLater(_sync)
    function _sync() {
        if (grouped) {
            _syncGroups()
            return
        }
        _itemIndex = []
        _groupNames = ({})
        const now = items || []
        const before = _shown
        let grows = before.length > 0 && before.length <= now.length
        for (let i = 0; grows && i < before.length; ++i)
            grows = now[i] === before[i]
        if (grows) {
            _shown = now
            if (now.length > before.length)
                _rows.append(now.slice(before.length).map(() => ({ row: 0 })))
            return
        }
        _rows.clear()
        clearPicked()
        _shown = now
        if (now.length > 0)
            _rows.append(now.map(() => ({ row: 0 })))
    }
    Component.onCompleted: _sync()

    readonly property real avail: width - 2 * Theme.pageMargin
    readonly property real gap: Theme.dp(24)
    // the tiles keep their size (`minTile`): a wider page fits more of them
    // (stretching them to fill the row made every cover rescale while the
    // window was resized)
    readonly property int columns: Math.max(1, Math.floor((avail + gap) / (minTile + gap)))
    readonly property real tile: Math.min(minTile, avail)

    leftMargin: listMode ? Theme.pageMargin - Theme.dp(10) : Theme.pageMargin
    cellWidth: listMode ? avail + Theme.dp(20) : tile + gap
    cellHeight: listMode ? Theme.dp(60) : tile / aspect + Theme.dp(64) + groupSpace

    // the view places its header at the content's left edge (the left margin):
    // in the list the rows bleed 10 px to the left, the title must not
    header: Item {
        width: grid.width - 2 * Theme.pageMargin
        height: headerLoader.height
        Loader {
            id: headerLoader
            x: grid.listMode ? Theme.dp(10) : 0
            width: parent.width
            sourceComponent: grid.headerContent
        }
    }
    // more to load as its end comes into view (a catalog's next page): the
    // page answers loadMore() and adds what came with appendItems()
    property bool canLoadMore: false
    property bool loadingMore: false
    // a catalog that pages: its next page asked for by hand too (Load More)
    property bool offersMore: false
    signal loadMore()
    // what is let through here of what comes ("|" all of it): a page can bring
    // none of them, so the next ones are looked at too — up to a dozen, then by hand
    property string sieve: "|"
    readonly property bool _sieved: sieve !== "|" && sieve !== ""
    property int _looked: 0
    onSieveChanged: { _looked = 0; Qt.callLater(checkMore) }
    onLoadingMoreChanged: if (!loadingMore && _sieved) Qt.callLater(checkMore)
    function appendItems(more) {
        const y = contentY
        items = items.concat(more)
        contentY = y
    }
    function checkMore() {
        if (!canLoadMore || loadingMore || !(originY + contentHeight - (contentY + height) < height))
            return
        if (_sieved) {
            // (on a page already full, scrolling asks as always)
            if (contentHeight < height * 1.5 && ++_looked > 12)
                return
        } else if (count === 0) {
            return
        }
        loadMore()
    }
    onContentYChanged: checkMore()
    onCanLoadMoreChanged: Qt.callLater(checkMore)
    onCountChanged: Qt.callLater(checkMore)

    // (from what it shows, not the button's `visible`: hidden, a page kept on
    // the way back would lose that height, and its place at the end)
    readonly property bool _moreShown: grid.offersMore && !grid.loadingMore && (grid.count > 0 || grid._sieved)
    footer: Item {
        width: grid.width - 2 * Theme.pageMargin
        height: grid.bottomInset + Theme.dp(28) + (grid.loadingMore || grid._moreShown ? Theme.dp(52) : 0)
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.dp(8)
            visible: grid.loadingMore
            text: qsTr("Loading more…")
            color: Theme.secondary
            font.pixelSize: Theme.dp(13)
        }
        PillButton {
            id: moreButton
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.dp(4)
            visible: grid._moreShown
            text: qsTr("Load More")
            onClicked: { grid._looked = 0; grid.loadMore() }
        }
    }

    delegate: Item {
        id: cell
        required property int index
        // (its item; as a row goes, its index is -1 a moment: it keeps the last)
        property var _kept: null
        readonly property var modelData: {
            const m = cell.index >= 0 ? grid._shown[cell.index] : undefined
            return m !== undefined ? m : (cell._kept || ({}))
        }
        onModelDataChanged: if (cell.index >= 0) cell._kept = modelData
        width: grid.cellWidth
        height: grid.cellHeight

        readonly property bool filler: !!cell.modelData.__filler
        readonly property bool groupRow: cell.modelData.__group !== undefined
        readonly property string groupName: grid._groupNames[cell.index] !== undefined ? grid._groupNames[cell.index] : ""
        // the group's name over its first row (wider than the cell: the
        // cells do not clip); in the list, a row of its own
        Label {
            visible: cell.groupName.length > 0 || cell.groupRow
            x: grid.listMode ? Theme.dp(10) : 0
            y: grid.listMode ? (grid.cellHeight - height) / 2 + Theme.dp(6) : Theme.dp(10)
            width: grid.avail
            text: cell.groupRow ? cell.modelData.__group : cell.groupName
            elide: Text.ElideRight
            font.pixelSize: Theme.dp(17)
            font.weight: Font.Bold
            color: Theme.text
        }
        Loader {
            id: cellLoader
            y: grid.groupSpace
            active: !cell.filler && !cell.groupRow
            width: grid.listMode ? grid.avail + Theme.dp(20) : grid.tile
            height: grid.listMode ? grid.cellHeight - Theme.dp(4) : implicitHeight
            sourceComponent: grid.listMode ? rowComponent : tileComponent
            // the cells come in softly when the view changes or the page opens
            opacity: 0
            Component.onCompleted: appear.start()
            NumberAnimation { id: appear; target: cellLoader; property: "opacity"; from: 0; to: 1; duration: 220; easing.type: Easing.OutCubic }
        }

        Component {
            id: tileComponent
            MediaTile {
                aspect: grid.aspect
                round: grid.round
                centered: grid.round
                title: grid.titleOf(cell.modelData)
                subtitle: grid.subtitleOf(cell.modelData)
                image: { Tags.revisions; Details.revision; return grid.imageOf(cell.modelData) }
                glyph: grid.glyphOf(cell.modelData)
                showPlay: grid.showPlayOf(cell.modelData) && !grid.picking
                badge: grid.badgeOf(cell.modelData)
                watched: grid.watchedOf(cell.modelData)
                picked: grid.picking && grid.isPicked(cell.index)
                featurable: grid.featureKey.length > 0 && String(image).length > 0 && !grid.picking
                featured: featurable && Theme.featured(grid.featureKey) === String(image)
                onFeatureClicked: Theme.toggleFeatured(grid.featureKey, String(image))
                onClicked: grid.clickCell(cell.modelData, cell.index)
                onContextMenuRequested: (x, y) => grid.contextCell(cell.modelData, this, x, y, cell.index)
            }
        }
        Component {
            id: rowComponent
            MediaRow {
                aspect: grid.aspect
                round: grid.round
                alternate: cell.index % 2 === 0
                title: grid.titleOf(cell.modelData)
                subtitle: grid.subtitleOf(cell.modelData)
                detail: grid.detailOf(cell.modelData)
                image: { Tags.revisions; Details.revision; return grid.imageOf(cell.modelData) }
                glyph: grid.glyphOf(cell.modelData)
                showPlay: grid.showPlayOf(cell.modelData) && !grid.picking
                picked: grid.picking && grid.isPicked(cell.index)
                onClicked: grid.clickCell(cell.modelData, cell.index)
                onContextMenuRequested: (x, y) => grid.contextCell(cell.modelData, this, x, y, cell.index)
            }
        }
    }

    MediaMenu { id: pickMenu }

    // ---- what is picked: done to all of them at once ----
    Item {
        id: pickBar
        parent: grid
        z: 60
        readonly property bool shown: grid.picking
        readonly property bool allWatched: { Library.historyRevision; const u = grid.picking ? grid.pickedUrls() : []; return u.length > 0 && u.every(x => Library.isWatched(String(x))) }
        width: Math.min(grid.width - Theme.dp(32), barRow.implicitWidth + Theme.dp(16))
        height: Theme.dp(52)
        x: (grid.width - width) / 2
        y: grid.height - grid.bottomInset - height - (shown ? Theme.dp(18) : -Theme.dp(10))
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Shade {
            target: barBg
            cornerRadius: barBg.height / 2
            strength: 0.2
            spread: Theme.dp(16)
            offsetY: Theme.dp(8)
        }
        Squircle {
            id: barBg
            anchors.fill: parent
            cornerRadius: height / 2
            smoothness: 2
            fill: Theme.popupBase
            strokeWidth: 1
            stroke: Theme.edge
        }
        Row {
            id: barRow
            anchors.centerIn: parent
            spacing: Theme.dp(6)
            Label {
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: Theme.dp(12)
                rightPadding: Theme.dp(8)
                text: grid.picked.length === 1 ? qsTr("1 selected") : qsTr("%1 selected").arg(grid.picked.length)
                font.weight: Font.DemiBold
            }
            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                accent: true
                iconText: Icons.play_filled
                text: qsTr("Play")
                onClicked: { Player.open(grid.pickedUrls()); grid.clearPicked() }
            }
            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                visible: grid.pickVideos
                iconText: pickBar.allWatched ? Icons.close : Icons.check
                text: pickBar.allWatched ? qsTr("Mark as Unwatched") : qsTr("Mark as Watched")
                onClicked: { Library.setWatchedAll(grid.pickedUrls(), !pickBar.allWatched); grid.clearPicked() }
            }
            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                iconText: Icons.enqueue
                text: qsTr("Add to Queue")
                onClicked: { Player.enqueue(grid.pickedUrls()); grid.clearPicked() }
            }
            ToolButton {
                id: pickMore
                anchors.verticalCenter: parent.verticalCenter
                radius: size / 2
                iconText: Icons.more
                description: qsTr("More")
                onClicked: pickMenu.show(pickMore, pickMore.width / 2, pickMore.height, { urls: grid.pickedUrls(), video: grid.pickVideos })
            }
            ToolButton {
                anchors.verticalCenter: parent.verticalCenter
                radius: size / 2
                iconText: Icons.close
                description: qsTr("Done")
                onClicked: grid.clearPicked()
            }
        }
    }
    // Escape lets them go (Main asks)
    onPickingChanged: Theme.pickingViews = Math.max(0, Theme.pickingViews + (picking ? 1 : -1))
    Component.onDestruction: if (picking) Theme.pickingViews = Math.max(0, Theme.pickingViews - 1)
    Connections {
        target: Theme
        function onClearPicksRequested() { grid.clearPicked() }
    }

    EmptyState {
        visible: grid.count === 0 && grid.emptyText.length > 0
        glyph: grid.emptyGlyph
        text: grid.emptyText
        // (under the header, when it reaches the middle)
        parent: grid
        anchors.verticalCenterOffset: Math.max(0, (grid.headerItem ? grid.headerItem.height : 0) + Theme.dp(20) + height / 2 - grid.height / 2)
    }

    // back to the top, once well down
    BackToTop {
        view: grid
        bottomMargin: Theme.dp(20)
    }
}
