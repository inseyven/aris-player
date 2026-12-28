// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a subtitle in a speech bubble (Settings › Subtitles › Bubble): the
// line shown now, on a rounded note with its tail, in the color and the
// typeface chosen. Drawn by ARIS over the picture; a track with a look of its
// own (ASS) keeps it and is drawn by mpv instead. Also the settings' sample.
import QtQuick
import VISIV.Core

Item {
    id: root
    property string text: ""
    // the height of the picture it sits on: the letters follow it
    property real frameHeight: 720
    property real size: 1
    property string colorName: Settings.subtitleColor
    property string back: Settings.subtitleBack
    property string font: Settings.subtitleFont

    // (less bright: its colors dimmed; it cannot be brighter than the desktop)
    readonly property real light: Math.pow(Math.max(0.2, Math.min(1, Settings.subtitleLight / 100)), 1 / 2.2)
    function dim(c) { return Qt.rgba(c.r * light, c.g * light, c.b * light, c.a) }
    readonly property color backColor: back === "black" ? "#000000" : back === "paper" ? "#FBF8F3" : Theme.onVideo(Qt.rgba(0.11, 0.09, 0.14, 0.92))
    // (the letters stay readable whatever was chosen: on paper, dark ink
    // when the color is light; on the dark, white when it is dark)
    function lum(c) { return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
    readonly property color chosen: colorName && colorName.length > 0 ? colorName : "#FFFFFF"
    readonly property color inkColor: back === "paper" ? (lum(chosen) > 0.62 ? "#1F1B24" : chosen)
                                                       : (lum(chosen) < 0.3 ? "#FFFFFF" : chosen)
    readonly property string family: font === "serif" ? "Georgia" : font === "mono" ? "Courier New"
                                   : font === "comic" ? "Comic Sans MS" : Theme.fontFamily

    visible: text.length > 0
    implicitWidth: bubble.width
    implicitHeight: bubble.height + tail.s * 0.45

    SoftRect {
        id: bubble
        readonly property real pad: label.font.pixelSize * 0.62
        width: label.width + pad * 2.4
        height: label.implicitHeight + pad * 1.5
        anchors.horizontalCenter: parent.horizontalCenter
        radius: Math.min(height / 2, label.font.pixelSize * 1.1)
        color: root.dim(root.backColor)
        Text {
            id: label
            anchors.centerIn: parent
            width: Math.min(implicitWidth, root.parent ? root.parent.width * 0.78 : implicitWidth)
            text: root.text
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            color: root.dim(root.inkColor)
            font.family: root.family
            font.pixelSize: Math.max(12, root.frameHeight * 0.048 * root.size)
            font.weight: root.font === "comic" ? Font.Bold : Font.DemiBold
            lineHeight: 1.08
        }
    }
    // its tail, a little off center, as in a comic: a corner of the note
    // turned down under it
    Rectangle {
        id: tail
        readonly property real s: label.font.pixelSize * 0.9
        width: s
        height: s
        x: bubble.x + bubble.width * 0.34
        y: bubble.y + bubble.height - s * 0.6
        z: -1
        radius: s * 0.18
        rotation: 45
        transform: Scale { origin.x: tail.width / 2; origin.y: tail.height / 2; xScale: 0.72 }
        color: root.dim(root.backColor)
        antialiasing: true
    }
}
