// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: micro text set around a circle, like the print around a bank note's
// window
import QtQuick

Item {
    id: root
    property string text
    property real radius: Theme.dp(80)
    property color color: "#3B2775"
    property real pixelSize: Theme.dp(8)
    property real tracking: Theme.dp(2)
    width: 2 * radius
    height: 2 * radius

    // the text repeated to go all the way round
    readonly property real advance: metrics.averageCharacterWidth + tracking
    readonly property int slots: Math.max(1, Math.floor(2 * Math.PI * radius / Math.max(1, advance)))
    // whole repetitions only, spread evenly round the circle (a cut word
    // running into the start again would read as a typo)
    readonly property string ring: {
        if (text.length === 0)
            return ""
        const unit = text + " · "
        const n = Math.floor(slots / unit.length)
        if (n < 1)
            return text.substring(0, Math.max(1, slots - 3)) + " · "
        return unit.repeat(n)
    }
    FontMetrics {
        id: metrics
        font.family: Theme.fontFamily
        font.pixelSize: root.pixelSize
        font.weight: Font.Bold
    }

    Repeater {
        model: root.ring.length
        delegate: Text {
            required property int index
            readonly property real angle: index / root.ring.length * 2 * Math.PI - Math.PI / 2
            text: root.ring.charAt(index)
            font.family: Theme.fontFamily
            font.pixelSize: root.pixelSize
            font.weight: Font.Bold
            color: root.color
            x: root.radius + Math.cos(angle) * root.radius - width / 2
            y: root.radius + Math.sin(angle) * root.radius - height / 2
            rotation: angle * 180 / Math.PI + 90
            Accessible.ignored: true
        }
    }
}
