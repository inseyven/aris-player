// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a Rectangle with rounded corners: its
// corners are continuous ("squircle"). The same properties, so it takes a
// Rectangle's place (one with neither a gradient nor corners of their own).
import QtQuick

Item {
    id: root

    component Pen: QtObject {
        property real width: 0
        property color color: "black"
    }
    property color color: "white"
    property real radius: 0
    readonly property Pen border: Pen {}

    Loader {
        z: -1000
        anchors.fill: parent
        // (a pixel around it: on a tilted note its straight edges were cut in steps)
        anchors.margins: -1
        sourceComponent: Squircle {
            pad: 1
            readonly property real least: Math.min(root.width, root.height) / 2
            readonly property bool circle: root.radius >= least - 0.5
            cornerRadius: circle ? least : Math.min(least, Theme.squircle(root.radius))
            smoothness: circle ? 2 : 4.6
            fill: root.color
            strokeWidth: root.border.width
            stroke: root.border.width > 0 ? root.border.color : "transparent"
        }
    }
}
