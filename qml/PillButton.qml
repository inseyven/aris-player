// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a pill button — ink with paper text (the main one) or outlined
import QtQuick
import QtQuick.Templates as T

T.AbstractButton {
    id: pill
    property bool accent: false
    property string iconText: ""
    // on a note (white on its paper was hardly a button): a wash of ink
    property bool onPaper: false
    property bool iconRight: false   // a disclosure chevron after the text
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    implicitHeight: Theme.dp(38)
    implicitWidth: row.implicitWidth + Theme.dp(34)
    Accessible.name: text
    scale: pressed ? 0.96 : 1
    Behavior on scale { NumberAnimation { duration: 120 } }

    background: SoftRect {
        radius: Theme.pill(height)
        color: pill.accent ? (pill.hovered ? Qt.lighter(Theme.ink, 1.5) : Theme.ink)
                           : pill.onPaper ? Theme.alpha(Theme.ink, pill.hovered ? 0.14 : 0.075)
                           : Theme.keyPaper(pill.hovered)
        border.width: pill.visualFocus ? Theme.dp(2) : (pill.accent || 0)
        border.color: pill.visualFocus ? Theme.accent : Theme.alpha(Theme.ink, 0.22)
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: Theme.dp(7)
            layoutDirection: pill.iconRight ? Qt.RightToLeft : Qt.LeftToRight
            IconLabel {
                visible: pill.iconText.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: pill.iconText
                font.pixelSize: Theme.dp(16)
                color: pill.accent ? Theme.paper : Theme.ink
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: pill.text
                font.pixelSize: Theme.dp(15)
                font.weight: Font.DemiBold
                color: pill.accent ? Theme.paper : Theme.ink
            }
        }
    }
}
