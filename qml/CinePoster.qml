// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a film's poster, whole, taped to the page by its two top corners and
// a little askew; one without a picture is set in type — its line at the
// top, its name, its billing block. A sash across a corner says what it won.
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root

    property string title: ""
    property string subtitle: ""
    property url image
    property string tagline: ""
    property string credits: ""
    // a sash across its corner ("" none)
    property string sash: ""
    // its place in a row: its tilt, its colors without a picture
    property int place: 0
    // its name and year under it
    property bool caption: true
    // (the film's own page: a little more askew, its tape wider)
    property bool large: false

    readonly property var tint: Theme.cycleNote(place + 2)
    // (a print with its white edge, one strip of tape)
    readonly property bool photo: true
    readonly property real radius: Theme.dp(photo ? 11 : 5)
    readonly property bool pictured: picture.status === Image.Ready

    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    rotation: Theme.tilt(large ? -1.4 : [-1.2, 0.8, -0.5, 1.3, -0.9, 0.6][place % 6])
    implicitHeight: art.height + (caption ? Theme.dp(12) + titleLabel.height + Theme.dp(2) + subLabel.height : 0)
    Accessible.name: title + (subtitle ? ". " + subtitle : "")

    property real lift: hovered ? (pressed ? 0.5 : 1) : 0
    Behavior on lift { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    background: Item {}
    contentItem: Item {
        Shade {
            target: art
            cornerRadius: root.radius
            strength: 0.26 + 0.1 * root.lift
            spread: Theme.dp(18) + Theme.dp(6) * root.lift
            offsetY: Theme.dp(14) + Theme.dp(6) * root.lift
        }
        Item {
            id: art
            width: parent.width
            height: Math.round(width * 1.5)
            y: -Theme.dp(3) * root.lift
            SoftRect {
                visible: root.photo
                anchors.fill: parent
                anchors.margins: -Theme.dp(root.large ? 10 : 7)
                radius: Theme.dp(root.large ? 20 : 16)
                antialiasing: true
                color: Theme.dark ? (Theme.sober ? "#2E3035" : "#3A3452") : "#FFFEFA"
            }
            // set in type (no picture)
            SoftRect {
                id: typeset
                anchors.fill: parent
                radius: root.radius
                antialiasing: true
                visible: !root.pictured
                color: Theme.dark ? Qt.darker(root.tint.fill, 2.6) : root.photo ? root.tint.fill : root.tint.deep
                readonly property color letters: Theme.dark ? root.tint.fill : root.photo ? root.tint.onFill : root.tint.card
                Label {
                    x: Theme.dp(12)
                    y: parent.height * 0.06
                    width: parent.width - Theme.dp(24)
                    visible: text.length > 0
                    text: root.tagline.toUpperCase()
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    font.family: Theme.cineFamily
                    font.weight: Font.DemiBold
                    font.pixelSize: Math.max(Theme.dp(9), parent.width * 0.05)
                    font.letterSpacing: parent.width * 0.012
                    color: Theme.alpha(typeset.letters, 0.75)
                }
                IconLabel {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -parent.height * 0.08
                    text: Icons.topbar_video
                    font.pixelSize: parent.width * 0.22
                    color: Theme.alpha(typeset.letters, 0.28)
                }
                Column {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: parent.height * 0.05
                    x: Theme.dp(12)
                    width: parent.width - Theme.dp(24)
                    spacing: Theme.dp(6)
                    Label {
                        width: parent.width
                        text: root.title.toUpperCase()
                        horizontalAlignment: Text.AlignHCenter
                        // (between words only: a word too long for a small poster is set smaller, never cut in two)
                        wrapMode: Text.WordWrap
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: Theme.dp(7)
                        maximumLineCount: 3
                        lineHeight: 0.92
                        font.family: Theme.displayFamily
                        font.weight: Font.ExtraBold
                        font.pixelSize: Math.max(Theme.dp(14), art.width * 0.12)
                        color: typeset.letters
                    }
                    Label {
                        width: parent.width
                        visible: text.length > 0
                        text: root.credits.toUpperCase()
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        lineHeight: 1.25
                        font.family: Theme.cineFamily
                        font.weight: Font.Medium
                        font.pixelSize: Math.max(Theme.dp(7), art.width * 0.034)
                        font.letterSpacing: Theme.dp(0.5)
                        color: Theme.alpha(typeset.letters, 0.7)
                    }
                }
            }
            RoundedImage {
                id: picture
                anchors.fill: parent
                radius: root.radius
                inset: root.rotation !== 0 ? 1 : 0
                source: root.image
                fillMode: Image.PreserveAspectCrop
                decodeSize: Qt.size(768, 1152)
                visible: status === Image.Ready
            }
            // what it won, across its corner
            Item {
                anchors.fill: parent
                visible: root.sash.length > 0
                clip: true
                // (its words across the middle of the corner it cuts)
                Rectangle {
                    width: sashLabel.implicitWidth + parent.width
                    height: Theme.dp(22)
                    x: parent.width * 0.8 - width / 2
                    y: parent.width * 0.19 - height / 2
                    rotation: 35
                    antialiasing: true
                    color: "#FBEFD8"
                    Label {
                        id: sashLabel
                        anchors.centerIn: parent
                        text: root.sash.toUpperCase()
                        font.family: Theme.cineFamily
                        font.weight: Font.Bold
                        font.pixelSize: Theme.dp(10)
                        font.letterSpacing: Theme.dp(2)
                        color: "#1F4F68"
                    }
                }
            }
            // (lifted: a little light across it)
            Rectangle {
                anchors.fill: parent
                radius: root.radius
                antialiasing: true
                opacity: 0.08 * root.lift
                gradient: Gradient {
                    GradientStop { position: 0; color: "white" }
                    GradientStop { position: 1; color: "transparent" }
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
            // the tape at its two top corners
            // (a film's page: wider, but never more than a quarter of it —
            // a narrow poster's two would meet)
            Rectangle {
                visible: !(root.photo && Theme.sober)
                x: root.photo ? (parent.width - width) / 2 : root.large ? Math.min(Theme.dp(40), parent.width * 0.09) : parent.width * 0.08
                y: -Theme.dp(root.photo ? (root.large ? 23 : 16) : 11)
                z: 2
                width: root.large ? Math.min(Theme.dp(104), parent.width * 0.26) : Math.max(Theme.dp(42), parent.width * 0.3)
                height: root.large ? Theme.dp(26) : Theme.dp(18)
                radius: Theme.dp(3)
                rotation: root.photo ? -2 : -6
                antialiasing: true
                color: Theme.alpha(root.tint.fill, 0.86)
            }
            Rectangle {
                visible: !root.photo
                x: parent.width - width - (root.large ? Math.min(Theme.dp(36), parent.width * 0.08) : parent.width * 0.08)
                y: -Theme.dp(9)
                z: 2
                width: root.large ? Math.min(Theme.dp(104), parent.width * 0.26) : Math.max(Theme.dp(42), parent.width * 0.3)
                height: root.large ? Theme.dp(26) : Theme.dp(18)
                radius: Theme.dp(3)
                rotation: 5
                antialiasing: true
                color: Theme.alpha(Theme.cycleNote(root.place + 3).fill, 0.86)
            }
        }
        Label {
            id: titleLabel
            visible: root.caption
            anchors.top: art.bottom
            anchors.topMargin: Theme.dp(12)
            width: parent.width
            text: root.title
            font.pixelSize: Theme.dp(15)
            font.weight: Font.Bold
            color: Theme.ink
        }
        Label {
            id: subLabel
            visible: root.caption && text.length > 0
            anchors.top: titleLabel.bottom
            anchors.topMargin: Theme.dp(2)
            width: parent.width
            text: root.subtitle
            font.pixelSize: Theme.dp(13)
            color: Theme.inkSoft
        }
    }
}
