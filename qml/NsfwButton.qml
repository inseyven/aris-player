// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// NSFW shown or hidden: one button, on or off, the same wherever it is
// (Discover, Read, Add-ons). Until ARIS closes: it always opens with it hidden.
// What is NSFW is marked elsewhere (an add-on's menu in Add-ons, a work's own).
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root
    // the ink of the card it is on
    property color tone: Theme.ink
    // of paper, as the buttons beside it on a picture 
    property bool onPicture: false
    implicitWidth: row.implicitWidth + Theme.dp(24)
    implicitHeight: Theme.dp(28)
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    text: "NSFW"
    checked: Addons.showNsfw
    onClicked: Addons.showNsfw = !Addons.showNsfw
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: checked
    Accessible.name: qsTr("Show NSFW")
    background: SoftRect {
        radius: Theme.pill(height)
        color: root.checked ? root.tone : root.onPicture ? Theme.keyPaper(root.hovered) : Theme.alpha(root.tone, root.hovered ? 0.16 : 0.08)
        border.width: root.visualFocus ? Theme.dp(2) : 0
        border.color: Theme.alpha(root.tone, 0.5)
        Behavior on color { ColorAnimation { duration: 160 } }
    }
    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: Theme.dp(6)
            EyeOffIcon {
                visible: !root.checked
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.dp(14)
                height: width
                stroke: Theme.dp(1.5)
                color: root.tone
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: root.text
                font.pixelSize: Theme.dp(13)
                font.weight: root.checked ? Font.Bold : Font.DemiBold
                color: root.checked ? Theme.paper : root.tone
            }
        }
    }
    Tip {
        visible: root.hovered
        delay: 500
        y: root.height + Theme.dp(8)
        text: root.checked ? qsTr("Hide what is NSFW") : qsTr("Show what is NSFW (until Aris closes)")
    }
}
