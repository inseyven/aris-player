// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a way of drawing the subtitles, shown as it looks — an outline, a
// box, a speech bubble — over a piece of night; the chosen one, framed
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root
    property string look: "outline"
    property color ink2: Theme.ink   // the frame of the chosen one
    property color words: Theme.ink
    readonly property bool chosen: Settings.subtitleStyle === look
    readonly property color ink: Settings.subtitleColor
    readonly property bool paper: Settings.subtitleBack === "paper"
    readonly property color back: Settings.subtitleBack === "black" ? "#000000" : paper ? "#FBF8F3" : "#1C1724"
    readonly property real light: 0.2126 * ink.r + 0.7152 * ink.g + 0.0722 * ink.b
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    implicitHeight: Theme.dp(86)
    Accessible.role: Accessible.RadioButton
    Accessible.name: text
    Accessible.checked: chosen
    onClicked: Settings.subtitleStyle = look
    contentItem: Item {
        SoftRect {
            id: frame
            width: parent.width
            height: Theme.dp(62)
            radius: Theme.dp(16)
            color: root.chosen ? root.ink2 : root.hovered || root.visualFocus ? Theme.alpha(root.words, 0.25) : "transparent"
            SoftRect {
                anchors.fill: parent
                anchors.margins: Theme.dp(3)
                radius: Theme.dp(13)
                color: "#46568A"
                SoftRect {
                    id: ground
                    anchors.centerIn: parent
                    visible: root.look !== "outline"
                    width: word.implicitWidth + Theme.dp(root.look === "bubble" ? 24 : 16)
                    height: word.implicitHeight + Theme.dp(8)
                    radius: root.look === "bubble" ? height / 2 : Theme.dp(2)
                    color: root.back
                }
                Rectangle {
                    visible: root.look === "bubble"
                    width: Theme.dp(9)
                    height: width
                    rotation: 45
                    x: ground.x + ground.width * 0.28
                    y: ground.y + ground.height - height * 0.62
                    color: root.back
                }
                Text {
                    id: word
                    anchors.centerIn: parent
                    text: qsTr("Hello")
                    font.family: Settings.subtitleFont === "serif" ? "Georgia" : Settings.subtitleFont === "mono" ? "Courier New"
                                 : Settings.subtitleFont === "comic" ? "Comic Sans MS" : Theme.fontFamily
                    font.pixelSize: Theme.dp(17)
                    font.weight: Font.Bold
                    color: root.look === "outline" ? root.ink : root.paper ? (root.light > 0.62 ? "#1F1B24" : root.ink)
                                                   : root.light < 0.3 ? "#FFFFFF" : root.ink
                    style: root.look === "outline" ? Text.Outline : Text.Normal
                    styleColor: "#000000"
                }
            }
        }
        Label {
            anchors.top: frame.bottom
            anchors.topMargin: Theme.dp(4)
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.text
            font.pixelSize: Theme.dp(12.5)
            font.weight: root.chosen ? Font.Bold : Font.DemiBold
            color: root.words
            elide: Text.ElideRight
        }
    }
}
