// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a tab on a page's card — the section's own tile, or an add-on's (its
// note color and its logo). The one shown rides big on the card, like the
// section's tile; the others wait small beside it, cut out of the card by a
// ring of the page around them. Choosing one, it grows and the other shrinks.
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root

    property var tint: Theme.section("video")
    property string glyph: tint.glyph || Icons.topbar_discover
    property string logo: ""
    property bool active: false
    signal menuRequested(real x, real y)

    readonly property real bigSize: Theme.dp(88)
    readonly property real smallSize: Theme.dp(54)
    property real size: active ? bigSize : smallSize
    Behavior on size { NumberAnimation { duration: 420; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
    // 0 small … 1 big
    readonly property real grow: Math.max(0, Math.min(1, (size - smallSize) / (bigSize - smallSize)))

    width: size
    height: size
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.role: Accessible.PageTab
    Accessible.name: text
    Accessible.selected: active

    // (a MouseArea: the right button kept from the button, which would also "click")
    MouseArea {
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.RightButton
        onClicked: (mouse) => root.menuRequested(mouse.x, mouse.y)
    }
    Tip { text: root.text; visible: root.hovered && !root.active; delay: 400 }

    background: Item {
        // the ring of the page: a small one is cut out of the card
        Face {
            anchors.centerIn: parent
            width: root.size + 2 * Theme.dp(5)
            height: width
            cornerRadius: width * 0.3
            color: Theme.paper
            guilloche: "none"
            opacity: 1 - root.grow
            visible: opacity > 0.01
        }
        Shade {
            target: face
            cornerRadius: face.cornerRadius
            color: root.tint.deep
            strength: 0.32 * root.grow
            spread: Theme.dp(16)
            offsetY: Theme.dp(10) * root.grow
            visible: root.grow > 0.01
        }
        Face {
            id: face
            anchors.centerIn: parent
            width: root.size
            height: root.size
            scale: root.active ? 1 : root.pressed ? 0.94 : root.hovered ? 1.06 : 1
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            color: root.tint.fill
            printColor: root.tint.onFill
            cornerRadius: root.size * 0.3
            guilloche: "tile"
        }
        // an add-on's logo, or the glyph
        RoundedImage {
            id: logoImage
            anchors.centerIn: face
            width: root.size * 0.54
            height: width
            radius: width * 0.26
            scale: face.scale
            source: root.logo
            fillMode: Image.PreserveAspectFit
            visible: root.logo.length > 0 && status === Image.Ready
        }
        IconLabel {
            anchors.centerIn: face
            visible: !logoImage.visible
            text: root.glyph
            font.pixelSize: root.size * 0.4
            scale: face.scale
            color: root.tint.onFill
        }
        SoftRect {
            anchors.centerIn: face
            width: root.size + Theme.dp(6)
            height: width
            radius: width * 0.3
            color: "transparent"
            border.width: root.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.ink
        }
    }
}
