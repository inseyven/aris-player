// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The way back to the top of a long list or grid: a round arrow that comes
// once one has scrolled well down (it floats over the view, bottom right)
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root
    property Flickable view: null
    // above what covers the view's bottom (the mini player)
    property real bottomMargin: Theme.dp(20)
    readonly property bool wanted: view !== null && view.contentY - view.originY > view.height * 1.2

    parent: view
    x: view ? view.width - width - Theme.dp(26) : 0
    y: view ? view.height - height - bottomMargin : 0
    z: 50
    width: Theme.dp(46)
    height: width
    hoverEnabled: true
    focusPolicy: Qt.NoFocus
    opacity: wanted ? 1 : 0
    visible: opacity > 0.01
    enabled: wanted
    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    Accessible.name: qsTr("Back to the top")

    Tip { text: root.Accessible.name; visible: root.hovered; delay: 600 }

    NumberAnimation {
        id: climb
        target: root.view
        property: "contentY"
        duration: 520
        easing.type: Easing.OutCubic
    }
    onClicked: {
        climb.from = view.contentY
        climb.to = view.originY
        climb.restart()
    }

    background: Item {
        Shade {
            target: face
            cornerRadius: face.radius
            strength: 0.22
            spread: Theme.dp(12)
            offsetY: Theme.dp(6)
        }
        SoftRect {
            id: face
            anchors.fill: parent
            radius: Theme.disc(width)
            color: Theme.paper
            border.width: 1
            border.color: Theme.edge
            scale: root.pressed ? 0.92 : root.hovered ? 1.06 : (root.wanted ? 1 : 0.8)
            Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
        }
    }
    contentItem: Item {
        IconLabel {
            anchors.centerIn: parent
            text: Icons.chevron_up
            font.pixelSize: Theme.dp(18)
            color: Theme.ink
            scale: face.scale
        }
    }
}
