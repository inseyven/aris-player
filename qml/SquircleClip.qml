// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// its children, cut to continuous ("squircle") corners like every shape of
// ARIS: artwork, video frames, previews
import QtQuick

Item {
    id: root
    property real radius: Theme.dp(10)
    property real smoothness: 4.6
    // (tilted: the shape a pixel inside, its edges anti-aliased)
    property real inset: 0

    layer.enabled: width > 0 && height > 0
    layer.smooth: true
    layer.effect: ShaderEffect {
        readonly property size size: Qt.size(root.width, root.height)
        readonly property real radius: root.radius
        readonly property real exponent: root.smoothness
        readonly property real inset: root.inset
        fragmentShader: "qrc:/qt/qml/VISIV/shaders/squircleclip.frag.qsb"
    }
}
