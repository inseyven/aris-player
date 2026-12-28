// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: one film or episode downloaded to watch offline (or coming), as a
// slip on the Downloads page: its poster, what it is, how far it came (along
// its foot) and how fast; on its stub the share of it here, done a check.
// Its button: play it, pause it, go on, try again; its menu, the rest.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: slip
    property var pal: Theme.sections.video
    property string downloadId: ""
    // on its own (its name, then the episode); else under its series' name
    property bool lone: true
    readonly property var download: { Downloads.revision; return downloadId ? Downloads.stateOf(downloadId) : ({}) }
    readonly property string state: download.state || ""
    readonly property bool ready: state === "done"
    readonly property bool coming: state === "looking" || state === "queued" || state === "downloading"
    signal menu(Item from, real x, real y)

    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    // (under its series: lower, its number where the poster was)
    readonly property bool numbered: !lone && !!download.series
    implicitHeight: numbered ? Theme.dp(74) : Theme.dp(92)
    Accessible.name: [heading.text, subheading.visible ? subheading.text : "", Theme.offlineTitle(download), Theme.offlineLine(download)]
                     .filter(s => s).join(", ")
    onClicked: {
        if (ready)
            Downloads.play(downloadId)
        else
            slip.menu(slip, width - stubWidth, height)
    }
    // (a MouseArea: the right button kept from the button, which would also "click")
    MouseArea {
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.RightButton
        onClicked: (mouse) => slip.menu(slip, mouse.x, mouse.y)
    }

    property real lift: hovered ? (pressed ? 0.4 : 1) : 0
    Behavior on lift { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    readonly property color paper: Theme.dark ? "#E6DFEE" : "#F6F2FA"
    readonly property color ink: "#1B1622"
    readonly property color inkSoft: "#5A4E62"
    readonly property real stubWidth: Theme.dp(84)
    readonly property color stubColor: ready ? pal.fill : state === "failed" ? Theme.mix(pal.fill, "#B4503C", 0.55)
                                              : Theme.mix(pal.fill, paper, 0.55)
    readonly property color stubInk: ready || state === "failed" ? pal.onFill : ink

    background: Item {
        Shade {
            target: whole
            cornerRadius: Theme.dp(12)
            strength: 0.12 + 0.1 * slip.lift
            spread: Theme.dp(12)
            offsetY: Theme.dp(6) + Theme.dp(3) * slip.lift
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
                    visible: slip.coming || slip.state === "paused"
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.dp(9)
                    x: Theme.dp(80)
                    width: parent.width - Theme.dp(98)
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
                Label {
                    visible: Theme.offlineStub(slip.download).length > 0
                    anchors.centerIn: parent
                    text: Theme.offlineStub(slip.download)
                    font.family: Theme.cineFamily
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(19)
                    font.letterSpacing: Theme.dp(1)
                    color: slip.stubInk
                }
                IconLabel {
                    visible: Theme.offlineStub(slip.download).length === 0
                    anchors.centerIn: parent
                    text: slip.ready ? Icons.check : slip.state === "failed" ? Icons.info
                          : slip.state === "queued" || slip.state === "looking" ? Icons.time : Icons.ic_fluent_arrow_download_24_regular
                    font.pixelSize: Theme.dp(22)
                    color: slip.stubInk
                }
            }
        }
    }
    contentItem: Item {
        y: -Theme.dp(1.5) * slip.lift
        RowLayout {
            x: Theme.dp(14)
            width: parent.width - slip.stubWidth - Theme.dp(26)
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: slip.coming || slip.state === "paused" ? -Theme.dp(3) : 0
            spacing: Theme.dp(14)
            // the episode's number (under its series)
            SoftRect {
                visible: slip.numbered
                Layout.preferredWidth: Theme.dp(46)
                Layout.preferredHeight: Theme.dp(50)
                radius: Theme.dp(7)
                color: Theme.mix(slip.pal.fill, slip.paper, 0.6)
                opacity: slip.state === "paused" || slip.state === "failed" ? 0.55 : 1
                Column {
                    anchors.centerIn: parent
                    spacing: -Theme.dp(3)
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: qsTr("S%1").arg(slip.download.season || 0)
                        font.family: Theme.cineFamily
                        font.weight: Font.DemiBold
                        font.pixelSize: Theme.dp(10.5)
                        font.letterSpacing: Theme.dp(1)
                        color: slip.ink
                        opacity: 0.7
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: slip.download.episode || 0
                        font.family: Theme.cineFamily
                        font.weight: Font.Bold
                        font.pixelSize: Theme.dp(22)
                        color: slip.ink
                    }
                }
            }
            // its poster
            Item {
                visible: !slip.numbered
                Layout.preferredWidth: Theme.dp(46)
                Layout.preferredHeight: Theme.dp(68)
                SoftRect {
                    anchors.fill: parent
                    radius: Theme.dp(7)
                    color: Theme.mix(slip.pal.fill, slip.paper, 0.6)
                    IconLabel {
                        anchors.centerIn: parent
                        visible: poster.status !== Image.Ready
                        text: slip.download.series ? Icons.tv : Icons.topbar_video
                        font.pixelSize: Theme.dp(18)
                        color: Theme.alpha(slip.ink, 0.45)
                    }
                }
                RoundedImage {
                    id: poster
                    anchors.fill: parent
                    radius: Theme.dp(7)
                    source: slip.download.poster || ""
                    fillMode: Image.PreserveAspectCrop
                    decodeSize: Qt.size(120, 180)
                    visible: status === Image.Ready
                    opacity: slip.state === "paused" || slip.state === "failed" ? 0.55 : 1
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(1)
                Label {
                    id: heading
                    Layout.fillWidth: true
                    text: slip.lone || !slip.download.subtitle ? (slip.download.title || "")
                          : slip.numbered ? (slip.download.item && slip.download.item.episodeTitle
                                             ? slip.download.item.episodeTitle : qsTr("Episode %1").arg(slip.download.episode))
                          : slip.download.subtitle
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(15.5)
                    font.weight: Font.ExtraBold
                    color: slip.ink
                }
                Label {
                    id: subheading
                    visible: slip.lone && text.length > 0
                    Layout.fillWidth: true
                    text: slip.download.subtitle || ""
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(13)
                    font.weight: Font.DemiBold
                    color: slip.ink
                    opacity: 0.8
                }
                Label {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(2)
                    text: {
                        const line = Theme.offlineLine(slip.download)
                        // (coming: what it does now, then how far)
                        // (failed: why, under "Not downloaded")
                        return slip.ready || (slip.state === "failed" && line) ? line
                               : [Theme.offlineTitle(slip.download), line].filter(s => s).join(" · ")
                    }
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(12.5)
                    font.weight: Font.DemiBold
                    color: slip.state === "failed" ? "#9A3E2E" : slip.inkSoft
                }
            }
            // play it, pause it, go on, try again
            T.AbstractButton {
                id: act
                Layout.preferredWidth: Theme.dp(36)
                Layout.preferredHeight: Theme.dp(36)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                readonly property string glyph: slip.ready ? Icons.play_filled
                                                : slip.coming ? Icons.pause_filled
                                                : slip.state === "paused" ? Icons.play_filled
                                                : Icons.ic_fluent_arrow_download_24_regular
                Accessible.name: slip.ready ? qsTr("Play") : slip.coming ? qsTr("Pause Download")
                                 : slip.state === "paused" ? qsTr("Resume Download") : qsTr("Try Again")
                Tip { text: act.Accessible.name; visible: act.hovered && !act.pressed; delay: 700 }
                onClicked: {
                    if (slip.ready)
                        Downloads.play(slip.downloadId)
                    else if (slip.coming)
                        Downloads.pause(slip.downloadId)
                    else if (slip.state === "paused")
                        Downloads.resume(slip.downloadId)
                    else
                        Downloads.retry(slip.downloadId)
                }
                background: Rectangle {
                    radius: width / 2
                    color: slip.ink
                    scale: act.pressed ? 0.92 : act.hovered ? 1.06 : 1
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    border.width: act.visualFocus ? Theme.dp(2) : 0
                    border.color: slip.pal.fill
                }
                contentItem: IconLabel {
                    text: act.glyph
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    leftPadding: act.glyph === Icons.play_filled ? Theme.dp(2) : 0
                    font.pixelSize: Theme.dp(15)
                    color: slip.ready ? slip.pal.fill : slip.paper
                }
            }
            ToolButton {
                id: more
                Layout.preferredWidth: Theme.dp(32)
                size: Theme.dp(32)
                radius: size / 2
                iconText: Icons.more
                iconSize: Theme.dp(16)
                iconColor: slip.ink
                hoverColor: Qt.rgba(27 / 255, 22 / 255, 34 / 255, 0.08)
                description: qsTr("More")
                onClicked: slip.menu(more, 0, more.height + Theme.dp(4))
            }
        }
    }
}
