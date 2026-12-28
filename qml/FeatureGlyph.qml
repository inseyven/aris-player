// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the icon of "show it in the card": a little card with its round
// window cut out (filled in while the image is the one shown)
import QtQuick

Item {
    id: root
    property color color: Theme.paper
    property bool on: false
    property real size: Theme.dp(18)
    implicitWidth: size
    implicitHeight: size

    Rectangle {
        anchors.centerIn: parent
        width: root.size
        height: Math.round(root.size * 0.78)
        radius: root.size * 0.24
        color: "transparent"
        border.width: Math.max(1, root.size * 0.09)
        border.color: root.color
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: parent.width - width - root.size * 0.17
            width: root.size * 0.42
            height: width
            radius: width / 2
            color: root.on ? root.color : "transparent"
            border.width: Math.max(1, root.size * 0.09)
            border.color: root.color
        }
    }
}
