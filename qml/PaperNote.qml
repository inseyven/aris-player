// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a dialog's paper — a printed note (paper, a fine guilloche from its
// corner in the ink of `printColor`) with its soft shadow
import QtQuick

Item {
    id: root
    property color printColor: Theme.inkSoft
    property real cornerRadius: Theme.dp(28)

    Shade {
        target: face
        hollow: true
        cornerRadius: root.cornerRadius
        color: "#0A0618"
        strength: 0.4
        spread: Theme.dp(36)
        offsetY: Theme.dp(18)
    }
    Face {
        id: face
        anchors.fill: parent
        color: Theme.notePaper
        printColor: root.printColor
        cornerRadius: root.cornerRadius
        guilloche: "tile"
    }
}
