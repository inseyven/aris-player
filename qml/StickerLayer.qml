// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the stickers the user has put on a page. They go with it as it
// scrolls and take no click; while the sheet of stickers is out
// (Theme.sticking) they are moved, turned, made larger and taken off.
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root
    // the page's name ("home", "show|…"): each keeps its own
    property string page: ""
    property Item content: parent
    property int chosen: -1
    readonly property var all: { try { return JSON.parse(Settings.placedStickers || "[]") } catch (e) { return [] } }
    // [{ i: its place in the list, n: name, x: 0..1 of the page's width, y, s: size, r: turned }]
    readonly property var here: all.map((s, i) => Object.assign({ i: i }, s)).filter(s => s.p === page)
    z: 60
    width: content ? content.width : 0
    height: content ? content.height : 0
    visible: !Theme.sober
    onPageChanged: chosen = -1

    function save(list) { Settings.placedStickers = JSON.stringify(list) }
    function change(i, what) {
        const list = all.slice()
        if (!list[i])
            return
        list[i] = Object.assign({}, list[i], what)
        save(list)
    }
    function drop(i) { chosen = -1; const list = all.slice(); list.splice(i, 1); save(list) }
    // a new one, its middle at a point of this layer
    function put(name, px, py) {
        const size = 92
        const list = all.concat([{ p: page, n: name, x: +(px / Math.max(1, width)).toFixed(4), y: Math.round(py / Theme.scale), s: size, r: [-9, 6, -4, 10, 3][all.length % 5] }])
        save(list)
        chosen = list.length - 1
    }

    // (with the sheet out, the page under them rests)
    MouseArea {
        anchors.fill: parent
        enabled: Theme.sticking
        visible: enabled
        hoverEnabled: true
        onClicked: root.chosen = -1
    }

    Repeater {
        model: root.here
        delegate: Item {
            id: one
            required property var modelData
            readonly property bool picked: Theme.sticking && root.chosen === modelData.i
            readonly property real size: Theme.dp(modelData.s)
            // (while it is dragged, where the pointer has it)
            property real dx: 0
            property real dy: 0
            x: modelData.x * root.width - size / 2 + dx
            y: Theme.dp(modelData.y) - size / 2 + dy
            z: picked ? 2 : 1
            width: size
            height: size
            Image {
                id: art
                anchors.fill: parent
                source: "qrc:/stickers/" + one.modelData.n + ".png"
                sourceSize: Qt.size(256, 256)
                rotation: one.modelData.r
                smooth: true
                mipmap: true
                asynchronous: true
                scale: drag.active ? 1.08 : 1
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
                Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
            }
            HoverHandler { enabled: Theme.sticking; cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
            TapHandler { enabled: Theme.sticking; gesturePolicy: TapHandler.WithinBounds; onTapped: root.chosen = one.modelData.i }
            DragHandler {
                id: drag
                enabled: Theme.sticking
                target: null
                onActiveChanged: {
                    if (active) {
                        root.chosen = one.modelData.i
                        return
                    }
                    const nx = (one.x + one.size / 2) / Math.max(1, root.width), ny = (one.y + one.size / 2) / Theme.scale
                    one.dx = 0
                    one.dy = 0
                    root.change(one.modelData.i, { x: +Math.max(0.01, Math.min(0.99, nx)).toFixed(4), y: Math.max(8, Math.round(ny)) })
                }
                onActiveTranslationChanged: { one.dx = activeTranslation.x; one.dy = activeTranslation.y }
            }
            // what can be done with the one chosen
            SoftRect {
                visible: one.picked && !drag.active
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.bottom
                anchors.topMargin: Theme.dp(4)
                width: tools.width + Theme.dp(8)
                height: Theme.dp(38)
                radius: Theme.dp(14)
                color: Theme.ink
                Row {
                    id: tools
                    anchors.centerIn: parent
                    Repeater {
                        model: [ { g: "turn", t: qsTr("Turn it") }, { g: "smaller", t: qsTr("Smaller") }, { g: "larger", t: qsTr("Larger") }, { g: "off", t: qsTr("Take it off") } ]
                        delegate: T.AbstractButton {
                            id: tool
                            required property var modelData
                            width: Theme.dp(32)
                            height: Theme.dp(32)
                            hoverEnabled: true
                            Accessible.name: modelData.t
                            background: SoftRect { radius: Theme.dp(11); color: Theme.alpha(Theme.paper, tool.hovered ? 0.2 : 0) }
                            contentItem: Item { Glyph { anchors.centerIn: parent; name: tool.modelData.g; size: Theme.dp(18); color: Theme.paper } }
                            Tip { text: tool.modelData.t; visible: tool.hovered; delay: 300 }
                            onClicked: {
                                const s = one.modelData, k = modelData.g
                                if (k === "off") root.drop(s.i)
                                else root.change(s.i, k === "turn" ? { r: s.r >= 24 ? -24 : s.r + 8 } : { s: Math.max(48, Math.min(220, s.s + (k === "larger" ? 16 : -16))) })
                            }
                        }
                    }
                }
            }
        }
    }
}
