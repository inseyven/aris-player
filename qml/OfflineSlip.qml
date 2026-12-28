// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a film (or an episode) downloaded to watch offline, as a slip under
// its ticket: how far it came (along its foot), how fast, and on its stub
// the share of it here; done, "Ready offline" and a check on the stub.
// Pressed: what can be done with it (DownloadMenu).
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: slip
    property var pal: Theme.sections.video
    // Downloads.stateOf(): {state, progress, done, size, rate, error}
    property var download: ({})
    readonly property string state: download && download.state ? download.state : ""
    readonly property bool ready: state === "done"
    readonly property bool coming: state === "looking" || state === "queued" || state === "downloading"
    signal menu(real x, real y)

    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    implicitHeight: Theme.dp(62)
    Accessible.name: Theme.offlineTitle(download) + ", " + Theme.offlineLine(download)
    onClicked: slip.menu(width - stubWidth, height)

    property real lift: hovered ? (pressed ? 0.4 : 1) : 0
    Behavior on lift { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    // (a slip, not the ticket: a little greyer than its paper)
    readonly property color paper: Theme.dark ? "#E6DFEE" : "#F6F2FA"
    readonly property color ink: "#1B1622"
    readonly property real stubWidth: Math.min(Theme.dp(78), Math.round(width * 0.22))
    readonly property color stubColor: ready ? pal.fill : state === "failed" ? Theme.mix(pal.fill, "#B4503C", 0.55)
                                              : Theme.mix(pal.fill, paper, 0.55)
    readonly property color stubInk: ready || state === "failed" ? pal.onFill : ink

    background: Item {
        Shade {
            target: whole
            cornerRadius: Theme.dp(12)
            strength: 0.16 + 0.08 * slip.lift
            spread: Theme.dp(12)
            offsetY: Theme.dp(8) + Theme.dp(3) * slip.lift
        }
        Item {
            id: whole
            width: parent.width
            height: parent.height
            y: -Theme.dp(1.5) * slip.lift
            Rectangle {
                width: parent.width - slip.stubWidth
                height: parent.height
                topLeftRadius: Theme.dp(12)
                bottomLeftRadius: Theme.dp(12)
                color: slip.paper
                border.width: slip.visualFocus ? Theme.dp(2) : 0
                border.color: slip.pal.deep
                // how far it came: along its foot
                Rectangle {
                    visible: slip.state === "downloading" || slip.state === "paused" || slip.state === "queued"
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.dp(8)
                    x: Theme.dp(18)
                    width: parent.width - Theme.dp(36)
                    height: Theme.dp(3)
                    radius: height / 2
                    color: Qt.rgba(27 / 255, 22 / 255, 34 / 255, 0.12)
                    Rectangle {
                        width: parent.width * Math.min(1, Math.max(0, slip.download.progress || 0))
                        height: parent.height
                        radius: height / 2
                        color: slip.state === "paused" ? "#8A7E92" : slip.ink
                        Behavior on width { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                    }
                }
            }
            Rectangle {
                x: parent.width - width
                width: slip.stubWidth
                height: parent.height
                topRightRadius: Theme.dp(12)
                bottomRightRadius: Theme.dp(12)
                color: slip.stubColor
                CinePerforation {
                    x: -width / 2
                    height: parent.height
                    color: Theme.alpha(slip.stubInk, 0.3)
                }
                // the share of it here; done, a check; failed, a mark
                Label {
                    visible: Theme.offlineStub(slip.download).length > 0
                    anchors.centerIn: parent
                    text: Theme.offlineStub(slip.download)
                    font.family: Theme.cineFamily
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(17)
                    font.letterSpacing: Theme.dp(1)
                    color: slip.stubInk
                }
                IconLabel {
                    visible: Theme.offlineStub(slip.download).length === 0
                    anchors.centerIn: parent
                    text: slip.ready ? Icons.check : slip.state === "failed" ? Icons.info
                          : slip.state === "queued" || slip.state === "looking" ? Icons.time : Icons.ic_fluent_arrow_download_24_regular
                    font.pixelSize: Theme.dp(20)
                    color: slip.stubInk
                }
            }
        }
    }
    contentItem: Item {
        y: -Theme.dp(1.5) * slip.lift
        RowLayout {
            x: Theme.dp(18)
            width: parent.width - slip.stubWidth - Theme.dp(30)
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: slip.coming || slip.state === "paused" ? -Theme.dp(3) : 0
            spacing: Theme.dp(12)
            Rectangle {
                Layout.preferredWidth: Theme.dp(32)
                Layout.preferredHeight: Theme.dp(32)
                radius: width / 2
                color: slip.ink
                scale: slip.pressed ? 0.94 : 1
                IconLabel {
                    anchors.centerIn: parent
                    text: slip.ready ? Icons.check : slip.state === "paused" ? Icons.pause_filled
                          : slip.state === "failed" ? Icons.info : Icons.ic_fluent_arrow_download_24_regular
                    font.pixelSize: Theme.dp(15)
                    color: slip.ready ? slip.pal.fill : slip.paper
                }
                // coming: a slow breath, while it comes
                SequentialAnimation on opacity {
                    running: slip.state === "downloading" || slip.state === "looking"
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { to: 0.55; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Label {
                    Layout.fillWidth: true
                    text: Theme.offlineTitle(slip.download)
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(15)
                    font.weight: Font.ExtraBold
                    color: slip.ink
                }
                Label {
                    visible: text.length > 0
                    Layout.fillWidth: true
                    text: Theme.offlineLine(slip.download)
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(12.5)
                    font.weight: Font.DemiBold
                    color: slip.state === "failed" ? "#9A3E2E" : "#5A4E62"
                }
            }
        }
    }
}
