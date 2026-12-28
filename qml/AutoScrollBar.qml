// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — the strip going by itself: pause, how fast, and away. At the
// chapter's end, the seconds to the next one.
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: bar
    required property Item reader
    readonly property bool tv: reader.tv
    readonly property bool hovered: hover.hovered || pace.pressed
    readonly property bool cozy: !Theme.sober
    readonly property bool drawn: cozy && !tv
    readonly property color paper: cozy ? "#FFFDF6" : "#26282C"
    readonly property color ink: cozy ? "#33291F" : "#EDEEF0"
    readonly property color mark: cozy ? "#E4573D" : "#7D93AE"
    width: row.implicitWidth + Theme.dp(tv ? 32 : 20)
    height: Theme.dp(tv ? 72 : 54)
    HoverHandler { id: hover }
    // (a click on it is not one on the page)
    MouseArea {
        anchors.fill: parent
        onWheel: (w) => { bar.reader.autoFaster(w.angleDelta.y > 0 ? 1 : -1); w.accepted = true }
    }
    Shade { target: sheet; cornerRadius: Theme.corner(Theme.dp(18)); color: "#0B0910"; strength: 0.4; spread: Theme.dp(20); offsetY: Theme.dp(8) }
    SoftRect { id: sheet; anchors.fill: parent; radius: Theme.dp(18); color: bar.paper }

    component Key: ToolButton {
        anchors.verticalCenter: parent.verticalCenter
        size: Theme.dp(bar.tv ? 52 : 36)
        radius: Theme.dp(12)
        iconSize: Theme.dp(bar.tv ? 20 : 15)
        iconColor: bar.ink
        hoverColor: Theme.alpha(bar.ink, 0.09)
        focusPolicy: Qt.NoFocus
    }
    Row {
        id: row
        anchors.centerIn: parent
        height: parent.height
        spacing: Theme.dp(4)
        Key {
            iconText: bar.reader.autoGoing ? Icons.pause_filled : Icons.play_filled
            description: bar.reader.autoGoing ? qsTr("Pause") : qsTr("Keep Going")
            onClicked: bar.reader.autoToggle()
        }
        // the end of the chapter: a moment before the next
        Label {
            visible: bar.reader.autoLeft >= 0
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: Theme.dp(4)
            rightPadding: Theme.dp(10)
            text: qsTr("Next chapter in %1 s").arg(Math.max(1, bar.reader.autoLeft))
            font.pixelSize: Theme.dp(bar.tv ? 19 : 14)
            font.weight: Font.DemiBold
            color: bar.ink
        }
        // (from a tortoise to a hare)
        Image {
            visible: bar.drawn && bar.reader.autoLeft < 0
            anchors.verticalCenter: parent.verticalCenter
            height: Theme.dp(22)
            width: implicitHeight > 0 ? height * implicitWidth / implicitHeight : height
            source: bar.drawn ? "qrc:/reading/tortoise.png" : ""
            mipmap: true
        }
        Item { visible: bar.drawn; width: Theme.dp(4); height: 1 }
        Label {
            visible: !bar.drawn && bar.reader.autoLeft < 0
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: Theme.dp(4)
            rightPadding: Theme.dp(6)
            text: qsTr("Speed")
            font.pixelSize: Theme.dp(bar.tv ? 18 : 13)
            color: Theme.alpha(bar.ink, 0.72)
        }
        T.Slider {
            id: pace
            visible: bar.reader.autoLeft < 0
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.dp(bar.tv ? 260 : 168)
            height: Theme.dp(30)
            focusPolicy: Qt.NoFocus
            from: 1
            to: 20
            stepSize: 1
            snapMode: T.Slider.SnapAlways
            Binding on value { when: !pace.pressed; value: bar.reader.autoSpeed }
            onMoved: bar.reader.setPref("autoSpeed", Math.round(value))
            Accessible.name: qsTr("Speed")
            background: SoftRect {
                y: (pace.height - height) / 2
                width: pace.width
                height: Theme.dp(6)
                radius: Theme.pill(height)
                color: Theme.alpha(bar.ink, 0.14)
                SoftRect { width: Math.max(parent.height, pace.visualPosition * parent.width); height: parent.height; radius: Theme.pill(height); color: bar.mark }
            }
            handle: SoftRect {
                x: pace.visualPosition * (pace.width - width)
                y: (pace.height - height) / 2
                width: Theme.dp(12)
                height: Theme.dp(22)
                radius: Theme.dp(4)
                color: bar.mark
            }
        }
        Item { visible: bar.drawn; width: Theme.dp(4); height: 1 }
        Image {
            visible: bar.drawn && bar.reader.autoLeft < 0
            anchors.verticalCenter: parent.verticalCenter
            height: Theme.dp(26)
            width: implicitHeight > 0 ? height * implicitWidth / implicitHeight : height
            source: bar.drawn ? "qrc:/reading/hare.png" : ""
            mipmap: true
        }
        Label {
            visible: bar.reader.autoLeft < 0
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.dp(bar.tv ? 40 : 28)
            horizontalAlignment: Text.AlignHCenter
            text: bar.reader.autoSpeed
            font.pixelSize: Theme.dp(bar.tv ? 20 : 15)
            font.weight: Font.Bold
            font.features: { "tnum": 1 }
            color: bar.ink
        }
        Key {
            iconText: Icons.close
            iconSize: Theme.dp(bar.tv ? 16 : 12)
            description: qsTr("Stop Auto-scroll")
            onClicked: bar.reader.autoStop()
        }
    }
}
