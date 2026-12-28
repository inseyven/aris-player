// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// its children cut to rounded corners (radius half the height: a pill, or a
// circle when square)
import QtQuick

Item {
    id: root
    property real radius: Math.min(width, height) / 2
    property real exponent: 2
    // (tilted: the shape a pixel inside, its edges anti-aliased)
    property real inset: 0
    layer.enabled: true
    layer.smooth: true
    layer.effect: ShaderEffect {
        readonly property size size: Qt.size(root.width, root.height)
        readonly property real radius: root.radius
        readonly property real exponent: root.exponent
        readonly property real inset: root.inset
        fragmentShader: "qrc:/qt/qml/VISIV/shaders/squircleclip.frag.qsb"
    }
}
