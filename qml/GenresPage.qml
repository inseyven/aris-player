// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import VISIV.Core

MediaGrid {
    id: root
    featureKey: "genres"
    signal navigateTo(string page)

    items: { Library.revision; return Library.genres() }
    headerContent: LibraryTitle {
        title: qsTr("Genres")
        detail: root.items.length === 0 ? "" : root.items.length === 1 ? qsTr("1 genre") : qsTr("%1 genres").arg(root.items.length)
    }
    titleOf: (m) => m.name
    subtitleOf: (m) => Theme.songs(m.songs)
    imageOf: (m) => Theme.thumbnail(m.cover)
    glyphOf: (m) => Icons.grid
    emptyText: Settings.folders.length === 0 ? qsTr("Add the folders with your music in Folders, and your genres appear here.")
                                             : (Library.scanning ? "" : qsTr("Your music has no genre tags yet"))
    onActivated: (m) => root.navigateTo("genre|" + m.name)
    onContextRequested: (m, tile, x, y) => menu.show(tile, x, y, { urls: Library.genre(m.name).songs.map(s => s.url) })

    MediaMenu { id: menu }
}
