// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — a light, shown as it falls on a round of paper
import QtQuick
import VISIV.Core

Item {
    id: swatch
    property string kind: "none"
    property real size: Theme.dp(46)
    property bool ring: false
    readonly property int mode: ({ none: 0, flexo: 1, vela: 2, ventana: 3, persiana: 4, hojas: 5, luna: 6, lluvia: 7 })[kind] || 0
    implicitWidth: size
    implicitHeight: size

    Rectangle {
        anchors.centerIn: parent
        width: swatch.size + Theme.dp(10)
        height: width
        radius: width / 2
        color: "transparent"
        border.width: Theme.dp(2.5)
        border.color: swatch.ring ? "#7A321C" : "transparent"
    }
    Rectangle {
        id: paper
        anchors.fill: parent
        radius: width / 2
        color: "#FBF8F3"
        border.width: swatch.mode === 0 ? Math.max(1, Theme.dp(1.5)) : 0
        border.color: "#C9BFB1"
        layer.enabled: swatch.mode > 0
        layer.effect: ShaderEffect {
            readonly property real mode: swatch.mode
            readonly property real time: 1.7
            readonly property real level: 1
            readonly property size size: Qt.size(paper.width * 3, paper.height * 3)
            fragmentShader: "qrc:/qt/qml/VISIV/shaders/ambience.frag.qsb"
        }
    }
}
