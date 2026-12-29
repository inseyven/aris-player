// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Ctrl+K: one box over everything — the library (films, shows, music,
// playlists), the add-ons' catalogs, what played before, and the app's own
// commands. Arrows to choose, Enter to go.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root
    onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))

    // a page to show (the window leaves the player for it), a command to run
    signal navigateRequested(string page)
    signal commandRequested(string id)
    // the commands offered: [{id, title, keys, words}] (Main gives them)
    property var commands: []

    parent: T.Overlay.overlay
    x: Math.round(((parent ? parent.width : 800) - width) / 2)
    y: Math.round(Math.max(Theme.dp(24), ((parent ? parent.height : 600) - Theme.dp(520)) * 0.3))
    width: Math.min(Theme.dp(640), (parent ? parent.width : 800) - Theme.dp(32))
    height: field.height + (list.count > 0 || hint.visible ? Math.min(list.contentHeight + Theme.dp(12), Theme.dp(440)) : 0) + Theme.dp(1)
    Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    padding: 0
    modal: true
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside

    onAboutToShow: {
        input.text = ""
        current = 0
    }
    onOpened: input.forceActiveFocus()

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160; easing.type: Easing.OutQuad }
        NumberAnimation { property: "scale"; from: 0.97; to: 1; duration: 240; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120; easing.type: Easing.InQuad }
    }
    T.Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.32) }

    background: Item {
        PaperNote {
            anchors.fill: parent
            cornerRadius: Theme.dp(22)
            printColor: Theme.sections.explore.deep
        }
        // a strip of tape in its section's color
        Rectangle {
            x: parent.width / 2 - width / 2
            y: -Theme.dp(12)
            width: Theme.dp(84)
            height: Theme.dp(24)
            radius: Theme.dp(3)
            rotation: -2
            antialiasing: true
            color: Theme.alpha(Theme.sections.explore.fill, 0.92)
        }
    }

    readonly property string query: input.text.trim()
    readonly property var words: query.toLowerCase().split(/\s+/).filter(w => w.length > 0)
    function matches(text) {
        const t = String(text || "").toLowerCase()
        return words.every(w => t.indexOf(w) >= 0)
    }

    // the add-ons: asked a moment after the typing stops
    property var addonGroups: []
    property bool addonSearching: false
    property int addonRequest: 0
    onQueryChanged: {
        current = 0
        addonGroups = []
        addonSearching = Addons.canSearch && query.length > 1
        addonTimer.restart()
    }
    Timer {
        id: addonTimer
        interval: 320
        onTriggered: if (Addons.canSearch && root.query.length > 1) root.addonRequest = Addons.search(root.query)
    }
    Connections {
        target: Addons
        function onSearchReady(r, groups, done) {
            if (r !== root.addonRequest)
                return
            root.addonGroups = groups
            root.addonSearching = !done
        }
    }

    // every result, in groups: {group, title, subtitle, image, glyph, wide, round, poster, run}
    readonly property var results: {
        const out = []
        const q = root.query
        if (q.length === 0) {
            // nothing typed: the commands, and what played last
            Library.historyRevision
            for (const r of Library.recents().slice(0, 4))
                out.push({ group: qsTr("Recent"), title: r.title, subtitle: r.subtitle || "", glyph: r.media === "audio" ? Icons.topbar_music : Icons.topbar_video,
                           image: r.path ? Theme.thumbnail(r.url) : "", wide: r.media !== "audio", run: () => Player.openUrl(r.url) })
            for (const c of root.commands.slice(0, 6))
                out.push({ group: qsTr("Commands"), title: c.title, keys: c.keys || "", glyph: c.glyph || Icons.more, run: () => root.commandRequested(c.id) })
            return out
        }
        Library.revision; Library.playlistRevision; Details.revision
        const lib = Library.search(q)
        const films = Details.findInLibrary(q)
        for (const f of films.slice(0, 5)) {
            const show = f.item.kind === "show"
            out.push({ group: qsTr("Films & Shows"), title: f.item.title, subtitle: f.why || (show ? qsTr("Show") : (f.item.year > 0 ? String(f.item.year) : qsTr("Film"))),
                       image: f.poster || Theme.thumbnail(f.item.url), poster: !!f.poster, glyph: show ? Icons.tv : Icons.topbar_video,
                       run: () => root.navigateRequested(show ? "show|" + f.item.show : "film|" + f.item.url) })
        }
        const filmUrls = films.map(f => f.item.url)
        for (const v of (lib.videos || []).filter(v => filmUrls.indexOf(v.url) < 0).slice(0, 4))
            out.push({ group: qsTr("Episodes and Clips"), title: v.show ? v.show + " · " + v.title : v.title,
                       subtitle: v.duration > 0 ? Theme.formatDuration(v.duration) : "", image: Theme.thumbnail(v.url), wide: true,
                       glyph: Icons.topbar_video, run: () => Player.openUrl(v.url) })
        for (const a of (lib.artists || []).slice(0, 3))
            out.push({ group: qsTr("Music"), title: a.name, subtitle: qsTr("Artist"), image: Theme.thumbnail(a.cover || ""), round: true,
                       glyph: Icons.artist, run: () => root.navigateRequested("artist|" + a.name) })
        for (const a of (lib.albums || []).slice(0, 3))
            out.push({ group: qsTr("Music"), title: a.title, subtitle: qsTr("Album") + " · " + a.artist, image: Theme.thumbnail(a.cover || ""),
                       glyph: Icons.album_cover, run: () => root.navigateRequested("album|" + a.key) })
        for (const s of (lib.songs || []).slice(0, 4))
            out.push({ group: qsTr("Music"), title: s.title, subtitle: qsTr("Song") + " · " + s.artist, image: Theme.thumbnail(s.url),
                       glyph: Icons.topbar_music, run: () => Player.openUrl(s.url) })
        for (const p of (lib.playlists || []).slice(0, 3))
            out.push({ group: qsTr("Playlists"), title: p.name, subtitle: Theme.items(p.count), image: p.cover ? Theme.thumbnail(p.cover) : "",
                       glyph: Icons.playlist, run: () => root.navigateRequested("playlist|" + p.name) })
        Library.historyRevision
        for (const r of Library.recents().filter(r => r.kind === "stream" && root.matches(r.title)).slice(0, 3))
            out.push({ group: qsTr("Played Before"), title: r.title, subtitle: r.subtitle || qsTr("Stream"), glyph: Icons.stream,
                       run: () => Hosts.openPage(r.url) })
        for (const g of root.addonGroups)
            for (const it of g.items.slice(0, 4))
                out.push({ group: g.addon, title: it.name, subtitle: [it.year, it.type === "series" ? qsTr("Series") : (it.type === "movie" ? qsTr("Film") : "")].filter(x => x).join(" · "),
                           image: it.poster || "", poster: true, glyph: it.type === "series" ? Icons.tv : Icons.topbar_video,
                           run: () => root.navigateRequested("addon|" + it.type + "|" + it.id + "|" + it.addonUrl) })
        for (const c of root.commands.filter(c => root.matches(c.title + " " + (c.words || ""))).slice(0, 5))
            out.push({ group: qsTr("Commands"), title: c.title, keys: c.keys || "", glyph: c.glyph || Icons.more, run: () => root.commandRequested(c.id) })
        // the whole search page, last
        out.push({ group: "", title: qsTr("All results for “%1”").arg(q), glyph: Icons.search, run: () => root.navigateRequested("search|" + q) })
        return out
    }

    property int current: 0
    function move(step) {
        if (list.count === 0)
            return
        current = (current + step + list.count) % list.count
        list.positionViewAtIndex(current, ListView.Contain)
    }
    function activate(i) {
        const r = results[i]
        if (!r)
            return
        close()
        r.run()
    }

    contentItem: Item {
        // ---- the box ----
        Item {
            id: field
            width: parent.width
            height: Theme.dp(60)
            IconLabel {
                id: glass
                x: Theme.dp(22)
                anchors.verticalCenter: parent.verticalCenter
                text: Icons.search
                font.pixelSize: Theme.dp(20)
                color: Theme.inkSoft
            }
            TextInput {
                id: input
                anchors.left: glass.right
                anchors.leftMargin: Theme.dp(14)
                anchors.right: escCap.left
                anchors.rightMargin: Theme.dp(12)
                anchors.verticalCenter: parent.verticalCenter
                font.pixelSize: Theme.dp(19)
                font.family: Theme.fontFamily
                color: Theme.ink
                selectionColor: Theme.accent
                selectedTextColor: Theme.inkOnAccent
                clip: true
                Keys.onDownPressed: root.move(1)
                Keys.onUpPressed: root.move(-1)
                Keys.onTabPressed: root.move(1)
                Keys.onBacktabPressed: root.move(-1)
                Keys.onReturnPressed: root.activate(root.current)
                Keys.onEnterPressed: root.activate(root.current)
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: input.text.length === 0
                    text: qsTr("Search your library, add-ons and commands")
                    font.pixelSize: input.font.pixelSize
                    color: Theme.inkSoft
                }
            }
            SoftRect {
                id: escCap
                anchors.right: parent.right
                anchors.rightMargin: Theme.dp(18)
                anchors.verticalCenter: parent.verticalCenter
                width: escLabel.implicitWidth + Theme.dp(14)
                height: Theme.dp(24)
                radius: Theme.dp(6)
                color: Theme.field
                border.width: 1
                border.color: Theme.edge
                Label { id: escLabel; anchors.centerIn: parent; text: "Esc"; font.pixelSize: Theme.dp(11); font.weight: Font.DemiBold; color: Theme.inkSoft }
                TapHandler { onTapped: root.close() }
            }
            LoadingDots {
                anchors.right: escCap.left
                anchors.rightMargin: Theme.dp(12)
                anchors.verticalCenter: parent.verticalCenter
                visible: root.addonSearching
                running: visible
                color: Theme.inkSoft
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Theme.separator
                visible: list.count > 0
            }
        }

        Label {
            id: hint
            visible: list.count === 0 && root.query.length > 0 && !root.addonSearching
            anchors.top: field.bottom
            anchors.topMargin: Theme.dp(14)
            x: Theme.dp(24)
            text: qsTr("Nothing found")
            color: Theme.inkSoft
        }

        // ---- what was found ----
        ListView {
            id: list
            anchors { left: parent.left; right: parent.right; top: field.bottom; bottom: parent.bottom }
            anchors.margins: Theme.dp(6)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: root.results
            currentIndex: root.current
            highlightFollowsCurrentItem: false
            delegate: Column {
                id: entry
                required property var modelData
                required property int index
                width: ListView.view.width
                // its group's name, over the first of the group
                readonly property bool first: index === 0 || root.results[index - 1].group !== modelData.group
                Label {
                    visible: entry.first
                    width: parent.width
                    height: entry.modelData.group.length > 0 ? Theme.dp(30) : Theme.dp(8)
                    leftPadding: Theme.dp(14)
                    topPadding: Theme.dp(10)
                    text: entry.modelData.group.toUpperCase()
                    font.pixelSize: Theme.dp(10.5)
                    font.weight: Font.Bold
                    font.letterSpacing: Theme.dp(0.5)
                    color: Theme.inkSoft
                }
            T.AbstractButton {
                id: row
                readonly property var modelData: entry.modelData
                readonly property int index: entry.index
                readonly property bool isCurrent: index === root.current
                width: entry.width
                height: Theme.dp(50)
                hoverEnabled: true
                Accessible.name: modelData.title
                onHoveredChanged: if (hovered) root.current = index
                onClicked: root.activate(index)
                background: SoftRect {
                    radius: Theme.dp(12)
                    color: row.isCurrent ? Theme.selected : "transparent"
                }
                contentItem: RowLayout {
                    spacing: Theme.dp(12)
                    Item {
                        Layout.leftMargin: Theme.dp(8)
                        Layout.preferredWidth: row.modelData.wide ? Theme.dp(60) : Theme.dp(34)
                        Layout.preferredHeight: row.modelData.poster ? Theme.dp(44) : Theme.dp(34)
                        Rectangle {
                            anchors.fill: parent
                            radius: row.modelData.round ? width / 2 : Theme.dp(7)
                            color: row.modelData.image ? Theme.tile : "transparent"
                        }
                        RoundedImage {
                            id: pic
                            anchors.fill: parent
                            radius: row.modelData.round ? width / 2 : Theme.dp(7)
                            source: row.modelData.image || ""
                            decodeSize: Qt.size(160, 160)
                            visible: status === Image.Ready
                        }
                        IconLabel {
                            anchors.centerIn: parent
                            visible: pic.status !== Image.Ready
                            text: row.modelData.glyph || Icons.search
                            font.pixelSize: Theme.dp(17)
                            color: row.isCurrent ? Theme.text : Theme.inkSoft
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(1)
                        Label {
                            Layout.fillWidth: true
                            text: row.modelData.title
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: text.length > 0
                            text: row.modelData.subtitle || ""
                            color: Theme.inkSoft
                            font.pixelSize: Theme.fontSmall + Theme.dp(1)
                            elide: Text.ElideRight
                        }
                    }
                    Label {
                        Layout.rightMargin: Theme.dp(12)
                        visible: text.length > 0
                        text: Theme.keys(row.modelData.keys || "") || (row.isCurrent ? "↵" : "")
                        color: Theme.inkSoft
                        font.pixelSize: Theme.dp(12)
                    }
                }
            }
            }
        }
    }
}
