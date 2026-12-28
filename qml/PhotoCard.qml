// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// something to watch as a photograph — a print with its white edge,
// held by a strip of tape (which may say when), how far it was seen along the
// picture's foot, its name under it. The sober style: the print alone, straight.
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root
    property string title: ""
    property string subtitle: ""
    property string image: ""
    // others to show when that one does not come
    property var spares: []
    readonly property ArtChain art: ArtChain { pictures: [root.image].concat(root.spares || []); status: picture.status }
    property string glyph: Icons.topbar_video
    // width over height of the picture
    property real ratio: 1.16
    // its place in the row: its tilt, its tape
    property int place: 0
    property string tape: ""
    property var tapePal: Theme.cycleNote(place + 1)
    // a small note on its corner ("6 more")
    property string tag: ""
    property var tagPal: Theme.sections.home
    // how far it was seen (< 0: nothing to show)
    property real progress: -1
    // it can be taken away from here
    property bool removable: false
    property string removeText: ""
    // it can be played from here: its key on the picture (the rest of it opens
    // its page, as the big one's)
    property bool plays: false
    property string playText: qsTr("Play")
    signal playRequested()
    signal removeRequested()
    signal menuRequested(real x, real y)

    readonly property color white: Theme.dark ? (Theme.sober ? "#2E3035" : "#3A3452") : "#FFFEFA"

    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    implicitWidth: Theme.dp(168)
    implicitHeight: Theme.dp(8) + frame.height + Theme.dp(9) + words.implicitHeight + Theme.dp(12)
    rotation: Theme.tilt([-1.4, 0.9, -0.6, 1.2, -0.9][place % 5])
    antialiasing: true
    Accessible.name: [title, subtitle, tag, tape].filter(s => s).join(". ")
    scale: pressed ? 0.985 : 1
    Behavior on scale { NumberAnimation { duration: 120 } }
    property real lift: hovered || visualFocus ? 1 : 0
    Behavior on lift { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    MouseArea {
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.RightButton
        onClicked: (m) => root.menuRequested(m.x, m.y)
    }
    background: Item {
        Shade {
            target: paper
            cornerRadius: Theme.dp(14)
            strength: 0.17 + 0.1 * root.lift
            spread: Theme.dp(13) + Theme.dp(5) * root.lift
            offsetY: Theme.dp(6) + Theme.dp(5) * root.lift
        }
        SoftRect {
            id: paper
            width: parent.width
            height: parent.height
            y: -Theme.dp(3) * root.lift
            radius: Theme.dp(14)
            antialiasing: true
            color: root.white
            border.width: root.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.ink
        }
    }
    contentItem: Item {
        Item {
            id: inner
            width: parent.width
            height: parent.height
            y: -Theme.dp(3) * root.lift
            Item {
                id: frame
                x: Theme.dp(8)
                y: Theme.dp(8)
                width: root.width - Theme.dp(16)
                height: Math.round(width / root.ratio)
                SoftRect {
                    anchors.fill: parent
                    anchors.margins: Theme.dp(1)
                    visible: picture.status !== Image.Ready
                    radius: Theme.dp(9)
                    antialiasing: true
                    color: Theme.dark ? Theme.alpha(root.tapePal.fill, 0.25) : root.tapePal.fill
                    IconLabel {
                        anchors.centerIn: parent
                        text: root.glyph
                        font.pixelSize: Theme.dp(26)
                        color: Theme.alpha(Theme.dark ? root.tapePal.fill : root.tapePal.onFill, 0.55)
                    }
                }
                RoundedImage {
                    id: picture
                    anchors.fill: parent
                    source: root.art.source
                    radius: Theme.dp(10)
                    inset: root.rotation !== 0 ? 1 : 0
                    fillMode: Image.PreserveAspectCrop
                }
                Rectangle {
                    visible: root.progress >= 0
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.dp(9) }
                    height: Theme.dp(4)
                    radius: height / 2
                    color: Qt.rgba(0.08, 0.05, 0.12, 0.38)
                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(1, root.progress))
                        height: parent.height
                        radius: height / 2
                        color: "#FFFEFA"
                    }
                }
                T.AbstractButton {
                    id: playKey
                    visible: root.plays
                    z: 11
                    anchors { left: parent.left; bottom: parent.bottom; leftMargin: Theme.dp(8); bottomMargin: Theme.dp(root.progress >= 0 ? 20 : 8) }
                    width: Theme.dp(36)
                    height: width
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.name: root.playText + ": " + root.title
                    scale: pressed ? 0.94 : hovered ? 1.1 : 1
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    onClicked: root.playRequested()
                    background: SoftRect {
                        radius: Theme.dp(12)
                        color: playKey.hovered ? "#FFFFFF" : Qt.rgba(1, 0.996, 0.98, 0.94)
                        border.width: playKey.visualFocus ? Theme.dp(2) : 0
                        border.color: Theme.ink
                    }
                    contentItem: IconLabel {
                        text: Icons.play_filled
                        font.pixelSize: Theme.dp(14)
                        color: "#241D30"
                        leftPadding: Theme.dp(2)
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    Tip { visible: playKey.hovered; delay: 400; text: root.playText }
                }
                ToolButton {
                    visible: root.removable && root.hovered
                    anchors { right: parent.right; top: parent.top; margins: Theme.dp(6) }
                    z: 11
                    size: Theme.dp(26)
                    radius: Theme.dp(9)
                    iconText: Icons.close
                    iconSize: Theme.dp(11)
                    iconColor: Theme.cream
                    baseColor: Qt.rgba(0.08, 0.05, 0.12, 0.5)
                    hoverColor: Qt.rgba(0.08, 0.05, 0.12, 0.7)
                    description: root.removeText
                    onClicked: root.removeRequested()
                }
            }
            Column {
                id: words
                x: Theme.dp(12)
                y: frame.y + frame.height + Theme.dp(9)
                width: root.width - Theme.dp(24)
                spacing: Theme.dp(1)
                Label {
                    width: parent.width
                    text: root.title
                    font.underline: root.plays && root.hovered && !playKey.hovered
                    font.pixelSize: Theme.dp(14.5)
                    font.weight: Font.Bold
                    color: Theme.ink
                    elide: Text.ElideRight
                }
                Label {
                    width: parent.width
                    text: root.subtitle
                    font.pixelSize: Theme.dp(12.5)
                    color: Theme.inkSoft
                    elide: Text.ElideRight
                }
            }
            // the tape
            Rectangle {
                visible: !Theme.sober || root.tape.length > 0
                x: (parent.width - width) / 2 + Theme.dp([-3, 5, 0, -5][root.place % 4])
                y: -Theme.dp(10)
                width: root.tape.length > 0 ? tapeLabel.implicitWidth + Theme.dp(22) : Theme.dp(54)
                height: Theme.dp(20)
                radius: Theme.dp(3)
                rotation: Theme.sober ? 0 : [-2.5, 2, -1.5, 3][root.place % 4]
                antialiasing: true
                color: Theme.festiveOn && !Theme.sober && root.tape.length === 0
                       ? (Theme.festive === "halloween" ? "#F2994A" : "#FBE6DA") : Theme.alpha(root.tapePal.fill, Theme.sober ? 1 : 0.9)
                // (a holiday's tape: candy stripes, orange and black, spring's)
                clip: true
                Row {
                    readonly property bool there: Theme.festiveOn && !Theme.sober && root.tape.length === 0
                    visible: there
                    x: -Theme.dp(3)
                    height: parent.height
                    spacing: Theme.dp(6)
                    Repeater {
                        model: parent.there ? 7 : 0
                        delegate: Rectangle {
                            required property int index
                            width: Theme.dp(5)
                            height: parent.height * 1.6
                            y: -parent.height * 0.3
                            rotation: 24
                            antialiasing: true
                            color: Theme.festive === "christmas" ? "#D9493F" : Theme.festive === "halloween" ? "#3A2A3E" : index % 2 ? "#F3A9C4" : "#9FD3B4"
                            opacity: 0.85
                        }
                    }
                }
                Label {
                    id: tapeLabel
                    anchors.centerIn: parent
                    text: root.tape
                    font.pixelSize: Theme.dp(11.5)
                    font.weight: Font.Bold
                    color: root.tapePal.onFill
                }
            }
            // the note on its corner
            SoftRect {
                visible: root.tag.length > 0
                x: parent.width - width + Theme.dp(8)
                y: frame.y + frame.height - height - Theme.dp(root.progress >= 0 ? 18 : 10)
                width: tagLabel.implicitWidth + Theme.dp(20)
                height: Theme.dp(26)
                radius: Theme.dp(8)
                rotation: Theme.tilt(3)
                antialiasing: true
                color: root.tagPal.fill
                Label {
                    id: tagLabel
                    anchors.centerIn: parent
                    text: root.tag
                    font.pixelSize: Theme.dp(12)
                    font.weight: Font.Bold
                    color: root.tagPal.onFill
                }
            }
        }
    }
}
