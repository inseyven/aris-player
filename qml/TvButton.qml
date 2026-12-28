// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: a big button; the one with the focus is ringed and a little bigger
import QtQuick
import VISIV.Core

SoftRect {
    id: root
    property string text: ""
    property bool primary: false
    property bool focused: false
    // the controller button it answers to, shown in it ("" none)
    property string glyph: ""
    // on Home's valley : of paper, not of glass
    property bool onPicture: false
    signal clicked()
    readonly property color fg: primary ? TvStyle.primaryInk : TvStyle.ink
    implicitHeight: TvStyle.px(84)
    implicitWidth: row.implicitWidth + TvStyle.px(64)
    radius: TvStyle.px(TvStyle.radius + 4)
    color: primary ? TvStyle.primary : onPicture ? Theme.mix(TvStyle.photo, TvStyle.ink, focused ? 0.16 : 0) : Theme.alpha(TvStyle.ink, focused ? 0.22 : 0.12)
    scale: focused ? 1.05 : 1
    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    Accessible.role: Accessible.Button
    Accessible.name: text
    SoftRect {
        anchors.fill: parent
        anchors.margins: -TvStyle.px(10)
        radius: parent.radius + TvStyle.px(10)
        color: "transparent"
        border.width: TvStyle.px(5)
        border.color: TvStyle.ink
        visible: root.focused
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: TvStyle.px(16)
        TvGlyph {
            visible: root.glyph.length > 0
            anchors.verticalCenter: parent.verticalCenter
            action: root.glyph
            filled: root.primary
            ink: root.fg
            inkOn: root.primary ? TvStyle.primary : TvStyle.ground
            size: TvStyle.px(38)
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.fg
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(29)
            font.weight: root.primary ? Font.ExtraBold : Font.Bold
        }
    }
    signal pointed()
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (Gamepad.pointer) root.pointed()
        onPositionChanged: if (Gamepad.pointer && !root.focused) root.pointed()
        onClicked: root.clicked()
    }
}
