// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import VISIV.Core

TrackList {
    id: root
    property string key
    signal navigateTo(string page)

    readonly property var album: { Library.revision; return Library.album(key) }
    // from the web: when it came out, its label, its genres, a few words
    readonly property var about: { Details.revision; Settings.webMusicDetails; return album.title ? Details.album(album.artist || "", album.title) : ({}) }
    readonly property string releaseLine: {
        const parts = []
        const d = about.released || ""
        if (d.length >= 10) parts.push(qsTr("Released %1").arg(Qt.locale().toString(new Date(d + "T12:00:00"), "d MMMM yyyy")))
        else if (d.length >= 4) parts.push(qsTr("Released %1").arg(d.slice(0, 4)))
        if (about.label) parts.push(about.label)
        if (about.type && about.type !== "Album") parts.push(about.type)
        return parts.join(" · ")
    }
    items: album.songs || []
    showCover: false
    showAlbum: false
    showNumber: true
    headerContent: Item {
        implicitHeight: headerColumn.implicitHeight + Theme.dp(26)
        ColumnLayout {
          id: headerColumn
          width: parent.width
          spacing: Theme.dp(18)
          CollectionHeader {
            id: header
            Layout.fillWidth: true
            kind: qsTr("Album")
            title: root.album.title || ""
            subtitle: root.album.artist || ""
            meta: [root.album.genre || (root.about.genres || []).slice(0, 2).join(", "),
                   root.album.year > 0 ? root.album.year : (root.about.year || ""),
                   Theme.songs((root.album.songs || []).length), Theme.formatDuration(root.album.duration)]
                  .filter(s => s !== "" && s !== undefined).join(" · ")
            cover: Theme.thumbnail(root.album.cover || "")
            onSubtitleClicked: root.navigateTo("artist|" + root.album.artist)
            onPlay: Player.open(root.items.map(s => s.url))
            onShuffle: Player.open(Theme.shuffled(root.items.map(s => s.url)))
          }
          Label {
            visible: root.releaseLine.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: Theme.dp(4)
            text: root.releaseLine
            color: Theme.secondary
          }
          AboutText {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.dp(4)
            Layout.topMargin: -Theme.dp(8)
            text: root.about.description || ""
            url: root.about.descriptionUrl || ""
          }
        }
    }
    onActivated: (i) => Player.openAt(items.map(s => s.url), i)
    onContextRequested: (m, row, x, y) => menu.show(row, x, y, { urls: [m.url], path: m.path })

    MediaMenu { id: menu }
}
