// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a glyph the icon font has none of, stroked from its SVG path
// (GlyphProvider: "addons", "player", "online") in the color asked for
import QtQuick
import QtQuick.Window

Item {
    id: root
    property string name: ""
    property color color: Theme.ink
    // the stroke, on the 24 grid
    property real stroke: 2
    implicitWidth: Theme.dp(20)
    implicitHeight: implicitWidth
    Accessible.ignored: true
    Image {
        anchors.fill: parent
        smooth: true
        cache: true
        // (drawn at the size shown, sharp on any screen)
        sourceSize: Qt.size(Math.max(1, Math.ceil(root.width * Screen.devicePixelRatio)), Math.max(1, Math.ceil(root.height * Screen.devicePixelRatio)))
        source: root.name === "" ? "" : "image://glyph/" + root.name + "-" + String(root.color).replace("#", "") + "-" + Math.round(root.stroke * 10)
    }
}
