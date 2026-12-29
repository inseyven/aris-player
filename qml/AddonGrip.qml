// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: six dots: this can be taken and moved
import QtQuick

Grid {
    property color ink: Theme.alpha(Theme.ink, 0.36)
    columns: 2
    spacing: Theme.dp(3)
    Repeater {
        model: 6
        delegate: Rectangle { width: Theme.dp(3); height: width; radius: width / 2; color: parent.ink }
    }
}
