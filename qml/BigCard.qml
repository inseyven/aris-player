// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the one thing of a row to look at first — its picture whole, its
// name and a line over its foot, how far it was seen, and play
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root
    property string title: ""
    property string line: ""
    property string kicker: ""
    property string image: ""
    // others to show when that one does not come
    property var spares: []
    readonly property ArtChain art: ArtChain { pictures: [root.image].concat(root.spares || []); status: picture.status }
    property string glyph: Icons.topbar_video
    property var pal: Theme.sections.video
    property real progress: -1
    property string playText: qsTr("Play")
    signal play()
    signal menuRequested(real x, real y)

    readonly property real corner: Theme.dp(18)
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.name: [kicker, title, line].filter(s => s).join(". ")
    property real lift: hovered || visualFocus ? 1 : 0
    Behavior on lift { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    MouseArea {
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.RightButton
        onClicked: (m) => root.menuRequested(m.x, m.y)
    }
    background: Item {
        Shade {
            target: face
            cornerRadius: root.corner
            strength: 0.2 + 0.1 * root.lift
            spread: Theme.dp(15) + Theme.dp(5) * root.lift
            offsetY: Theme.dp(7) + Theme.dp(5) * root.lift
        }
        Item {
            id: face
            width: parent.width
            height: parent.height
            y: -Theme.dp(3) * root.lift
            SquircleClip {
                anchors.fill: parent
                radius: Theme.corner(root.corner)
                smoothness: Theme.cornerSmoothness
                Rectangle {
                    anchors.fill: parent
                    color: Theme.dark ? Qt.darker(root.pal.fill, 2.4) : root.pal.deep
                    IconLabel {
                        visible: picture.status !== Image.Ready
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -parent.height * 0.12
                        text: root.glyph
                        font.pixelSize: Theme.dp(40)
                        color: Theme.alpha(root.pal.fill, 0.4)
                    }
                }
                Image {
                    id: picture
                    anchors.fill: parent
                    source: root.art.source
                    sourceSize.width: 960
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 240 } }
                }
                // (its foot darker, for the words)
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: parent.height * 0.72
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#0014101E" }
                        GradientStop { position: 0.55; color: "#8C14101E" }
                        GradientStop { position: 1; color: "#DB14101E" }
                    }
                }
            }
            SoftRect {
                visible: root.visualFocus
                anchors.fill: parent
                radius: root.corner
                color: "transparent"
                border.width: Theme.dp(2)
                border.color: Theme.ink
            }
        }
    }
    contentItem: Item {
        Item {
            width: parent.width
            height: parent.height
            y: -Theme.dp(3) * root.lift
            SoftRect {
                visible: root.kicker.length > 0
                x: Theme.dp(14)
                y: Theme.dp(14)
                width: Math.min(kick.implicitWidth + Theme.dp(20), parent.width - Theme.dp(28))
                height: Theme.dp(26)
                radius: Theme.dp(8)
                color: root.pal.fill
                Label {
                    id: kick
                    anchors.fill: parent
                    anchors.leftMargin: Theme.dp(10)
                    anchors.rightMargin: Theme.dp(10)
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: root.kicker
                    font.pixelSize: Theme.dp(12)
                    font.weight: Font.Bold
                    color: root.pal.onFill
                    elide: Text.ElideRight
                }
            }
            Column {
                anchors { left: parent.left; right: playKey.left; bottom: parent.bottom
                          leftMargin: Theme.dp(18); rightMargin: Theme.dp(12); bottomMargin: Theme.dp(root.progress >= 0 ? 28 : 18) }
                spacing: Theme.dp(1)
                Label {
                    width: parent.width
                    text: root.title
                    // (a click there: its page)
                    font.underline: root.hovered && !playKey.hovered
                    font.family: Theme.displayFamily
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(23)
                    font.letterSpacing: -0.02 * Theme.dp(23)
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Theme.dp(17)
                    elide: Text.ElideRight
                    color: "#FFFEFA"
                }
                Label {
                    width: parent.width
                    visible: text.length > 0
                    text: root.line
                    font.pixelSize: Theme.dp(13.5)
                    elide: Text.ElideRight
                    color: "#E8E1EE"
                }
            }
            T.AbstractButton {
                id: playKey
                anchors { right: parent.right; bottom: parent.bottom; rightMargin: Theme.dp(16); bottomMargin: Theme.dp(root.progress >= 0 ? 28 : 18) }
                width: Theme.dp(48)
                height: width
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: root.playText + ": " + root.title
                scale: pressed ? 0.94 : hovered ? 1.06 : 1
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                onClicked: root.play()
                background: SoftRect {
                    radius: Theme.dp(16)
                    color: "#FFFEFA"
                    border.width: playKey.visualFocus ? Theme.dp(2) : 0
                    border.color: root.pal.candy || root.pal.fill
                }
                contentItem: IconLabel {
                    text: Icons.play_filled
                    font.pixelSize: Theme.dp(17)
                    color: "#241D30"
                    leftPadding: Theme.dp(2)
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                Tip { visible: playKey.hovered; delay: 400; text: root.playText }
            }
            Rectangle {
                visible: root.progress >= 0
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.dp(18); rightMargin: Theme.dp(18); bottomMargin: Theme.dp(14) }
                height: Theme.dp(5)
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.3)
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, root.progress))
                    height: parent.height
                    radius: height / 2
                    color: Theme.sober ? "#FFFEFA" : "#FFD36E"
                }
            }
        }
    }
}
