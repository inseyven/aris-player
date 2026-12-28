// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: choices about one thing, on a sheet that rises from below;
// up and down go through them, accept chooses, back closes
import QtQuick
import VISIV.Core

Item {
    id: root
    anchors.fill: parent
    property bool opened: false
    property string title: ""
    property string subtitle: ""
    property string picture: ""
    // its picture's shape: "wide" 16:9, "poster" 2:3, "square"
    property string shape: "wide"
    // [{ label, run: function, checked?: bool, note?: string }]
    property var options: []
    property int index: 0
    visible: shown > 0
    property real shown: opened ? 1 : 0
    Behavior on shown { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    z: 50

    function open(title, subtitle, options, picture, shape) {
        root.title = title || ""
        root.subtitle = subtitle || ""
        root.picture = picture || ""
        root.shape = shape || "wide"
        root.options = options || []
        root.index = Math.max(0, root.options.findIndex(o => o.checked))
        root.opened = true
    }
    function close() { opened = false }
    function handle(action) {
        if (!opened)
            return false
        if (action === "up") index = Math.max(0, index - 1)
        else if (action === "down") index = Math.min(options.length - 1, index + 1)
        else if (action === "accept") choose(index)
        else if (action === "back" || action === "options" || action === "menu") close()
        return true
    }
    function choose(i) {
        const o = options[i]
        close()
        if (o && o.run)
            Qt.callLater(o.run)
    }

    Rectangle {
        anchors.fill: parent
        color: TvStyle.scrim
        opacity: root.shown
        MouseArea { anchors.fill: parent; onClicked: root.close() }
    }
    SoftRect {
        id: sheet
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - TvStyle.px(192), TvStyle.px(960))
        height: column.implicitHeight + TvStyle.px(96)
        y: parent.height - height * root.shown + TvStyle.px(TvStyle.radius * 2)
        radius: TvStyle.px(TvStyle.radius * 2)
        color: TvStyle.note
        MouseArea { anchors.fill: parent }
        Column {
            id: column
            x: TvStyle.px(48)
            y: TvStyle.px(40)
            width: parent.width - TvStyle.px(96)
            spacing: TvStyle.px(10)
            Row {
                spacing: TvStyle.px(24)
                bottomPadding: TvStyle.px(14)
                SoftRect {
                    visible: root.picture.length > 0
                    width: TvStyle.px(root.shape === "poster" ? 112 : root.shape === "square" ? 136 : 192)
                    height: TvStyle.px(root.shape === "poster" ? 168 : root.shape === "square" ? 136 : 108)
                    radius: TvStyle.px(14)
                    color: "#1C2340"
                    clip: true
                    ArtFill { anchors.fill: parent; source: root.picture }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: TvStyle.px(4)
                    Text {
                        text: root.title
                        color: TvStyle.ink
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(36)
                        font.weight: Font.ExtraBold
                        width: Math.min(implicitWidth, column.width - TvStyle.px(230))
                        elide: Text.ElideRight
                        maximumLineCount: 2
                        wrapMode: Text.Wrap
                    }
                    Text {
                        visible: text.length > 0
                        width: column.width - (root.picture.length > 0 ? TvStyle.px(230) : 0)
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        text: root.subtitle
                        color: TvStyle.soft
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(24)
                    }
                }
            }
            // (a long list scrolls, the chosen one in view)
            ListView {
                id: list
                width: column.width
                height: Math.min(contentHeight, root.height * 0.62)
                clip: true
                interactive: false
                spacing: TvStyle.px(6)
                model: root.options
                currentIndex: root.index
                highlightRangeMode: ListView.ApplyRange
                preferredHighlightBegin: height * 0.3
                preferredHighlightEnd: height * 0.7
                highlightMoveDuration: 180
                delegate: SoftRect {
                    required property var modelData
                    required property int index
                    readonly property bool focused: index === root.index
                    width: list.width
                    height: TvStyle.px(72)
                    radius: TvStyle.px(TvStyle.radius)
                    color: focused ? TvStyle.ink : "transparent"
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        x: TvStyle.px(30)
                        width: parent.width - TvStyle.px(120)
                        text: modelData.label
                        color: parent.focused ? TvStyle.ground : TvStyle.ink
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(28)
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }
                    Text {
                        visible: !!modelData.checked
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: TvStyle.px(30)
                        text: "✓"
                        color: parent.focused ? TvStyle.ground : TvStyle.ink
                        font.pixelSize: TvStyle.px(28)
                        font.weight: Font.Bold
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: if (Gamepad.pointer) root.index = index
                        onClicked: root.choose(index)
                    }
                }
            }
            Row {
                topPadding: TvStyle.px(12)
                spacing: TvStyle.px(12)
                TvGlyph {
                    action: "back"; filled: false; ink: TvStyle.soft; size: TvStyle.px(32)
                    MouseArea { anchors.fill: parent; anchors.margins: -TvStyle.px(8); cursorShape: Qt.PointingHandCursor; onClicked: root.close() }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Close")
                    color: TvStyle.soft
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(22)
                }
            }
        }
    }
}
