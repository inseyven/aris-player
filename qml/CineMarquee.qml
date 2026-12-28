// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a cinema's marquee for what an add-on features — a frame of bulbs
// that take turns to glow, its name in the sign's black letters on cream
// strips, its times and versions on smaller ones, a line about it, what to do
// and its poster; one at a time when it features several
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root
    // [{title, badge, tags, description, image, action, buttons: [{title, action}]}]
    property var items: []
    // over its name ("" none: its first item's badge)
    property string kicker: ""
    signal activated(var item, var action)

    property int current: 0
    readonly property var item: items.length > 0 ? items[Math.min(current, items.length - 1)] : null
    readonly property bool roomy: width >= Theme.dp(720)
    implicitHeight: panel.implicitHeight + 2 * Theme.dp(22)

    // one after another, unless the pointer rests on it
    HoverHandler { id: hover }
    Timer {
        interval: 9000
        repeat: true
        running: root.items.length > 1 && !hover.hovered && root.visible
        onTriggered: root.current = (root.current + 1) % root.items.length
    }

    // the bulbs along the frame (two sets: they take turns)
    readonly property real bulbStep: Theme.dp(22)
    readonly property var bulbs: {
        const out = []
        const cols = Math.max(2, Math.floor(width / bulbStep)), rows = Math.max(2, Math.floor(height / bulbStep))
        const dx = width / cols, dy = height / rows
        for (let i = 0; i < cols; ++i)
            out.push({ x: (i + 0.5) * dx, y: dy / 2, set: i % 2 }, { x: (i + 0.5) * dx, y: height - dy / 2, set: (i + rows - 1) % 2 })
        for (let j = 1; j < rows - 1; ++j)
            out.push({ x: dx / 2, y: (j + 0.5) * dy, set: j % 2 }, { x: width - dx / 2, y: (j + 0.5) * dy, set: (j + cols - 1) % 2 })
        return out
    }
    component Bulb: Item {
        property bool bright: true
        width: Theme.dp(12)
        height: width
        opacity: bright ? 1 : 0.5
        Behavior on opacity { NumberAnimation { duration: 500 } }
        Rectangle { anchors.centerIn: parent; width: parent.width; height: width; radius: width / 2; color: Qt.rgba(1, 0.84, 0.47, 0.22) }
        Rectangle { anchors.centerIn: parent; width: parent.width * 0.72; height: width; radius: width / 2; color: Qt.rgba(1, 0.84, 0.47, 0.4) }
        Rectangle { anchors.centerIn: parent; width: parent.width * 0.56; height: width; radius: width / 2; color: "#FFE3A0" }
    }

    // the sign's letters on a cream strip
    component Letters: Rectangle {
        id: strip
        property string text: ""
        property real size: Theme.dp(22)
        property real most: Theme.dp(400)
        property bool lit: false
        implicitWidth: Math.min(most, letters.implicitWidth + 2 * size * 0.55)
        implicitHeight: Math.round(size * 1.32)
        radius: Theme.dp(3)
        color: lit ? "#FFD9A0" : "#F6EFDC"
        // (light from above, its foot in shade)
        Rectangle { width: parent.width; height: Theme.dp(2); radius: parent.radius; color: Qt.rgba(1, 1, 1, 0.7) }
        Rectangle { y: parent.height - height; width: parent.width; height: Theme.dp(3); radius: parent.radius; color: strip.lit ? "#E9BE7E" : "#D9CFB4" }
        Label {
            id: letters
            anchors.centerIn: parent
            anchors.verticalCenterOffset: strip.size * 0.03
            width: Math.min(implicitWidth, strip.most - 2 * strip.size * 0.55)
            text: strip.text.toUpperCase()
            elide: Text.ElideNone
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Math.round(strip.size * 0.45)
            font.family: Theme.cineFamily
            font.weight: Font.DemiBold
            font.pixelSize: strip.size
            font.letterSpacing: strip.size * 0.12
            color: "#1B1622"
        }
    }

    Shade {
        target: frame
        cornerRadius: Theme.dp(28)
        strength: 0.3
        spread: Theme.dp(22)
        offsetY: Theme.dp(16)
    }
    Rectangle {
        id: frame
        anchors.fill: parent
        radius: Theme.dp(28)
        color: "#1A1422"
        clip: true
        // (the bulbs take turns, slowly)
        property bool turn: false
        Timer {
            interval: 1100
            repeat: true
            running: root.visible
            onTriggered: frame.turn = !frame.turn
        }
        Repeater {
            model: root.bulbs
            delegate: Bulb {
                required property var modelData
                x: modelData.x - width / 2
                y: modelData.y - height / 2
                bright: (modelData.set === 1) === frame.turn
            }
        }
    }

    Rectangle {
        id: panel
        anchors.fill: parent
        anchors.margins: Theme.dp(22)
        radius: Theme.dp(14)
        color: "#120E19"
        implicitHeight: Math.max(sign.implicitHeight, root.roomy ? poster.implicitHeight : 0) + 2 * Theme.dp(26)

        ColumnLayout {
            id: sign
            x: Theme.dp(30)
            y: Theme.dp(26)
            width: parent.width - x - Theme.dp(30) - (root.roomy ? poster.width + Theme.dp(30) : 0)
            spacing: Theme.dp(10)
            // its kicker, a red light by it
            RowLayout {
                visible: kickerLabel.text.length > 0
                spacing: Theme.dp(10)
                Rectangle {
                    Layout.preferredWidth: Theme.dp(10)
                    Layout.preferredHeight: Theme.dp(10)
                    radius: width / 2
                    color: "#FF8A6B"
                    Rectangle { anchors.centerIn: parent; width: Theme.dp(20); height: width; radius: width / 2; color: Qt.rgba(1, 0.54, 0.42, 0.25) }
                }
                Label {
                    id: kickerLabel
                    text: ((root.item && root.item.badge) || root.kicker).toUpperCase()
                    font.pixelSize: Theme.dp(12)
                    font.weight: Font.ExtraBold
                    font.letterSpacing: Theme.dp(1.6)
                    color: "#FFD9A0"
                }
            }
            Letters {
                text: root.item ? root.item.title : ""
                size: Theme.dp(root.width >= Theme.dp(1000) ? 58 : 44)
                most: sign.width
            }
            Flow {
                visible: tags.count > 0
                Layout.fillWidth: true
                spacing: Theme.dp(10)
                Repeater {
                    id: tags
                    model: root.item ? (root.item.tags || []) : []
                    delegate: Letters {
                        required property string modelData
                        required property int index
                        text: modelData
                        size: Theme.dp(20)
                        most: sign.width
                        lit: index % 2 === 1
                    }
                }
            }
            Label {
                visible: text.length > 0
                Layout.fillWidth: true
                Layout.maximumWidth: Theme.dp(560)
                Layout.topMargin: Theme.dp(6)
                text: root.item ? (root.item.description || root.item.subtitle || "") : ""
                wrapMode: Text.Wrap
                maximumLineCount: 4
                lineHeight: 1.2
                font.pixelSize: Theme.dp(15)
                color: "#D9D0E8"
            }
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(6)
                spacing: Theme.dp(10)
                visible: children.length > 1
                // what it does itself, then its own buttons
                Repeater {
                    model: {
                        const it = root.item
                        if (!it)
                            return []
                        const out = []
                        const a = it.action || {}
                        if (a.kind === "play")
                            out.push({ title: qsTr("Watch Now"), action: a, play: true })
                        else if (a.kind === "open")
                            out.push({ title: qsTr("Details"), action: a, play: false })
                        for (const b of (it.buttons || []))
                            out.push({ title: b.title, action: b.action, play: false })
                        return out
                    }
                    delegate: T.AbstractButton {
                        id: button
                        required property var modelData
                        required property int index
                        readonly property bool primary: index === 0
                        implicitWidth: buttonRow.implicitWidth + Theme.dp(44)
                        implicitHeight: Theme.dp(46)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        onClicked: root.activated(root.item, modelData.action)
                        background: Rectangle {
                            radius: height / 2
                            color: button.primary ? (button.hovered ? "#FFFFFF" : "#F3EDFA") : (button.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent")
                            border.width: button.primary ? 0 : Theme.dp(1.5)
                            border.color: Qt.rgba(243 / 255, 237 / 255, 250 / 255, 0.35)
                            scale: button.pressed ? 0.97 : 1
                        }
                        contentItem: Item {
                            Row {
                                id: buttonRow
                                anchors.centerIn: parent
                                spacing: Theme.dp(8)
                                IconLabel {
                                    visible: button.modelData.play
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Icons.play_filled
                                    font.pixelSize: Theme.dp(14)
                                    color: "#1B1622"
                                }
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: button.modelData.title
                                    font.pixelSize: Theme.dp(15)
                                    font.weight: button.primary ? Font.ExtraBold : Font.Bold
                                    color: button.primary ? "#1B1622" : "#F3EDFA"
                                }
                            }
                        }
                    }
                }
            }
            // one at a time: which
            Row {
                visible: root.items.length > 1
                Layout.topMargin: Theme.dp(8)
                spacing: Theme.dp(8)
                Repeater {
                    model: root.items.length
                    delegate: T.AbstractButton {
                        required property int index
                        width: Theme.dp(index === root.current ? 26 : 10)
                        height: Theme.dp(10)
                        Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                        focusPolicy: Qt.TabFocus
                        Accessible.name: (root.items[index] || {}).title || ""
                        onClicked: root.current = index
                        background: Rectangle { radius: height / 2; color: index === root.current ? "#FFD9A0" : Qt.rgba(1, 0.85, 0.63, 0.3) }
                    }
                }
            }
        }

        CinePoster {
            id: poster
            visible: root.roomy
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(34)
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.dp(190)
            caption: false
            place: 1
            title: root.item ? root.item.title : ""
            image: root.item ? (root.item.image || "") : ""
            tagline: root.item ? (root.item.tagline || "") : ""
            credits: root.item ? (root.item.credits || "") : ""
            onClicked: if (root.item) root.activated(root.item, root.item.action)
        }
    }
}
