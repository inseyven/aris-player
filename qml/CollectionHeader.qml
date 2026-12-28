// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the top of an album, artist, genre, playlist or show — the section's
// card with the cover in a big round window, titles, Play and Shuffle
import QtQuick
import QtQuick.Layouts
import VISIV.Core

HeaderCard {
    id: root

    property string kind          // "Album", "Artist"…
    property string meta
    property url cover
    property string glyph: Icons.album_cover
    property bool round: false
    property real coverSize: Theme.dp(200)
    property bool canPlay: true
    // (an add-on's film: Play or Resume, and its Sources)
    property string playText: qsTr("Play")
    property string shuffleText: qsTr("Shuffle")
    property string shuffleGlyph: Icons.shuffle
    default property alias extraActions: actions.data
    signal play()
    signal shuffle()

    section: {
        let p = parent
        while (p) {
            if (p.arisSection !== undefined)
                return p.arisSection
            p = p.parent
        }
        return "music"
    }
    width: parent ? parent.width : implicitWidth
    implicitHeight: photo ? Theme.dp(22) + cardHeight + Theme.dp(12) : Theme.dp(24) + Theme.dp(56) + cardHeight
    cardHeight: Theme.dp(photo ? 236 : 268)
    // (its cover as a photograph on the page, no card; an album's
    // record half out of it)
    readonly property bool photo: true
    readonly property bool hasRecord: photo && !round && section === "music"
    textless: photo
    bare: photo
    windowKind: section === "video" ? "oval" : "round"
    titleSize: Theme.dp(40)
    eyebrow: kind
    subtitleLink: subtitle.length > 0
    art: cover.toString() !== "" ? [cover] : []
    ringText: windowKind === "round" ? [title, subtitle].filter(s => !!s).join(" · ") : ""
    showPlus: false

    stage: Item {
        anchors.fill: parent
        visible: root.photo
        readonly property real side: Theme.dp(214)
        Item {
            id: shot
            x: Theme.dp(8)
            y: Theme.dp(8)
            width: parent.side
            height: width
            rotation: Theme.tilt(-1.6)
            // the record
            Rectangle {
                visible: root.hasRecord
                x: parent.width * 0.42
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width * 0.9
                height: width
                radius: width / 2
                antialiasing: true
                color: Theme.dark ? "#15121C" : "#221C2C"
                Repeater {
                    model: [0.86, 0.72, 0.58]
                    delegate: Rectangle {
                        required property real modelData
                        anchors.centerIn: parent
                        width: parent.width * modelData
                        height: width
                        radius: width / 2
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.09)
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width * 0.34
                    height: width
                    radius: width / 2
                    antialiasing: true
                    color: root.sec.candy || root.sec.fill
                    Rectangle { anchors.centerIn: parent; width: Theme.dp(8); height: width; radius: width / 2; color: Theme.sheetSeen }
                }
            }
            Shade { target: edge; cornerRadius: Theme.dp(18); strength: 0.24; spread: Theme.dp(15); offsetY: Theme.dp(8) }
            SoftRect {
                id: edge
                anchors.fill: parent
                radius: Theme.dp(18)
                antialiasing: true
                color: Theme.dark ? (Theme.sober ? "#2E3035" : "#3A3452") : "#FFFEFA"
            }
            SoftRect {
                anchors.fill: parent
                anchors.margins: Theme.dp(10)
                visible: picture.status !== Image.Ready
                radius: Theme.dp(11)
                color: root.sec.fill
                IconLabel { anchors.centerIn: parent; text: root.glyph; font.pixelSize: Theme.dp(56); color: Theme.alpha(root.sec.onFill, 0.5) }
            }
            RoundedImage {
                id: picture
                anchors.fill: parent
                anchors.margins: Theme.dp(9)
                radius: Theme.dp(12)
                inset: 1
                source: root.cover
                fillMode: Image.PreserveAspectCrop
            }
            Rectangle {
                visible: !Theme.sober
                x: (parent.width - width) / 2
                y: -Theme.dp(12)
                width: Theme.dp(74)
                height: Theme.dp(23)
                radius: Theme.dp(3)
                rotation: 2
                antialiasing: true
                color: Theme.alpha(root.sec.fill, 0.92)
            }
        }
        ColumnLayout {
            x: shot.x + shot.width + Theme.dp(root.hasRecord ? 118 : 44)
            width: parent.width - x
            anchors.verticalCenter: shot.verticalCenter
            spacing: Theme.dp(4)
            Label { Layout.fillWidth: true; text: root.kind; font.pixelSize: Theme.dp(14); font.weight: Font.DemiBold; color: root.sec.deep; elide: Text.ElideRight }
            Label {
                Layout.fillWidth: true
                text: root.title
                font.family: Theme.displayFamily
                font.weight: Font.ExtraBold
                font.pixelSize: Theme.dp(44)
                font.letterSpacing: -0.03 * Theme.dp(44)
                fontSizeMode: Text.Fit
                minimumPixelSize: Theme.dp(24)
                Layout.maximumHeight: Theme.dp(98)
                lineHeight: 0.95
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: Theme.ink
                Accessible.role: Accessible.Heading
            }
            Label {
                id: by
                visible: text.length > 0
                Layout.maximumWidth: parent.width
                text: root.subtitle
                font.pixelSize: Theme.dp(16)
                font.weight: Font.DemiBold
                font.underline: root.subtitleLink && byHover.hovered
                color: Theme.ink
                elide: Text.ElideRight
                HoverHandler { id: byHover; enabled: root.subtitleLink; cursorShape: Qt.PointingHandCursor }
                TapHandler { enabled: root.subtitleLink; onTapped: root.subtitleClicked() }
            }
            Label { visible: text.length > 0; Layout.fillWidth: true; text: root.meta; font.pixelSize: Theme.dp(14); color: Theme.inkSoft; elide: Text.ElideRight }
            Item {
                id: actionsSlot
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(12)
                implicitHeight: Theme.dp(38)
            }
        }
    }

    extra: [
        Label {
            visible: root.meta.length > 0
            Layout.fillWidth: true
            text: root.meta
            color: root.sec.deep
            opacity: 0.85
            font.pixelSize: Theme.dp(14)
        },
        Row {
            id: actions
            parent: root.photo ? actionsSlot : root.words
            Layout.topMargin: Theme.dp(6)
            spacing: Theme.dp(10)
            PillButton {
                accent: true
                enabled: root.canPlay
                opacity: enabled ? 1 : 0.5
                iconText: Icons.play_filled
                text: root.playText
                onClicked: root.play()
            }
            PillButton {
                enabled: root.canPlay
                opacity: enabled ? 1 : 0.5
                iconText: root.shuffleGlyph
                text: root.shuffleText
                onClicked: root.shuffle()
            }
        }
    ]
}
