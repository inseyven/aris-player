// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The sober style: Home's card — the ways in, each one saying what it does
import QtQuick
import VISIV.Core

Row {
    id: glance
    property var page
    layoutDirection: Qt.RightToLeft
    spacing: Theme.dp(8)

    PillButton {
        visible: glance.page.newVideos.length + glance.page.listenAlbums.length > 1 && !glance.page.online
        iconText: Icons.shuffle
        text: qsTr("Surprise me")
        onClicked: glance.page.surprise()
    }
    PillButton {
        iconText: Icons.stream
        text: qsTr("Open URL…")
        onClicked: glance.page.openUrl()
    }
    PillButton {
        iconText: Icons.add
        text: qsTr("Open File…")
        onClicked: glance.page.openFiles()
    }
}
