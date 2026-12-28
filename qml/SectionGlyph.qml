// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a section's sign — the font's glyph, or one drawn (Studio's
// clapperboard, the add-ons' piece)
import QtQuick
import VISIV.Core

Item {
    id: root
    property string section: "home"
    property color color: Theme.ink
    property real size: Theme.dp(20)
    implicitWidth: size
    implicitHeight: size
    Accessible.ignored: true

    // drawn (GlyphProvider): the add-ons' piece, Discover's compass
    readonly property var drawn: ({ addons: "addons", discover: "compass" })

    IconLabel {
        anchors.centerIn: parent
        visible: root.section !== "studio" && root.drawn[root.section] === undefined
        text: Theme.section(root.section).glyph
        font.pixelSize: root.size
        color: root.color
    }
    StudioGlyph {
        visible: root.section === "studio"
        anchors.centerIn: parent
        width: root.size
        height: root.size
        color: root.color
    }
    PathGlyph {
        visible: root.drawn[root.section] !== undefined
        anchors.centerIn: parent
        width: root.size
        height: root.size
        name: root.drawn[root.section] || ""
        color: root.color
    }
}
