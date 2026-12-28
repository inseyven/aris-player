// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// a library item as a list row (the list view of the grids): artwork, title,
// subtitle and a detail on the right; hover lights it, double click plays
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root

    property string title
    property string subtitle
    property string detail
    property string glyph: Icons.topbar_music
    property real aspect: 1
    property bool round: false
    property url image
    property bool showPlay: true
    property bool alternate: false
    // picked with others (a grid's selection)
    property bool picked: false
    signal contextMenuRequested(real x, real y)

    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.name: title

    MouseArea {
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.RightButton
        onClicked: (mouse) => root.contextMenuRequested(mouse.x, mouse.y)
    }

    background: SoftRect {
        radius: Theme.dp(10)
        color: root.picked ? Theme.alpha(Theme.accent, 0.16)
               : root.hovered ? Theme.hover
                            : (root.alternate ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.025) : "transparent")
        Behavior on color { ColorAnimation { duration: 120 } }
        border.width: root.visualFocus || root.picked ? Theme.dp(2) : 0
        border.color: Theme.accent
    }

    contentItem: RowLayout {
        spacing: Theme.dp(14)

        SquircleRect {
            id: art
            Layout.leftMargin: Theme.dp(10)
            Layout.preferredHeight: Theme.dp(46)
            Layout.preferredWidth: Math.round(Theme.dp(46) * Math.min(root.aspect, 16 / 9))
            radius: root.round ? height / 2 : Theme.dp(7)
            color: Theme.tile
            IconLabel {
                anchors.centerIn: parent
                visible: thumb.status !== Image.Ready
                text: root.glyph
                font.pixelSize: Theme.dp(18)
                color: Theme.secondary
            }
            RoundedImage {
                id: thumb
                anchors.fill: parent
                radius: art.radius
                source: root.image
                visible: root.image.toString() !== "" && status === Image.Ready
            }
            SquircleRect {
                anchors.fill: parent
                radius: art.radius
                color: Qt.rgba(0, 0, 0, 0.45)
                opacity: root.hovered && root.showPlay ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 120 } }
                IconLabel {
                    anchors.centerIn: parent
                    text: Icons.play_filled
                    font.pixelSize: Theme.dp(16)
                    color: "white"
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(2)
            Label {
                Layout.fillWidth: true
                text: root.title
                font.weight: Font.Medium
            }
            Label {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.subtitle
                color: Theme.secondary
                font.pixelSize: Theme.fontSmall
            }
        }

        Label {
            Layout.rightMargin: Theme.dp(12)
            visible: text.length > 0
            text: root.detail
            color: Theme.secondary
        }
    }
}
