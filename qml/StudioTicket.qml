// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Studio: a figure as a ticket — its stub (a word, standing), what it
// is, how much, and how it went against the period before
import QtQuick
import QtQuick.Layouts
import VISIV.Core

Item {
    id: root
    property string stub
    property color stubColor: Theme.sections.home.fill
    property string label
    property string value
    property string trend
    // the trend is good news (green), bad (red), or neither
    property int mood: 0
    implicitHeight: Theme.dp(96)
    implicitWidth: Theme.dp(260)
    Accessible.role: Accessible.StaticText
    Accessible.name: [label, value, trend].filter(s => s).join(", ")

    Shade { target: face; cornerRadius: Theme.dp(14); strength: 0.22; spread: Theme.dp(16); offsetY: Theme.dp(10) }
    Item {
        id: face
        anchors.fill: parent
        SoftRect {
            id: stubBox
            width: Theme.dp(54)
            height: parent.height
            radius: Theme.dp(14)
            color: root.stubColor
            Rectangle { x: parent.width - Theme.dp(14); width: Theme.dp(14); height: parent.height; color: parent.color }
            Label {
                anchors.centerIn: parent
                text: root.stub
                rotation: -90
                font.family: Theme.cineFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(12)
                font.letterSpacing: Theme.dp(2.5)
                color: "#1B1A1F"
            }
        }
        SoftRect {
            x: stubBox.width
            width: parent.width - x
            height: parent.height
            radius: Theme.dp(14)
            color: Theme.dark ? "#2A292F" : "#FFFFFF"
            Rectangle { width: Theme.dp(14); height: parent.height; color: parent.color }
            // the tear
            Column {
                x: -Theme.dp(1)
                y: Theme.dp(6)
                spacing: Theme.dp(5)
                Repeater {
                    model: Math.max(0, Math.floor((root.height - Theme.dp(12)) / Theme.dp(9)))
                    Rectangle { width: Theme.dp(2); height: Theme.dp(4); color: Theme.alpha(Theme.ink, 0.25) }
                }
            }
            ColumnLayout {
                anchors.verticalCenter: parent.verticalCenter
                x: Theme.dp(20)
                width: parent.width - Theme.dp(32)
                spacing: Theme.dp(3)
                Label {
                    Layout.fillWidth: true
                    text: root.label.toUpperCase()
                    elide: Text.ElideRight
                    font.family: Theme.cineFamily
                    font.weight: Font.DemiBold
                    font.pixelSize: Theme.dp(11)
                    font.letterSpacing: Theme.dp(2)
                    color: Theme.inkSoft
                }
                Label {
                    Layout.fillWidth: true
                    text: root.value
                    elide: Text.ElideRight
                    font.family: Theme.displayFamily
                    font.weight: Font.ExtraBold
                    font.pixelSize: Theme.dp(30)
                    color: Theme.ink
                }
                Label {
                    Layout.fillWidth: true
                    text: root.trend
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(12.5)
                    font.weight: Font.DemiBold
                    color: root.mood > 0 ? (Theme.dark ? "#B8DFCF" : "#1E6B4F") : root.mood < 0 ? (Theme.dark ? "#EDB9A6" : "#9A3B22") : Theme.inkSoft
                }
            }
        }
    }
}
