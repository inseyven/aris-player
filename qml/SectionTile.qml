// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a section's tile — its note color, its glyph — riding on its card
// (or, `cutout`, with no shadow: its card cuts a ring of the page around it)
import QtQuick
import VISIV.Core

Item {
    id: root
    property string section: "home"
    property real size: Theme.dp(88)
    // an add-on's tab of Video: its note and its logo
    property var tint: null
    property string logo: ""
    property bool cutout: false
    readonly property var sec: tint || Theme.section(section)
    width: size
    height: size

    FestiveCap { behind: true }
    Shade {
        visible: !root.cutout
        target: face
        cornerRadius: face.cornerRadius
        color: root.sec.deep
        strength: 0.32
        spread: Theme.dp(16)
        offsetY: Theme.dp(10)
    }
    Face {
        id: face
        anchors.fill: parent
        color: root.sec.fill
        printColor: root.sec.onFill
        cornerRadius: root.size * 0.3
        guilloche: "tile"
    }
    RoundedImage {
        id: logoImage
        anchors.centerIn: parent
        width: root.size * 0.54
        height: width
        radius: width * 0.26
        source: root.logo
        fillMode: Image.PreserveAspectFit
        visible: root.logo.length > 0 && status === Image.Ready
    }
    IconLabel {
        anchors.centerIn: parent
        visible: !logoImage.visible && !!root.tint
        text: root.sec.glyph
        font.pixelSize: root.size * 0.4
        color: root.sec.onFill
    }
    SectionGlyph {
        anchors.centerIn: parent
        visible: !logoImage.visible && !root.tint
        section: root.section
        size: root.size * 0.4
        color: root.sec.onFill
    }
    FestiveCap { }
}
