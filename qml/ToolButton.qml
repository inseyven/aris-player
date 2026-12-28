// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// plain square/round icon button of the mockups (no chrome until hovered)
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root

    property real size: Theme.dp(32)
    property real radius: Theme.dp(8)

    property string iconText: ""
    property real iconSize: Theme.dp(18)
    property color iconColor: Theme.text

    property color baseColor: "transparent"
    property color hoverColor: Theme.hover
    property color checkedColor: Theme.chip

    property string description: ""

    implicitWidth: size
    implicitHeight: size

    focusPolicy: Qt.TabFocus
    hoverEnabled: true

    Accessible.name: description
    Accessible.role: Accessible.Button

    opacity: enabled ? 1.0 : 0.4

    Tip {
        text: root.description
        visible: root.hovered && root.description.length > 0 && !root.pressed
        delay: 700
    }

    // reacts to the pointer: the background lights where the pointer is, the
    // icon leans a little toward it, a press springs
    HoverHandler { id: pointer }
    readonly property point lean: hovered && !pressed
                                  ? Qt.point((pointer.point.position.x - width / 2) / Math.max(1, width) * Theme.dp(3),
                                             (pointer.point.position.y - height / 2) / Math.max(1, height) * Theme.dp(3))
                                  : Qt.point(0, 0)
    scale: pressed ? 0.9 : 1
    Behavior on scale { SpringAnimation { spring: 6; damping: 0.28; epsilon: 0.002 } }

    background: Squircle {
        // (no circles; a round one is a soft square)
        readonly property bool round: root.radius >= Math.min(root.width, root.height) / 2 - 0.5
        cornerRadius: round ? Theme.corner(Theme.disc(Math.min(root.width, root.height))) : root.radius
        smoothness: round && 4.6
        fill: root.checked ? root.checkedColor
                           : (root.pressed ? Qt.tint(root.hoverColor, root.hoverColor)
                                           : (root.hovered ? root.hoverColor : root.baseColor))
        Behavior on fill { ColorAnimation { duration: 120 } }
        strokeWidth: root.visualFocus ? Theme.dp(2) : 0
        stroke: Theme.accent
        liquid: root.hovered || root.checked
        sheenStrength: 0.35
        pointerStrength: 0.55
        pointerReach: Math.max(root.width, root.height) * 0.6
        innerGlow: 0.06
        glassLight: Qt.rgba(1, 1, 1, Theme.dark || root.iconColor.hslLightness > 0.6 ? 0.45 : 0.25)
    }

    contentItem: IconLabel {
        text: root.iconText
        font.pixelSize: root.iconSize
        color: root.iconColor
        transform: Translate {
            x: root.lean.x
            y: root.lean.y
            Behavior on x { SpringAnimation { spring: 5; damping: 0.35 } }
            Behavior on y { SpringAnimation { spring: 5; damping: 0.35 } }
        }
    }
}
