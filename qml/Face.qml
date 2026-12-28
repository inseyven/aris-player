// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a printed face — a card, a tab, a tile, a note — like a polymer bank
// note: its color with a fine guilloche print, rounded corners, and windows
// cut through it, each framed by printed rings. What lies below the face
// shows through the windows (put the artwork under it).
import QtQuick

ShaderEffect {
    id: root

    property color color: "#FBF8F3"
    // the print: guilloche lines and the windows' frames
    property color printColor: "#1F1B24"
    property real printOpacity: 1
    property real cornerRadius: Theme.dp(28)

    // windows: "none", "ellipse" (windowA = center, radii), "lens"
    // (windowA = both centers, windowB.x = radius), "circles" (windowA = first
    // two centers, windowB = third center, radius, count)
    property string windowShape: "none"
    property vector4d windowA: Qt.vector4d(0, 0, 0, 0)
    property vector4d windowB: Qt.vector4d(0, 0, 0, 0)
    property int frames: 2

    // the guilloche: "card" (rings from below right, fading in from the
    // left), "tab", "tile", "note" (around a center), or "none"
    property string guilloche: "card"
    property point guillocheCenter: Qt.point(width / 2, height * 0.42)
    property real guillocheStrength: 1

    // convenience: a lens (vesica) window at `c`, `halfWidth` × `halfHeight`
    // (pointed at the top and bottom when taller, at the sides when wider)
    function lens(c, halfWidth, halfHeight) {
        windowShape = "lens"
        if (halfHeight >= halfWidth) {
            const R = (halfHeight * halfHeight + halfWidth * halfWidth) / (2 * halfWidth)
            const d = R - halfWidth
            windowA = Qt.vector4d(c.x - d, c.y, c.x + d, c.y)
            windowB = Qt.vector4d(R, 0, 0, 0)
        } else {
            const R = (halfWidth * halfWidth + halfHeight * halfHeight) / (2 * halfHeight)
            const d = R - halfHeight
            windowA = Qt.vector4d(c.x, c.y - d, c.x, c.y + d)
            windowB = Qt.vector4d(R, 0, 0, 0)
        }
    }

    readonly property size size: Qt.size(width, height)
    // (as vectors: Qt would hand colors to the shader premultiplied)
    readonly property vector4d face: Qt.vector4d(color.r, color.g, color.b, color.a)
    readonly property vector4d ink: Qt.vector4d(printColor.r, printColor.g, printColor.b, printColor.a * printOpacity)
    readonly property real radius: -Theme.squircle(cornerRadius)
    readonly property real shape: windowShape === "ellipse" ? 1 : windowShape === "lens" ? 2 : windowShape === "circles" ? 3 : 0
    readonly property vector4d a: windowA
    readonly property vector4d b: windowB
    readonly property real frame: windowShape === "none" ? 0 : frames
    readonly property real unit: Theme.dp(100) / 100
    // (light print on the dark shows more: it is printed fainter; Settings ›
    // Appearance › Print: off, fine, rich)
    readonly property real printScale: (Theme.dark ? 0.6 : 1) * Theme.printAmount
    // the paper's texture (Settings › Appearance › Paper), and for a tilted
    // face a pixel of room in its quad (its edges anti-aliased)
    property real grainAmount: Theme.paperGrain
    property bool tilted: false
    readonly property vector4d grain: Qt.vector4d(grainAmount, Theme.paperKind, tilted ? 1 : 0, 0)
    readonly property vector4d guil: {
        const u = unit, k = guillocheStrength * printScale
        switch (guilloche) {
        case "tab":  return Qt.vector4d(width * 0.96, height * 1.4, 7 * u, 0.075 * k)
        case "tile": return Qt.vector4d(width, 0, 6 * u, 0.09 * k)
        case "note": return Qt.vector4d(guillocheCenter.x, guillocheCenter.y, 7 * u, 0.09 * k)
        case "card": return Qt.vector4d(width, height * 1.2, 8 * u, 0.06 * k)
        default:     return Qt.vector4d(0, 0, 0, 0)
        }
    }
    readonly property vector4d guil2: {
        const u = unit, k = guillocheStrength * printScale
        switch (guilloche) {
        case "tab":  return Qt.vector4d(width * 0.58, height * 1.9, 10 * u, 0.05 * k)
        case "note": return Qt.vector4d(width * 0.5, height * 1.2, 10 * u, 0.06 * k)
        case "card": return Qt.vector4d(width * 0.7, height * 1.8, 11 * u, 0.04 * k)
        default:     return Qt.vector4d(0, 0, 0, 0)
        }
    }
    readonly property point fade: guilloche === "tab" ? Qt.point(0.18, 0.72)
                                : guilloche === "card" ? Qt.point(0.35, 0.8)
                                : Qt.point(-1, 0)

    fragmentShader: "qrc:/qt/qml/VISIV/shaders/arisface.frag.qsb"
}
