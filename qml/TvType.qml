// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: a few words written with the controller (or a keyboard), on a
// sheet that rises from below: a filter that is not in its add-on's list
import QtQuick
import VISIV.Core

Item {
    id: root
    anchors.fill: parent
    property bool opened: false
    property string title: ""
    property string text: ""
    property var done: null
    property int key: 0
    readonly property int cols: 13
    readonly property var keys: "abcdefghijklmnopqrstuvwxyz1234567890-&/".split("")
    // its last row: space, erase, and that is it
    readonly property var wide: [qsTr("Space"), qsTr("Erase"), qsTr("Done")]
    readonly property int rows: Math.ceil(keys.length / cols)
    visible: shown > 0
    property real shown: opened ? 1 : 0
    Behavior on shown { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    z: 51

    function open(title, done) {
        root.title = title
        root.done = done
        text = ""
        key = 0
        opened = true
        Gamepad.typing = true
    }
    function close() { opened = false; Gamepad.typing = false }
    function finish() {
        const said = text.trim(), run = done
        close()
        if (said && run)
            Qt.callLater(() => run(said))
    }
    function type(t) { text = (text + t).slice(0, 60) }
    function press(i) {
        if (i < keys.length) type(keys[i])
        else if (i === keys.length) type(" ")
        else if (i === keys.length + 1) text = text.slice(0, -1)
        else finish()
    }
    function handle(action, said) {
        if (!opened)
            return false
        const n = keys.length, last = key >= n
        if (action === "char") type(said)
        else if (action === "erase" || action === "options") text = text.slice(0, -1)
        else if (action === "play") type(" ")
        else if (action === "accept") press(key)
        else if (action === "back" || action === "menu") close()
        else if (action === "left") { if (last ? key > n : key % cols > 0) key-- }
        else if (action === "right") { if (last ? key < n + 2 : key % cols < cols - 1 && key < n - 1) key++ }
        else if (action === "down") { if (!last) key = key + cols < n ? key + cols : n + Math.min(2, Math.floor((key % cols) / 5)) }
        else if (action === "up") { if (last) key = Math.min(n - 1, (rows - 1) * cols + (key - n) * 5 + 2); else if (key >= cols) key -= cols }
        return true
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
        width: Math.min(parent.width - TvStyle.px(192), TvStyle.px(1180))
        height: column.implicitHeight + TvStyle.px(110)
        y: parent.height - height * root.shown + TvStyle.px(TvStyle.radius * 2)
        radius: TvStyle.px(TvStyle.radius * 2)
        color: TvStyle.note
        MouseArea { anchors.fill: parent }
        Column {
            id: column
            x: TvStyle.px(48)
            y: TvStyle.px(40)
            width: parent.width - TvStyle.px(96)
            spacing: TvStyle.px(20)
            Text { text: root.title; color: TvStyle.ink; font.family: TvStyle.font; font.pixelSize: TvStyle.px(36); font.weight: Font.ExtraBold }
            SoftRect {
                width: parent.width
                height: TvStyle.px(80)
                radius: TvStyle.px(TvStyle.radius)
                color: TvStyle.sheet
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    x: TvStyle.px(28)
                    width: parent.width - TvStyle.px(56)
                    text: root.text || qsTr("Write one…")
                    color: root.text ? TvStyle.ink : TvStyle.quiet
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(34)
                    font.weight: root.text ? Font.Bold : Font.Normal
                    elide: Text.ElideLeft
                }
            }
            Grid {
                id: letters
                columns: root.cols
                spacing: TvStyle.px(10)
                Repeater {
                    model: root.keys
                    delegate: Key { width: (column.width - letters.spacing * (root.cols - 1)) / root.cols; label: modelData; at: index }
                }
            }
            Row {
                spacing: TvStyle.px(10)
                Repeater {
                    model: root.wide
                    delegate: Key { width: (column.width - TvStyle.px(20)) / 3; label: modelData; at: root.keys.length + index }
                }
            }
        }
    }
    component Key: SoftRect {
        id: one
        required property var modelData
        required property int index
        property string label: ""
        property int at: 0
        readonly property bool focused: root.key === at
        height: TvStyle.px(62)
        radius: TvStyle.px(16)
        color: focused ? TvStyle.ink : TvStyle.raised
        Text {
            anchors.centerIn: parent
            text: one.label
            color: one.focused ? TvStyle.ground : TvStyle.ink
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(26)
            font.weight: Font.Bold
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.key = one.at; root.press(one.at) } }
    }
}
