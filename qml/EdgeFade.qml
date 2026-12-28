// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a horizontal strip's ends, faded (Seguir viendo and the like): set as
// the strip's layer.effect. A side fades only while there is more past it,
// so the strip's first card, at rest, is whole; it eases in as it scrolls.
import QtQuick

ShaderEffect {
    id: root
    // the strip (a ListView or a Flickable)
    property Flickable strip: null
    // how wide each fade is, in pixels
    property real fade: Theme.dp(72)

    readonly property bool moreLeft: !!strip && strip.contentX > strip.originX + 1
    readonly property bool moreRight: !!strip && strip.contentX + strip.width < strip.originX + strip.contentWidth - 1
    property real leftPx: moreLeft ? fade : 0
    property real rightPx: moreRight ? fade : 0
    Behavior on leftPx { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    Behavior on rightPx { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    readonly property real leftFade: width > 0 ? leftPx / width : 0
    readonly property real rightFade: width > 0 ? rightPx / width : 0
    fragmentShader: "qrc:/qt/qml/VISIV/shaders/edgefade.frag.qsb"
}
