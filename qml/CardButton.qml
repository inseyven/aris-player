// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a pill on a card: the one to press in ink (Play), the others
// outlined (Details)
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: cb
    property bool filled: false
    property string glyph: ""
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    implicitHeight: Theme.dp(38)
    implicitWidth: cbRow.implicitWidth + Theme.dp(36)
    opacity: enabled ? 1 : 0.5
    Accessible.name: text
    scale: pressed ? 0.96 : 1
    Behavior on scale { NumberAnimation { duration: 120 } }
    background: SoftRect {
        radius: Theme.pill(height)
        color: cb.filled ? (cb.hovered ? Qt.tint(Theme.ink, Theme.alpha(Theme.paper, 0.12)) : Theme.ink)
                         : (cb.hovered ? Theme.alpha(Theme.ink, 0.08) : "transparent")
        border.width: cb.visualFocus ? Theme.dp(2) : (cb.filled ? 0 : Math.max(1, Theme.dp(1.5)))
        border.color: cb.visualFocus ? Theme.sections.video.deep : Theme.alpha(Theme.ink, 0.28)
    }
    contentItem: Item {
        Row {
            id: cbRow
            anchors.centerIn: parent
            spacing: Theme.dp(8)
            IconLabel {
                visible: cb.glyph.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: cb.glyph
                font.pixelSize: Theme.dp(cb.glyph === Icons.play_filled ? 11 : 14)
                color: cb.filled ? Theme.paper : Theme.ink
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: cb.text
                font.pixelSize: Theme.dp(14)
                font.weight: Font.Bold
                color: cb.filled ? Theme.paper : Theme.ink
            }
        }
    }
}
