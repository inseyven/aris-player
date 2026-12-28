// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the dashed line a ticket tears along — its dashes spread evenly
// from one edge to the other, the first and the last as near the ends
import QtQuick
import VISIV.Core

Item {
    id: root
    property color color: "#CDBFA0"
    readonly property real dash: Theme.dp(6)
    readonly property int count: Math.max(2, Math.round(height / Theme.dp(10)))
    width: Theme.dp(2)
    Repeater {
        model: root.count
        delegate: Rectangle {
            required property int index
            y: (index + 0.5) * root.height / root.count - root.dash / 2
            width: root.width
            height: root.dash
            radius: width / 2
            color: root.color
        }
    }
}
