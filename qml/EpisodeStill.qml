// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: an episode as a still of it — how far it was seen along its foot, a
// check once seen, the next one to watch taped down ("Up next"), play under
// the pointer, downloaded (or coming) to watch offline as a tag in its
// corner; its number and name under it, and a line more
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root

    property url image
    property string title: ""
    property string detail: ""
    // how far it was seen (0–1; < 0 none), seen, the next one, playing now
    property real progress: -1
    property bool watched: false
    property bool upNext: false
    property bool playing: false
    property var pal: Theme.sections.video
    // its place in the grid (the tape's tilt)
    property int place: 0
    // a button for its sources, under the pointer (an add-on's)
    property bool sourcesButton: false
    // downloaded to watch offline, or coming (Downloads.stateOf()); a button
    // to download it, under the pointer, when it is not
    property var offline: null
    property bool downloadButton: false
    readonly property bool hasOffline: !!offline && !!offline.state
    signal sources()
    signal download()
    signal offlineMenu(Item from, real x, real y)
    signal contextMenu(real x, real y)

    readonly property real radius: Theme.dp(14)
    implicitHeight: art.height + Theme.dp(10) + titleLabel.implicitHeight + Theme.dp(2) + detailLabel.implicitHeight
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.name: [title, detail, upNext ? qsTr("Up next") : "", watched ? qsTr("Seen") : "",
                      hasOffline ? Theme.offlineTitle(offline) : ""].filter(s => s).join(". ")

    property real lift: hovered ? (pressed ? 0.4 : 1) : 0
    Behavior on lift { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

    // (a MouseArea: the right button kept from the button, which would also "click")
    MouseArea {
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.RightButton
        onClicked: (mouse) => root.contextMenu(mouse.x, mouse.y)
    }

    background: Item {}
    contentItem: Item {
        Shade {
            target: art
            cornerRadius: root.radius
            strength: 0.12 + 0.12 * root.lift
            spread: Theme.dp(12)
            offsetY: Theme.dp(7) + Theme.dp(5) * root.lift
        }
        Item {
            id: art
            width: parent.width
            height: Math.round(width * 9 / 16)
            y: -Theme.dp(3) * root.lift
            SoftRect {
                anchors.fill: parent
                radius: root.radius
                color: root.pal.card
                IconLabel {
                    anchors.centerIn: parent
                    visible: picture.status !== Image.Ready
                    text: Icons.topbar_video
                    font.pixelSize: Theme.dp(22)
                    color: Theme.alpha(root.pal.deep, 0.6)
                }
            }
            RoundedImage {
                id: picture
                anchors.fill: parent
                source: root.image
                radius: root.radius
                fillMode: Image.PreserveAspectCrop
                decodeSize: Qt.size(640, 360)
                visible: status === Image.Ready
                // (seen: quieter)
                opacity: root.watched && !root.hovered ? 0.6 : 1
                Behavior on opacity { NumberAnimation { duration: 150 } }
            }
            // under the pointer, or playing: a light over it, and play
            SoftRect {
                anchors.fill: parent
                radius: root.radius
                color: "black"
                opacity: root.hovered ? 0.18 : 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
            }
            SoftRect {
                anchors.centerIn: parent
                width: Theme.dp(46)
                height: width
                radius: Theme.disc(width)
                color: Qt.rgba(243 / 255, 237 / 255, 250 / 255, 0.94)
                opacity: root.hovered || root.playing ? 1 : 0
                scale: root.pressed ? 0.92 : (root.hovered ? 1 : 0.85)
                Behavior on opacity { NumberAnimation { duration: 150 } }
                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                IconLabel {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: root.playing ? 0 : Theme.dp(1)
                    text: root.playing && Player.playing ? Icons.visualization : Icons.play_filled
                    font.pixelSize: Theme.dp(17)
                    color: "#1B1622"
                }
            }
            // how far it was seen
            Rectangle {
                visible: root.progress > 0.02 && !root.watched
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.dp(9) }
                height: Theme.dp(4)
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.38)
                Rectangle {
                    width: parent.width * Math.min(1, root.progress)
                    height: parent.height
                    radius: height / 2
                    color: "#FBF8F3"
                }
            }
            // seen
            SoftRect {
                visible: root.watched
                anchors { left: parent.left; top: parent.top; margins: Theme.dp(8) }
                width: Theme.dp(24)
                height: width
                radius: Theme.disc(width)
                color: root.pal.fill
                IconLabel {
                    anchors.centerIn: parent
                    text: Icons.check
                    font.pixelSize: Theme.dp(12)
                    color: root.pal.onFill
                }
            }
            // in its corner: downloaded (or coming), always; under the
            // pointer, its sources (an add-on's) and download it
            Row {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.dp(6)
                layoutDirection: Qt.RightToLeft
                spacing: Theme.dp(6)
                OfflineBadge {
                    id: offlineBadge
                    visible: root.hasOffline
                    pal: root.pal
                    download: root.offline || ({})
                    implicitHeight: Theme.dp(28)
                    onMenu: (x, y) => root.offlineMenu(offlineBadge, x, y)
                }
                ToolButton {
                    visible: root.sourcesButton && root.hovered
                    size: Theme.dp(28)
                    radius: size / 2
                    iconText: Icons.list
                    iconSize: Theme.dp(13)
                    iconColor: Theme.cream
                    baseColor: Qt.rgba(0.08, 0.05, 0.12, 0.45)
                    hoverColor: Qt.rgba(0.08, 0.05, 0.12, 0.65)
                    description: qsTr("Sources")
                    onClicked: root.sources()
                }
                ToolButton {
                    visible: root.downloadButton && !root.hasOffline && root.hovered
                    size: Theme.dp(28)
                    radius: size / 2
                    iconText: Icons.ic_fluent_arrow_download_24_regular
                    iconSize: Theme.dp(14)
                    iconColor: Theme.cream
                    baseColor: Qt.rgba(0.08, 0.05, 0.12, 0.45)
                    hoverColor: Qt.rgba(0.08, 0.05, 0.12, 0.65)
                    description: qsTr("Download")
                    onClicked: root.download()
                }
            }
            SoftRect {
                anchors.fill: parent
                radius: root.radius
                color: "transparent"
                visible: root.visualFocus
                border.width: Theme.dp(2)
                border.color: Theme.ink
            }
            // the next one to watch: taped down, saying so
            Rectangle {
                visible: root.upNext
                x: parent.width / 2 - width / 2 + Theme.dp([-6, 4, 0, -3][root.place % 4])
                y: -Theme.dp(10)
                width: upLabel.implicitWidth + Theme.dp(22)
                height: Theme.dp(20)
                radius: Theme.dp(3)
                rotation: [-3, 2.5, -2, 3][root.place % 4]
                antialiasing: true
                color: Theme.alpha(root.pal.fill, 0.92)
                Label {
                    id: upLabel
                    anchors.centerIn: parent
                    text: qsTr("Up next").toUpperCase()
                    font.family: Theme.cineFamily
                    font.weight: Font.DemiBold
                    font.pixelSize: Theme.dp(11)
                    font.letterSpacing: Theme.dp(1.5)
                    color: root.pal.onFill
                }
            }
        }
        Label {
            id: titleLabel
            anchors.top: art.bottom
            anchors.topMargin: Theme.dp(10)
            width: parent.width
            text: root.title
            font.pixelSize: Theme.dp(14)
            font.weight: Font.DemiBold
            color: root.playing ? root.pal.deep : Theme.ink
        }
        Label {
            id: detailLabel
            anchors.top: titleLabel.bottom
            anchors.topMargin: Theme.dp(2)
            width: parent.width
            visible: text.length > 0
            text: root.detail
            font.pixelSize: Theme.dp(12)
            color: Theme.inkSoft
        }
    }
}
