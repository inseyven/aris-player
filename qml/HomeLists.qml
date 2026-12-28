// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Home, on the player's side — your playlists, the last changed first
import QtQuick
import QtQuick.Layouts
import VISIV.Core

ColumnLayout {
    id: root
    property var page
    readonly property var lists: {
        Library.playlistRevision
        return Library.playlists().filter(p => p.count > 0).sort((a, b) => b.modified - a.modified)
    }
    visible: lists.length > 0
    spacing: Theme.dp(12)
    RowLayout {
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            text: qsTr("Your Playlists")
            font.family: Theme.displayFamily
            font.pixelSize: Theme.dp(22)
            font.weight: Font.Bold
            font.letterSpacing: -0.02 * Theme.dp(22)
            elide: Text.ElideRight
        }
        PillButton { implicitHeight: Theme.dp(32); text: qsTr("All your playlists"); onClicked: root.page.navigateTo("playlists") }
    }
    Item {
        Layout.fillWidth: true
        implicitHeight: Theme.dp(66)
        Row {
            id: line
            width: parent.width
            spacing: Theme.dp(16)
            readonly property int fits: Math.max(1, Math.floor((width + spacing) / (Theme.dp(204) + spacing)))
            readonly property real tile: Math.max(1, Math.floor((width - (fits - 1) * spacing) / fits))
            Repeater {
                model: root.lists.slice(0, line.fits)
                delegate: SmallTile {
                    required property var modelData
                    width: line.tile
                    pal: Theme.sections.lists
                    title: modelData.name
                    subtitle: Theme.items(modelData.count)
                    image: modelData.art || Theme.thumbnail(modelData.cover)
                    glyph: Icons.playlist
                    onClicked: root.page.navigateTo("playlist|" + modelData.name)
                }
            }
        }
    }
}
