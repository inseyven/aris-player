// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// centered glyph + message for empty pages
import QtQuick
import VISIV.Core

Column {
    id: root
    property string glyph: Icons.album_cover
    property string text
    property string detail: ""
    anchors.centerIn: parent
    spacing: Theme.dp(10)
    width: Math.min(parent ? parent.width - Theme.dp(64) : 400, Theme.dp(460))

    IconLabel {
        anchors.horizontalCenter: parent.horizontalCenter
        text: root.glyph
        font.pixelSize: Theme.dp(44)
        color: Theme.secondary
    }
    Label {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
        text: root.text
        color: Theme.secondary
        font.pixelSize: Theme.dp(15)
    }
    Label {
        visible: root.detail.length > 0
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        elide: Text.ElideNone
        text: root.detail
        color: Theme.secondary
        font.pixelSize: Theme.fontSmall
    }
}
