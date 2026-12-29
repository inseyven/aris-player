// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// a torrent being opened (its file list comes from the peers first), or why
// it could not be: a glass pill at the bottom of the library
import QtQuick
import QtQuick.Layouts
import VISIV.Core

Item {
    id: root

    property string error: ""
    readonly property var s: Torrents.status
    readonly property bool shown: Torrents.opening || error.length > 0

    function speed(bytes) {
        if (!(bytes > 0)) return ""
        return bytes >= 1e6 ? qsTr("%1 MB/s").arg((bytes / 1e6).toFixed(1)) : qsTr("%1 KB/s").arg(Math.round(bytes / 1e3))
    }
    readonly property string detail: {
        if (error.length > 0) return ""
        const peers = s.peers || 0
        if (s.state === "checking") return qsTr("Checking what is already here")
        if (peers === 0) return qsTr("Looking for peers…")
        const parts = [peers === 1 ? qsTr("1 peer") : qsTr("%1 peers").arg(peers)]
        const rate = speed(s.downloadRate)
        if (rate) parts.push(rate)
        return parts.join(" · ")
    }

    Connections {
        target: Torrents
        function onFailed(message) { root.error = message; errorTimer.restart() }
        function onReady() { root.error = "" }
    }
    Timer { id: errorTimer; interval: 6000; onTriggered: root.error = "" }

    implicitHeight: Theme.dp(52)
    implicitWidth: Math.min(Theme.dp(560), row.implicitWidth + Theme.dp(36))
    opacity: shown ? 1 : 0
    visible: opacity > 0
    scale: shown ? 1 : 0.92
    Behavior on opacity { NumberAnimation { duration: 180 } }
    Behavior on scale { NumberAnimation { duration: 340; easing.type: Easing.OutBack; easing.overshoot: 1.6 } }

    Squircle {
        id: pill
        anchors.fill: parent
        cornerRadius: height / 2
        smoothness: 2
        fill: Qt.rgba(Theme.popupBase.r, Theme.popupBase.g, Theme.popupBase.b, 0.97)
        strokeWidth: 1
        stroke: Theme.edge
        liquid: true
        sheenStrength: Theme.dark ? 0.5 : 0
        pointerStrength: 0
        glassLight: Qt.rgba(1, 1, 1, 0.5)
    }

    RowLayout {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Theme.dp(20)
        anchors.rightMargin: Theme.dp(10)
        spacing: Theme.dp(14)

        LoadingDots {
            visible: root.error.length === 0
            color: Theme.accent
            dot: Theme.dp(6)
        }
        Label {
            visible: root.error.length > 0
            text: "!"
            font.weight: Font.Bold
            color: Theme.accent
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(1)
            Label {
                Layout.fillWidth: true
                Layout.maximumWidth: Theme.dp(380)
                elide: Text.ElideMiddle
                font.weight: Font.DemiBold
                text: root.error.length > 0 ? root.error
                      : (root.s.name ? qsTr("Opening “%1”").arg(root.s.name) : qsTr("Opening torrent"))
                wrapMode: root.error.length > 0 ? Text.Wrap : Text.NoWrap
                maximumLineCount: 2
            }
            Label {
                visible: text.length > 0
                text: Vpn.missing ? qsTr("Waiting for your VPN. Turn it on and it goes on by itself.") : root.detail
                color: Theme.secondary
                font.pixelSize: Theme.dp(12)
            }
        }
        PillButton {
            visible: root.error.length === 0
            text: qsTr("Cancel")
            onClicked: Torrents.cancelOpen()
        }
    }
}
