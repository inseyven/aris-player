// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// jump to a time: "1:23:45", "83:20", "95" (seconds) or "50%"
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root

    width: Theme.dp(300)
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? parent.height * 0.3 : 0
    padding: Theme.dp(18)
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    modal: false
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
    onAboutToHide: Theme.popupClosedAt = Date.now()
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160; easing.type: Easing.OutQuad }
        NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120; easing.type: Easing.InQuad }
        NumberAnimation { property: "scale"; from: 1; to: 0.97; duration: 120; easing.type: Easing.InQuad }
    }

    onOpened: { field.text = Theme.formatTime(Player.time); field.selectAll(); field.forceActiveFocus() }

    function parse(text) {
        const s = text.trim()
        if (s.endsWith("%"))
            return Player.duration * Math.max(0, Math.min(100, parseFloat(s))) / 100
        const parts = s.split(":").map(Number)
        if (parts.some(isNaN)) return -1
        return parts.reduce((acc, v) => acc * 60 + v, 0)
    }

    function accept() {
        const t = parse(field.text)
        if (t >= 0) {
            Player.jumpTo(Math.min(t, Math.max(0, Player.duration - 0.5)))
            close()
        }
    }

    background: Squircle {
        cornerRadius: Theme.dp(28)
        fill: Qt.rgba(32/255, 32/255, 36/255, 0.95)
        strokeWidth: 1
        stroke: Qt.rgba(1, 1, 1, 0.14)
    }

    contentItem: ColumnLayout {
        spacing: Theme.dp(12)
        Label {
            text: qsTr("Jump to Time")
            color: "#F5F5F7"
            font.pixelSize: Theme.dp(15)
            font.weight: Font.Bold
        }
        SoftRect {
            Layout.fillWidth: true
            implicitHeight: Theme.dp(36)
            radius: Theme.dp(10)
            color: Qt.rgba(1, 1, 1, 0.08)
            border.width: 1
            border.color: root.parse(field.text) >= 0 ? Qt.rgba(1, 0.54, 0.12, 0.8) : "#E5484D"
            TextInput {
                id: field
                anchors.fill: parent
                anchors.leftMargin: Theme.dp(12)
                anchors.rightMargin: Theme.dp(12)
                verticalAlignment: TextInput.AlignVCenter
                color: "#F5F5F7"
                selectionColor: Theme.accentFill
                font.family: Theme.fontFamily
                font.pixelSize: Theme.dp(15)
                selectByMouse: true
                onAccepted: root.accept()
            }
        }
        Label {
            Layout.fillWidth: true
            text: qsTr("Hours:minutes:seconds, seconds, or a percentage. Length %1").arg(Theme.formatTime(Player.duration))
            color: Qt.rgba(1, 1, 1, 0.6)
            font.pixelSize: Theme.fontSmall
            wrapMode: Text.WordWrap
        }
    }
}
