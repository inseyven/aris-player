// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Studio: a switch (Studio's blue when on)
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.Switch {
    id: sw
    implicitWidth: Theme.dp(46)
    implicitHeight: Theme.dp(26)
    focusPolicy: Qt.StrongFocus
    indicator: SoftRect {
        anchors.fill: parent
        radius: Theme.pill(height)
        color: sw.checked ? Theme.sections.studio.candy : Theme.alpha(Theme.ink, Theme.dark ? 0.2 : 0.22)
        border.width: sw.visualFocus ? Theme.dp(2) : 0
        border.color: Theme.alpha(Theme.ink, 0.5)
        Behavior on color { ColorAnimation { duration: 160 } }
        SoftRect {
            width: Theme.dp(20)
            height: width
            radius: Theme.disc(width)
            y: Theme.dp(3)
            x: sw.checked ? parent.width - width - Theme.dp(3) : Theme.dp(3)
            color: sw.checked ? Theme.sections.studio.onFill : "#FFFFFF"
            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }
    }
}
