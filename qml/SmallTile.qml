// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// something of a quiet row — a small picture and its name beside it;
// an album, its cover with the record half out of it
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root
    property string title: ""
    property string subtitle: ""
    property string image: ""
    // others to show when that one does not come
    property var spares: []
    readonly property ArtChain art: ArtChain { pictures: [root.image].concat(root.spares || []); status: picture.status }
    property string glyph: Icons.topbar_video
    property var pal: Theme.sections.video
    property bool record: false
    property bool removable: false
    property string removeText: ""
    signal removeRequested()
    signal menuRequested(real x, real y)

    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    implicitWidth: Theme.dp(220)
    implicitHeight: Theme.dp(66)
    Accessible.name: [title, subtitle].filter(s => s).join(". ")
    scale: pressed ? 0.98 : 1
    Behavior on scale { NumberAnimation { duration: 120 } }

    MouseArea {
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.RightButton
        onClicked: (m) => root.menuRequested(m.x, m.y)
    }
    background: SoftRect {
        anchors.fill: parent
        anchors.leftMargin: -Theme.dp(6)
        radius: Theme.dp(14)
        color: root.hovered ? Theme.alpha(Theme.ink, 0.06) : "transparent"
        border.width: root.visualFocus ? Theme.dp(2) : 0
        border.color: Theme.ink
        Behavior on color { ColorAnimation { duration: 140 } }
    }
    contentItem: Item {
        Item {
            id: art
            anchors.verticalCenter: parent.verticalCenter
            width: root.record ? Theme.dp(54) : Theme.dp(88)
            height: Theme.dp(54)
            // the record (it slides out under the pointer)
            Rectangle {
                visible: root.record
                x: Theme.dp(root.hovered ? 28 : 21)
                y: Theme.dp(2)
                width: Theme.dp(50)
                height: width
                radius: width / 2
                color: Theme.dark ? "#4A4363" : "#221C2C"
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Rectangle { anchors.centerIn: parent; width: Theme.dp(36); height: width; radius: width / 2; color: "transparent"; border.width: 1; border.color: Theme.dark ? "#5C5478" : "#3A3247" }
                Rectangle { anchors.centerIn: parent; width: Theme.dp(16); height: width; radius: width / 2; color: root.pal.candy || root.pal.fill }
            }
            SoftRect {
                anchors.fill: parent
                anchors.margins: Theme.dp(1)
                visible: picture.status !== Image.Ready
                radius: Theme.dp(10)
                color: root.pal.fill
                IconLabel {
                    anchors.centerIn: parent
                    text: root.glyph
                    font.pixelSize: Theme.dp(20)
                    color: Theme.alpha(root.pal.onFill, 0.6)
                }
            }
            RoundedImage {
                id: picture
                anchors.fill: parent
                source: root.art.source
                radius: Theme.dp(10)
                fillMode: Image.PreserveAspectCrop
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            x: art.width + Theme.dp(root.record ? 30 : 12)
            width: parent.width - x - Theme.dp(root.removable && root.hovered ? 32 : 6)
            Label {
                width: parent.width
                text: root.title
                font.pixelSize: Theme.dp(14)
                font.weight: Font.Bold
                color: Theme.ink
                elide: Text.ElideRight
            }
            Label {
                width: parent.width
                visible: text.length > 0
                text: root.subtitle
                font.pixelSize: Theme.dp(12.5)
                color: Theme.inkSoft
                elide: Text.ElideRight
            }
        }
        ToolButton {
            visible: root.removable && root.hovered
            anchors { right: parent.right; rightMargin: Theme.dp(4); verticalCenter: parent.verticalCenter }
            size: Theme.dp(26)
            radius: Theme.dp(9)
            iconText: Icons.close
            iconSize: Theme.dp(10)
            description: root.removeText
            onClicked: root.removeRequested()
        }
    }
}
