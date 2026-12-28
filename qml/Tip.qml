// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// small tooltip, used through the attached ToolTip of buttons
import QtQuick
import QtQuick.Templates as T

T.ToolTip {
    id: control
    x: parent ? (parent.width - implicitWidth) / 2 : 0
    y: -implicitHeight - Theme.dp(6)
    padding: Theme.dp(6)
    leftPadding: Theme.dp(10)
    rightPadding: Theme.dp(10)
    implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    contentItem: Label {
        text: control.text
        font.pixelSize: Theme.dp(12)
        color: Theme.dark ? "#F5F5F7" : "#1D1D1F"
    }
    background: SoftRect {
        radius: Theme.dp(6)
        color: Theme.popupBase
        border.width: 1
        border.color: Theme.edge
    }
}
