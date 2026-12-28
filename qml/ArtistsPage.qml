// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import VISIV.Core

MediaGrid {
    id: root
    featureKey: "artists"
    signal navigateTo(string page)

    items: { Library.revision; return Library.artists() }
    round: true
    minTile: Theme.dp(150)
    headerContent: LibraryTitle {
        title: qsTr("Artists")
        detail: root.items.length === 0 ? "" : root.items.length === 1 ? qsTr("1 artist") : qsTr("%1 artists").arg(root.items.length)
    }
    titleOf: (m) => m.name
    subtitleOf: (m) => m.albums === 1 ? qsTr("1 album") : qsTr("%1 albums").arg(m.albums)
    imageOf: (m) => Theme.thumbnail(m.cover)
    glyphOf: (m) => Icons.artist
    showPlayOf: (m) => false
    emptyText: Settings.folders.length === 0 ? qsTr("Add the folders with your music in Folders, and your artists appear here.")
                                             : (Library.scanning ? "" : qsTr("No artists yet"))
    onActivated: (m) => root.navigateTo("artist|" + m.name)
    onContextRequested: (m, tile, x, y) => menu.show(tile, x, y, { urls: Library.artist(m.name).songs.map(s => s.url) })

    MediaMenu { id: menu }
}
