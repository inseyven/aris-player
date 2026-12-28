// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// short feedback for keyboard actions and gestures (volume, delays, screenshot…):
// a glass pill that pops in with a little spring and adapts its width
import QtQuick
import VISIV.Core

Item {
    id: root

    property bool themed: false
    function show(text) {
        label.text = text
        shown = true
        popAnimation.restart()
        // longer words stay longer
        hideTimer.interval = Math.max(1400, Math.min(7000, text.length * 65))
        hideTimer.restart()
    }

    property bool shown: false
    property real pop: 1
    NumberAnimation {
        id: popAnimation
        target: root; property: "pop"
        from: 0.86; to: 1; duration: 340
        easing.type: Easing.OutBack; easing.overshoot: 2.2
    }

    implicitWidth: pill.width
    implicitHeight: Theme.dp(38)
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Theme.durationShort } }
    scale: pop

    Accessible.role: Accessible.AlertMessage
    Accessible.name: label.text

    Squircle {
        id: pill
        anchors.horizontalCenter: parent.horizontalCenter
        width: label.width + Theme.dp(32)
        height: parent.height
        Behavior on width { SpringAnimation { spring: 6; damping: 0.4; epsilon: 0.25 } }
        cornerRadius: height / 2
        smoothness: 2
        fill: root.themed ? Qt.rgba(Theme.popupBase.r, Theme.popupBase.g, Theme.popupBase.b, 0.96)
                          : Theme.onVideo(Qt.rgba(28/255, 28/255, 32/255, 0.9))
        strokeWidth: 1
        stroke: root.themed ? Theme.edge : Qt.rgba(1, 1, 1, 0.12)
        liquid: true
        sheenStrength: root.themed && !Theme.dark ? 0 : 0.5
        pointerStrength: 0
        glassLight: Qt.rgba(1, 1, 1, 0.5)
    }

    Label {
        id: label
        anchors.centerIn: pill
        // a long one is cut where the window ends
        width: Math.min(implicitWidth, (root.parent ? root.parent.width : implicitWidth + Theme.dp(80)) - Theme.dp(80))
        elide: Text.ElideRight
        color: root.themed ? Theme.text : "#F5F5F7"
        font.weight: Font.Medium
    }

    Timer {
        id: hideTimer
        interval: 1400
        onTriggered: root.shown = false
    }
}
