// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Studio's sign — a clapperboard, drawn in strokes (the icon font has none)
import QtQuick

Item {
    id: root
    property color color: Theme.ink
    // (the stroke: a tenth of its size)
    readonly property real stroke: Math.max(1.5, width * 0.1)
    implicitWidth: Theme.dp(20)
    implicitHeight: implicitWidth
    Accessible.ignored: true

    // its board
    Rectangle {
        x: root.width * 0.08
        y: root.height * 0.42
        width: root.width * 0.84
        height: root.height * 0.48
        radius: root.stroke
        color: "transparent"
        border.width: root.stroke
        border.color: root.color
    }
    // its arm, open, with its stripes
    Item {
        x: root.width * 0.08
        y: root.height * 0.1
        width: root.width * 0.84
        height: root.height * 0.24
        rotation: -12
        transformOrigin: Item.BottomLeft
        Rectangle {
            anchors.fill: parent
            radius: root.stroke
            color: "transparent"
            border.width: root.stroke
            border.color: root.color
        }
        Repeater {
            model: 2
            Rectangle {
                required property int index
                x: parent.width * (0.32 + index * 0.3)
                y: 0
                width: root.stroke
                height: parent.height
                rotation: 28
                color: root.color
            }
        }
    }
}
