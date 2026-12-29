// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: one ready to be added, in a line: what comes with Aris, and what was
// read from a folder or a file and is not in yet
import QtQuick
import VISIV.Core

Item {
    id: root
    property var offer: ({})        // { name, description, picture, added, sample, pkg }
    property var market
    implicitHeight: Theme.dp(50)
    AddonTile {
        id: tile
        size: Theme.dp(46)
        anchors.verticalCenter: parent.verticalCenter
        addon: ({ name: root.offer.name, id: root.offer.id })
        picture: root.offer.picture || ""
    }
    Column {
        anchors.verticalCenter: parent.verticalCenter
        x: tile.width + Theme.dp(14)
        width: buttons.x - x - Theme.dp(10)
        Label { width: parent.width; text: root.offer.name || ""; font.pixelSize: Theme.dp(15); font.weight: Font.Bold; color: Theme.ink; elide: Text.ElideRight }
        Label { width: parent.width; visible: text.length > 0; text: root.offer.description || ""; font.pixelSize: Theme.dp(13); color: Theme.inkSoft; elide: Text.ElideRight }
    }
    Row {
        id: buttons
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.dp(6)
        Label {
            visible: !!root.offer.added
            anchors.verticalCenter: parent.verticalCenter
            rightPadding: Theme.dp(14)
            text: qsTr("Added")
            font.pixelSize: Theme.dp(14)
            font.weight: Font.Bold
            color: Theme.inkSoft
        }
        ToolButton {
            visible: !root.offer.added && !!root.offer.pkg && (!!root.offer.pkg.folder || root.offer.pkg.installed === true)
            anchors.verticalCenter: parent.verticalCenter
            size: Theme.dp(30)
            radius: Theme.disc(size)
            iconText: Icons.close
            iconSize: Theme.dp(10)
            iconColor: Theme.inkSoft
            description: root.offer.pkg && root.offer.pkg.folder ? qsTr("Forget this folder") : qsTr("Delete its files")
            onClicked: root.offer.pkg.folder ? NativeAddons.forgetFolder(root.offer.pkg.id) : NativeAddons.removePackage(root.offer.pkg.id)
        }
        PillButton { onPaper: true;
            visible: !root.offer.added
            text: qsTr("Add")
            enabled: !Addons.installing
            onClicked: root.market.accept(root.offer)
        }
    }
}
