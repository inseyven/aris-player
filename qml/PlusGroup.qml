// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the round "+" beside a section's tile. Resting on it, the ink grows
// to the right with more ways in (`more`); `side` are round buttons always
// there after it.
//   more / side: [{ glyph, magnet (draw the magnet), description, action }]
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root

    property string description
    property string glyph: Icons.add
    property var more: []
    property var side: []
    signal clicked()

    readonly property real size: Theme.dp(46)
    readonly property real step: Theme.dp(42)
    // open while the pointer rests on it (or the keyboard is on it); it
    // closes a moment after the pointer leaves, so moving along it is calm
    readonly property bool open: more.length > 0 && (hover.hovered || plus.visualFocus || keepOpen)
    property bool keepOpen: false
    Timer { id: closeLater; interval: 380; onTriggered: root.keepOpen = false }
    HoverHandler {
        id: hover
        onHoveredChanged: {
            if (hovered) { closeLater.stop(); root.keepOpen = true }
            else closeLater.restart()
        }
    }

    implicitWidth: row.implicitWidth
    implicitHeight: size

    component Glyph: Item {
        id: g
        property var entry
        property color color: Theme.paper
        implicitWidth: Theme.dp(20)
        implicitHeight: Theme.dp(20)
        IconLabel {
            anchors.centerIn: parent
            visible: !g.entry.magnet
            text: g.entry.glyph || ""
            font.pixelSize: Theme.dp(19)
            color: g.color
        }
        MagnetGlyph {
            anchors.centerIn: parent
            visible: !!g.entry.magnet
            color: g.color
            size: Theme.dp(19)
        }
    }

    Row {
        id: row
        spacing: Theme.dp(10)

        // the ink capsule: "+" and, open, the others
        SoftRect {
            id: capsule
            width: root.size + (root.open ? root.more.length * root.step + Theme.dp(2) : 0)
            Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
            height: root.size
            radius: Theme.pill(height)
            color: Theme.ink
            clip: true

            T.AbstractButton {
                id: plus
                width: root.size
                height: root.size
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: root.description
                onClicked: root.clicked()
                background: Rectangle {
                    radius: width / 2
                    color: Theme.alpha(Theme.paper, plus.pressed ? 0.22 : plus.hovered && root.more.length > 0 ? 0.12 : 0)
                    border.width: plus.visualFocus ? Theme.dp(2) : 0
                    border.color: Theme.accent
                }
                contentItem: IconLabel {
                    text: root.glyph
                    font.pixelSize: Theme.dp(20)
                    color: Theme.paper
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                Tip { text: root.description; visible: plus.hovered && !plus.pressed; delay: 600 }
            }

            Repeater {
                model: root.more
                delegate: T.AbstractButton {
                    id: extra
                    required property var modelData
                    required property int index
                    x: root.size + index * root.step - Theme.dp(2)
                    y: (root.size - height) / 2
                    width: Theme.dp(40)
                    height: Theme.dp(40)
                    opacity: root.open ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: root.open ? 260 : 120 } }
                    enabled: root.open
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.name: modelData.description
                    onClicked: { root.keepOpen = false; modelData.action() }
                    background: Rectangle {
                        radius: width / 2
                        color: Theme.alpha(Theme.paper, extra.pressed ? 0.24 : extra.hovered ? 0.14 : 0)
                        border.width: extra.visualFocus ? Theme.dp(2) : 0
                        border.color: Theme.accent
                    }
                    contentItem: Item { Glyph { anchors.centerIn: parent; entry: extra.modelData } }
                    Tip { text: extra.modelData.description; visible: extra.hovered; delay: 300 }
                }
            }
        }

        // always there, beside it
        Repeater {
            model: root.side
            delegate: T.AbstractButton {
                id: sideButton
                required property var modelData
                width: root.size
                height: root.size
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: modelData.description
                onClicked: modelData.action()
                background: Rectangle {
                    radius: width / 2
                    color: Theme.ink
                    scale: sideButton.pressed ? 0.92 : (sideButton.hovered ? 1.05 : 1)
                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    border.width: sideButton.visualFocus ? Theme.dp(2) : 0
                    border.color: Theme.accent
                }
                contentItem: Item { Glyph { anchors.centerIn: parent; entry: sideButton.modelData } }
                Tip { text: sideButton.modelData.description; visible: sideButton.hovered; delay: 400 }
            }
        }
    }
}
