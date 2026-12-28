// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// A fade over the video, for what is drawn on it to be read: from `topAlpha` to
// `bottomAlpha` (through `middleAlpha` at `middleAt`, if set), eased and without bands
import QtQuick

ShaderEffect {
    id: root
    property color color: "black"
    property real topAlpha: 0
    property real bottomAlpha: 0
    property real middleAlpha: -1
    property real middleAt: 0.5

    // (off where it lies on something of ours, in the same window)
    property bool overVideo: true
    function dense(a) { return overVideo ? Theme.denser(a) : a }

    readonly property vector4d shade: Qt.vector4d(color.r, color.g, color.b, 1)
    readonly property vector4d stops: middleAlpha < 0
                                      ? Qt.vector4d(dense(topAlpha), dense(bottomAlpha), dense(bottomAlpha), 1)
                                      : Qt.vector4d(dense(topAlpha), dense(middleAlpha), dense(bottomAlpha), middleAt)

    fragmentShader: "qrc:/qt/qml/VISIV/shaders/scrim.frag.qsb"
}
