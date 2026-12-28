// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// grid item of the mockups: square/16:9 artwork r10 with shadow, 13px title + secondary subtitle
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root

    property string title
    property string subtitle
    property string glyph: Icons.topbar_music
    property real aspect: 1
    property bool round: false        // artists
    property bool centered: false     // centered captions (artists)
    property url image
    property bool showPlay: true
    // a sticker on the picture ("NEW": just added, not yet watched)
    property string badge: ""
    // watched: its picture a little dimmed, a check in its corner
    property bool watched: false
    // picked with others (a grid's selection): ringed, a check in its corner
    property bool picked: false
    // ARIS: the button that shows this image in the page's card
    property bool featurable: false
    property bool featured: false
    signal featureClicked()
    // right click (or long press): position in the tile
    signal contextMenuRequested(real x, real y)

    hoverEnabled: true
    focusPolicy: Qt.TabFocus

    implicitHeight: art.height + Theme.dp(8) + titleLabel.height + Theme.dp(2) + subLabel.height

    Accessible.name: title

    // right button only: takes right presses away from the button (which would
    // otherwise also "click" with some Qt versions); left presses pass through
    MouseArea {
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.RightButton
        onClicked: (mouse) => root.contextMenuRequested(mouse.x, mouse.y)
    }
    TapHandler {
        acceptedDevices: PointerDevice.TouchScreen
        onLongPressed: root.contextMenuRequested(point.position.x, point.position.y)
    }

    contentItem: Item {
        SoftRect {
            id: shadow
            anchors.fill: art
            anchors.topMargin: Theme.dp(6)
            radius: art.radius
            color: "black"
            opacity: 0.22
            visible: false
        }

        Item {
            id: art
            width: parent.width
            height: width / root.aspect
            property real radius: root.round ? width / 2 : Theme.dp(18)   // ARIS: soft round corners

            Squircle {
                anchors.fill: parent
                cornerRadius: root.round ? width / 2 : Theme.corner(art.radius)
                smoothness: root.round ? 2 : Theme.cornerSmoothness
                fill: Theme.tile
            }

            IconLabel {
                anchors.centerIn: parent
                visible: thumb.status !== Image.Ready
                text: root.glyph
                font.pixelSize: parent.height * 0.32
                color: Theme.dark ? Qt.rgba(1, 1, 1, 0.85) : Qt.rgba(0, 0, 0, 0.45)
            }

            RoundedImage {
                id: thumb
                anchors.fill: parent
                radius: parent.radius
                source: root.image
                visible: root.image.toString() !== "" && status === Image.Ready
                opacity: visible ? (root.watched ? 0.6 : 1) : 0
                Behavior on opacity { NumberAnimation { duration: Theme.durationLong } }
            }

            Squircle {
                anchors.fill: parent
                cornerRadius: root.round ? width / 2 : Theme.corner(art.radius)
                smoothness: root.round ? 2 : Theme.cornerSmoothness
                fill: "black"
                opacity: root.hovered ? 0.12 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.durationShort } }
            }
            // picked
            Squircle {
                anchors.fill: parent
                visible: root.picked
                cornerRadius: root.round ? width / 2 : Theme.corner(art.radius)
                smoothness: root.round ? 2 : Theme.cornerSmoothness
                fill: Theme.alpha(Theme.accent, 0.18)
                strokeWidth: Theme.dp(3)
                stroke: Theme.accent
            }
            SoftRect {
                visible: root.picked
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: Theme.dp(10)
                width: Theme.dp(26)
                height: width
                radius: Theme.disc(width)
                color: Theme.accent
                border.width: Theme.dp(2)
                border.color: "white"
                IconLabel { anchors.centerIn: parent; text: Icons.check; font.pixelSize: Theme.dp(12); color: "white" }
            }
            // keyboard focus
            Squircle {
                anchors.fill: parent
                visible: root.visualFocus
                cornerRadius: root.round ? width / 2 : Theme.corner(art.radius)
                smoothness: root.round ? 2 : Theme.cornerSmoothness
                fill: "transparent"
                strokeWidth: Theme.dp(2)
                stroke: Theme.accent
            }

            // the sticker: a round one (Settings › Appearance), or a pill
            Item {
                visible: root.badge.length > 0
                x: -Theme.dp(8)
                y: -Theme.dp(8)
                width: Theme.stickers ? Theme.dp(46) : badgeLabel.implicitWidth + Theme.dp(16)
                height: Theme.stickers ? Theme.dp(46) : Theme.dp(22)
                rotation: Theme.stickers ? -12 : 0
                Shade {
                    visible: Theme.stickers
                    target: stickerDisc
                    cornerRadius: stickerDisc.radius
                    strength: 0.25
                    spread: Theme.dp(10)
                    offsetY: Theme.dp(5)
                }
                Rectangle {
                    id: stickerDisc
                    anchors.fill: parent
                    radius: Theme.stickers ? width / 2 : height / 2
                    color: Theme.sections.video.candy
                    border.width: Theme.stickers ? Theme.dp(3) : 0
                    border.color: Theme.notePaper
                }
                Label {
                    id: badgeLabel
                    anchors.centerIn: parent
                    text: root.badge
                    font.pixelSize: Theme.stickers ? Theme.dp(12) : Theme.dp(11)
                    font.weight: Font.ExtraBold
                    font.letterSpacing: 0.5
                    color: Theme.sections.video.onFill
                }
            }
            SoftRect {
                visible: root.watched
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.dp(8)
                width: Theme.dp(22)
                height: width
                radius: Theme.disc(width)
                color: Theme.notePaper
                IconLabel { anchors.centerIn: parent; text: Icons.check; font.pixelSize: Theme.dp(11); color: Theme.ink }
            }

            // show it in the card (always there for the one shown)
            T.AbstractButton {
                id: featureButton
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: root.hovered && root.showPlay ? Theme.dp(10) + Theme.dp(38) + Theme.dp(8) : Theme.dp(10)
                anchors.bottomMargin: Theme.dp(10)
                width: Theme.dp(38)
                height: width
                visible: root.featurable && (root.hovered || root.featured || visualFocus)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: root.featured ? qsTr("Shown in the card") : qsTr("Show in the card")
                onClicked: root.featureClicked()
                background: SoftRect {
                    radius: Theme.disc(width)
                    color: root.featured ? Theme.accent : Theme.ink
                    scale: featureButton.pressed ? 0.92 : (featureButton.hovered ? 1.06 : 1)
                    Behavior on scale { NumberAnimation { duration: 140 } }
                    border.width: featureButton.visualFocus ? Theme.dp(2) : 0
                    border.color: Theme.paper
                }
                contentItem: Item {
                    FeatureGlyph {
                        anchors.centerIn: parent
                        on: root.featured
                        color: root.featured ? Theme.inkOnAccent : Theme.paper
                    }
                }
                Tip {
                    text: featureButton.Accessible.name
                    visible: featureButton.hovered
                    delay: 500
                }
            }

            SoftRect {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Theme.dp(10)
                width: Theme.dp(38)
                height: width
                radius: Theme.disc(width)
                color: Theme.ink
                visible: root.hovered && root.showPlay
                IconLabel {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: Theme.dp(1)
                    text: Icons.play_filled
                    font.pixelSize: Theme.dp(16)
                    color: Theme.paper
                }
            }
        }

        Label {
            id: titleLabel
            anchors.top: art.bottom
            anchors.topMargin: Theme.dp(8)
            width: parent.width
            text: root.title
            horizontalAlignment: root.centered ? Text.AlignHCenter : Text.AlignLeft
            font.weight: Font.DemiBold
            font.pixelSize: Theme.dp(15)
        }

        Label {
            id: subLabel
            anchors.top: titleLabel.bottom
            anchors.topMargin: Theme.dp(2)
            width: parent.width
            text: root.subtitle
            horizontalAlignment: root.centered ? Text.AlignHCenter : Text.AlignLeft
            color: Theme.secondary
            font.pixelSize: Theme.dp(13)
        }
    }
}
