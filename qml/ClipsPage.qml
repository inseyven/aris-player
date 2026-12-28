// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import VISIV.Core

MediaGrid {
    id: root
    featureKey: "clips"
    signal navigateTo(string page)

    // in the order and the groups chosen (kept in Settings)
    items: { Library.revision; arrange.sort; arrange.group; return arrange.arrange(Library.clips()) }
    groupOf: Settings.clipsGroup.length > 0 ? (m) => arrange.groupName(m) : null
    // (the scroll bar: by the order, unless in groups: then the group's name)
    labelOf: {
        if (Settings.clipsGroup.length > 0)
            return null
        switch (Settings.clipsSort) {
        case "added": case "oldest": return (m) => arrange.monthLabel(m)
        case "longest": case "shortest": return (m) => arrange.lengthNames[arrange.lengthBand(m)]
        }
        return null
    }
    markOf: {
        if (Settings.clipsGroup.length > 0)
            return null
        switch (Settings.clipsSort) {
        case "added": case "oldest": return (m) => arrange.yearAdded(m)
        case "longest": case "shortest": return (m) => arrange.lengthNames[arrange.lengthBand(m)]
        }
        return null
    }
    aspect: 16 / 9
    minTile: Theme.dp(220)
    headerContent: LibraryTitle {
        title: qsTr("Clips")
        detail: root.items.length === 0 ? "" : root.items.length === 1 ? qsTr("1 clip") : qsTr("%1 clips").arg(root.items.length)
        // (Video's tabs: an add-on's opens in Movies & Shows)
        menus: [arrange.label]
        onMenuClicked: (i, chip) => arrange.popupAt(chip, 0, chip.height + Theme.dp(6))
        plusDescription: qsTr("Add a tab or a folder")
        plus: () => tabsNote.open()
        onTabClicked: (key) => root.navigateTo(key ? "movies|" + key : "movies")
    }
    titleOf: (m) => m.title
    subtitleOf: (m) => m.duration > 0 ? Theme.formatTime(m.duration) : ""
    imageOf: (m) => Theme.thumbnail(m.url)
    glyphOf: (m) => Icons.clips
    emptyGlyph: Icons.clips
    emptyText: Settings.folders.length === 0 ? qsTr("Add the folders with your videos in Folders. Short videos appear here.")
                                             : (Library.scanning ? "" : qsTr("No clips yet"))
    pickVideos: true
    urlsOf: (m) => [m.url]
    onActivated: (m, i) => Player.openAt(items.map(c => c.url), i)
    onContextRequested: (m, tile, x, y) => menu.show(tile, x, y, { urls: [m.url], path: m.path })

    MediaMenu { id: menu }
    ArrangeMenu {
        id: arrange
        parent: root
        sorts: [{ value: "name", text: qsTr("Name") }, { value: "added", text: qsTr("Newest") }, { value: "oldest", text: qsTr("Oldest") },
                { value: "longest", text: qsTr("Longest") }, { value: "shortest", text: qsTr("Shortest") }]
        groups: [{ value: "", text: qsTr("None") }, { value: "folder", text: qsTr("Folder") },
                 { value: "month", text: qsTr("Month") }, { value: "length", text: qsTr("Length") }]
        sort: Settings.clipsSort
        group: Settings.clipsGroup
        onSortPicked: (v) => Settings.clipsSort = v
        onGroupPicked: (v) => Settings.clipsGroup = v
    }
    VideoTabsNote {
        id: tabsNote
        onShowTab: (url) => root.navigateTo("movies|" + url)
    }
}
