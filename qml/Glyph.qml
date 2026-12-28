// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// a line drawing of 24 × 24 in a color (assets/valley: "glyphs")
import QtQuick
import VISIV.Core

Image {
    property string name
    property real size: Theme.dp(20)
    property color color: Theme.ink
    width: size
    height: size
    sourceSize: Qt.size(Math.ceil(size * Screen.devicePixelRatio), Math.ceil(size * Screen.devicePixelRatio))
    source: "image://valley/glyph-" + name + "-" + String(color).slice(-6)
    opacity: color.a
    smooth: true
    Accessible.ignored: true
}
