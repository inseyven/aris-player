// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import VISIV.Core

TrackList {
    id: root
    property string name
    signal navigateTo(string page)

    readonly property var playlist: { Library.playlistRevision; Library.revision; return Library.playlist(name) }
    // what it is being asked, and what came of it
    property int asked: -1
    property string askedFor: ""
    property string told: ""
    onNameChanged: told = ""
    Connections {
        target: Hosts
        function onListRead(request, list, error) {
            if (request !== root.asked)
                return
            root.asked = -1
            if (error.length > 0) {
                root.told = qsTr("Could not be read: try again")
                return
            }
            const n = Library.refreshPlaylist(root.askedFor, list.items)
            if (root.name === root.askedFor)
                root.told = n === 0 ? qsTr("Nothing new") : n === 1 ? qsTr("1 new") : qsTr("%1 new").arg(n)
        }
    }
    items: playlist.items || []
    emptyText: qsTr("Add songs and videos with “Add to Playlist” in their menu")
    emptyGlyph: Icons.playlist
    headerContent: Item {
        implicitHeight: header.implicitHeight + Theme.dp(26)
        CollectionHeader {
            id: header
            y: 0
            width: parent.width
            kind: qsTr("Playlist")
            title: root.name
            glyph: Icons.playlist
            canPlay: root.items.length > 0
            meta: [Theme.items(root.items.length), root.playlist.duration > 0 ? Theme.formatDuration(root.playlist.duration) : ""]
                  .filter(s => s).join(" · ")
            cover: root.items.length > 0 ? (root.items[0].art || Theme.thumbnail(root.items[0].url)) : ""
            onPlay: Player.open(root.items.map(s => s.url))
            onShuffle: Player.open(Theme.shuffled(root.items.map(s => s.url)))
            // (a list from YouTube: what is new there)
            PillButton {
                visible: (root.playlist.source || "").length > 0
                enabled: root.asked < 0
                opacity: enabled ? 1 : 0.55
                iconText: Icons.ic_fluent_arrow_sync_24_regular
                text: root.asked >= 0 ? qsTr("Reading the playlist…") : root.told.length > 0 ? root.told : qsTr("Look for New Ones")
                onClicked: {
                    if (!Hosts.helperReady) {
                        Hosts.openList(root.playlist.source)
                        return
                    }
                    root.askedFor = root.name
                    root.asked = Hosts.readList(root.playlist.source)
                }
            }
            PillButton {
                text: qsTr("Delete")
                onClicked: { Library.deletePlaylist(root.name); root.navigateTo("playlists") }
            }
        }
    }
    onActivated: (i) => Player.openAt(items.map(s => s.url), i)
    onContextRequested: (m, row, x, y) => menu.show(row, x, y, {
        urls: [m.url], path: m.path || "",
        removeText: qsTr("Remove from Playlist"),
        onRemove: () => {
            const urls = root.items.map(s => s.url)
            urls.splice(root.items.indexOf(m), 1)
            Library.savePlaylist(root.name, urls)
        } })

    MediaMenu { id: menu }
}
