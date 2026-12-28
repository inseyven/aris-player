// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// a channel of a row — its logo on a square of its color, its name
// and what its add-on says of it (what is on, or its kind)
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root
    property string title: ""
    property string line: ""
    property string image: ""
    property int place: 0
    // what is on now and what comes after ({ title, start, end }, in ms), when
    // its add-on has the schedule
    property var now: null
    property var next: null
    property double clock: Date.now()
    readonly property var show: [now, next].find(s => s && s.start <= clock && s.end > clock) || null
    Timer {
        interval: 30000
        repeat: true
        triggeredOnStart: true
        running: root.visible && !!root.now
        onTriggered: root.clock = Date.now()
    }
    readonly property var pal: Theme.cycleNote(place)

    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    implicitHeight: Theme.dp(78)
    Accessible.name: [title, show ? show.title : line].filter(s => s).join(". ")
    scale: pressed ? 0.98 : 1
    Behavior on scale { NumberAnimation { duration: 120 } }
    background: SoftRect {
        radius: Theme.dp(18)
        color: Theme.dark ? Theme.alpha(root.pal.fill, root.hovered ? 0.24 : 0.15) : root.hovered ? root.pal.card : root.pal.soft
        border.width: root.visualFocus ? Theme.dp(2) : 0
        border.color: Theme.ink
        Behavior on color { ColorAnimation { duration: 140 } }
    }
    contentItem: Item {
        SoftRect {
            id: logo
            x: Theme.dp(12)
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.dp(54)
            height: width
            radius: Theme.dp(14)
            color: picture.status === Image.Ready ? "#FFFEFA" : root.pal.fill
            Label {
                anchors.centerIn: parent
                visible: picture.status !== Image.Ready
                text: root.title.charAt(0).toUpperCase()
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(24)
                color: root.pal.onFill
            }
            Image {
                id: picture
                anchors.fill: parent
                anchors.margins: Theme.dp(8)
                source: root.image
                sourceSize: Qt.size(160, 160)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                mipmap: true
                visible: status === Image.Ready
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            x: logo.x + logo.width + Theme.dp(12)
            width: parent.width - x - Theme.dp(12)
            Label { width: parent.width; text: root.title; font.pixelSize: Theme.dp(14); font.weight: Font.Bold; color: Theme.ink; elide: Text.ElideRight }
            Label { width: parent.width; visible: text.length > 0; text: root.show ? root.show.title : root.now ? "" : root.line; font.pixelSize: Theme.dp(12.5); color: Theme.inkSoft; elide: Text.ElideRight }
            // how far into it
            Item {
                visible: !!root.show
                width: parent.width
                height: Theme.dp(12)
                SoftRect {
                    id: track
                    anchors.bottom: parent.bottom
                    width: parent.width - until.implicitWidth - Theme.dp(8)
                    height: Theme.dp(4)
                    radius: height / 2
                    anchors.bottomMargin: Theme.dp(3)
                    color: Theme.alpha(Theme.ink, 0.12)
                    SoftRect {
                        height: parent.height
                        radius: height / 2
                        width: root.show ? Math.max(height, parent.width * (root.clock - root.show.start) / Math.max(1, root.show.end - root.show.start)) : 0
                        color: Theme.dark ? root.pal.fill : root.pal.deep
                    }
                }
                Label {
                    id: until
                    anchors.right: parent.right
                    anchors.verticalCenter: track.verticalCenter
                    text: root.show ? new Date(root.show.end).toLocaleTimeString(Qt.locale(), Locale.ShortFormat) : ""
                    font.pixelSize: Theme.dp(11)
                    color: Theme.inkSoft
                }
            }
        }
    }
}
