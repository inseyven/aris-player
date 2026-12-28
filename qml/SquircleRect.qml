// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// a Rectangle with continuous ("squircle") corners: `radius` is the corner
// of the rounded rectangle it replaces; half the size makes a circle
import QtQuick

Item {
    id: root
    property real radius: 0
    property color color: "white"
    property real borderWidth: 0
    property color borderColor: "transparent"
    readonly property bool circle: radius > 0 && radius >= Math.min(width, height) / 2 - 0.5
    readonly property real squircleRadius: circle ? Math.min(width, height) / 2 : radius * Theme.squircleScale

    Squircle {
        anchors.fill: parent
        z: -1
        cornerRadius: root.squircleRadius
        smoothness: root.circle ? 2 : 4.6
        fill: root.color
        strokeWidth: root.borderWidth
        stroke: root.borderColor
    }
}
