// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a button of frosted glass over a picture (the player's "Library",
// its round tools)
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root
    property string glyph: ""
    property real glyphSize: Theme.dp(18)
    property string description: text
    property color tint: Theme.cream
    readonly property bool round: text.length === 0

    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    implicitHeight: Theme.dp(38)
    implicitWidth: round ? implicitHeight : row.implicitWidth + Theme.dp(26)
    Accessible.name: description
    scale: pressed ? 0.95 : 1
    Behavior on scale { NumberAnimation { duration: 120 } }

    // (they sit at the top of the window: the tip goes below)
    Tip { visible: root.round && root.hovered && root.description.length > 0; text: root.description; y: root.height + Theme.dp(8) }

    background: SoftRect {
        radius: Theme.pill(height)
        color: Theme.alpha(root.tint, root.pressed ? 0.24 : root.hovered || root.checked ? 0.18 : 0.10)
        Behavior on color { ColorAnimation { duration: 150 } }
        border.width: root.visualFocus ? Theme.dp(2) : 1
        border.color: root.visualFocus ? root.tint : Theme.alpha(root.tint, 0.14)
    }
    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: root.round ? 0 : -Theme.dp(3)
            spacing: Theme.dp(6)
            IconLabel {
                visible: root.glyph.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: root.glyph
                font.pixelSize: root.glyphSize
                color: root.tint
            }
            Label {
                visible: !root.round
                anchors.verticalCenter: parent.verticalCenter
                text: root.text
                font.pixelSize: Theme.dp(14)
                font.weight: Font.DemiBold
                color: root.tint
            }
        }
    }
}
