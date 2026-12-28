// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a soft shadow under a rounded box. Place it around the box: it
// reaches `spread` beyond it on every side (offset it with x/y).
import QtQuick

ShaderEffect {
    id: root
    property Item target: null
    property real spread: Theme.dp(18)
    property real cornerRadius: Theme.dp(20)
    // (a section's own shadow color is used on the oat; on the wood every
    // shadow is the dark one)
    property color color: Theme.shadowColor
    property real strength: 0.22
    property real offsetY: Theme.dp(10)
    // leave the box itself clear (for a shadow drawn over the box's corners)
    property bool hollow: false

    x: target ? target.x - spread : 0
    y: target ? target.y - spread + offsetY : 0
    width: target ? target.width + 2 * spread : 0
    height: target ? target.height + 2 * spread : 0
    visible: target ? target.visible && target.opacity > 0 : false

    readonly property size size: Qt.size(width, height)
    readonly property color _c: Theme.dark ? Theme.shadowColor : color
    readonly property vector4d shade: Qt.vector4d(_c.r, _c.g, _c.b, Math.min(0.9, strength * Theme.shadowBoost))
    readonly property real radius: cornerRadius
    readonly property real cut: hollow ? 1 : 0
    readonly property real lift: offsetY

    fragmentShader: "qrc:/qt/qml/VISIV/shaders/arisshadow.frag.qsb"
}
