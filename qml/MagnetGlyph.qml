// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// a magnet (the icon font has none): a U with its two poles
import QtQuick

Item {
    id: root
    property color color: "#FBF8F3"
    property real size: Theme.dp(22)
    width: size
    height: size
    readonly property real stroke: size * 0.16
    Item {
        x: size * 0.18
        y: size * 0.36
        width: size * 0.64
        height: size * 0.5
        clip: true
        Rectangle {
            y: -parent.height
            width: parent.width
            height: parent.height * 2
            radius: width / 2
            color: "transparent"
            border.width: root.stroke
            border.color: root.color
        }
    }
    Rectangle { x: size * 0.18; y: size * 0.14; width: root.stroke; height: size * 0.24; color: root.color }
    Rectangle { x: size * 0.82 - root.stroke; y: size * 0.14; width: root.stroke; height: size * 0.24; color: root.color }
    Rectangle { x: size * 0.18; y: size * 0.14; width: root.stroke; height: size * 0.08; color: Qt.darker(root.color, 1.6) }
    Rectangle { x: size * 0.82 - root.stroke; y: size * 0.14; width: root.stroke; height: size * 0.08; color: Qt.darker(root.color, 1.6) }
}
