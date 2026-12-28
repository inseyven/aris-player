// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// what is playing, at the foot of the page — the sheet ends in a
// hill of paper, the cover (or the video) leaning on it. The hill behind is
// how far it is: it takes color as the sun crosses it (the moon, by night),
// and is dragged to seek. The sober style: a straight edge and a fine line.
// It stands in PlayerTicket's place, with the same things for Main.
import QtQuick
import QtQuick.Templates as T
import QtQuick.Window
import VISIV.Core

Item {
    id: root

    // the page it is the foot of (its section's colors)
    property string page: "home"
    // the live video is shown in the frame (positioned by Main)
    property bool showsVideo: false
    readonly property Item artworkItem: film
    readonly property bool artworkHovered: filmHover.hovered
    readonly property rect artworkGeometry: Qt.rect(frame.x + film.x, frame.y + film.y, film.width, film.height)

    signal openPlayer(int tab)
    signal closeRequested()

    readonly property bool video: Player.hasVideo
    readonly property bool flat: Theme.sober
    readonly property bool endless: !(Player.duration > 0)

    // the position and the time, held while nothing shows them, in whole
    // pixels and seconds (see PlayerTicket)
    property real livePosition: 0
    property int liveTime: 0
    onVisibleChanged: if (visible) _catchUp()
    Component.onCompleted: _catchUp()
    function _catchUp() {
        const w = Math.max(1, path.width)
        livePosition = Math.round(Math.max(0, Math.min(1, Player.position || 0)) * w) / w
        liveTime = Math.floor(Math.max(0, Player.time || 0))
    }
    Connections {
        target: Player
        enabled: root.visible
        function onTimeChanged() { root._catchUp() }
    }
    readonly property int secondsLeft: Player.duration > 0 ? Math.max(0, Math.round(Player.duration - liveTime)) : -1

    property real _stillAt: 0
    onShowsVideoChanged: if (!showsVideo) _stillAt = Math.floor(Player.time || 0)

    // it rises from the page's edge
    function appear() { appearing.restart() }
    property real rise: 0
    ParallelAnimation {
        id: appearing
        NumberAnimation { target: root; property: "opacity"; from: 0; to: 1; duration: 220; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "rise"; from: Theme.dp(34); to: 0; duration: 460; easing.type: Easing.OutCubic }
    }

    height: Theme.dp(flat ? 88 : 112)
    implicitHeight: height
    // where the page may go on to (the hills' crest)
    readonly property real room: height - (flat ? 0 : Theme.dp(24))
    Accessible.name: qsTr("Now playing")

    // ---- its colors: the section's ----
    readonly property string place: Theme.valleyPlace(Theme.sectionOf(page), page)
    readonly property var sec: Theme.section(Theme.sectionOf(page))
    readonly property color sky: Theme.valleySky(place)
    readonly property color front: flat ? (Theme.dark ? "#1F2023" : "#FFFFFF") : Theme.dark ? Theme.mix(Theme.notePaper, sky, 0.3) : Theme.mix("#FFFEFA", sky, 0.14)
    readonly property color pale: flat ? (Theme.dark ? "#33353A" : "#DEE1E5") : Theme.dark ? Theme.mix(front, "#FFFFFF", 0.09) : Theme.mix(sky, "#FFFEFA", 0.35)
    readonly property color full: flat ? "#7D93AE" : Theme.festive === "christmas" ? "#8FA9D4" : Theme.festive === "halloween" ? "#8E5A8C"
                                : Theme.festive === "easter" ? "#EBB3CC" : Theme.mix(sec.candy || sec.fill, sec.deep, Theme.dark ? 0 : 0.12)
    readonly property color sun: Theme.dark ? "#F7E3AE" : Theme.festive === "christmas" ? "#F2CF73" : "#F2A24E"
    readonly property color wordInk: Theme.ink
    readonly property color wordSoft: Theme.inkSoft
    function hex(c) { return String(Theme.mix(c, c, 0)).slice(-6) }

    readonly property real side: Theme.dp(40)
    // the crest behind, at x (ValleyProvider's own)
    function crest(x) { return Theme.dp(30) + Theme.dp(6) * Math.sin(x / Theme.dp(1180) * 7 + 0.6) }

    // drawn for its width once it has stopped changing (meanwhile stretched)
    property size drawn: Qt.size(0, 0)
    function settle() { if (width > 0) drawn = Qt.size(Math.round(width * Screen.devicePixelRatio), Math.round(height * Screen.devicePixelRatio)) }
    onWidthChanged: drawn.width === 0 ? settle() : later.restart()
    onHeightChanged: settle()
    Timer { id: later; interval: 140; onTriggered: root.settle() }

    component Hill: Image {
        property string which: "back"
        property color ink
        width: root.width
        height: root.height
        source: root.flat || root.drawn.width === 0 ? ""
                : "image://valley/hill-" + which + "-" + root.hex(ink) + "-" + Math.round(Theme.corner(Theme.dp(28)) * Screen.devicePixelRatio)
                  + "-" + Math.round(Theme.dp(100) * Screen.devicePixelRatio)
        sourceSize: root.drawn
        asynchronous: true
        retainWhileLoading: true
        smooth: true
        Accessible.ignored: true
    }

    Item {
        id: ground
        width: parent.width
        height: parent.height
        y: root.rise

        // (clicks on it are its own, not the page's under it)
        MouseArea {
            y: Theme.dp(root.flat ? 0 : 34)
            width: parent.width
            height: parent.height - y
            hoverEnabled: true
            onClicked: root.openPlayer(-1)
            onWheel: (e) => { Player.volume = Math.max(0, Math.min(1.3, Player.volume + (e.angleDelta.y > 0 ? 0.05 : -0.05))); e.accepted = true }
        }

        // ---- the hills, or the straight edge ----
        Rectangle {
            visible: !root.flat
            x: root.side + path.visualPosition * path.width - width / 2
            y: root.crest(x + width / 2) - width * 0.62
            width: Theme.dp(26)
            height: width
            radius: width / 2
            color: root.sun
        }
        Hill { which: "back"; ink: root.pale }
        Item {
            visible: !root.flat
            width: root.endless ? root.width : root.side + path.visualPosition * path.width
            height: root.height
            clip: true
            Hill { which: "back"; ink: root.full }
        }
        Image {
            visible: !root.flat && root.width > Theme.dp(620)
            x: root.width - Theme.dp(300)
            y: root.crest(x + Theme.dp(80)) - Theme.dp(31)
            width: Theme.dp(160)
            height: Theme.dp(40)
            source: !root.flat ? "image://valley/foot-" + (Theme.festive || "none") + "-" + root.hex(Theme.dark ? "#6A6296" : Theme.mix(root.sec.deep, "#7FA36F", 0.7))
                              + "-" + (Theme.dark ? "0F0D1E" : "33291F") : ""
            sourceSize: Qt.size(Math.round(width * Screen.devicePixelRatio), Math.round(height * Screen.devicePixelRatio))
            Accessible.ignored: true
        }
        Hill { which: "front"; ink: root.front }
        SquircleClip {
            visible: root.flat
            // (only its lower corners: the upper ones above its edge)
            y: -Theme.dp(60)
            width: parent.width
            height: parent.height + Theme.dp(60)
            radius: Theme.corner(Theme.dp(28))
            smoothness: Theme.cornerSmoothness
            Item {
                anchors.fill: parent
                Rectangle { y: Theme.dp(60); width: parent.width; height: root.height; color: root.front }
                Rectangle { y: Theme.dp(60); width: parent.width; height: Theme.dp(4); color: root.pale }
                Rectangle { y: Theme.dp(60); width: root.side + path.visualPosition * path.width; height: Theme.dp(4); color: root.full }
            }
        }
        SoftRect {
            visible: root.flat && !root.endless
            x: root.side + path.visualPosition * path.width - width / 2
            y: Theme.dp(2) - height / 2
            width: Theme.dp(14)
            height: width
            radius: Theme.dp(4)
            color: root.full
        }

        // the way along: over the hill behind
        T.Slider {
            id: path
            x: root.side
            y: Theme.dp(root.flat ? -9 : 8)
            width: root.width - 2 * root.side
            height: Theme.dp(root.flat ? 22 : 34)
            enabled: Player.seekable
            focusPolicy: Qt.TabFocus
            stepSize: 0.02
            snapMode: T.Slider.NoSnap
            Binding on value { when: !path.pressed; value: root.endless ? 0.5 : root.livePosition }
            onMoved: Player.seekToPosition(position, !pressed)
            onPressedChanged: if (!pressed) Player.seekToPosition(position, true)
            Accessible.name: qsTr("Position")
            HoverHandler { id: pathHover; cursorShape: Qt.PointingHandCursor }
            Rectangle {
                visible: path.visualFocus
                y: parent.height - height
                width: parent.width
                height: Theme.dp(2)
                color: root.wordInk
            }
            Tip {
                visible: (pathHover.hovered || path.pressed) && Player.duration > 0
                delay: 0
                readonly property real at: path.pressed ? path.visualPosition : Math.max(0, Math.min(1, pathHover.point.position.x / Math.max(1, path.width)))
                text: Theme.formatTime(at * Player.duration)
                x: at * path.width - implicitWidth / 2
                y: -implicitHeight - Theme.dp(4)
            }
        }

        // ---- the cover, or the video, leaning on it ----
        Item {
            visible: !root.video
            x: root.side
            y: Theme.dp(root.flat ? 18 : 40)
            width: Theme.dp(root.flat ? 54 : 58)
            height: width
            Shade { target: coverBase; cornerRadius: Theme.dp(12); strength: root.flat ? 0 : 0.22; spread: Theme.dp(6); offsetY: Theme.dp(3) }
            SoftRect {
                id: coverBase
                anchors.fill: parent
                radius: Theme.dp(12)
                color: root.sec.fill
                IconLabel {
                    anchors.centerIn: parent
                    visible: !Player.hasCover
                    text: Icons.topbar_music
                    font.pixelSize: Theme.dp(20)
                    color: root.sec.onFill
                }
            }
            RoundedImage {
                anchors.fill: parent
                visible: Player.hasCover && !root.video
                source: root.video ? "" : Player.cover
                radius: Theme.dp(12)
            }
            TapHandler { onTapped: root.openPlayer(-1) }
        }
        // (a photograph of it: the native video is square, so its frame is)
        Item {
            id: frame
            visible: root.video
            x: root.side
            y: Theme.dp(root.flat ? 13 : 34)
            width: Theme.dp(118)
            height: Theme.dp(root.flat ? 62 : 68)
            Shade { target: photo; cornerRadius: Theme.dp(10); strength: root.flat ? 0.12 : 0.24; spread: Theme.dp(7); offsetY: Theme.dp(3) }
            SoftRect { id: photo; anchors.fill: parent; radius: Theme.dp(9); color: root.flat ? root.pale : Theme.dark ? "#F3EDFA" : "#FFFEFA" }
            Item {
                id: film
                anchors.fill: parent
                anchors.margins: Theme.dp(root.flat ? 2 : 4)
                clip: true
                HoverHandler { id: filmHover; enabled: root.showsVideo }
                Rectangle { anchors.fill: parent; color: "#1C2340" }
                Image {
                    id: still
                    anchors.fill: parent
                    visible: !root.showsVideo && status === Image.Ready
                    source: !root.video || root.showsVideo || !root.visible ? ""
                            : Player.url.toString().startsWith("file:") ? Theme.seekPreview(Player.url, root._stillAt) : Theme.thumbnail(Player.url)
                    sourceSize.width: Math.round(width * 2)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    opacity: Player.listenOnly ? 0.55 : 1
                }
                IconLabel {
                    anchors.centerIn: parent
                    visible: Player.listenOnly || !root.showsVideo && still.status !== Image.Ready
                    text: Player.listenOnly ? Icons.headphones_filled : Icons.topbar_video
                    font.pixelSize: Theme.dp(20)
                    color: Theme.cream
                }
                TapHandler { onTapped: root.openPlayer(-1) }
            }
        }

        readonly property real line: Theme.dp(flatLine)
        readonly property int flatLine: root.flat ? 46 : 80       // the middle of its words and buttons
        Column {
            id: words
            x: root.side + Theme.dp(root.video ? 134 : root.flat ? 70 : 74)
            y: ground.line - height / 2
            width: Math.max(Theme.dp(60), center.x - x - Theme.dp(20))
            Label {
                width: parent.width
                text: Player.title
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(15)
                elide: Text.ElideRight
                maximumLineCount: 1
                color: root.wordInk
            }
            Label {
                width: parent.width
                visible: text.length > 0
                text: Player.listenOnly && root.video ? qsTr("Sound only")
                      : root.video ? (root.secondsLeft >= 0 ? qsTr("%1 left").arg(root.secondsLeft >= 60 ? qsTr("%1 min").arg(Math.ceil(root.secondsLeft / 60)) : qsTr("%1 s").arg(root.secondsLeft)) : "")
                      : Player.artist || ""
                font.pixelSize: Theme.dp(13)
                elide: Text.ElideRight
                maximumLineCount: 1
                color: root.wordSoft
            }
        }

        component Key: ToolButton {
            size: Theme.dp(38)
            radius: Theme.dp(12)
            iconSize: Theme.dp(18)
            iconColor: root.wordInk
            hoverColor: Theme.alpha(root.wordInk, 0.08)
            checkedColor: Theme.alpha(root.wordInk, 0.12)
        }
        Row {
            id: center
            // (in the middle of the page, unless what is beside it needs the room)
            x: Math.min((root.width - width) / 2, tools.x - width - Theme.dp(12))
            y: ground.line - height / 2
            spacing: Theme.dp(6)
            Key {
                anchors.verticalCenter: parent.verticalCenter
                iconText: root.video ? Icons.skip_back : Icons.previous
                description: root.video ? qsTr("Back 10 seconds") : qsTr("Previous")
                onClicked: root.video ? Player.seekRelative(-10) : Player.previous()
            }
            T.AbstractButton {
                id: playButton
                width: Theme.dp(44)
                height: width
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: Player.playing ? qsTr("Pause") : qsTr("Play")
                onClicked: Player.togglePause()
                scale: pressed ? 0.94 : hovered ? 1.04 : 1
                Behavior on scale { NumberAnimation { duration: 120 } }
                background: SoftRect {
                    radius: Theme.dp(15)
                    color: Theme.ink
                    border.width: playButton.visualFocus ? Theme.dp(2) : 0
                    border.color: root.full
                }
                contentItem: IconLabel {
                    text: Player.playing ? Icons.pause_filled : Icons.play_filled
                    font.pixelSize: Theme.dp(17)
                    color: root.front
                }
            }
            Key {
                anchors.verticalCenter: parent.verticalCenter
                iconText: root.video ? Icons.skip_for : Icons.next
                description: root.video ? qsTr("Forward 10 seconds") : qsTr("Next")
                onClicked: root.video ? Player.seekRelative(10) : Player.next()
            }
        }
        Row {
            id: tools
            x: root.width - width - Theme.dp(28)
            y: ground.line - height / 2
            spacing: Theme.dp(2)
            Label {
                visible: root.width > Theme.dp(820)
                anchors.verticalCenter: parent.verticalCenter
                rightPadding: Theme.dp(10)
                text: Theme.formatTime(root.liveTime) + (Player.duration > 0 ? " · " + Theme.formatTime(Player.duration) : "")
                font.pixelSize: Theme.dp(13)
                font.features: { "tnum": 1 }
                color: root.wordSoft
            }
            Key {
                visible: root.video
                checked: Player.listenOnly
                iconText: Player.listenOnly ? Icons.headphones_filled : Icons.headphones
                description: Player.listenOnly ? qsTr("Show the picture again") : qsTr("Listen only: the picture rests, the sound goes on")
                onClicked: Player.listenOnly = !Player.listenOnly
            }
            Key {
                iconText: Player.muted || Player.volume === 0 ? Icons.volume_muted : Player.volume < 0.5 ? Icons.volume_low : Icons.volume_high
                description: Player.muted ? qsTr("Unmute") : qsTr("Mute")
                onClicked: Player.muted = !Player.muted
            }
            Key {
                iconText: Icons.fullscreen
                description: qsTr("Open the player")
                onClicked: root.openPlayer(-1)
            }
            Key {
                iconText: Icons.close
                iconSize: Theme.dp(13)
                description: qsTr("Stop and close")
                onClicked: root.closeRequested()
            }
        }
    }
}
