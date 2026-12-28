// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import VISIV.Core

MediaGrid {
    id: root
    featureKey: "playlists"
    signal navigateTo(string page)

    items: { Library.playlistRevision; return Library.playlists() }
    headerContent: LibraryTitle {
        title: qsTr("Playlists")
        detail: root.items.length === 0 ? "" : root.items.length === 1 ? qsTr("1 playlist") : qsTr("%1 playlists").arg(root.items.length)
        showScan: false
        PillButton {
            accent: true
            iconText: Icons.add
            text: qsTr("New Playlist…")
            onClicked: prompt.ask(qsTr("New Playlist"), (name) => { Library.savePlaylist(name, []); root.navigateTo("playlist|" + name) })
        }
        PillButton {
            iconText: Icons.stream
            text: qsTr("From YouTube…")
            onClicked: Hosts.openList("")
        }
        PillButton {
            visible: Player.queue.length > 0
            iconText: Icons.queue
            text: qsTr("Save Queue as Playlist…")
            onClicked: prompt.ask(qsTr("Save the Queue"), (name) => {
                Library.savePlaylist(name, Player.queue.map(q => q.url))
                root.navigateTo("playlist|" + name)
            })
        }
    }
    titleOf: (m) => m.name
    subtitleOf: (m) => Theme.items(m.count)
    imageOf: (m) => m.art || (m.cover ? Theme.thumbnail(m.cover) : "")
    glyphOf: (m) => Icons.playlist
    emptyGlyph: Icons.playlist
    emptyText: qsTr("Create playlists here, or save the queue as one")
    onActivated: (m) => root.navigateTo("playlist|" + m.name)
    onContextRequested: (m, tile, x, y) => menu.show(tile, x, y, {
        urls: Library.playlist(m.name).items.map(i => i.url),
        removeText: qsTr("Delete Playlist"),
        onRemove: () => Library.deletePlaylist(m.name) })

    MediaMenu { id: menu }
    NamePrompt { id: prompt }
}
