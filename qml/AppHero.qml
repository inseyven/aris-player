// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: what an add-on's tab features — one at a time on a wide card of its
// color: what it is (on now: since when, until when, how far along), its
// picture in a window, a way to play or open it, the others a dot away
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root
    property var items: []
    property var tint: Theme.section("video")
    signal activated(var item, var action)

    property int current: 0
    readonly property var item: items.length > 0 ? items[Math.min(current, items.length - 1)] : null
    onItemsChanged: current = 0
    implicitHeight: Theme.dp(272)
    visible: items.length > 0

    // the next one now and then (not while the pointer is on it)
    Timer {
        interval: 8000
        running: root.items.length > 1 && root.visible && !hover.hovered
        repeat: true
        onTriggered: root.current = (root.current + 1) % root.items.length
    }
    HoverHandler { id: hover }
    onCurrentChanged: fade.restart()
    NumberAnimation { id: fade; target: content; property: "opacity"; from: 0.25; to: 1; duration: 320; easing.type: Easing.OutCubic }

    property real now: Date.now()
    Timer { interval: 30000; running: root.visible; repeat: true; onTriggered: root.now = Date.now() }
    function hhmm(ms) { return Qt.formatTime(new Date(ms), "HH:mm") }
    readonly property bool timed: !!item && item.start > 0 && item.end > item.start
    readonly property real progress: !item ? -1 : item.progress >= 0 ? item.progress
                                     : timed && now >= item.start && now < item.end ? (now - item.start) / (item.end - item.start) : -1
    function labelOf(a) {
        switch (a ? a.kind : "") {
        case "play": return qsTr("Play")
        case "page": return a.title || qsTr("Open")
        case "link": return qsTr("Open in the Browser")
        default: return qsTr("Open")
        }
    }

    Shade {
        target: card
        cornerRadius: card.radius
        strength: 0.16
        spread: Theme.dp(18)
        offsetY: Theme.dp(10)
    }
    SoftRect {
        id: card
        anchors.fill: parent
        radius: Theme.dp(30)
        color: root.tint.card
    }

    // its picture, in a window at the right: a still filling it, or a logo
    // (a channel's) whole on the color
    SoftRect {
        id: window
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: Theme.dp(16)
        width: Math.min(parent.width * 0.42, height * 16 / 9)
        radius: Theme.dp(22)
        color: root.tint.fill
        readonly property bool still: !!root.item && root.item.background.length > 0
        RoundedImage {
            anchors.fill: parent
            visible: window.still && status === Image.Ready
            radius: window.radius
            source: window.still ? root.item.background : ""
            fillMode: Image.PreserveAspectCrop
            decodeSize: Qt.size(1280, 720)
        }
        RoundedImage {
            anchors.centerIn: parent
            visible: !window.still && status === Image.Ready
            width: Math.min(parent.width, parent.height) * 0.62
            height: width
            radius: 0
            source: !window.still && root.item ? root.item.image : ""
            fillMode: Image.PreserveAspectFit
            decodeSize: Qt.size(512, 512)
        }
        // (no picture: what it is)
        IconLabel {
            anchors.centerIn: parent
            visible: !!root.item && !root.item.background && !root.item.image
            text: root.item && (root.item.type === "tv" || root.item.type === "series") ? Icons.tv : Icons.topbar_video
            font.pixelSize: parent.height * 0.3
            color: Theme.alpha(root.tint.onFill, 0.7)
        }
    }

    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.leftMargin: Theme.dp(34)
        anchors.right: window.left
        anchors.rightMargin: Theme.dp(30)
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: root.items.length > 1 ? -Theme.dp(8) : 0
        spacing: Theme.dp(8)

        // its badge (ON NOW), and its hours
        Row {
            spacing: Theme.dp(10)
            visible: badge.visible || hours.visible
            Rectangle {
                id: badge
                visible: !!root.item && root.item.badge.length > 0
                anchors.verticalCenter: parent.verticalCenter
                width: badgeRow.implicitWidth + Theme.dp(18)
                height: Theme.dp(24)
                radius: height / 2
                color: Theme.dark ? root.tint.fill : root.tint.deep
                Row {
                    id: badgeRow
                    anchors.centerIn: parent
                    spacing: Theme.dp(6)
                    Rectangle {
                        visible: root.progress >= 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.dp(7)
                        height: width
                        radius: width / 2
                        color: Theme.dark ? root.tint.onFill : root.tint.card
                    }
                    Label {
                        text: root.item ? root.item.badge.toUpperCase() : ""
                        font.pixelSize: Theme.dp(11)
                        font.weight: Font.ExtraBold
                        font.letterSpacing: Theme.dp(1.2)
                        color: Theme.dark ? root.tint.onFill : root.tint.card
                    }
                }
            }
            Label {
                id: hours
                visible: root.timed
                anchors.verticalCenter: parent.verticalCenter
                text: root.timed ? root.hhmm(root.item.start) + " – " + root.hhmm(root.item.end) : ""
                font.pixelSize: Theme.dp(13.5)
                font.weight: Font.Bold
                color: Theme.inkSoft
            }
        }
        Label {
            Layout.fillWidth: true
            text: root.item ? root.item.title : ""
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.family: Theme.displayFamily
            font.weight: Font.Bold
            font.pixelSize: Theme.dp(32)
            font.letterSpacing: -0.02 * Theme.dp(32)
            lineHeight: 0.95
            color: Theme.ink
        }
        Label {
            visible: text.length > 0
            Layout.fillWidth: true
            text: root.item ? (root.item.subtitle || root.item.description) : ""
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.pixelSize: Theme.dp(15)
            color: Theme.inkSoft
        }
        // how far along
        Row {
            visible: root.progress >= 0
            Layout.topMargin: Theme.dp(2)
            spacing: Theme.dp(10)
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.dp(200)
                height: Theme.dp(5)
                radius: height / 2
                color: Theme.alpha(Theme.ink, 0.12)
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, root.progress))
                    height: parent.height
                    radius: height / 2
                    color: Theme.dark ? root.tint.deep : root.tint.onFill
                }
            }
            Label {
                visible: root.timed
                anchors.verticalCenter: parent.verticalCenter
                text: root.timed ? qsTr("%n min left", "", Math.max(1, Math.round((root.item.end - root.now) / 60000))) : ""
                font.pixelSize: Theme.dp(12.5)
                color: Theme.inkSoft
            }
        }
        Row {
            Layout.topMargin: Theme.dp(8)
            spacing: Theme.dp(10)
            PillButton {
                accent: true
                iconText: root.item && root.item.action.kind === "play" ? Icons.play_filled : ""
                text: root.labelOf(root.item ? root.item.action : null)
                onClicked: root.activated(root.item, root.item.action)
            }
            // (played: its page too, when it has one)
            PillButton {
                visible: !!root.item && root.item.action.kind === "play" && !!root.item.type && !!root.item.id
                text: qsTr("Details")
                onClicked: root.activated(root.item, { kind: "open", type: root.item.type, id: root.item.id })
            }
        }
    }

    // the others, a dot each
    Row {
        visible: root.items.length > 1
        anchors.left: parent.left
        anchors.leftMargin: Theme.dp(34)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.dp(18)
        spacing: Theme.dp(6)
        Repeater {
            model: root.items.length
            delegate: T.AbstractButton {
                id: dot
                required property int index
                implicitWidth: (index === root.current ? Theme.dp(22) : Theme.dp(8)) + Theme.dp(8)
                implicitHeight: Theme.dp(20)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: root.items[index] ? root.items[index].title : ""
                Behavior on implicitWidth { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                onClicked: root.current = index
                background: SoftRect {
                    anchors.centerIn: parent
                    width: parent.width - Theme.dp(8)
                    height: Theme.dp(8)
                    radius: Theme.pill(height)
                    color: dot.index === root.current ? (Theme.dark ? root.tint.deep : root.tint.onFill)
                                                       : Theme.alpha(Theme.ink, dot.hovered ? 0.3 : 0.16)
                    border.width: dot.visualFocus ? Theme.dp(2) : 0
                    border.color: Theme.ink
                }
            }
        }
    }
}
