// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: the music that plays, for the controller: its cover big in
// the room its colors light, the buttons in a row, what comes next below.
// B closes it (the music stops) and goes back to Home.
import QtQuick
import VISIV.Core

Item {
    id: root
    anchors.fill: parent
    signal closed()

    // the buttons, left to right
    readonly property var buttons: [
        { key: "shuffle", glyph: Icons.shuffle, name: qsTr("Shuffle"), on: Player.shuffle, size: 80 },
        { key: "prev", glyph: Icons.previous, name: qsTr("Previous"), size: 80 },
        { key: "play", glyph: Player.paused ? Icons.play_filled : Icons.pause_filled, name: Player.paused ? qsTr("Play") : qsTr("Pause"), size: 108 },
        { key: "next", glyph: Icons.next, name: qsTr("Next"), size: 80 },
        { key: "repeat", glyph: Player.repeatMode === 2 ? Icons.repeat_one : Icons.repeat_all, name: qsTr("Repeat"), on: Player.repeatMode > 0, size: 80 }
    ]
    property int at: 2
    // (what the library knows of it: the album's cover, the artist)
    readonly property var info: Player.url.toString().startsWith("file:") ? (Library.info(Player.url) || ({})) : ({})
    readonly property string coverSource: Player.hasCover ? Player.cover : Theme.thumbnail(Player.url)
    readonly property string artistName: Player.artist || info.artist || ""
    readonly property string albumName: Player.album || info.album || ""
    // 0 the buttons, 1 what comes next
    property int row: 0
    onVisibleChanged: if (visible) { at = 2; row = 0 }

    // what comes after this one
    readonly property var upNext: {
        const q = Player.queue || []
        const out = []
        for (let i = Player.queuePosition + 1; i < q.length && out.length < 30; ++i) {
            const info = Library.info(q[i].url) || {}
            out.push({ kind: "track", index: i, title: info.title || q[i].title || "", sub: info.artist || "",
                       picture: q[i].image || Theme.thumbnail(q[i].url) })
        }
        return out
    }

    function press(key) {
        switch (key) {
        case "shuffle": Player.setShuffle(!Player.shuffle); break
        case "prev": Player.previous(); break
        case "play": Player.togglePause(); break
        case "next": Player.next(); break
        case "repeat": Player.setRepeatMode((Player.repeatMode + 1) % 3); break
        case "close": close(); break
        }
    }
    function close() {
        Player.stop()
        root.closed()
    }
    function handle(a) {
        switch (a) {
        case "back": close(); return true
        case "play": Player.togglePause(); return true
        case "prev": Player.previous(); return true
        case "next": Player.next(); return true
        case "pageUp": case "pageDown": Player.seekRelative(a === "pageUp" ? -10 : 10); return true
        case "up": row = 0; return true
        case "down": if (upNext.length > 0) row = 1; return true
        }
        if (row === 1) {
            if (a === "left") queue.move(-1)
            else if (a === "right") queue.move(1)
            else if (a === "accept" && queue.current) Player.playIndex(queue.current.index)
            return true
        }
        if (a === "left") at = Math.max(0, at - 1)
        else if (a === "right") at = Math.min(buttons.length, at + 1)
        else if (a === "accept") press(at < buttons.length ? buttons[at].key : "close")
        return true
    }
    function fmt(s) {
        s = Math.max(0, Math.floor(s))
        return Math.floor(s / 60) + ":" + (s % 60 < 10 ? "0" : "") + (s % 60)
    }

    // the room, lit by the cover; the grid over it, faint
    Rectangle { anchors.fill: parent; color: "#141020" }
    RoomGlow {
        anchors.fill: parent
        cover: root.coverSource
    }
    GlassPane {
        anchors.fill: parent
        color: "transparent"
        patternKind: Theme.sober ? 0 : Theme.chosenPattern
        patternColor: "#FFFFFF"
        patternStrength: 0.06
        cellSize: TvStyle.px(32)
    }
    MouseArea { anchors.fill: parent; hoverEnabled: true }

    // the cover, as a print on the table
    Item {
        id: coverBox
        x: TvStyle.px(120)
        y: TvStyle.px(96)
        width: TvStyle.px(460)
        height: width
        rotation: Theme.tilt(-1.5)
        Shade {
            target: coverArt
            cornerRadius: TvStyle.px(TvStyle.radius)
            color: "#000000"
            strength: 0.55
            spread: TvStyle.px(40)
            offsetY: TvStyle.px(24)
        }
        SoftRect {
            id: coverArt
            anchors.fill: parent
            radius: TvStyle.px(TvStyle.radius)
            color: Theme.section("music").fill
            IconLabel {
                anchors.centerIn: parent
                visible: coverImage.status !== Image.Ready
                text: Icons.album_cover
                font.pixelSize: parent.width * 0.3
                color: Theme.section("music").onFill
            }
            RoundedImage {
                id: coverImage
                anchors.fill: parent
                visible: status === Image.Ready
                radius: parent.radius
                source: root.coverSource
                decodeSize: Qt.size(1024, 1024)
                fillMode: Image.PreserveAspectCrop
            }
        }
    }

    Column {
        x: coverBox.x + coverBox.width + TvStyle.px(90)
        y: TvStyle.px(150)
        width: root.width - x - TvStyle.px(120)
        spacing: TvStyle.px(14)
        Text {
            text: (root.albumName ? qsTr("From %1").arg(root.albumName) : qsTr("Now playing")).toUpperCase()
            width: parent.width
            elide: Text.ElideRight
            color: "#D6CCE6"
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(20)
            font.weight: Font.Bold
            font.letterSpacing: TvStyle.px(3)
        }
        Text {
            width: parent.width
            text: Player.title
            color: "#FBF8F3"
            font.family: Theme.displayFamily
            font.pixelSize: TvStyle.px(66)
            font.weight: Font.ExtraBold
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            lineHeight: 0.95
        }
        Text {
            width: parent.width
            text: root.artistName
            color: "#D6CCE6"
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(32)
            elide: Text.ElideRight
        }
        Item { width: 1; height: TvStyle.px(24) }
        // where it is
        Item {
            width: parent.width
            height: TvStyle.px(56)
            Rectangle {
                id: track
                width: parent.width
                height: TvStyle.px(10)
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.22)
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, Player.position))
                    height: parent.height
                    radius: parent.radius
                    color: "#FBF8F3"
                }
            }
            Text {
                y: track.height + TvStyle.px(12)
                text: root.fmt(Player.time)
                color: "#D6CCE6"
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(22)
                font.weight: Font.DemiBold
            }
            Text {
                anchors.right: parent.right
                y: track.height + TvStyle.px(12)
                text: Player.duration > 0 ? "−" + root.fmt(Player.duration - Player.time) : ""
                color: "#D6CCE6"
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(22)
                font.weight: Font.DemiBold
            }
        }
        Item { width: 1; height: TvStyle.px(10) }
        Row {
            spacing: TvStyle.px(26)
            Repeater {
                model: root.buttons
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool focused: root.row === 0 && root.at === index
                    anchors.verticalCenter: parent.verticalCenter
                    width: TvStyle.px(modelData.size)
                    height: width
                    radius: width / 2
                    color: focused ? "#FBF8F3" : modelData.on ? Qt.rgba(1, 1, 1, 0.3) : Qt.rgba(1, 1, 1, 0.14)
                    scale: focused ? 1.08 : 1
                    Behavior on scale { NumberAnimation { duration: 140 } }
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.name
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -TvStyle.px(9)
                        radius: width / 2
                        color: "transparent"
                        border.width: TvStyle.px(5)
                        border.color: "#FBF8F3"
                        visible: parent.focused
                    }
                    IconLabel {
                        anchors.centerIn: parent
                        text: modelData.glyph
                        color: parent.focused ? "#1C1830" : "#FBF8F3"
                        font.pixelSize: TvStyle.px(modelData.size * 0.4)
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: if (Gamepad.pointer) { root.row = 0; root.at = index }
                        onClicked: { root.row = 0; root.at = index; root.press(modelData.key) }
                    }
                }
            }
            Rectangle {
                readonly property bool focused: root.row === 0 && root.at === root.buttons.length
                anchors.verticalCenter: parent.verticalCenter
                height: TvStyle.px(76)
                width: closeRow.implicitWidth + TvStyle.px(52)
                radius: height / 2
                color: focused ? "#FBF8F3" : Qt.rgba(1, 1, 1, 0.14)
                scale: focused ? 1.05 : 1
                Behavior on scale { NumberAnimation { duration: 140 } }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -TvStyle.px(9)
                    radius: height / 2
                    color: "transparent"
                    border.width: TvStyle.px(5)
                    border.color: "#FBF8F3"
                    visible: parent.focused
                }
                Row {
                    id: closeRow
                    anchors.centerIn: parent
                    spacing: TvStyle.px(10)
                    IconLabel {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Icons.close
                        color: parent.parent.focused ? "#1C1830" : "#FBF8F3"
                        font.pixelSize: TvStyle.px(26)
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Close")
                        color: parent.parent.focused ? "#1C1830" : "#FBF8F3"
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(26)
                        font.weight: Font.Bold
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: if (Gamepad.pointer) { root.row = 0; root.at = root.buttons.length }
                    onClicked: root.close()
                }
            }
        }
    }

    // what comes next
    TvRow {
        id: queue
        visible: root.upNext.length > 0
        x: TvStyle.px(100)
        y: root.height - height - TvStyle.px(36)
        width: root.width - x
        title: qsTr("Up next")
        shape: "square"
        items: root.upNext
        focused: root.row === 1
        onActivated: (item) => Player.playIndex(item.index)
        onPointed: root.row = 1
    }

    // what the buttons do here
    Row {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: TvStyle.px(48)
        spacing: TvStyle.px(28)
        Repeater {
            model: [{ a: "prev", b: "next", t: qsTr("previous or next") }, { a: "back", t: qsTr("closes the music") }]
            delegate: Row {
                required property var modelData
                spacing: TvStyle.px(8)
                TvGlyph { anchors.verticalCenter: parent.verticalCenter; action: modelData.a; filled: false; ink: "#D6CCE6"; size: TvStyle.px(30) }
                TvGlyph { anchors.verticalCenter: parent.verticalCenter; visible: !!modelData.b; action: modelData.b || "accept"; filled: false; ink: "#D6CCE6"; size: TvStyle.px(30) }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: TvStyle.px(4)
                    text: modelData.t
                    color: "#D6CCE6"
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(21)
                    font.weight: Font.DemiBold
                }
            }
        }
    }
}
