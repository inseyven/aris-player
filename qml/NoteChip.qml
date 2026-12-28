// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a chip to choose with (Discover's add-ons and kinds, Home's rows).
// Plain: the chosen one in ink, the others outlined; an add-on's: its own
// note color, a dot of it, solid when chosen.
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: chip
    property bool selected: false
    // an add-on's note color ({ fill, deep, onFill }); null a plain chip
    property var tint: null
    // outlined, also when chosen (the kinds, beside the add-ons)
    property bool outlined: false
    // opens a menu: a chevron after the text
    property bool menu: false
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    implicitHeight: Theme.dp(32)
    implicitWidth: row.implicitWidth + Theme.dp(30)
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.checked: selected
    scale: pressed ? 0.96 : 1
    Behavior on scale { NumberAnimation { duration: 120 } }

    readonly property color face: tint ? (selected ? tint.fill : Theme.alpha(tint.fill, hovered ? 0.34 : 0.22))
                                       : outlined ? ((selected ? Theme.ink : Theme.keyPaper(hovered)))
                                       : selected ? Theme.ink : Theme.keyPaper(hovered)
    readonly property color inkColor: tint ? (selected ? tint.onFill : (Theme.dark ? tint.deep : tint.onFill))
                                           : outlined ? ((selected ? Theme.paper : Theme.ink))
                                           : selected ? Theme.paper : Theme.ink

    background: SoftRect {
        radius: Theme.pill(height)
        color: chip.face
        Behavior on color { ColorAnimation { duration: 140 } }
        border.width: chip.visualFocus ? Theme.dp(2)
                      : chip.tint || 0
        border.color: chip.visualFocus ? Theme.ink : Theme.alpha(Theme.ink, chip.selected ? 0.5 : 0.18)
    }
    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: Theme.dp(7)
            Rectangle {
                visible: !!chip.tint
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.dp(9)
                height: width
                radius: Theme.dp(3)
                color: chip.tint ? (chip.selected ? chip.tint.onFill : chip.tint.fill) : "transparent"
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: chip.text
                font.pixelSize: Theme.dp(13.5)
                font.weight: chip.selected || chip.tint ? Font.Bold : Font.DemiBold
                color: chip.inkColor
            }
            IconLabel {
                visible: chip.menu
                anchors.verticalCenter: parent.verticalCenter
                text: Icons.chevron_down
                font.pixelSize: Theme.dp(12)
                color: chip.inkColor
            }
        }
    }
}
