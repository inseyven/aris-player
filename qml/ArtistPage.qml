// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import VISIV.Core

TrackList {
    id: root
    property string name
    signal navigateTo(string page)

    readonly property var artist: { Library.revision; return Library.artist(name) }
    // from the web: who they are, where from, since when, a few words, a picture
    readonly property var about: { Details.revision; Settings.webMusicDetails; return Details.artist(name) }
    readonly property string aboutLine: {
        const parts = []
        if (about.area) parts.push(about.area)
        if (about.begin) parts.push(about.end ? about.begin + "–" + about.end
                                              : (about.type === "Person" ? qsTr("Born %1").arg(about.begin) : qsTr("Since %1").arg(about.begin)))
        if ((about.genres || []).length > 0) parts.push(about.genres.slice(0, 3).join(", "))
        return parts.join(" · ")
    }
    items: artist.songs || []
    showArtist: false
    headerContent: ColumnLayout {
        spacing: Theme.dp(18)
        Item { Layout.preferredHeight: Theme.dp(10) }
        CollectionHeader {
            Layout.fillWidth: true
            kind: qsTr("Artist")
            round: true
            coverSize: Theme.dp(170)
            glyph: Icons.artist
            title: root.name
            meta: [root.artist.albums ? (root.artist.albums.length === 1 ? qsTr("1 album") : qsTr("%1 albums").arg(root.artist.albums.length)) : "",
                   Theme.songs(root.items.length)].filter(s => s).join(" · ")
            cover: root.about.image || Theme.thumbnail(root.artist.cover || "")
            onPlay: Player.open(root.items.map(s => s.url))
            onShuffle: Player.open(Theme.shuffled(root.items.map(s => s.url)))
        }
        Label {
            visible: root.aboutLine.length > 0
            Layout.fillWidth: true
            text: root.aboutLine
            color: Theme.secondary
        }
        AboutText {
            Layout.fillWidth: true
            Layout.topMargin: -Theme.dp(8)
            text: root.about.description || ""
            url: root.about.descriptionUrl || ""
        }
        Label {
            visible: (root.artist.albums || []).length > 0
            text: qsTr("Albums")
            font.pixelSize: Theme.fontTitle2
            font.weight: Font.Bold
        }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.dp(20)
            Repeater {
                model: root.artist.albums || []
                delegate: MediaTile {
                    required property var modelData
                    width: Theme.dp(150)
                    title: modelData.title
                    subtitle: modelData.year > 0 ? String(modelData.year) : Theme.songs(modelData.count)
                    image: Theme.thumbnail(modelData.cover)
                    glyph: Icons.album_cover
                    onClicked: root.navigateTo("album|" + modelData.key)
                }
            }
        }
        Label {
            text: qsTr("Songs")
            font.pixelSize: Theme.fontTitle2
            font.weight: Font.Bold
        }
        Item { Layout.preferredHeight: Theme.dp(2) }
    }
    onActivated: (i) => Player.openAt(items.map(s => s.url), i)
    onContextRequested: (m, row, x, y) => menu.show(row, x, y, { urls: [m.url], path: m.path })

    MediaMenu { id: menu }
}
