// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a film's facts written on a clapperboard — its striped stick lifted a
// little, the production's name across the top, then direction, year, length,
// language… in three columns
import QtQuick
import QtQuick.Layouts
import VISIV.Core

Item {
    id: root
    // the production (across the top) and the rest: [{label, value}]
    property string production: ""
    property var fields: []

    readonly property color board: "#1E1A24"
    readonly property color chalk: "#F4F1EA"
    readonly property color dim: "#9C93AE"
    readonly property real stickHeight: Theme.dp(32)
    readonly property real bandHeight: Theme.dp(28)

    // (how far its lifted stick rises at its far end)
    // (closed and straight, its name already over it)
    readonly property bool closed: true
    readonly property real rise: closed ? 0 : width * Math.sin(4 * Math.PI / 180)
    readonly property real boardTop: closed ? 0 : rise + stickHeight + Theme.dp(4)
    implicitHeight: boardTop + bandHeight + body.implicitHeight
    rotation: closed ? 0 : Theme.tilt(0.6)

    // the stripes of the stick and the band (black and white, at a slant)
    component Stripes: Item {
        id: stripes
        property bool shifted: false
        readonly property real bar: Theme.dp(26)
        clip: true
        Rectangle { anchors.fill: parent; color: stripes.shifted ? "#17131D" : "#F4F1EA" }
        // (upright bars, sheared into a slant)
        Row {
            transform: Matrix4x4 {
                matrix: Qt.matrix4x4(1, -0.47, 0, 0,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1)
            }
            Repeater {
                model: Math.max(0, Math.ceil((stripes.width + stripes.height) / (2 * stripes.bar)) + 1)
                delegate: Item {
                    width: 2 * stripes.bar
                    height: stripes.height
                    Rectangle {
                        x: stripes.bar
                        width: stripes.bar
                        height: parent.height
                        antialiasing: true
                        color: stripes.shifted ? "#F4F1EA" : "#17131D"
                    }
                }
            }
        }
    }

    Shade {
        target: board
        cornerRadius: Theme.dp(10)
        strength: 0.24
        spread: Theme.dp(16)
        offsetY: Theme.dp(12)
    }
    // the stick, lifted from its hinge on the left
    Clipped {
        visible: !root.closed
        y: root.rise
        width: parent.width
        height: root.stickHeight
        radius: Theme.dp(6)
        transformOrigin: Item.BottomLeft
        rotation: -4
        antialiasing: true
        Stripes { anchors.fill: parent }
    }
    Item {
        id: board
        y: root.boardTop
        width: parent.width
        height: root.bandHeight + body.implicitHeight
        Clipped {
            width: parent.width
            height: root.bandHeight + (root.closed ? Theme.dp(14) : 0)
            radius: root.closed ? Theme.dp(14) : 0
            Stripes {
                width: parent.width
                height: root.bandHeight
                shifted: true
            }
        }
        Rectangle {
            y: root.bandHeight
            width: parent.width
            height: body.implicitHeight
            color: root.board
            bottomLeftRadius: Theme.dp(root.closed ? 16 : 10)
            bottomRightRadius: bottomLeftRadius
        }
        GridLayout {
            id: body
            y: root.bandHeight
            x: Theme.dp(22)
            width: parent.width - Theme.dp(44)
            columns: 3
            columnSpacing: Theme.dp(18)
            rowSpacing: Theme.dp(14)
            // (its padding, as rows)
            Item { Layout.columnSpan: 3; Layout.preferredHeight: Theme.dp(4) }
            ColumnLayout {
                visible: root.production.length > 0 && !root.closed
                Layout.columnSpan: 3
                Layout.fillWidth: true
                spacing: Theme.dp(3)
                Label {
                    text: qsTr("Production").toUpperCase()
                    font.family: Theme.cineFamily
                    font.weight: Font.Medium
                    font.pixelSize: Theme.dp(11)
                    font.letterSpacing: Theme.dp(2)
                    color: root.dim
                }
                Label {
                    Layout.fillWidth: true
                    text: root.production.toUpperCase()
                    font.family: Theme.cineFamily
                    font.weight: Font.DemiBold
                    font.pixelSize: Theme.dp(26)
                    font.letterSpacing: Theme.dp(2)
                    color: root.chalk
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(9)
                    Layout.preferredHeight: 1
                    color: "#3A3446"
                }
            }
            Repeater {
                model: root.fields
                delegate: ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: Theme.dp(3)
                    Label {
                        Layout.fillWidth: true
                        text: String(modelData.label || "").toUpperCase()
                        font.family: Theme.cineFamily
                        font.weight: Font.Medium
                        font.pixelSize: Theme.dp(11)
                        font.letterSpacing: Theme.dp(2)
                        color: root.dim
                    }
                    Label {
                        Layout.fillWidth: true
                        text: modelData.value || ""
                        font.pixelSize: Theme.dp(root.closed ? 16 : 19)
                        font.weight: Font.DemiBold
                        color: root.chalk
                    }
                }
            }
            Item { Layout.columnSpan: 3; Layout.preferredHeight: Theme.dp(6) }
        }
    }
}
