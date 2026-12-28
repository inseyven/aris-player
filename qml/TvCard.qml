// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: a picture with its name under it (wide: a frame of a video,
// else a poster or a cover), laid a little askew like the desktop's notes;
// the focused one straightens, grows, lifts its shadow and is ringed.
// Two cards of their own: a catalog's "See all" and a row's "Back to the start".
import QtQuick
import VISIV.Core

Item {
    id: root
    property var item: ({})
    property int slot: 0
    // "wide" 16:9, "poster" 2:3, "square" 1:1, "logo" 1:1 (a channel's
    // logo, whole, on a card)
    property string shape: "wide"
    readonly property bool logo: shape === "logo"
    property bool focused: false
    signal clicked()
    readonly property bool special: !!(item && (item.more || item.toStart))
    readonly property real artW: shape === "wide" ? TvStyle.px(300) : TvStyle.px(188)
    readonly property real artH: shape === "wide" ? TvStyle.px(169) : shape === "poster" ? TvStyle.px(282) : TvStyle.px(188)
    // the scenes the wide placeholders draw, in turn (ARIS's own)
    readonly property var scenes: [["#1C2340", "#F2CF73", "#2D3A5E"], ["#33295A", "#FFD7A1", "#3A2F5E"],
                                   ["#2E2350", "#E9B872", "#8C6FD6"], ["#1E2A44", "#F2CF73", "#E5745B"],
                                   ["#CFE9DF", "#F2CF73", "#2F7E66"]]
    readonly property var scene: scenes[slot % scenes.length]
    readonly property var tape: Theme.cycleNote(slot + 1)
    readonly property string picture: (item && item.picture) || ""
    // a wide one is a note, as Continue Watching's on the desktop: its
    // picture in a window of the printed paper, its name on the paper
    // (the picture alone, straight, its name under it)
    readonly property real pad: TvStyle.px(12)
    readonly property real picH: Math.round((artW - 2 * pad) * 9 / 16)
    readonly property real noteH: pad + picH + TvStyle.px(item && item.sub ? 82 : 56)
    readonly property var sec: Theme.cycleNote(slot)
    // (not out yet: an episode of a season still coming)
    readonly property bool upcoming: !!(item && item.upcoming)
    width: artW
    height: artH + TvStyle.px(item && item.sub ? 84 : 54)
    z: focused ? 2 : 1
    Accessible.role: Accessible.Button
    Accessible.name: (item && item.title) || ""

    Item {
        id: lift
        width: root.artW
        height: root.height
        transformOrigin: Item.Top
        // askew at rest (the desktop's "Notes a little askew"), straight when chosen
        rotation: root.focused || 0
        scale: root.focused ? (1.05) : 1
        Behavior on rotation { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

        Shade {
            target: art
            cornerRadius: art.radius
            strength: root.focused ? 0.5 : 0.22
            spread: root.focused ? TvStyle.px(34) : TvStyle.px(14)
            offsetY: root.focused ? TvStyle.px(20) : TvStyle.px(9)
            Behavior on strength { NumberAnimation { duration: 220 } }
        }
        SoftRect {
            id: art
            x: 0
            y: 0
            width: root.artW
            height: root.artH
            radius: TvStyle.px(TvStyle.radius - (6))
            opacity: root.upcoming ? 0.5 : 1
            antialiasing: true
            color: root.special ? TvStyle.raised : root.shape === "wide" ? root.scene[0] : Theme.tile
            clip: root.shape === "wide"

            // without a picture: a wide one draws a scene, a poster its glyph (as on the desktop)
            ArtFill {
                anchors.fill: parent
                visible: root.shape === "wide" && !root.special
                source: root.shape === "wide" ? root.picture : ""
                base: root.scene[0]; light: root.scene[1]; low: root.scene[2]
                layer.enabled: visible && width > 0
                layer.effect: ShaderEffect {
                    readonly property size size: Qt.size(art.width, art.height)
                    readonly property real radius: Theme.corner(art.radius)
                    readonly property real exponent: Theme.cornerSmoothness
                    readonly property real inset: 0
                    fragmentShader: "qrc:/qt/qml/VISIV/shaders/squircleclip.frag.qsb"
                }
            }
            IconLabel {
                anchors.centerIn: parent
                visible: root.shape !== "wide" && !root.special && cover.status !== Image.Ready && !initials.visible
                text: root.item && root.item.kind === "work" ? Icons.bookmark : root.item && root.item.kind === "album" ? Icons.album_cover : (root.item && root.item.kind === "show") || (root.item && root.item.m && (root.item.m.type === "series" || root.item.m.type === "tv")) ? Icons.tv : Icons.topbar_video
                font.pixelSize: parent.width * 0.26
                color: Theme.alpha(TvStyle.ink, 0.4)
            }
            // a channel without its logo: its name's first letters
            Label {
                id: initials
                anchors.centerIn: parent
                visible: root.logo && !root.special && cover.status !== Image.Ready && text.length > 0
                text: ((root.item && root.item.title) || "").split(/[\s\-_.,:]+/).filter(w => w.length > 0).slice(0, 2)
                          .map(w => w.charAt(0).toUpperCase()).join("")
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: parent.width * 0.3
                color: Theme.alpha(root.tape.deep, 0.9)
            }
            RoundedImage {
                id: cover
                anchors.fill: parent
                // (a logo whole, with room around it)
                anchors.margins: root.logo ? parent.width * 0.14 : 0
                visible: root.shape !== "wide" && !root.special && status === Image.Ready
                radius: root.logo ? 0 : art.radius
                decodeSize: Qt.size(512, 768)
                inset: lift.rotation !== 0 ? 1 : 0
                source: root.shape !== "wide" && !root.special ? root.picture : ""
                fillMode: root.logo ? Image.PreserveAspectFit : Image.PreserveAspectCrop
            }
            // chosen: a little light falls across it
            Rectangle {
                anchors.fill: parent
                radius: art.radius
                opacity: root.focused ? 0.12 : 0
                Behavior on opacity { NumberAnimation { duration: 220 } }
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: "white" }
                }
            }
            // how far it was watched
            Rectangle {
                visible: !!root.item && root.item.progress > 0
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                height: TvStyle.px(7)
                width: parent.width * Math.min(1, (root.item && root.item.progress) || 0)
                color: (Theme.sober ? "#F2CF73" : TvStyle.primary)
            }
            // See all / Back to the start
            Column {
                visible: root.special
                anchors.centerIn: parent
                spacing: TvStyle.px(10)
                IconLabel {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.item && root.item.toStart ? Icons.ic_fluent_chevron_left_24 : Icons.grid
                    color: TvStyle.ink
                    font.pixelSize: TvStyle.px(46)
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: art.width - TvStyle.px(24)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: root.item && root.item.toStart ? qsTr("Back to the start") : (root.item && root.item.label) || qsTr("See all")
                    color: TvStyle.ink
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(25)
                    font.weight: Font.ExtraBold
                }
            }
        }
        // new this week: taped down, as on the desktop
        SoftRect {
            visible: !!(root.item && root.item.fresh) && Theme.stickers && !tape.visible
            x: art.width / 2 - width / 2 + TvStyle.px([-2, 4, 0, -5][root.slot % 4])
            y: -TvStyle.px(10)
            width: Math.max(TvStyle.px(64), newLabel.implicitWidth + TvStyle.px(22))
            height: TvStyle.px(24)
            radius: TvStyle.px(4)
            rotation: [-4, 3, -2, 4][root.slot % 4]
            antialiasing: true
            color: Theme.alpha(root.tape.fill, 0.92)
            Text {
                id: newLabel
                anchors.centerIn: parent
                text: qsTr("NEW")
                color: root.tape.onFill
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(13)
                font.weight: Font.ExtraBold
                font.letterSpacing: TvStyle.px(1.2)
            }
        }
        // (a photograph, taped; its tape may say when)
        TvTape {
            id: tape
            visible: !root.special && text.length > 0
            place: root.slot
            text: (root.item && root.item.tape) || (root.item && root.item.fresh ? qsTr("NEW") : "")
            x: root.artW - width - TvStyle.px(14)
        }
        // not out yet: when it comes
        Rectangle {
            visible: root.upcoming
            x: art.x + TvStyle.px(10)
            y: art.y + TvStyle.px(10)
            height: TvStyle.px(30)
            width: soon.implicitWidth + TvStyle.px(24)
            radius: height / 2
            color: TvStyle.ground
            Text {
                id: soon
                anchors.centerIn: parent
                text: (root.item && root.item.soon) || ""
                color: TvStyle.ink
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(17)
                font.weight: Font.ExtraBold
            }
        }
        SoftRect {
            anchors.fill: art
            anchors.margins: -TvStyle.px(9)
            radius: (art.radius) + TvStyle.px(9)
            color: "transparent"
            border.width: TvStyle.px(4)
            border.color: TvStyle.ink
            opacity: root.focused ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }
        Text {
            id: title
            x: 0
            y: root.artH + TvStyle.px(15)
            width: root.artW - (0)
            visible: !root.special
            text: (root.item && root.item.title) || ""
            color: TvStyle.ink
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(23)
            font.weight: Font.Bold
            elide: Text.ElideRight
        }
        Text {
            x: title.x
            y: title.y + title.height + TvStyle.px(2)
            width: title.width
            visible: text.length > 0 && !root.special
            text: (root.item && root.item.sub) || ""
            color: TvStyle.soft
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(20)
            elide: Text.ElideRight
        }
    }
    // (the mouse: pointing chooses, as the controller would; clicking opens)
    signal pointed()
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (Gamepad.pointer) root.pointed()
        onPositionChanged: if (Gamepad.pointer && !root.focused) root.pointed()
        onClicked: root.clicked()
    }
}
