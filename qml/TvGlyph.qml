// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: a controller button (or a key) as the controller names it
import QtQuick
import VISIV.Core

Rectangle {
    id: root
    property string action: "accept"
    // filled (on a button that is in the ink) or outlined
    property bool filled: true
    property color ink: TvStyle.ink
    property color inkOn: TvStyle.ground
    property real size: TvStyle.px(34)
    readonly property string label: TvStyle.glyph(action)
    // PlayStation's face buttons: their symbols drawn, not characters
    readonly property string shape: ({ "✕": "cross", "○": "circle", "□": "square", "△": "triangle" })[label] || ""
    readonly property bool round: label.length <= 1
    implicitHeight: size
    implicitWidth: round ? size : Math.max(size, text.implicitWidth + TvStyle.px(18))
    radius: round ? size / 2 : TvStyle.px(10)
    color: filled ? ink : "transparent"
    border.width: filled ? 0 : Math.max(1, TvStyle.px(2))
    border.color: ink
    Accessible.ignored: true
    PadSymbol {
        anchors.centerIn: parent
        visible: root.shape !== ""
        width: root.size
        height: root.size
        shape: root.shape
        color: root.filled ? root.inkOn : root.ink
    }
    // (centred by its letters' own ink, not by the font's line: A, LB, ≡…
    // sit in the middle whatever the font's ascent and descent)
    // (TextMetrics: its ink box follows the font as it is set, where a
    // FontMetrics call is made once, with the font before it)
    TextMetrics {
        id: metrics
        font: text.font
        text: root.label
    }
    Text {
        id: text
        visible: root.shape === ""
        readonly property rect inked: metrics.tightBoundingRect
        x: (root.width - inked.width) / 2 - inked.x
        y: root.height / 2 - (baselineOffset + inked.y + inked.height / 2)
        text: root.label
        color: root.filled ? root.inkOn : root.ink
        font.family: TvStyle.font
        font.pixelSize: root.round ? root.size * 0.52 : root.size * 0.44
        font.weight: Font.ExtraBold
    }
}
