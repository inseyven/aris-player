// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a film's or a series' poster from an add-on, laid a little askew on
// the page (what is new this week is taped down), its name and year under it
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root

    property string title
    property string subtitle
    property url image
    property string glyph: Icons.topbar_video
    // its place in the row (its tilt, its tape)
    property int place: 0
    // new this week: a strip of tape holds it (saying so, or what it is given)
    property bool taped: false
    property string tapeText: qsTr("NEW")
    // how far along it is (a programme on now): a line along its foot; < 0 none
    property real progress: -1
    // (a place held while its catalog is asked)
    property bool placeholder: false
    // as its add-on draws it: "poster" (tall), "square" (a channel's logo,
    // whole, on a card) or "landscape"
    property string shape: "poster"
    readonly property bool logo: shape === "square"

    readonly property var tape: Theme.cycleNote(place + 1)
    hoverEnabled: !placeholder
    focusPolicy: placeholder ? Qt.NoFocus : Qt.TabFocus
    rotation: 0
    implicitHeight: art.height + Theme.dp(10) + titleLabel.height + Theme.dp(2) + subLabel.height
    Accessible.name: title + (subtitle ? ". " + subtitle : "")

    background: Item {}
    contentItem: Item {
        // the poster and its tape, peeled together: under the pointer its
        // lower edge comes toward you, as if someone lifted it to take it
        // off the page (the tape at the top is the hinge), its shadow deeper
        Item {
            id: sheet
            width: parent.width
            height: art.height
            property real lift: root.hovered && !root.placeholder ? (root.pressed ? 0.5 : 1) : 0
            Behavior on lift { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            // how far its lower edge comes past where it lay (the turn is
            // seen in perspective: the edge coming toward you grows), so its
            // name and year step down as much and are never covered
            readonly property real overhang: {
                const a = peel.angle * Math.PI / 180, h = height, d = 1024 // (Rotation's distance to the plane)
                return Math.max(0, h * Math.cos(a) * d / (d - h * Math.sin(a)) - h) * 1.15
            }
            transform: Rotation {
                id: peel
                origin.x: sheet.width / 2
                origin.y: 0
                axis { x: 1; y: 0; z: 0 }
                angle: 12 * sheet.lift
            }
            Shade {
                target: art
                cornerRadius: art.radius
                strength: root.placeholder ? 0 : 0.2 + 0.16 * sheet.lift
                spread: Theme.dp(14) + Theme.dp(10) * sheet.lift
                offsetY: Theme.dp(9) + Theme.dp(12) * sheet.lift
            }
            Item {
                id: art
                width: parent.width
                height: width * (root.shape === "square" ? 1 : root.shape === "landscape" ? 0.5625 : 1.5)
                readonly property real radius: Theme.dp(14)
                SoftRect {
                    anchors.fill: parent
                    anchors.margins: Theme.dp(1)
                    visible: picture.status !== Image.Ready || root.logo
                    radius: art.radius
                    antialiasing: true
                    color: root.placeholder ? Theme.alpha(Theme.ink, 0.06) : Theme.tile
                    IconLabel {
                        anchors.centerIn: parent
                        visible: !root.placeholder && !initials.visible && picture.status !== Image.Ready
                        text: root.glyph
                        font.pixelSize: parent.width * 0.26
                        color: Theme.alpha(Theme.ink, 0.4)
                    }
                    // a channel without its logo: its name's first letters
                    Label {
                        id: initials
                        anchors.centerIn: parent
                        visible: root.logo && !root.placeholder && picture.status !== Image.Ready && text.length > 0
                        text: root.title.split(/[\s\-_.,:]+/).filter(w => w.length > 0).slice(0, 2)
                                  .map(w => w.charAt(0).toUpperCase()).join("")
                        font.family: Theme.displayFamily
                        font.weight: Font.Bold
                        font.pixelSize: parent.width * 0.3
                        font.letterSpacing: -0.006 * parent.width
                        color: Theme.alpha(root.tape.deep, 0.9)
                    }
                }
                RoundedImage {
                    id: picture
                    anchors.fill: parent
                    // (a logo whole, with room around it)
                    anchors.margins: root.logo ? parent.width * 0.14 : 0
                    radius: root.logo ? 0 : art.radius
                    // (decoded once, big enough for a wide window's tiles:
                    // growing with them, every poster decoded again at each
                    // size the window paused at)
                    decodeSize: Qt.size(768, 768)
                    inset: root.rotation !== 0 ? 1 : 0
                    source: root.image
                    fillMode: root.logo ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                    visible: status === Image.Ready
                }
                // how far along (on now)
                Rectangle {
                    visible: root.progress >= 0 && !root.placeholder
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: Theme.dp(9)
                    height: Theme.dp(4)
                    radius: height / 2
                    color: Theme.alpha(Theme.ink, 0.14)
                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(1, root.progress))
                        height: parent.height
                        radius: height / 2
                        color: root.tape.deep
                    }
                }
                // (lifted: a little light falls across it)
                Rectangle {
                    anchors.fill: parent
                    radius: art.radius
                    antialiasing: true
                    opacity: 0.1 * sheet.lift
                    gradient: Gradient {
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 1; color: "white" }
                    }
                }
                SoftRect {
                    anchors.fill: parent
                    radius: art.radius
                    antialiasing: true
                    color: "transparent"
                    visible: root.visualFocus
                    border.width: Theme.dp(2)
                    border.color: Theme.ink
                }
            }
            // the tape over its top edge, saying what it holds: new this week
            Rectangle {
                visible: root.taped
                x: art.width / 2 - width / 2 + Theme.dp([-2, 4, 0, -5][root.place % 4])
                y: -Theme.dp(9)
                width: Math.max(Theme.dp(48), tapeLabel.implicitWidth + Theme.dp(18))
                height: Theme.dp(18)
                radius: Theme.dp(3)
                rotation: [-4, 3, -2, 4][root.place % 4]
                antialiasing: true
                color: Theme.alpha(root.tape.fill, 0.9)
                Label {
                    id: tapeLabel
                    anchors.centerIn: parent
                    text: root.tapeText
                    font.pixelSize: Theme.dp(9.5)
                    font.weight: Font.ExtraBold
                    font.letterSpacing: Theme.dp(1)
                    color: Theme.alpha(root.tape.onFill, 0.85)
                }
            }
        }
        Label {
            id: titleLabel
            anchors.top: sheet.bottom
            anchors.topMargin: Theme.dp(10) + sheet.overhang
            width: parent.width
            text: root.title
            font.pixelSize: Theme.dp(14)
            font.weight: Font.DemiBold
            color: Theme.ink
            elide: Text.ElideRight
        }
        Label {
            id: subLabel
            anchors.top: titleLabel.bottom
            anchors.topMargin: Theme.dp(2)
            width: parent.width
            text: root.subtitle
            font.pixelSize: Theme.dp(12.5)
            color: Theme.inkSoft
            elide: Text.ElideRight
        }
    }
}
