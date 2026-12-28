// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the dark room of the player, lit by the colors of the cover
import QtQuick
import VISIV.Core

ShaderEffect {
    id: root

    property url cover
    // without a cover: the music section's lights
    property color base0: "#5A3E9E"
    property color base1: "#B9864E"
    property color base2: "#3A2C70"
    // the room's dark, tinted by the picture
    property color tint: Player.ambientColor

    readonly property color groundColor: {
        const h = tint.hslHue < 0 ? 0.71 : tint.hslHue
        const sat = Math.min(0.42, tint.hslSaturation * 0.7 + 0.1)
        return Qt.hsla(h, sat, 0.125, 1)
    }

    Image {
        id: sample
        visible: false
        source: root.cover
        // a few pixels: each one the average of a region of the cover
        sourceSize: Qt.size(8, 8)
        smooth: true
    }

    readonly property size size: Qt.size(width, height)
    readonly property vector4d ground: Qt.vector4d(groundColor.r, groundColor.g, groundColor.b, 1)
    readonly property vector4d c0: Qt.vector4d(base0.r, base0.g, base0.b, 1)
    readonly property vector4d c1: Qt.vector4d(base1.r, base1.g, base1.b, 1)
    readonly property vector4d c2: Qt.vector4d(base2.r, base2.g, base2.b, 1)
    property real fromCover: sample.status === Image.Ready && String(root.cover).length > 0 ? 1 : 0
    Behavior on fromCover { NumberAnimation { duration: 600 } }
    readonly property Image source: sample

    fragmentShader: "qrc:/qt/qml/VISIV/shaders/arisglow.frag.qsb"
}
