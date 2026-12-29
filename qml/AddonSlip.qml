// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: an add-on on its stall in Add-ons: what it is, on or off. Taken with
// the mouse (or by its dots) it moves; a click opens its note. By keyboard:
// Alt and the arrows.
import QtQuick
import VISIV.Core

SoftRect {
    id: root
    property var addon: ({})
    property string words: ""
    property bool paused: false
    property bool ghost: false      // the one that follows the pointer
    signal opened()
    signal menuWanted()
    signal flipped()
    signal resumed()
    signal shifted(int dx, int dy)
    signal taken(point at)          // (in the window)
    signal carried(point at)
    signal dropped()
    signal letGo()
    readonly property bool lit: !!addon.enabled && !paused

    implicitHeight: Theme.dp(62)
    radius: Theme.dp(17)
    color: area.containsMouse && !ghost ? Theme.mix(Theme.notePaper, Theme.ink, 0.03) : Theme.notePaper
    Behavior on color { ColorAnimation { duration: 140 } }
    border.width: activeFocus ? Theme.dp(2) : 0
    border.color: Theme.ink
    activeFocusOnTab: !ghost
    Accessible.role: Accessible.Button
    Accessible.name: String(addon.name || "") + (words ? ", " + words : "")
    Accessible.description: qsTr("Alt and the arrows move it")
    Accessible.onPressAction: opened()
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
            root.opened()
        else if (event.key === Qt.Key_Menu)
            root.menuWanted()
        else if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_Up)
            root.shifted(0, -1)
        else if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_Down)
            root.shifted(0, 1)
        else if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_Left)
            root.shifted(-1, 0)
        else if ((event.modifiers & Qt.AltModifier) && event.key === Qt.Key_Right)
            root.shifted(1, 0)
        else
            return
        event.accepted = true
    }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: !root.ghost
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property point from
        property bool carrying: false
        property bool may: false
        preventStealing: carrying
        cursorShape: carrying ? Qt.ClosedHandCursor : mouseX < Theme.dp(30) ? Qt.OpenHandCursor : Qt.PointingHandCursor
        onPressed: (mouse) => {
            from = Qt.point(mouse.x, mouse.y)
            // (a finger on the slip scrolls the page: it takes it by its dots)
            may = mouse.button === Qt.LeftButton && (mouse.source === Qt.MouseEventNotSynthesized || mouse.x < Theme.dp(36))
        }
        onPositionChanged: (mouse) => {
            if (!pressed)
                return
            if (!carrying && may && Math.hypot(mouse.x - from.x, mouse.y - from.y) > Theme.dp(6)) {
                carrying = true
                root.taken(mapToItem(null, from.x, from.y))
            }
            if (carrying)
                root.carried(mapToItem(null, mouse.x, mouse.y))
        }
        onReleased: (mouse) => {
            if (carrying) {
                carrying = false
                root.dropped()
            } else if (containsMouse) {
                if (mouse.button === Qt.RightButton)
                    root.menuWanted()
                else
                    root.opened()
            }
        }
        onCanceled: if (carrying) { carrying = false; root.letGo() }
    }

    AddonGrip {
        x: Theme.dp(12)
        anchors.verticalCenter: parent.verticalCenter
    }
    AddonTile {
        x: Theme.dp(30)
        anchors.verticalCenter: parent.verticalCenter
        addon: root.addon
        opacity: root.lit ? 1 : 0.5
    }
    Column {
        x: Theme.dp(86)
        width: root.width - x - Theme.dp(12) - (resumeButton.visible ? resumeButton.width : knob.width) - Theme.dp(10)
        anchors.verticalCenter: parent.verticalCenter
        opacity: root.lit ? 1 : 0.62
        Label {
            width: parent.width
            text: root.addon.name || ""
            font.pixelSize: Theme.dp(15)
            font.weight: Font.Bold
            color: Theme.ink
            elide: Text.ElideRight
        }
        Label {
            width: parent.width
            visible: text.length > 0
            text: root.words
            font.pixelSize: Theme.dp(13)
            color: Theme.inkSoft
            elide: Text.ElideRight
        }
    }
    AddonSwitch {
        id: knob
        visible: !root.paused
        anchors.right: parent.right
        anchors.rightMargin: Theme.dp(12)
        anchors.verticalCenter: parent.verticalCenter
        text: root.addon.name || ""
        checked: !!root.addon.enabled
        onFlip: root.flipped()
    }
    PillButton {
        id: resumeButton
        visible: root.paused
        anchors.right: parent.right
        anchors.rightMargin: Theme.dp(10)
        anchors.verticalCenter: parent.verticalCenter
        implicitHeight: Theme.dp(30)
        text: qsTr("Resume")
        onClicked: root.resumed()
    }
}
