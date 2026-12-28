// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: an episode downloaded to watch offline, or coming, as a small tag:
// its share here filling it while it comes; done, "Downloaded" in the
// section's color. Pressed: what can be done with it (DownloadMenu).
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: badge
    property var pal: Theme.sections.video
    // Downloads.stateOf()
    property var download: ({})
    // over a picture (a still): dark glass; else in the section's colors
    property bool onPicture: true
    readonly property string state: download && download.state ? download.state : ""
    readonly property bool ready: state === "done"
    readonly property bool failed: state === "failed"
    readonly property real progress: download && download.progress ? download.progress : 0
    readonly property color ink: ready ? pal.onFill : failed ? "#FBF8F3" : onPicture ? "#FBF8F3" : pal.deep
    signal menu(real x, real y)

    visible: state.length > 0
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    implicitHeight: Theme.dp(26)
    implicitWidth: content.implicitWidth + Theme.dp(18)
    Accessible.name: Theme.offlineTitle(download)
    onClicked: badge.menu(0, height + Theme.dp(4))

    background: SoftRect {
        radius: Theme.pill(height)
        color: badge.ready ? badge.pal.fill
               : badge.failed ? "#B4503C"
               : badge.onPicture ? Qt.rgba(0.08, 0.05, 0.12, badge.hovered ? 0.78 : 0.62)
               : Theme.alpha(badge.pal.fill, badge.hovered ? 0.5 : 0.32)
        border.width: badge.visualFocus ? Theme.dp(2) : 0
        border.color: Theme.ink
        // its share here, filling it from the left
        Rectangle {
            visible: badge.state === "downloading" || badge.state === "paused"
            height: parent.height
            width: Math.max(height, parent.width * Math.min(1, badge.progress))
            radius: height / 2
            color: badge.onPicture ? Qt.rgba(1, 1, 1, 0.24) : Theme.alpha(badge.pal.deep, 0.22)
            Behavior on width { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
        }
    }
    contentItem: Item {
        Row {
            id: content
            anchors.centerIn: parent
            spacing: Theme.dp(4)
            IconLabel {
                anchors.verticalCenter: parent.verticalCenter
                text: badge.ready ? Icons.check : badge.failed ? Icons.info
                      : badge.state === "paused" ? Icons.pause_filled
                      : badge.state === "queued" || badge.state === "looking" ? Icons.time
                      : Icons.ic_fluent_arrow_download_24_regular
                font.pixelSize: Theme.dp(12)
                color: badge.ink
                SequentialAnimation on opacity {
                    running: badge.state === "downloading" || badge.state === "looking"
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { to: 0.45; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                }
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                visible: text.length > 0
                text: badge.ready ? qsTr("Downloaded")
                      : (badge.state === "downloading" || badge.state === "paused") && (badge.download.size || 0) > 0
                        ? Math.floor(badge.progress * 100) + "%" : ""
                font.family: badge.ready ? Theme.fontFamily : Theme.cineFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(badge.ready ? 11.5 : 12.5)
                font.letterSpacing: badge.ready ? 0 : Theme.dp(0.5)
                color: badge.ink
            }
        }
    }
}
