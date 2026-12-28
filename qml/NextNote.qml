// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// an episode ends — the next one as a photograph taped over the
// credits, when it begins, a button to see it now (it fills as the seconds
// go) and, apart, one to stay with the credits.
import QtQuick
import QtQuick.Templates as T
import QtQuick.Window
import VISIV.Core

Item {
    id: root
    property var next
    property int count: -1
    property int countFrom: 10
    property bool running: false
    signal playRequested()
    signal stayRequested()
    readonly property bool flat: Theme.sober
    readonly property color paperColor: flat ? "#24262A" : "#FFFDF6"
    readonly property color ink: flat ? "#EDEEF0" : "#33291F"
    readonly property color faint: Theme.alpha(ink, 0.7)
    implicitHeight: note.height + Theme.dp(12) + stay.height

    Item {
        id: note
        width: parent.width
        height: picture.height + words.height + Theme.dp(40)
        rotation: root.flat ? 0 : 1.2
        Shade { target: paper; cornerRadius: Theme.corner(Theme.dp(18)); color: "#0B0910"; strength: 0.4; spread: Theme.dp(26); offsetY: Theme.dp(12) }
        SoftRect { id: paper; anchors.fill: parent; radius: Theme.dp(18); color: root.paperColor }

        Item {
            id: picture
            x: Theme.dp(12)
            y: x
            width: parent.width - 2 * x
            height: Math.round(width * 0.42)
            // (by night even at noon: it lies on a film)
            Valley {
                anchors.fill: parent
                visible: still.status !== Image.Ready
                place: "video"
                radius: Theme.dp(12)
            }
            RoundedImage {
                id: still
                anchors.fill: parent
                radius: Theme.dp(12)
                source: root.next && root.next.image ? root.next.image : ""
                fillMode: Image.PreserveAspectCrop
                decodeSize: Qt.size(960, 540)
                visible: status === Image.Ready
            }
        }
        Column {
            id: words
            x: Theme.dp(22)
            y: picture.y + picture.height + Theme.dp(12)
            width: play.x - x - Theme.dp(14)
            spacing: Theme.dp(1)
            Label {
                width: parent.width
                text: root.count > 0 ? qsTr("Starts in %1 s").arg(root.count) : qsTr("Next episode")
                font.pixelSize: Theme.dp(13)
                elide: Text.ElideRight
                color: root.faint
            }
            Label {
                width: parent.width
                text: root.next ? (root.next.title ? root.next.episode + " · " + root.next.title : qsTr("S%1 · E%2").arg(root.next.season).arg(root.next.episode)) : ""
                font.pixelSize: Theme.dp(17)
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: root.ink
            }
        }
        T.AbstractButton {
            id: play
            x: parent.width - width - Theme.dp(22)
            y: words.y + (words.height - height) / 2
            width: playText.implicitWidth + Theme.dp(44)
            height: Theme.dp(44)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: qsTr("Play the next episode now")
            onClicked: root.playRequested()
            scale: pressed ? 0.96 : hovered ? 1.03 : 1
            Behavior on scale { NumberAnimation { duration: 120 } }
            background: SquircleClip {
                radius: Theme.corner(Theme.dp(14))
                smoothness: Theme.cornerSmoothness
                Rectangle { anchors.fill: parent; color: root.flat ? "#3A3D43" : "#33291F" }
                // (the seconds, going across)
                Rectangle {
                    visible: root.count >= 0
                    height: parent.height
                    color: root.flat ? "#5C6F86" : "#8A5A2B"
                    width: parent.width * Math.min(1, 1 - (root.count - 1) / Math.max(1, root.countFrom))
                    Behavior on width { enabled: root.running; NumberAnimation { duration: 1000 } }
                }
            }
            contentItem: Label {
                id: playText
                text: qsTr("Watch It Now")
                font.pixelSize: Theme.dp(15)
                font.weight: Font.Bold
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: "#FFFDF6"
            }
            SoftRect {
                anchors.fill: parent
                anchors.margins: -Theme.dp(3)
                visible: play.visualFocus
                radius: Theme.dp(17)
                color: "transparent"
                border.width: Theme.dp(2)
                border.color: "#F3BE62"
            }
        }
        Rectangle {
            visible: !root.flat
            x: (parent.width - width) / 2
            y: -height * 0.55
            width: Theme.dp(74)
            height: Theme.dp(21)
            radius: Theme.dp(3)
            rotation: -3
            antialiasing: true
            color: Theme.alpha("#F3BE62", 0.94)
        }
    }

    T.AbstractButton {
        id: stay
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: stayText.implicitWidth + Theme.dp(44)
        height: Theme.dp(40)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: stayText.text
        onClicked: root.stayRequested()
        background: SoftRect {
            radius: Theme.dp(13)
            color: Theme.onVideo(Qt.rgba(0.14, 0.12, 0.19, stay.hovered ? 0.92 : 0.78))
            border.width: stay.visualFocus ? Theme.dp(2) : 0
            border.color: "#F3BE62"
        }
        contentItem: Label {
            id: stayText
            text: qsTr("Stay with the Credits")
            font.pixelSize: Theme.dp(14)
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: "#FFFDF6"
        }
    }
}
