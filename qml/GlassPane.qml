// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a pane of tinted glass with the grid of Settings › Appearance on it
// (the window, the sheet, a small note). Its grid is placed from the
// window's corner (`origin`: where the pane lies in the window), so the
// grids of panes lying on each other line up.
import QtQuick

ShaderEffect {
    id: root

    property color color: Theme.groundFill
    property real patternStrength: Theme.groundPattern
    property int patternKind: Theme.pattern
    property color patternColor: Theme.patternColor
    // the notebook's margin line
    property color marginColor: Theme.patternMargin
    property real cornerRadius: 0
    property real rimStrength: 0
    property color rimColor: Theme.glassEdge
    // where the pane lies in the window (the grid starts at the window's corner)
    property point origin: Qt.point(0, 0)
    // (tilted: the pane a pixel inside, its edges anti-aliased)
    property real inset: 0

    readonly property size size: Qt.size(width, height)
    // (as vectors: Qt would hand colors to the shader premultiplied)
    readonly property vector4d fill: Qt.vector4d(color.r, color.g, color.b, color.a)
    readonly property vector4d line: Qt.vector4d(patternColor.r, patternColor.g, patternColor.b, patternKind > 0 ? patternStrength : 0)
    readonly property real pattern: patternKind
    property real cellSize: Theme.patternCell
    readonly property real cell: cellSize
    readonly property real radius: -Theme.squircle(cornerRadius)
    readonly property vector4d rim: Qt.vector4d(rimColor.r, rimColor.g, rimColor.b, rimStrength * rimColor.a)
    readonly property vector4d margin: Qt.vector4d(marginColor.r, marginColor.g, marginColor.b,
                                                   patternKind === 4 ? Math.min(1, patternStrength * 1.4) * marginColor.a : 0)

    // the holidays' grids: their motif (a tile), else a transparent pixel
    property var motif: motifImage
    Image {
        id: motifImage
        visible: false
        source: "qrc:/stickers/" + (Theme.patternMotifs[root.patternKind] || "blank") + ".png"
        // (scattered at all sizes by the shader, sampled from the full size)
        mipmap: false
        smooth: true
    }

    fragmentShader: "qrc:/qt/qml/VISIV/shaders/glasspane.frag.qsb"
}
