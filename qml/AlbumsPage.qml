// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import VISIV.Core

MediaGrid {
    id: root
    featureKey: "albums"
    signal navigateTo(string page)

    items: { Library.revision; return Library.albums() }
    headerContent: LibraryTitle {
        title: qsTr("Albums")
        detail: root.items.length === 0 ? "" : (root.items.length === 1 ? qsTr("1 album") : qsTr("%1 albums").arg(root.items.length))
                                           + " · " + Theme.songs(Library.songCount)
    }
    titleOf: (m) => m.title
    subtitleOf: (m) => m.artist + (m.year > 0 ? " · " + m.year : "")
    detailOf: (m) => m.count > 0 ? Theme.songs(m.count) : ""
    imageOf: (m) => Theme.thumbnail(m.cover)
    glyphOf: (m) => Icons.album_cover
    emptyText: Settings.folders.length === 0 ? qsTr("Add the folders with your music in Folders, and your albums appear here.")
                                             : (Library.scanning ? "" : qsTr("No albums yet"))
    urlsOf: (m) => Library.album(m.key).songs.map(s => s.url)
    onActivated: (m) => root.navigateTo("album|" + m.key)
    onContextRequested: (m, tile, x, y) => menu.show(tile, x, y, { urls: Library.album(m.key).songs.map(s => s.url) })

    MediaMenu { id: menu }
}
