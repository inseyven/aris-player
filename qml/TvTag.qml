// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode, 2.0: a small fact beside the others (its rating, "New")
import QtQuick
import VISIV.Core

SoftRect {
    id: root
    property string text: ""
    property bool star: false
    property bool lit: false
    visible: text.length > 0
    width: words.implicitWidth + TvStyle.px(28)
    height: TvStyle.px(36)
    radius: TvStyle.px(12)
    color: lit ? TvStyle.primary : Qt.rgba(1, 1, 1, 0.13)
    Row {
        id: words
        anchors.centerIn: parent
        spacing: TvStyle.px(7)
        Text {
            visible: root.star
            anchors.verticalCenter: parent.verticalCenter
            text: "★"
            color: "#F6C763"
            font.pixelSize: TvStyle.px(20)
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.lit ? TvStyle.primaryInk : TvStyle.ink
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(19)
            font.weight: Font.Bold
        }
    }
}
