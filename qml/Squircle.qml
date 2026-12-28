// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// filled shape with continuous ("squircle") corners and an optional border.
// Colors are given straight; the shader works premultiplied.
//
// `liquid`: Apple-style glass light. The rim is lit from above (thickness)
// and catches the pointer as it comes near; `glassLight` tints that light
// (the menus and controls over a video take the picture's colors).
import QtQuick
import QtQuick.Window
import VISIV.Core

ShaderEffect {
    id: root
    property color fill: "white"
    property color stroke: "transparent"
    property real strokeWidth: 0
    property real cornerRadius: 12
    // 2: circular arcs; 4-5: Apple's continuous corners. A squircle needs a
    // larger radius than a circle for the same look (about 1.6x)
    property real smoothness: 4.6

    property bool liquid: false
    property real sheenStrength: 0.5     // light on the top rim
    property real pointerStrength: 1.0   // light of the pointer
    property real pointerReach: Theme.dp(110)
    property real bevelWidth: Theme.dp(1.6)
    property color glassLight: Qt.rgba(1, 1, 1, 0.55)
    property real innerGlow: 0.09        // the pointer's light inside the shape

    // the pointer in this item's coordinates, when it is in this window
    readonly property point pointerPoint: {
        if (!liquid || !Theme.pointerWindow || Theme.pointerWindow !== Window.window)
            return Qt.point(-100000, -100000)
        const p = Theme.pointer
        return mapFromItem(null, p.x, p.y)
    }

    readonly property vector4d color: Qt.vector4d(fill.r * fill.a, fill.g * fill.a, fill.b * fill.a, fill.a)
    readonly property vector4d borderColor: Qt.vector4d(stroke.r * stroke.a, stroke.g * stroke.a, stroke.b * stroke.a, stroke.a)
    readonly property size size: Qt.size(width, height)
    readonly property real radius: cornerRadius
    readonly property real exponent: smoothness
    readonly property real borderWidth: strokeWidth
    readonly property vector2d light: Qt.vector2d(pointerPoint.x, pointerPoint.y)
    readonly property real lightRadius: pointerReach
    readonly property real glow: liquid && !Settings.reduceTransparency ? pointerStrength : 0
    readonly property real sheen: liquid ? sheenStrength : 0
    readonly property real bevel: bevelWidth
    readonly property real bloom: innerGlow
    // (clear pixels around it, inside the item: its edge, tilted, stays smooth)
    property real pad: 0
    readonly property vector4d rimColor: Qt.vector4d(glassLight.r * glassLight.a, glassLight.g * glassLight.a,
                                                     glassLight.b * glassLight.a, glassLight.a)

    fragmentShader: "qrc:/qt/qml/VISIV/shaders/squircle.frag.qsb"
}
