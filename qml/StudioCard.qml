// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Studio: a card of the page — its heading (and a word on its right),
// what it holds under it; `ink`: the dark one (what a ticket leaves you, the
// next premiere)
import QtQuick
import QtQuick.Layouts
import VISIV.Core

SoftRect {
    id: card
    property string title
    property string aside
    property bool ink: false
    property real pad: Theme.dp(22)
    default property alias body: column.data
    readonly property color text: ink ? "#F2F0F5" : Theme.ink
    readonly property color soft: ink ? "#B9B5C2" : Theme.inkSoft
    implicitHeight: column.implicitHeight + 2 * pad
    radius: Theme.dp(22)
    color: ink ? (Theme.dark ? "#121115" : "#1E1D22") : Theme.notePaper

    Item { id: edge; anchors.fill: parent }
    Shade { visible: !card.ink; z: -1; target: edge; hollow: true; cornerRadius: card.radius; strength: 0.12; spread: Theme.dp(18); offsetY: Theme.dp(8) }
    ColumnLayout {
        id: column
        x: card.pad
        y: card.pad
        width: card.width - 2 * card.pad
        spacing: Theme.dp(12)
        RowLayout {
            visible: card.title.length > 0
            Layout.fillWidth: true
            spacing: Theme.dp(12)
            Label {
                Layout.fillWidth: true
                text: card.title
                elide: Text.ElideRight
                font.family: Theme.displayFamily
                font.weight: Font.ExtraBold
                font.pixelSize: Theme.dp(20)
                color: card.text
                Accessible.role: Accessible.Heading
            }
            Label {
                visible: text.length > 0
                text: card.aside
                font.pixelSize: Theme.dp(13)
                color: card.soft
            }
        }
    }
}
