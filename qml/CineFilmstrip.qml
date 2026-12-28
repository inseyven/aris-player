// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: stills as frames of a 35 mm strip — its sprocket holes above and
// below, each frame with its name (and a minute, a length) under it; as many
// strips as it takes
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

ColumnLayout {
    id: root
    // [{title, subtitle, image}]
    property var items: []
    // the frames along one strip at the most
    property real frameWidth: Theme.dp(250)
    // (a button on each frame: play)
    property bool playable: true
    signal activated(int index)

    readonly property color film: "#15111C"
    readonly property real pad: Theme.dp(12)
    readonly property real gap: Theme.dp(12)
    readonly property int perStrip: Math.max(2, Math.floor((width - 2 * pad + gap) / (frameWidth + gap)))
    readonly property real cell: (width - 2 * pad - gap * (perStrip - 1)) / perStrip
    readonly property var strips: {
        const out = []
        for (let i = 0; i < items.length; i += perStrip)
            out.push(i)
        return out
    }
    spacing: Theme.dp(18)

    component Holes: Item {
        clip: true
        implicitHeight: Theme.dp(14)
        Row {
            x: Theme.dp(9)
            spacing: Theme.dp(18)
            Repeater {
                model: Math.max(0, Math.ceil(root.width / Theme.dp(34)) + 1)
                delegate: Rectangle {
                    width: Theme.dp(16)
                    height: Theme.dp(14)
                    radius: Theme.dp(3)
                    color: "#3B3350"
                }
            }
        }
    }

    Repeater {
        model: root.strips
        delegate: Item {
            id: strip
            required property int modelData
            required property int index
            readonly property var frames: root.items.slice(modelData, modelData + root.perStrip)
            Layout.fillWidth: true
            implicitHeight: band.height
            Shade {
                target: band
                cornerRadius: Theme.dp(10)
                strength: 0.22
                spread: Theme.dp(14)
                offsetY: Theme.dp(10)
                rotation: band.rotation
            }
            Rectangle {
                id: band
                width: parent.width
                height: column.implicitHeight + Theme.dp(20)
                radius: Theme.dp(10)
                color: root.film
                antialiasing: true
                rotation: Theme.tilt([-0.4, 0.3, -0.2][strip.index % 3])
                Column {
                    id: column
                    y: Theme.dp(10)
                    width: parent.width
                    spacing: Theme.dp(10)
                    Holes { width: parent.width }
                    Row {
                        x: root.pad
                        spacing: root.gap
                        Repeater {
                            model: strip.frames
                            delegate: T.AbstractButton {
                                id: frame
                                required property var modelData
                                required property int index
                                width: root.cell
                                height: still.height + Theme.dp(8) + caption.implicitHeight
                                hoverEnabled: true
                                focusPolicy: Qt.TabFocus
                                Accessible.name: [modelData.title, modelData.subtitle].filter(s => s).join(", ")
                                onClicked: root.activated(strip.modelData + index)
                                background: Item {}
                                contentItem: Item {
                                    Rectangle {
                                        id: still
                                        width: parent.width
                                        height: Math.round(width * 9 / 16)
                                        radius: Theme.dp(3)
                                        color: "#2A2436"
                                        border.width: frame.visualFocus ? Theme.dp(2) : 0
                                        border.color: "#F3EDFA"
                                        IconLabel {
                                            anchors.centerIn: parent
                                            visible: picture.status !== Image.Ready
                                            text: Icons.topbar_video
                                            font.pixelSize: Theme.dp(22)
                                            color: Qt.rgba(243 / 255, 237 / 255, 250 / 255, 0.3)
                                        }
                                        RoundedImage {
                                            id: picture
                                            anchors.fill: parent
                                            radius: Theme.dp(3)
                                            source: frame.modelData.image || ""
                                            fillMode: Image.PreserveAspectCrop
                                            decodeSize: Qt.size(512, 288)
                                            visible: status === Image.Ready
                                        }
                                        // (under the pointer: a little light, and play)
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: Theme.dp(3)
                                            color: "white"
                                            opacity: frame.hovered ? 0.08 : 0
                                            Behavior on opacity { NumberAnimation { duration: 150 } }
                                        }
                                        Rectangle {
                                            visible: root.playable
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: Theme.dp(10)
                                            width: Theme.dp(34)
                                            height: width
                                            radius: width / 2
                                            color: Qt.rgba(243 / 255, 237 / 255, 250 / 255, frame.hovered ? 1 : 0.88)
                                            scale: frame.pressed ? 0.92 : 1
                                            IconLabel {
                                                anchors.centerIn: parent
                                                anchors.horizontalCenterOffset: Theme.dp(1)
                                                text: Icons.play_filled
                                                font.pixelSize: Theme.dp(13)
                                                color: "#1B1622"
                                            }
                                        }
                                    }
                                    Text {
                                        id: caption
                                        anchors.top: still.bottom
                                        anchors.topMargin: Theme.dp(8)
                                        x: Theme.dp(2)
                                        width: parent.width - Theme.dp(4)
                                        textFormat: Text.StyledText
                                        elide: Text.ElideRight
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.dp(13)
                                        font.weight: Font.Bold
                                        color: "#F3EDFA"
                                        // (its name, and in grey its minute or length)
                                        text: Theme.plainMarkup(frame.modelData.title || "")
                                              + (frame.modelData.subtitle ? " <font color=\"#9C93AE\">" + Theme.plainMarkup(frame.modelData.subtitle) + "</font>" : "")
                                    }
                                }
                            }
                        }
                    }
                    Holes { width: parent.width }
                }
            }
        }
    }
}
