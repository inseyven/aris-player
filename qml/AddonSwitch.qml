// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a small switch alone (its words are beside it, in what holds it)
import QtQuick
import QtQuick.Templates as T

T.AbstractButton {
    id: root
    signal flip()
    // (as it is when it is made: it moves only when it changes)
    property bool made: false
    Component.onCompleted: made = true
    readonly property color lit: Theme.sober ? (Theme.dark ? "#8FA7C6" : "#7D93AE") : Theme.dark ? "#86AE86" : "#5E8A5F"
    implicitWidth: Theme.dp(42)
    implicitHeight: Theme.dp(25)
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    opacity: enabled ? 1 : 0.5
    Accessible.role: Accessible.CheckBox
    Accessible.name: text
    Accessible.checkable: true
    Accessible.checked: checked
    onClicked: flip()
    contentItem: Item { }
    background: SoftRect {
        radius: Theme.pill(height)
        color: root.checked ? root.lit : Theme.alpha(Theme.ink, root.hovered ? 0.26 : 0.18)
        Behavior on color { enabled: root.made; ColorAnimation { duration: 140 } }
        border.width: root.visualFocus ? Theme.dp(2) : 0
        border.color: Theme.ink
        SoftRect {
            width: parent.height - Theme.dp(6)
            height: width
            radius: Theme.disc(width)
            y: Theme.dp(3)
            x: root.checked ? parent.width - width - Theme.dp(3) : Theme.dp(3)
            Behavior on x { enabled: root.made; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            color: Theme.dark ? (root.checked ? "#17181A" : "#C9C9CE") : "#FFFDF6"
        }
    }
}
