// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Leer — two tabs of paper from the window's top: what is read (and
// the way back), and the window's own buttons. Between them, nothing.
import QtQuick
import QtQuick.Window
import VISIV.Core

Item {
    id: tabs
    required property Item reader
    readonly property bool flat: Theme.sober
    readonly property bool hovered: headHover.hovered || winHover.hovered
    readonly property color paper: flat ? "#26282C" : "#FFFDF6"
    readonly property color ink: flat ? "#EDEEF0" : "#33291F"
    height: Theme.dp(58)

    component Sheet: Item {
        id: sheet
        default property alias content: inner.data
        height: parent.height
        // (its top is out of the window: only its feet are round)
        Shade { target: face; cornerRadius: Theme.corner(Theme.dp(18)); color: "#1A0D06"; strength: 0.34; spread: Theme.dp(16); offsetY: Theme.dp(5) }
        SoftRect { id: face; y: -Theme.dp(30); width: parent.width; height: parent.height + Theme.dp(30); radius: Theme.dp(18); color: tabs.paper }
        Item { id: inner; anchors.fill: parent }
    }
    component Key: ToolButton {
        size: Theme.dp(38)
        radius: Theme.dp(13)
        iconSize: Theme.dp(16)
        iconColor: tabs.ink
        hoverColor: Theme.alpha(tabs.ink, 0.09)
        anchors.verticalCenter: parent.verticalCenter
    }

    Sheet {
        id: head
        x: Platform.mac ? Theme.dp(96) : Theme.dp(22)
        width: Math.min(tabs.width - x - win.width - Theme.dp(60), headRow.implicitWidth + Theme.dp(18))
        HoverHandler { id: headHover }
        DragArea { anchors.fill: parent; window: tabs.reader.Window.window }
        Row {
            id: headRow
            x: Theme.dp(8)
            height: parent.height
            spacing: Theme.dp(6)
            Key {
                iconText: Icons.ic_fluent_chevron_left_24
                description: qsTr("Close the Reader")
                onClicked: tabs.reader.close()
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                readonly property real room: Math.max(Theme.dp(80), Math.min(Theme.dp(420), tabs.width - win.width - Theme.dp(230)))
                width: Math.min(room, Math.max(workName.implicitWidth, chapterLine.implicitWidth))
                Label {
                    id: workName
                    width: parent.width
                    text: tabs.reader.work.name || ""
                    font.pixelSize: Theme.dp(15)
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    color: tabs.ink
                }
                Label {
                    id: chapterLine
                    width: parent.width
                    visible: text.length > 0
                    text: tabs.reader.chapterName(tabs.reader.chapter) + (tabs.reader.offline && !tabs.reader.local ? " · " + qsTr("offline") : "")
                    font.pixelSize: Theme.dp(12.5)
                    elide: Text.ElideRight
                    color: Theme.alpha(tabs.ink, 0.72)
                }
            }
            Item { width: Theme.dp(2); height: 1 }
            Key {
                visible: !tabs.reader.local && tabs.reader.chapter.id !== undefined
                iconText: tabs.reader.offline ? Icons.ok : Icons.ic_fluent_arrow_download_24_regular
                description: tabs.reader.offline ? qsTr("Downloaded") : qsTr("Download This Chapter")
                onClicked: if (!tabs.reader.offline) Reader.download(tabs.reader.work, [tabs.reader.chapter])
            }
        }
    }
    Sheet {
        id: win
        x: tabs.width - width - Theme.dp(22)
        height: Theme.dp(48)
        width: winRow.implicitWidth + Theme.dp(16)
        HoverHandler { id: winHover }
        Row {
            id: winRow
            x: Theme.dp(8)
            height: parent.height
            spacing: Theme.dp(4)
            Key { iconText: Icons.fullscreen; description: qsTr("Full Screen"); onClicked: tabs.reader.fullScreen() }
            WindowButtons {
                anchors.verticalCenter: parent.verticalCenter
                window: tabs.reader.Window.window
                color: Theme.alpha(tabs.ink, 0.8)
                hoverColor: Theme.alpha(tabs.ink, 0.1)
                visible: !Platform.mac && window !== null && window.visibility !== Window.FullScreen
            }
        }
    }
}
