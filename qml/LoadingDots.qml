// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// three dots breathing one after the other: something is on its way
import QtQuick

Row {
    id: root
    property color color: "#F5F5F7"
    property real dot: Theme.dp(6)
    property bool running: visible
    spacing: dot * 0.75

    Repeater {
        model: 3
        delegate: Rectangle {
            id: d
            required property int index
            width: root.dot
            height: root.dot
            radius: root.dot / 2
            color: root.color
            opacity: 0.3
            scale: 0.8
            SequentialAnimation {
                running: root.running
                loops: Animation.Infinite
                PauseAnimation { duration: d.index * 160 }
                ParallelAnimation {
                    NumberAnimation { target: d; property: "opacity"; to: 1; duration: 320; easing.type: Easing.OutCubic }
                    NumberAnimation { target: d; property: "scale"; to: 1.1; duration: 320; easing.type: Easing.OutCubic }
                }
                ParallelAnimation {
                    NumberAnimation { target: d; property: "opacity"; to: 0.3; duration: 520; easing.type: Easing.InOutSine }
                    NumberAnimation { target: d; property: "scale"; to: 0.8; duration: 520; easing.type: Easing.InOutSine }
                }
                PauseAnimation { duration: (2 - d.index) * 160 + 200 }
            }
        }
    }
}
