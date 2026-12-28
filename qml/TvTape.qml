// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode, 2.0: the strip of tape that holds a photograph, and may say when
import QtQuick
import VISIV.Core

SoftRect {
    id: root
    property int place: 0
    property string text: ""
    readonly property var pal: Theme.cycleNote(place + 1)
    visible: Theme.stickers
    width: Math.max(TvStyle.px(84), label.implicitWidth + TvStyle.px(32))
    height: TvStyle.px(28)
    y: -TvStyle.px(13)
    z: 2
    radius: TvStyle.px(4)
    rotation: Theme.sober ? 0 : [-3, 2, -2, 3][place % 4]
    antialiasing: true
    // (a holiday's: stripes, when it says nothing)
    readonly property bool striped: visible && Theme.festiveOn && text.length === 0
    color: striped ? (Theme.festive === "halloween" ? "#F2994A" : "#FBE6DA") : Theme.alpha(pal.fill, 0.94)
    Item {
        anchors.fill: parent
        clip: true
        Repeater {
            model: root.striped ? 7 : 0
            delegate: Rectangle {
                required property int index
                x: index * TvStyle.px(14)
                y: -root.height * 0.3
                width: TvStyle.px(6)
                height: root.height * 1.6
                rotation: 24
                antialiasing: true
                color: Theme.festive === "christmas" ? "#D9493F" : Theme.festive === "halloween" ? "#3A2A3E" : index % 2 ? "#F3A9C4" : "#9FD3B4"
                opacity: 0.85
            }
        }
    }
    Text {
        id: label
        anchors.centerIn: parent
        text: root.text.toUpperCase()
        color: root.pal.onFill
        font.family: TvStyle.font
        font.pixelSize: TvStyle.px(16)
        font.weight: Font.ExtraBold
        font.letterSpacing: TvStyle.px(1.2)
    }
}
