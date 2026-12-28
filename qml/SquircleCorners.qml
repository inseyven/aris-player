// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the corners around a squircle, painted in `fillColor`: laid over something
// that cannot be clipped (the native video window on Windows) it rounds it
import QtQuick

ShaderEffect {
    id: root
    property real cornerRadius: Theme.dp(10)
    property real smoothness: 4.6
    property color fillColor: "black"

    readonly property size size: Qt.size(width, height)
    readonly property real radius: cornerRadius
    readonly property real exponent: smoothness
    readonly property vector4d color: Qt.vector4d(fillColor.r * fillColor.a, fillColor.g * fillColor.a,
                                                  fillColor.b * fillColor.a, fillColor.a)
    fragmentShader: "qrc:/qt/qml/VISIV/shaders/squirclecorners.frag.qsb"
}
