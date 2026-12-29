// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the awning of a stall: stripes of its color and cream, each with a
// round foot
import QtQuick

Item {
    id: root
    property color ink: "#E2705A"
    property color cream: Theme.dark ? "#E9DFCB" : "#FFFDF6"
    readonly property int count: Math.max(7, Math.round(Math.max(0, width) / Theme.dp(32) / 2) * 2 + 1)
    implicitHeight: Theme.dp(46)

    component Stripes: Item {
        id: stripes
        property bool shadow: false
        Repeater {
            model: root.count
            delegate: Rectangle {
                required property int index
                readonly property real step: root.width / root.count
                x: Math.round(index * step)
                width: Math.max(0, Math.round((index + 1) * step) - x)
                height: root.height
                bottomLeftRadius: Math.max(0, width / 2)
                bottomRightRadius: Math.max(0, width / 2)
                antialiasing: true
                color: stripes.shadow ? "#2A1A10" : index % 2 ? root.cream : root.ink
            }
        }
    }
    Stripes {
        y: Theme.dp(4)
        width: root.width
        height: root.height
        shadow: true
        opacity: Theme.dark ? 0.3 : 0.13
    }
    // (its two upper corners, as every corner here)
    SquircleClip {
        width: root.width
        height: root.height + Theme.dp(60)
        radius: Theme.squircle(Theme.dp(14))
        Stripes { width: root.width; height: root.height }
    }
}
