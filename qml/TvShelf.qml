// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode, 2.0: a row of posters under its name. The one looked at opens
// to its wide picture, with what it is about under it; the others make room.
// Or the first ten of a catalog, each beside its number. (As TvRow: move(),
// current, goStart(), and it keeps where you were.)
import QtQuick
import VISIV.Core

Item {
    id: root
    property string title: ""
    property var items: []
    property bool focused: false
    property bool loading: false
    property bool ten: false
    property int startIndex: 0
    property int index: startIndex
    readonly property var current: items.length > 0 ? items[Math.min(index, items.length - 1)] : null
    signal activated(var item, int index)
    signal pointed()
    property bool byPointer: false

    readonly property real margin: TvStyle.px(80)
    readonly property real gap: TvStyle.px(24)
    readonly property real posterH: TvStyle.px(ten ? 262 : 324)
    readonly property real posterW: Math.round(posterH / 1.5)
    readonly property real wideW: Math.round(posterH * 16 / 9)
    // (the number stands in front of the poster's edge)
    readonly property real numberW: ten ? TvStyle.px(132) : 0
    readonly property real cell: posterW + numberW + (ten ? TvStyle.px(16) : gap)
    readonly property bool opens: !ten && focused && !!current && !current.more && !current.toStart
    readonly property real rest: heading.height + TvStyle.px(26) + posterH
    readonly property real told: TvStyle.px(ten ? 122 : 134)
    implicitHeight: rest + (focused && current && !current.more && !current.toStart ? told : 0)
    Behavior on implicitHeight { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    Accessible.role: Accessible.List
    Accessible.name: title

    function goStart() { byPointer = false; index = Math.min(startIndex, Math.max(0, items.length - 1)) }
    function move(d) {
        const i = index + d
        if (items.length === 0 || i < 0 || i >= items.length)
            return false
        byPointer = false
        index = i
        return true
    }
    onItemsChanged: if (items.length > 0 && index >= items.length) index = Math.max(0, items.length - 1)
    onStartIndexChanged: if (index === 0) index = startIndex

    function xOf(i) { return i * cell + (opens && i > index ? wideW - posterW : 0) }
    readonly property real curW: opens ? wideW : posterW + numberW
    // (the one before it stays in sight; the mouse moves nothing)
    property real scroll: 0
    function settle() {
        if (byPointer)
            return
        const x = index * cell, room = width - 2 * margin
        const least = x + curW + cell * 0.35 - room, most = Math.max(0, x - (index > 0 ? cell : 0))
        const end = Math.max(0, items.length * cell - gap + (opens ? wideW - posterW : 0) - room)
        scroll = Math.min(end, Math.max(least, Math.min(scroll, most)), most)
    }
    onIndexChanged: settle()
    onOpensChanged: settle()
    onWidthChanged: settle()

    TvFacts { id: facts; item: root.focused && root.current && !root.current.more && !root.current.toStart ? root.current : null }

    Text {
        id: heading
        x: root.margin
        text: root.title
        color: root.focused ? TvStyle.ink : TvStyle.soft
        font.family: Theme.displayFamily
        font.pixelSize: TvStyle.px(34)
        font.weight: Font.Bold
        font.letterSpacing: -0.02 * TvStyle.px(34)
        Behavior on color { ColorAnimation { duration: 200 } }
    }
    Item {
        id: lane
        x: root.margin - root.scroll
        y: heading.height + TvStyle.px(26)
        Behavior on x { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        Repeater {
            model: root.loading && root.items.length === 0 ? 9 : root.items.length
            delegate: Loader {
                id: slot
                required property int index
                readonly property bool placeholder: root.items.length === 0
                readonly property var item: placeholder ? ({}) : root.items[index] || ({})
                readonly property bool here: root.focused && !placeholder && root.index === index
                readonly property bool opened: here && root.opens
                x: root.xOf(index)
                z: here ? 2 : 1
                Behavior on x { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                active: Math.abs(index - root.index) < 14
                sourceComponent: one
            }
        }
    }
    Component {
        id: one
        Item {
            id: card
            readonly property var slot: parent
            readonly property var item: slot ? slot.item : ({})
            readonly property bool here: !!slot && slot.here
            readonly property bool opened: !!slot && slot.opened
            readonly property int at: slot ? slot.index : 0
            readonly property bool special: !!(item.more || item.toStart)
            width: root.numberW + face.width
            height: root.posterH
            opacity: slot && slot.placeholder ? 0.35 : 1
            // its number, cut out of paper
            Text {
                visible: root.ten && !card.special && !(slot && slot.placeholder)
                x: card.at === 9 ? -TvStyle.px(16) : 0
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -TvStyle.px(4)
                text: card.at + 1
                color: Theme.sober ? "#4A4C53" : Theme.cycleNote(card.at).fill
                font.family: Theme.displayFamily
                font.weight: Font.ExtraBold
                font.pixelSize: TvStyle.px(card.at === 9 ? 210 : 286)
                font.letterSpacing: -0.07 * TvStyle.px(card.at === 9 ? 210 : 286)
                style: Text.Raised
                styleColor: Qt.rgba(0.03, 0.02, 0.06, 0.45)
            }
            Shade {
                target: face
                cornerRadius: face.radius
                strength: card.here ? 0.55 : 0.3
                spread: TvStyle.px(card.here ? 34 : 18)
                offsetY: TvStyle.px(card.here ? 16 : 10)
            }
            Item {
                id: face
                readonly property real radius: TvStyle.px(20)
                x: root.numberW
                width: card.opened ? root.wideW : root.posterW
                height: root.posterH
                Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                SquircleClip {
                    anchors.fill: parent
                    radius: Theme.corner(face.radius)
                    smoothness: Theme.cornerSmoothness
                    Rectangle {
                        anchors.fill: parent
                        color: card.special ? TvStyle.raised : TvStyle.photo
                        // (with no poster: its name)
                        Text {
                            anchors.centerIn: parent
                            width: root.posterW - TvStyle.px(36)
                            visible: poster.status !== Image.Ready && !card.special && !card.opened
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            maximumLineCount: 5
                            elide: Text.ElideRight
                            text: card.item.title || ""
                            color: TvStyle.soft
                            font.family: Theme.displayFamily
                            font.weight: Font.Bold
                            font.pixelSize: TvStyle.px(26)
                        }
                        Column {
                            visible: card.special
                            anchors.centerIn: parent
                            width: root.posterW - TvStyle.px(30)
                            spacing: TvStyle.px(12)
                            IconLabel {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: card.item.toStart ? Icons.ic_fluent_chevron_left_24 : Icons.grid
                                color: TvStyle.ink
                                font.pixelSize: TvStyle.px(46)
                            }
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.Wrap
                                text: card.item.toStart ? qsTr("Back to the start") : card.item.label || qsTr("See all")
                                color: TvStyle.ink
                                font.family: TvStyle.font
                                font.pixelSize: TvStyle.px(25)
                                font.weight: Font.ExtraBold
                            }
                        }
                    }
                    Image {
                        id: poster
                        anchors.centerIn: parent
                        width: Math.max(root.posterW, parent.width)
                        height: Math.max(parent.height, width * (card.opened ? 0.6 : 1.4))
                        source: card.special ? "" : card.item.poster || card.item.picture || ""
                        sourceSize: Qt.size(Math.ceil(root.posterW * 1.4), 0)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        mipmap: true
                    }
                    Image {
                        id: scene
                        property string asked: ""
                        anchors.centerIn: parent
                        width: root.wideW
                        height: parent.height
                        source: asked
                        sourceSize: Qt.size(root.wideW, 0)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        mipmap: true
                        opacity: card.opened && status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 260 } }
                        Binding on asked {
                            when: card.opened && facts.wide !== ""
                            value: facts.wide
                            restoreMode: Binding.RestoreNone
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        opacity: card.opened ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 260 } }
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.rgba(0.07, 0.05, 0.12, 0.86) }
                            GradientStop { position: 0.6; color: Qt.rgba(0.07, 0.05, 0.12, 0.3) }
                            GradientStop { position: 1; color: Qt.rgba(0.07, 0.05, 0.12, 0.1) }
                        }
                    }
                    // the rest wait in a lower light
                    Rectangle {
                        anchors.fill: parent
                        color: TvStyle.sheet
                        opacity: root.focused && !card.here ? 0.22 : 0
                        Behavior on opacity { NumberAnimation { duration: 260 } }
                    }
                    Rectangle {
                        visible: (card.item.progress || 0) > 0
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: TvStyle.px(8)
                        color: Qt.rgba(0.04, 0.03, 0.07, 0.5)
                        Rectangle { width: parent.width * Math.min(1, card.item.progress || 0); height: parent.height; color: TvStyle.primary }
                    }
                }
                // open: its name (its own lettering when it has it), and play
                Item {
                    width: root.wideW
                    height: parent.height
                    opacity: card.opened && face.width > root.wideW * 0.8 ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 180 } }
                    Image {
                        id: lettering
                        x: TvStyle.px(28)
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: TvStyle.px(30)
                        width: root.wideW * 0.52
                        height: parent.height * 0.42
                        visible: status === Image.Ready
                        source: card.opened ? facts.logo : ""
                        sourceSize: Qt.size(800, 0)
                        fillMode: Image.PreserveAspectFit
                        horizontalAlignment: Image.AlignLeft
                        verticalAlignment: Image.AlignBottom
                        asynchronous: true
                        mipmap: true
                    }
                    Text {
                        visible: !lettering.visible
                        x: TvStyle.px(28)
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: TvStyle.px(26)
                        width: root.wideW - TvStyle.px(150)
                        text: card.item.title || ""
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        color: "#F6F1FC"
                        lineHeight: 0.96
                        font.family: Theme.displayFamily
                        font.weight: Font.ExtraBold
                        font.pixelSize: TvStyle.px(44)
                        font.letterSpacing: -0.02 * TvStyle.px(44)
                    }
                    SoftRect {
                        visible: !card.item.later
                        anchors { right: parent.right; bottom: parent.bottom; margins: TvStyle.px(26) }
                        width: TvStyle.px(68)
                        height: width
                        radius: TvStyle.px(24)
                        color: TvStyle.primary
                        IconLabel { anchors.centerIn: parent; text: Icons.play_filled; color: TvStyle.primaryInk; font.pixelSize: TvStyle.px(25) }
                    }
                }
                SoftRect {
                    anchors.fill: parent
                    anchors.margins: -TvStyle.px(9)
                    radius: face.radius + TvStyle.px(9)
                    color: "transparent"
                    border.width: TvStyle.px(5)
                    border.color: TvStyle.ink
                    opacity: card.here ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                }
                TvTape {
                    visible: text.length > 0
                    place: card.at
                    text: card.item.tape || (card.item.fresh ? qsTr("NEW") : "")
                    x: (root.posterW - width) / 2
                }
            }
            MouseArea {
                x: root.numberW
                width: face.width
                height: parent.height
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                function point() {
                    if (!Gamepad.pointer || card.here || !card.slot || card.slot.placeholder)
                        return
                    root.byPointer = true
                    root.index = card.at
                    root.pointed()
                }
                onEntered: point()
                onPositionChanged: point()
                onClicked: if (card.slot && !card.slot.placeholder) { root.index = card.at; root.activated(card.item, card.at) }
            }
        }
    }
    // what it is about, under it
    Item {
        id: words
        readonly property real want: root.margin - root.scroll + root.index * root.cell + root.numberW
        x: Math.max(root.margin, Math.min(want, root.width - root.margin - width))
        y: lane.y + root.posterH + TvStyle.px(24)
        width: Math.min(TvStyle.px(980), root.width - 2 * root.margin)
        height: root.told
        opacity: facts.item && root.focused ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        Behavior on x { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        Row {
            id: first
            spacing: TvStyle.px(14)
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, TvStyle.px(620))
                elide: Text.ElideRight
                text: root.ten || !(root.current && (root.current.kind === "episode")) ? facts.title : facts.sub
                color: TvStyle.ink
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(27)
                font.weight: Font.Bold
            }
            TvTag { star: true; text: facts.rating }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: facts.line || (facts.kind !== "episode" ? facts.sub : "")
                color: TvStyle.soft
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(22)
                font.weight: Font.DemiBold
            }
        }
        Text {
            y: first.height + TvStyle.px(8)
            width: Math.min(parent.width, TvStyle.px(960))
            text: facts.about
            color: Theme.mix(TvStyle.soft, TvStyle.ink, 0.5)
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            lineHeight: 1.2
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(23)
        }
    }
}
