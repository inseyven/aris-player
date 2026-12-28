// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import VISIV.Core

TrackList {
    id: root
    // what of it is kept when it is left, for the way back (SectionHost)
    readonly property var keep: ["sortIndex"]
    signal navigateTo(string page)

    property int sortIndex: 0
    readonly property var sorts: ["artist", "title", "recent"]
    items: { Library.revision; return Library.songs(sorts[sortIndex]) }
    headerContent: LibraryTitle {
        title: qsTr("Songs")
        detail: Library.songCount > 0 ? Theme.songs(Library.songCount) : ""
        chips: [qsTr("By Artist"), qsTr("By Title"), qsTr("Recently Added")]
        currentChip: root.sortIndex
        onChipClicked: (i) => root.sortIndex = i
        PillButton {
            accent: true
            enabled: root.items.length > 0
            opacity: enabled ? 1 : 0.5
            iconText: Icons.play_filled
            text: qsTr("Play")
            onClicked: Player.open(root.items.map(s => s.url))
        }
        PillButton {
            enabled: root.items.length > 1
            opacity: enabled ? 1 : 0.5
            iconText: Icons.shuffle
            text: qsTr("Shuffle")
            onClicked: Player.open(Theme.shuffled(root.items.map(s => s.url)))
        }
    }
    emptyText: Settings.folders.length === 0 ? qsTr("Add the folders with your music in Folders, and your songs appear here.")
                                             : (Library.scanning ? "" : qsTr("No songs yet"))
    onActivated: (i) => Player.openAt(items.map(s => s.url), i)
    onContextRequested: (m, row, x, y) => menu.show(row, x, y, { urls: [m.url], path: m.path })

    MediaMenu { id: menu }
}
