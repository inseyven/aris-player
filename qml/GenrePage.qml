// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import VISIV.Core

TrackList {
    id: root
    property string name
    signal navigateTo(string page)

    readonly property var genre: { Library.revision; return Library.genre(name) }
    items: genre.songs || []
    headerContent: Item {
        implicitHeight: header.implicitHeight + Theme.dp(26)
        CollectionHeader {
            id: header
            y: 0
            width: parent.width
            kind: qsTr("Genre")
            title: root.name
            glyph: Icons.grid
            meta: Theme.songs(root.items.length)
            cover: root.items.length > 0 ? Theme.thumbnail(root.items[0].url) : ""
            onPlay: Player.open(root.items.map(s => s.url))
            onShuffle: Player.open(Theme.shuffled(root.items.map(s => s.url)))
        }
    }
    onActivated: (i) => Player.openAt(items.map(s => s.url), i)
    onContextRequested: (m, row, x, y) => menu.show(row, x, y, { urls: [m.url], path: m.path })

    MediaMenu { id: menu }
}
