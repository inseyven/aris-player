// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// a few lines about an album or an artist (Wikipedia), and the rest on asking
import QtQuick
import QtQuick.Layouts
import VISIV.Core

ColumnLayout {
    id: root
    property string text
    property string source: "Wikipedia"
    property string url
    property int lines: 4
    property bool expanded: false
    spacing: Theme.dp(6)
    visible: text.length > 0

    Label {
        id: body
        Layout.fillWidth: true
        Layout.maximumWidth: Theme.dp(760)
        text: root.text
        font.pixelSize: Theme.dp(14)
        lineHeight: 1.3
        wrapMode: Text.Wrap
        maximumLineCount: root.expanded ? 1000 : root.lines
        elide: Text.ElideRight
    }
    Row {
        spacing: Theme.dp(14)
        Label {
            visible: body.truncated || root.expanded
            text: root.expanded ? qsTr("Less") : qsTr("More")
            color: Theme.accent
            font.weight: Font.Medium
            MouseArea {
                anchors.fill: parent
                anchors.margins: -Theme.dp(4)
                cursorShape: Qt.PointingHandCursor
                onClicked: root.expanded = !root.expanded
            }
        }
        Label {
            visible: root.url.length > 0
            text: qsTr("From %1").arg(root.source)
            color: Theme.secondary
            font.pixelSize: Theme.fontSmall
            anchors.verticalCenter: parent.verticalCenter
            MouseArea {
                anchors.fill: parent
                anchors.margins: -Theme.dp(4)
                cursorShape: Qt.PointingHandCursor
                onClicked: Qt.openUrlExternally(root.url)
            }
        }
    }
}
