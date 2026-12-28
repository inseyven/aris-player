// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a holiday sticker (a pumpkin, a snowman, a bunny…): a die-cut vinyl
// sticker stuck a little askew; under the pointer it gives a little wiggle
import QtQuick
import VISIV.Core

Image {
    id: root
    property string name: "pumpkin"
    property real size: Theme.dp(80)
    property real tilt: 0

    width: size
    height: size
    visible: Theme.festiveOn
    source: "qrc:/stickers/" + name + ".png"
    sourceSize: Qt.size(256, 256)
    smooth: true
    mipmap: true
    asynchronous: true
    Accessible.ignored: true
    rotation: tilt + wiggle
    property real wiggle: 0
    HoverHandler {
        id: hover
        onHoveredChanged: if (hovered) wiggleAnimation.restart()
    }
    SequentialAnimation {
        id: wiggleAnimation
        NumberAnimation { target: root; property: "wiggle"; to: -7; duration: 90; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "wiggle"; to: 6; duration: 140; easing.type: Easing.InOutQuad }
        NumberAnimation { target: root; property: "wiggle"; to: -3; duration: 120; easing.type: Easing.InOutQuad }
        NumberAnimation { target: root; property: "wiggle"; to: 0; duration: 160; easing.type: Easing.OutBack }
    }
}
