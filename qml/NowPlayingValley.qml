// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the music, playing — out in the valley, by day or by night: the
// cover is a photograph with its record behind it, the song's words (or what
// comes next, or the song itself) beside it, and the hill at the window's
// foot is how far the song is, dragged to go along it. The sober style: a
// quiet ground and a straight edge.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window
import VISIV.Core

FocusScope {
    id: root
    // NowPlaying (what is known of the song, the signals)
    required property Item host
    readonly property bool flat: Theme.sober
    readonly property bool night: Theme.dark
    readonly property bool playing: Player.playing && visible && !!host.window && host.window.active
    readonly property bool tight: width < Theme.dp(980)
    readonly property bool tiny: width < Theme.dp(720)
    readonly property real side: tight ? Theme.dp(28) : Theme.dp(44)

    // ---- its colors ----
    readonly property var sec: Theme.section("music")
    readonly property color sky: flat ? sec.card : Theme.valleySky("music")
    readonly property color front: flat ? (night ? "#1F2023" : "#FFFFFF") : night ? Theme.mix(Theme.notePaper, sky, 0.3) : Theme.mix("#FFFEFA", sky, 0.14)
    readonly property color pale: flat ? (night ? "#33353A" : "#DEE1E5") : night ? Theme.mix(sec.deep, sky, 0.62) : Theme.mix(sky, "#FFFEFA", 0.35)
    readonly property color full: flat ? "#7D93AE" : night ? "#F3BE62" : Theme.mix(sec.candy || sec.fill, sec.deep, 0.12)
    readonly property color sun: night ? "#F7E3AE" : "#F2A24E"
    readonly property color ink: night ? Theme.cream : Theme.ink
    readonly property color soft: Theme.alpha(ink, 0.7)
    function hex(c) { return String(Theme.mix(c, c, 0)).slice(-6) }

    // what is beside the photograph: 0 the words, 1 what comes, 2 what played
    // before; the song itself when there is none of it
    property bool wantsQueue: false
    readonly property var upNext: Player.queue.filter((q) => q.index > Player.queuePosition)
    readonly property var before: Player.queue.filter((q) => q.index < Player.queuePosition).reverse()
    readonly property bool queued: Player.queue.length > 1
    readonly property string beside: Lyrics.found && !(wantsQueue && queued) ? "words" : queued && (wantsQueue || !Lyrics.found) ? "queue" : "song"

    // ---- the valley ----
    // how large its things are, and what they take over the foot (the words
    // end where they begin)
    readonly property real large: Math.max(0.8, Math.min(1.3, room / Theme.dp(460)))
    readonly property real things: flat ? 0 : Theme.dp(158) * large
    property size drawn: Qt.size(0, 0)
    function settle() { if (width > 0) drawn = Qt.size(Math.round(width * Screen.devicePixelRatio), Math.round((height - footHeight + Theme.dp(60)) * Screen.devicePixelRatio)) }
    onWidthChanged: drawn.width === 0 ? settle() : later.restart()
    onHeightChanged: drawn.width === 0 ? settle() : later.restart()
    Component.onCompleted: settle()
    Timer { id: later; interval: 160; onTriggered: root.settle() }

    Rectangle {
        anchors.fill: parent
        color: root.sky
        Behavior on color { ColorAnimation { duration: 320 } }
    }
    Image {
        anchors.right: parent.right
        y: root.height - root.footHeight + Theme.dp(60) - height
        width: root.drawn.width / Screen.devicePixelRatio
        height: root.drawn.height / Screen.devicePixelRatio
        // (larger than over a page: it is a place to be in)
        source: root.drawn.width === 0 ? ""
                : root.flat ? "image://valley/relief-" + (Theme.dark ? "2C2E33-34373D" : "E8EAED-DDE1E6")
                : Theme.valleyScene("music", root.tiny ? 0 : 100).replace("-" + Math.round(Theme.dp(100)) + "-", "-" + Math.round(Theme.dp(100) * root.large) + "-")
        sourceSize: root.drawn
        asynchronous: true
        retainWhileLoading: true
        opacity: status === Image.Ready || implicitWidth > 0 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 260 } }
        Accessible.ignored: true
    }

    // ---- the top: back, the window ----
    Item {
        id: top_
        width: parent.width
        height: Theme.dp(78)
        DragArea { anchors.fill: parent; window: root.host.window }
        // (soft paper under them, over the lights of a holiday)
        SoftRect {
            visible: !root.flat && Theme.festiveOn
            x: backButton.x
            y: backButton.y
            width: Theme.dp(42)
            height: width
            radius: Theme.dp(14)
            color: Theme.alpha(root.front, 0.86)
        }
        SoftRect {
            visible: !root.flat && Theme.festiveOn && buttons.visible
            x: buttons.x - Theme.dp(8)
            anchors.verticalCenter: parent.verticalCenter
            width: buttons.width + Theme.dp(16)
            height: Theme.dp(42)
            radius: Theme.dp(14)
            color: Theme.alpha(root.front, 0.86)
        }
        ToolButton {
            id: backButton
            // (after macOS's window buttons, in line with them)
            readonly property bool macLights: Platform.mac && root.host && root.host.window && root.host.window.lightsMiddle > 0
            x: macLights ? root.host.window.lightsEnd + Theme.dp(14) : Theme.dp(26)
            y: macLights ? Math.max(0, root.host.window.lightsMiddle - height / 2) : Theme.dp(20)
            size: Theme.dp(42)
            radius: Theme.dp(14)
            iconText: Icons.ic_fluent_chevron_left_24
            iconSize: Theme.dp(19)
            iconColor: root.ink
            hoverColor: Theme.alpha(root.ink, 0.1)
            description: qsTr("Close player")
            onClicked: root.host.closeRequested()
        }
        WindowButtons {
            id: buttons
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(20)
            anchors.verticalCenter: parent.verticalCenter
            window: root.host.window
            color: Theme.alpha(root.ink, 0.8)
            hoverColor: Theme.alpha(root.ink, 0.12)
            visible: !Platform.mac && root.host.window && root.host.window.visibility !== Window.FullScreen
        }
    }

    // ---- the photograph and its record ----
    readonly property real room: height - top_.height - footHeight
    readonly property bool alone: width < Theme.dp(640)
    readonly property real photo: Math.max(Theme.dp(120), Math.min(Theme.dp(460), room - Theme.dp(70), alone ? width * 0.6 : width * 0.31))
    readonly property real peek: photo * 0.36
    readonly property real gap: tight ? Theme.dp(40) : Theme.dp(84)
    readonly property real column: Math.max(Theme.dp(220), Math.min(Theme.dp(600), width - 2 * Theme.dp(tight ? 36 : 90) - photo - peek - gap))
    readonly property real groupX: alone ? (width - photo - peek) / 2 : Math.max(Theme.dp(32), (width - photo - peek - gap - column) / 2)

    Item {
        id: cover
        x: root.groupX
        y: top_.height + (root.room - height) / 2 - Theme.dp(6)
        width: root.photo
        height: root.photo + Theme.dp(34)

        // the record: it turns while the song plays
        Item {
            id: record
            width: root.photo * 0.9
            height: width
            x: root.photo + root.peek - width
            y: (parent.height - height) / 2
            Shade { target: disc; cornerRadius: disc.radius; strength: root.flat ? 0.1 : 0.3; spread: Theme.dp(22); offsetY: Theme.dp(12) }
            Rectangle {
                id: disc
                anchors.fill: parent
                radius: width / 2
                color: "#1E1A26"
                antialiasing: true
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        anchors.centerIn: parent
                        width: parent.width * (0.92 - index * 0.13)
                        height: width
                        radius: width / 2
                        color: "transparent"
                        border.width: Math.max(1, Theme.dp(1))
                        border.color: Qt.rgba(1, 1, 1, 0.07)
                    }
                }
            }
            Item {
                id: label
                anchors.centerIn: parent
                width: parent.width * 0.36
                height: width
                Rectangle { anchors.fill: parent; radius: width / 2; color: root.sec.fill; antialiasing: true }
                RoundedImage {
                    anchors.fill: parent
                    visible: Player.hasCover && status === Image.Ready
                    source: Player.hasCover ? Player.cover : ""
                    radius: width / 2
                }
                Rectangle { anchors.centerIn: parent; width: Theme.dp(9); height: width; radius: width / 2; color: "#1E1A26" }
                // (only while it is looked at)
                Timer {
                    interval: 40
                    repeat: true
                    running: root.playing && !root.flat
                    onTriggered: label.rotation = (label.rotation + 1.3) % 360
                }
            }
        }

        Item {
            anchors.fill: parent
            rotation: root.flat ? 0 : -1.8
            Shade { target: paper; cornerRadius: Theme.corner(Theme.dp(14)); strength: root.flat ? 0.12 : 0.34; spread: Theme.dp(30); offsetY: Theme.dp(root.flat ? 8 : 16) }
            SoftRect {
                id: paper
                anchors.fill: parent
                radius: Theme.dp(root.flat ? 10 : 14)
                color: root.flat ? root.front : "#FFFDF6"
            }
            SoftRect {
                x: Theme.dp(12)
                y: x
                width: parent.width - 2 * x
                height: width
                radius: Theme.dp(8)
                color: root.sec.soft
                IconLabel {
                    anchors.centerIn: parent
                    visible: !Player.hasCover
                    text: Icons.topbar_music
                    font.pixelSize: root.photo * 0.22
                    color: root.sec.deep
                }
            }
            RoundedImage {
                x: Theme.dp(12)
                y: x
                width: parent.width - 2 * x
                height: width
                visible: Player.hasCover
                source: Player.hasCover ? Player.cover : ""
                decodeSize: Qt.size(1024, 1024)
                radius: Theme.dp(8)
            }
            // (written on it: the record, and how it is kept)
            RowLayout {
                x: Theme.dp(18)
                width: parent.width - 2 * x
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.dp(9)
                spacing: Theme.dp(12)
                Label {
                    Layout.fillWidth: true
                    text: [Player.album, root.host.known.year > 0 ? String(root.host.known.year) : ""].filter(t => t).join(" · ")
                    font.pixelSize: Theme.dp(13)
                    elide: Text.ElideRight
                    color: root.flat ? root.soft : "#6B5F52"
                }
                Label {
                    text: root.host.formatLine
                    font.pixelSize: Theme.dp(11)
                    font.weight: Font.Bold
                    font.letterSpacing: Theme.dp(1)
                    color: root.flat ? root.soft : "#6B5F52"
                }
            }
            // the tape
            Rectangle {
                visible: !root.flat
                x: (parent.width - width) / 2
                y: -height * 0.5
                width: Theme.dp(92)
                height: Theme.dp(24)
                radius: Theme.dp(3)
                rotation: -2
                antialiasing: true
                color: Theme.alpha(root.sun, 0.92)
            }
        }
    }

    // ---- beside it ----
    Item {
        id: panel
        visible: !root.alone
        x: root.groupX + root.photo + root.peek + root.gap
        width: root.column
        y: top_.height
        height: root.room

        // the words: the one sung now large, and a click goes to it
        ListView {
            id: words
            visible: root.beside === "words"
            anchors.fill: parent
            anchors.topMargin: Theme.dp(10)
            anchors.bottomMargin: Math.max(Theme.dp(16), root.things)
            clip: true
            model: Lyrics.lines
            spacing: Theme.dp(14)
            boundsBehavior: Flickable.StopAtBounds
            readonly property int now: { Lyrics.lines; return Lyrics.timed ? Lyrics.lineAt(root.host.liveTime) : -1 }
            currentIndex: Lyrics.timed ? Math.max(0, now) : -1
            // (left alone for a moment after one has looked through them)
            highlightRangeMode: Lyrics.timed && !looking.running && !moving ? ListView.ApplyRange : ListView.NoHighlightRange
            preferredHighlightBegin: height * 0.42
            preferredHighlightEnd: height * 0.42 + Theme.dp(60)
            highlightMoveDuration: 420
            highlightFollowsCurrentItem: !looking.running
            header: Item { width: 1; height: Lyrics.timed ? words.height * 0.42 : Theme.dp(20) }
            footer: Item { width: 1; height: Lyrics.timed ? words.height * 0.5 : Theme.dp(20) }
            onMovementEnded: looking.restart()
            Timer { id: looking; interval: 3500 }
            WheelHandler {
                onWheel: (e) => {
                    looking.restart()
                    words.contentY = Math.max(words.originY, Math.min(words.originY + words.contentHeight - words.height, words.contentY - e.angleDelta.y * 0.8))
                }
            }
            delegate: Item {
                id: line
                required property var modelData
                required property int index
                readonly property bool current: index === words.now
                readonly property int away: Lyrics.timed ? Math.abs(index - Math.max(0, words.now)) : 1
                // (gone before the edges, never cut by them)
                readonly property real edge: Math.max(0, Math.min(1, Math.min(y - words.contentY + height * 0.5, words.contentY + words.height - y - height) / Theme.dp(26)))
                width: words.width
                height: lineText.implicitHeight
                Label {
                    id: lineText
                    // (laid out for its larger size, so nothing moves as it grows)
                    width: parent.width / 1.16
                    text: line.modelData.text || (Lyrics.timed ? "···" : " ")
                    font.family: Theme.displayFamily
                    font.weight: Font.Bold
                    font.pixelSize: Math.max(Theme.dp(18), Math.min(Theme.dp(27), root.column * 0.052))
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                    color: root.ink
                    transformOrigin: Item.Left
                    scale: line.current ? 1.16 : 1
                    opacity: line.edge * (!Lyrics.timed ? 0.92 : line.current ? 1 : lineHover.hovered || looking.running ? 0.8 : line.away < 3 ? 0.62 : line.away < 5 ? 0.4 : 0.24)
                    Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                }
                HoverHandler { id: lineHover; enabled: Lyrics.timed; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    enabled: Lyrics.timed && Player.seekable && Player.duration > 0
                    onTapped: { looking.stop(); Player.seekToPosition(line.modelData.t / Player.duration, true) }
                }
            }
        }

        // the song itself, when there is nothing else to tell
        Column {
            visible: root.beside === "song"
            width: parent.width
            y: Math.max(0, (parent.height - height) * 0.42)
            spacing: Theme.dp(10)
            Label {
                width: parent.width
                readonly property real size: Math.max(Theme.dp(30), Math.min(Theme.dp(58), root.column * 0.11))
                text: Player.title
                font.family: Theme.displayFamily
                font.weight: Font.ExtraBold
                font.pixelSize: size
                font.letterSpacing: -0.03 * size
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: root.ink
                Accessible.role: Accessible.Heading
            }
            Label {
                width: parent.width
                visible: text.length > 0
                text: Player.artist
                font.pixelSize: Theme.dp(20)
                elide: Text.ElideRight
                color: Theme.alpha(root.ink, 0.85)
            }
            Label {
                width: parent.width
                visible: text.length > 0
                text: [root.host.known.genre || "", root.host.trackNumber > 0 && root.host.trackCount > 1 ? qsTr("Track %1 of %2").arg(root.host.trackNumber).arg(root.host.trackCount) : ""].filter(t => t).join(" · ")
                font.pixelSize: Theme.dp(14)
                elide: Text.ElideRight
                color: root.soft
            }
        }

        // what comes next, or what played: a sheet of paper
        Item {
            id: queue
            visible: root.beside === "queue"
            readonly property bool past: root.host.tab === 2
            readonly property var rows: past ? root.before : root.upNext
            readonly property real rowHeight: Theme.dp(58)
            width: parent.width
            height: Math.min(parent.height - Theme.dp(40), Theme.dp(74) + Math.max(1, rows.length) * rowHeight)
            y: (parent.height - height) / 2 - Theme.dp(6)
            Shade { target: sheet; cornerRadius: Theme.corner(Theme.dp(20)); strength: root.flat ? 0.1 : 0.2; spread: Theme.dp(22); offsetY: Theme.dp(10) }
            SoftRect { id: sheet; anchors.fill: parent; radius: Theme.dp(20); color: Theme.alpha(root.front, 0.94) }
            RowLayout {
                id: queueHead
                x: Theme.dp(24)
                y: Theme.dp(16)
                width: parent.width - 2 * x
                height: Theme.dp(30)
                spacing: Theme.dp(16)
                Label {
                    Layout.fillWidth: true
                    text: queue.past ? qsTr("Played before") : qsTr("Up next")
                    font.family: Theme.displayFamily
                    font.pixelSize: Theme.dp(18)
                    font.weight: Font.Bold
                    color: root.ink
                }
                component Link: Label {
                    id: link
                    signal clicked()
                    font.pixelSize: Theme.dp(13)
                    font.weight: Font.DemiBold
                    color: linkArea.containsMouse ? root.ink : root.soft
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    MouseArea {
                        id: linkArea
                        anchors.fill: parent
                        anchors.margins: -Theme.dp(5)
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: link.clicked()
                    }
                }
                Link { visible: !queue.past && root.upNext.length > 1; text: qsTr("Clear"); onClicked: Player.clearQueue() }
                Link { text: queue.past ? qsTr("Up next") : qsTr("History"); onClicked: root.host.tab = queue.past ? 1 : 2 }
            }
            ListView {
                x: Theme.dp(12)
                y: Theme.dp(54)
                width: parent.width - 2 * x
                height: parent.height - y - Theme.dp(12)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: queue.rows
                delegate: T.ItemDelegate {
                    id: row
                    required property var modelData
                    readonly property var info: { Library.revision; return Library.info(modelData.filename) }
                    width: ListView.view.width
                    height: queue.rowHeight
                    hoverEnabled: true
                    leftPadding: Theme.dp(12)
                    rightPadding: Theme.dp(12)
                    Accessible.name: (info.title || modelData.title) + (info.artist ? ", " + info.artist : "")
                    background: SoftRect {
                        radius: Theme.dp(14)
                        color: row.hovered ? Theme.alpha(root.ink, 0.07) : "transparent"
                        border.width: row.visualFocus ? Theme.dp(2) : 0
                        border.color: root.full
                    }
                    contentItem: RowLayout {
                        spacing: Theme.dp(12)
                        Item {
                            Layout.preferredWidth: Theme.dp(42)
                            Layout.preferredHeight: Theme.dp(42)
                            SoftRect {
                                anchors.fill: parent
                                radius: Theme.dp(10)
                                color: root.sec.fill
                                IconLabel { anchors.centerIn: parent; visible: thumb.status !== Image.Ready; text: Icons.topbar_music; font.pixelSize: Theme.dp(17); color: root.sec.onFill }
                            }
                            RoundedImage {
                                id: thumb
                                anchors.fill: parent
                                radius: Theme.dp(10)
                                visible: status === Image.Ready
                                source: row.modelData.image || Theme.thumbnail(row.modelData.url)
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Label { Layout.fillWidth: true; text: row.info.title || row.modelData.title; font.pixelSize: Theme.dp(15); font.weight: Font.DemiBold; elide: Text.ElideRight; color: root.ink }
                            Label { Layout.fillWidth: true; visible: text.length > 0; text: row.info.artist || ""; font.pixelSize: Theme.dp(13); elide: Text.ElideRight; color: root.soft }
                        }
                        Label {
                            visible: !removeButton.visible && row.info.duration > 0
                            text: Theme.formatTime(row.info.duration || 0)
                            font.pixelSize: Theme.dp(13)
                            color: root.soft
                        }
                        ToolButton {
                            id: removeButton
                            visible: !queue.past && (row.hovered || hovered)
                            size: Theme.dp(28)
                            iconText: Icons.close
                            iconSize: Theme.dp(12)
                            iconColor: root.soft
                            hoverColor: Theme.alpha(root.ink, 0.1)
                            description: qsTr("Remove from queue")
                            onClicked: Player.removeFromQueue(row.modelData.index)
                        }
                    }
                    onClicked: Player.playIndex(modelData.index)
                }
                Label {
                    x: Theme.dp(12)
                    y: Theme.dp(16)
                    visible: queue.rows.length === 0
                    text: queue.past ? qsTr("Songs you play appear here") : qsTr("Nothing after this one")
                    font.pixelSize: Theme.dp(14)
                    color: root.soft
                }
            }
        }
    }

    // ---- the foot: the hill is how far it is ----
    readonly property real k: 1.18       // (larger than the page's own foot)
    readonly property real footHeight: Theme.dp(flat ? 104 : 150)
    function crest(x) { return k * (Theme.dp(30) + Theme.dp(6) * Math.sin(x / (k * Theme.dp(1180)) * 7 + 0.6)) }
    property size footDrawn: Qt.size(Math.round(drawn.width), Math.round(footHeight * Screen.devicePixelRatio))

    component Hill: Image {
        property string which: "back"
        property color ink
        width: root.width
        height: root.footHeight
        source: root.flat || root.drawn.width === 0 ? ""
                : "image://valley/hill-" + which + "-" + root.hex(ink) + "-0-" + Math.round(root.k * Theme.dp(100) * Screen.devicePixelRatio)
        sourceSize: root.footDrawn
        asynchronous: true
        retainWhileLoading: true
        smooth: true
        Accessible.ignored: true
    }

    Item {
        id: foot
        width: parent.width
        height: root.footHeight
        anchors.bottom: parent.bottom

        Rectangle {
            visible: !root.flat
            x: path.visualPosition * parent.width - width / 2
            y: root.crest(x + width / 2) - width * 0.62
            width: Theme.dp(32)
            height: width
            radius: width / 2
            color: root.sun
        }
        Hill { which: "back"; ink: root.pale }
        Item {
            visible: !root.flat
            width: path.visualPosition * parent.width
            height: parent.height
            clip: true
            Hill { which: "back"; ink: root.full }
        }
        Hill { which: "front"; ink: root.front }
        Rectangle { visible: root.flat; anchors.fill: parent; color: root.front }
        Rectangle { visible: root.flat; width: parent.width; height: Theme.dp(4); color: root.pale }
        Rectangle { visible: root.flat; width: path.visualPosition * parent.width; height: Theme.dp(4); color: root.full }
        SoftRect {
            visible: root.flat
            x: path.visualPosition * parent.width - width / 2
            y: Theme.dp(2) - height / 2
            width: Theme.dp(14)
            height: width
            radius: Theme.dp(4)
            color: root.full
        }

        T.Slider {
            id: path
            y: Theme.dp(root.flat ? -9 : 14)
            width: parent.width
            height: Theme.dp(root.flat ? 22 : 40)
            enabled: Player.seekable
            focusPolicy: Qt.TabFocus
            stepSize: 0.02
            snapMode: T.Slider.NoSnap
            // (in whole pixels: a change draws the window again)
            Binding on value { when: !path.pressed; value: Player.duration > 0 ? Math.round(root.host.livePosition * path.width) / Math.max(1, path.width) : 0 }
            onMoved: Player.seekToPosition(position, !pressed)
            onPressedChanged: if (!pressed) Player.seekToPosition(position, true)
            Accessible.name: qsTr("Position")
            HoverHandler { id: pathHover; cursorShape: Qt.PointingHandCursor }
            Rectangle {
                visible: path.visualFocus
                y: parent.height - height
                width: parent.width
                height: Theme.dp(2)
                color: root.ink
            }
            Tip {
                visible: (pathHover.hovered || path.pressed) && Player.duration > 0
                delay: 0
                readonly property real at: path.pressed ? path.visualPosition : Math.max(0, Math.min(1, pathHover.point.position.x / Math.max(1, path.width)))
                text: Theme.formatTime(at * Player.duration)
                x: Math.max(Theme.dp(8), Math.min(path.width - implicitWidth - Theme.dp(8), at * path.width - implicitWidth / 2))
                y: -implicitHeight - Theme.dp(8)
            }
        }

        readonly property real line: root.flat ? Theme.dp(56) : Theme.dp(104)

        component Key: ToolButton {
            size: Theme.dp(42)
            radius: Theme.dp(14)
            iconSize: Theme.dp(20)
            iconColor: root.ink
            hoverColor: Theme.alpha(root.ink, 0.08)
            checkedColor: Theme.alpha(root.ink, 0.12)
        }
        component Drawn: T.AbstractButton {
            id: drawnKey
            property string glyph
            property string description
            property bool lit: false
            implicitWidth: Theme.dp(42)
            implicitHeight: Theme.dp(42)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: description
            background: SoftRect {
                radius: Theme.dp(14)
                color: Theme.alpha(root.ink, drawnKey.lit ? 0.12 : drawnKey.hovered ? 0.08 : 0)
                border.width: drawnKey.visualFocus ? Theme.dp(2) : 0
                border.color: root.full
            }
            contentItem: Item { Glyph { anchors.centerIn: parent; name: drawnKey.glyph; size: Theme.dp(21); color: root.ink } }
            Tip { text: drawnKey.description; visible: drawnKey.hovered; delay: 400 }
        }

        Column {
            visible: !root.tiny || root.alone
            x: root.side
            y: foot.line - height / 2
            width: Math.max(0, keys.x - x - Theme.dp(18))
            Label {
                width: parent.width
                text: Player.title
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(20)
                elide: Text.ElideRight
                maximumLineCount: 1
                color: root.ink
            }
            Label {
                width: parent.width
                visible: text.length > 0
                text: Player.artist || Player.album
                font.pixelSize: Theme.dp(14)
                elide: Text.ElideRight
                maximumLineCount: 1
                color: root.soft
            }
        }
        Row {
            id: keys
            x: Math.max(root.side, Math.min((parent.width - width) / 2, tools.x - width - Theme.dp(12)))
            y: foot.line - height / 2
            spacing: Theme.dp(6)
            Key {
                visible: !root.tiny
                anchors.verticalCenter: parent.verticalCenter
                iconText: Icons.shuffle
                checked: Player.shuffle
                description: Player.shuffle ? qsTr("Shuffle: on") : qsTr("Shuffle")
                onClicked: Player.shuffle = !Player.shuffle
            }
            Key { anchors.verticalCenter: parent.verticalCenter; iconText: Icons.previous; description: qsTr("Previous"); onClicked: Player.previous() }
            T.AbstractButton {
                id: playButton
                width: Theme.dp(root.flat ? 52 : 58)
                height: width
                focus: true
                hoverEnabled: true
                Accessible.name: Player.playing ? qsTr("Pause") : qsTr("Play")
                onClicked: Player.togglePause()
                scale: pressed ? 0.94 : hovered ? 1.04 : 1
                Behavior on scale { NumberAnimation { duration: 120 } }
                background: SoftRect {
                    radius: Theme.dp(19)
                    color: root.ink
                    border.width: playButton.visualFocus ? Theme.dp(2) : 0
                    border.color: root.full
                }
                contentItem: IconLabel {
                    text: Player.playing ? Icons.pause_filled : Icons.play_filled
                    font.pixelSize: Theme.dp(22)
                    color: root.front
                }
            }
            Key { anchors.verticalCenter: parent.verticalCenter; iconText: Icons.next; description: qsTr("Next"); onClicked: Player.next() }
            Key {
                visible: !root.tiny
                anchors.verticalCenter: parent.verticalCenter
                iconText: Player.repeatMode === 2 ? Icons.repeat_one : Icons.repeat_all
                checked: Player.repeatMode !== 0
                description: Player.repeatMode === 0 ? qsTr("Repeat") : Player.repeatMode === 1 ? qsTr("Repeat: all") : qsTr("Repeat: one")
                onClicked: Player.repeatMode = (Player.repeatMode + 1) % 3
            }
        }
        Row {
            id: tools
            x: parent.width - width - root.side + Theme.dp(10)
            y: foot.line - height / 2
            spacing: Theme.dp(2)
            Label {
                visible: root.width > Theme.dp(900)
                anchors.verticalCenter: parent.verticalCenter
                rightPadding: Theme.dp(10)
                text: Theme.formatTime(Math.floor(root.host.liveTime)) + (Player.duration > 0 ? " · " + Theme.formatTime(Player.duration) : "")
                font.pixelSize: Theme.dp(14)
                font.features: { "tnum": 1 }
                color: root.soft
            }
            Key {
                iconText: Player.muted || Player.volume === 0 ? Icons.volume_muted : Player.volume < 0.5 ? Icons.volume_low : Icons.volume_high
                description: Player.muted ? qsTr("Unmute") : qsTr("Mute")
                onClicked: Player.muted = !Player.muted
            }
            Slider {
                visible: root.width > Theme.dp(1120)
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.dp(84)
                height: Theme.dp(18)
                thickness: Theme.dp(4)
                hoverThickness: Theme.dp(6)
                trackColor: Theme.alpha(root.ink, 0.2)
                fillColor: root.ink
                value: Player.muted ? 0 : Math.min(1, Player.volume)
                wheelAdjusts: true
                onMoved: (v) => { Player.muted = false; Player.volume = v }
                Accessible.name: qsTr("Volume")
            }
            Item { width: Theme.dp(6); height: 1 }
            // (the words or what comes: where there are both)
            Drawn {
                visible: !root.alone && Lyrics.found && root.queued
                glyph: root.beside === "words" ? "queue" : "lyrics"
                description: root.beside === "words" ? qsTr("Up next") : qsTr("Lyrics")
                onClicked: root.wantsQueue = root.beside === "words"
            }
            Key {
                id: moreKey
                iconText: Icons.ellipsis
                description: qsTr("More")
                onClicked: root.host.moreRequested(moreKey)
            }
            Key {
                readonly property bool on: !!root.host.window && root.host.window.visibility === Window.FullScreen
                iconText: on ? Icons.defullscreen : Icons.fullscreen
                description: on ? qsTr("Exit full screen") : qsTr("Full screen")
                onClicked: on ? root.host.window.showNormal() : root.host.window.showFullScreen()
            }
        }
    }
}
