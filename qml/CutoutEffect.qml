// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a card's layer cut to its round corners, with a hole cut out of it
// around Home's tile — what is behind the card shows there (layer.effect)
import QtQuick

ShaderEffect {
    // the card's corners
    property real radius: 0
    // the hole (in the card's own coordinates; 0 wide: none) and its corners
    property rect hole: Qt.rect(0, 0, 0, 0)
    property real holeRadius: 0
    // (a rect reaches the shader as a vec4: x, y, width, height)
    readonly property size size: Qt.size(width, height)
    fragmentShader: "qrc:/qt/qml/VISIV/shaders/cutout.frag.qsb"
}
