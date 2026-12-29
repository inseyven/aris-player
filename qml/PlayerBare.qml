// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the player's controls with nothing under them but the picture and
// a soft shade: what plays and what it is (4K, Dolby Vision, RTX HDR, the
// peers), how far it is, and a row with what is always used, what the user
// pinned (PlayerDrawer) and "More". Back and the window's buttons come when
// the pointer goes up.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root
    property Item host
    property PlayerDrawer drawer
    property bool ccOpen: false
    property real pointerY: 0
    readonly property bool narrow: width < Theme.dp(960)
    readonly property bool tiny: width < Theme.dp(620)
    readonly property real side: width > Theme.dp(900) ? Theme.dp(44) : Theme.dp(22)
    readonly property color cream: "#FFFDF6"
    readonly property color amber: Theme.sober ? "#A9C1DA" : "#F3BE62"
    // where the notes that open over the row start, and the room it takes
    readonly property real barTop: height - Theme.dp(138)
    readonly property real wordsTop: Math.min(words.y, facts.visible ? facts.y : words.y)
    readonly property alias more: moreButton
    readonly property alias tracks: tracksButton
    function pinItem(k) {
        for (let i = 0; i < pinned.count; ++i)
            if (pinned.itemAt(i) && pinned.itemAt(i).modelData === k)
                return pinned.itemAt(i)
        return null
    }
    // the top: the pointer up there, the video paused, or the keyboard
    readonly property bool topShown: !Player.playing || pointerY < height * 0.24 || topHover.hovered || backButton.visualFocus || endButton.visualFocus

    component Plain: ToolButton {
        size: Theme.dp(44)
        iconSize: Theme.dp(21)
        radius: size / 2
        hoverColor: Theme.alpha(root.cream, 0.16)
        checkedColor: Theme.alpha(root.cream, 0.24)
        iconColor: root.cream
    }
    // a button with one of the line drawings
    component Drawn: T.AbstractButton {
        id: drawn
        property string glyph
        property color fg: root.cream
        property string description
        property bool lit: false
        implicitWidth: Theme.dp(44)
        implicitHeight: Theme.dp(44)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: description
        background: SoftRect {
            radius: Theme.dp(16)
            color: Theme.onVideo(root.cream, drawn.lit ? 0.24 : drawn.hovered ? 0.16 : 0)
            border.width: drawn.visualFocus ? Theme.dp(2) : 0
            border.color: root.cream
            Behavior on color { ColorAnimation { duration: 130 } }
        }
        contentItem: Item {
            Glyph { anchors.centerIn: parent; name: drawn.glyph; size: Theme.dp(22); color: drawn.fg }
        }
        Tip { text: drawn.description; visible: drawn.hovered && !drawn.lit; delay: 400 }
    }
    component Lit: Label { color: root.cream; style: Text.Raised; styleColor: Qt.rgba(0, 0, 0, 0.32) }

    // ---- soft shades (plain black: a tint shows as a veil over an HDR picture) ----
    Scrim {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.dp(120)
        topAlpha: 0.34
        opacity: root.topShown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
    }
    Scrim {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.dp(270)
        bottomAlpha: 0.56
    }

    // ---- the top ----
    Item {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.dp(76)
        opacity: root.topShown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        HoverHandler { id: topHover }
        readonly property bool macLights: Platform.mac && root.host && root.host.window && root.host.window.lightsMiddle > 0
        Row {
            x: head.macLights ? root.host.window.lightsEnd + 16 : root.side - Theme.dp(14)
            y: head.macLights ? Math.max(0, root.host.window.lightsMiddle - Theme.dp(22)) : Theme.dp(16)
            spacing: Theme.dp(2)
            HoverHandler { onHoveredChanged: root.host._hoverCount += hovered ? 1 : -1 }
            Plain {
                id: backButton
                iconText: Icons.ic_fluent_chevron_left_24
                iconSize: Theme.dp(18)
                description: qsTr("Back to library")
                onClicked: root.host.backRequested()
            }
            Plain {
                id: endButton
                iconText: Icons.stop
                iconSize: Theme.dp(17)
                description: qsTr("Stop the video and close it")
                onClicked: root.host.closeRequested()
            }
        }
        WindowButtons {
            visible: !Platform.mac && root.host.window && root.host.window.visibility !== Window.FullScreen
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(20)
            y: Theme.dp(20)
            window: root.host.window
            color: Theme.alpha(root.cream, 0.92)
            hoverColor: Theme.alpha(root.cream, 0.16)
        }
    }

    // ---- what plays, and what it is ----
    Column {
        id: words
        x: root.side
        anchors.bottom: seekBar.top
        anchors.bottomMargin: Theme.dp(10)
        width: Math.max(Theme.dp(200), root.width - 2 * root.side - facts.width - Theme.dp(24))
        Lit {
            width: parent.width
            text: Player.title
            elide: Text.ElideRight
            maximumLineCount: 1
            font.family: Theme.displayFamily
            font.weight: Font.ExtraBold
            font.pixelSize: Theme.dp(root.tiny ? 20 : 29)
            font.letterSpacing: -0.015 * Theme.dp(29)
        }
        Lit {
            width: parent.width
            readonly property var chapter: Player.chapters[Player.chapter] || null
            // (when it ends, from the time left and how fast it goes)
            readonly property real leftMs: Player.duration > 0 ? (Player.duration - root.host.liveTime) / Math.max(0.1, Player.speed) * 1000 : 0
            text: [chapter && chapter.title ? chapter.title : "",
                   leftMs > 0 ? qsTr("Ends at %1").arg(new Date(Date.now() + leftMs).toLocaleTimeString(Qt.locale(), Locale.ShortFormat)) : ""].filter(s => s).join(" · ")
            visible: text.length > 0
            elide: Text.ElideRight
            font.pixelSize: Theme.dp(14)
            color: Theme.alpha(root.cream, 0.92)
        }
    }
    // the picture's and the sound's names; what ARIS does to it, in amber; and
    // how a torrent comes
    Flow {
        id: facts
        readonly property var made: Player.enhancementStatus.split(" · ").filter(s => s.length > 0)
        readonly property var list: [Player.videoQuality, Player.hdrFormat].concat(Player.audioBadges).filter(b => b.length > 0).map(b => ({ t: b, k: "is" }))
                                    .concat(made.map(b => ({ t: b, k: "made" })))
                                    .concat(root.host.torrentLine ? [{ t: root.host.torrentLine, k: "peers" }] : [])
        anchors.right: parent.right
        anchors.rightMargin: root.side
        anchors.bottom: seekBar.top
        anchors.bottomMargin: Theme.dp(12)
        width: Math.min(root.width - 2 * root.side - Theme.dp(root.narrow ? 170 : 320), natural)
        property real natural: 0
        function measure() {
            let w = 0
            for (let i = 0; i < factRepeater.count; ++i)
                if (factRepeater.itemAt(i)) w += factRepeater.itemAt(i).width + spacing
            natural = Math.ceil(w) + 1
        }
        layoutDirection: Qt.RightToLeft
        spacing: Theme.dp(6)
        visible: !root.tiny
        Repeater {
            id: factRepeater
            // (from the right: the last first)
            model: facts.list.slice().reverse()
            onCountChanged: Qt.callLater(facts.measure)
            delegate: SoftRect {
                id: fact
                required property var modelData
                readonly property color fg: modelData.k === "made" ? (Theme.sober ? "#C4D6E8" : "#FFD98C") : root.cream
                implicitWidth: factText.implicitWidth + Theme.dp(18) + (dot.visible ? Theme.dp(12) : 0)
                implicitHeight: Theme.dp(25)
                onImplicitWidthChanged: Qt.callLater(facts.measure)
                radius: Theme.dp(9)
                color: Theme.onVideo("black", 0.3)
                border.width: Math.max(1, Theme.dp(1.2))
                border.color: Theme.alpha(fg, modelData.k === "peers" ? 0 : 0.62)
                Rectangle {
                    id: dot
                    visible: fact.modelData.k === "peers"
                    x: Theme.dp(9)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.dp(7)
                    height: width
                    radius: width / 2
                    color: (root.host.ts.peers || 0) > 0 || root.host.ts.state === "finished" ? "#8FD3A6" : "#F0A08A"
                }
                Label {
                    id: factText
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.dp(9) + (dot.visible ? Theme.dp(12) : 0)
                    text: fact.modelData.t
                    font.pixelSize: Theme.dp(12)
                    font.weight: Font.Bold
                    color: fact.fg
                }
            }
        }
    }

    // ---- where in it ----
    Slider {
        id: seekBar
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: root.side; rightMargin: root.side; bottomMargin: Theme.dp(88) }
        height: Theme.dp(22)
        thickness: Theme.dp(6)
        hoverThickness: Theme.dp(8)
        trackColor: Theme.onVideo(root.cream, 0.38)
        fillColor: root.amber
        gaps: true
        knobAlways: true
        knobColor: root.cream
        knobSize: Theme.dp(20)
        knobHalo: Qt.rgba(0, 0, 0, 0.14)
        markColor: root.cream
        value: root.host.livePosition
        bufferValue: Player.buffered
        marks: Player.chapters
        duration: Player.duration
        preview: true
        previewImage: Player.seekPreviews ? (seconds) => Theme.seekPreview(Player.url, seconds) : null
        enabled: Player.seekable
        onMoved: (v) => Player.seekToPosition(v)
        onReleased: (v) => Player.seekToPosition(v, true)
        Accessible.name: qsTr("Position")
    }

    // ---- the row ----
    RowLayout {
        id: row
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: root.side - Theme.dp(12); rightMargin: root.side - Theme.dp(11); bottomMargin: Theme.dp(26) }
        height: Theme.dp(54)
        spacing: Theme.dp(2)
        HoverHandler { onHoveredChanged: root.host._hoverCount += hovered ? 1 : -1 }

        Plain {
            size: Theme.dp(54)
            iconSize: Theme.dp(31)
            iconText: Player.playing ? Icons.pause_filled : Icons.play_filled
            description: Player.playing ? qsTr("Pause") : qsTr("Play")
            onClicked: Player.togglePause()
        }
        Plain { visible: !root.tiny; iconText: Icons.skip_back; iconSize: Theme.dp(23); description: qsTr("Back 10 seconds"); onClicked: Player.seekRelative(-10) }
        Plain { visible: !root.tiny; iconText: Icons.skip_for; iconSize: Theme.dp(23); description: qsTr("Forward 10 seconds"); onClicked: Player.seekRelative(10) }
        Drawn {
            visible: !root.tiny && Player.queue.length - 1 - Player.queuePosition > 0
            glyph: "next"
            description: qsTr("Next")
            onClicked: Player.next()
        }
        Lit {
            Layout.leftMargin: Theme.dp(10)
            readonly property real at: seekBar.pressed ? seekBar.visualValue * Player.duration : root.host.liveTime
            text: Theme.formatTime(at)
            font.pixelSize: Theme.dp(14.5)
            font.weight: Font.DemiBold
        }
        Lit {
            Layout.leftMargin: Theme.dp(6)
            visible: Player.duration > 0 && !root.tiny
            text: "/ " + Theme.formatTime(Player.duration)
            font.pixelSize: Theme.dp(14.5)
            color: Theme.alpha(root.cream, 0.78)
        }
        Item { Layout.fillWidth: true }

        // what the user keeps here
        Repeater {
            id: pinned
            // (as many as there is room for)
            readonly property int room: Math.max(0, Math.floor((root.width - Theme.dp(706)) / Theme.dp(46)))
            model: root.drawer ? root.drawer.pins.filter(k => root.drawer.keys.indexOf(k) >= 0 && root.drawer.there(k)).slice(0, room) : []
            delegate: Drawn {
                required property string modelData
                readonly property bool on: root.drawer.isOn(modelData)
                glyph: modelData
                fg: on ? (Theme.sober ? "#C4D6E8" : "#FCDD8C") : root.cream
                description: root.drawer.named(modelData)
                onClicked: root.drawer.run(modelData, this)
                // (how fast, said)
                SoftRect {
                    visible: parent.modelData === "speed" && parent.on
                    anchors { right: parent.right; top: parent.top; topMargin: Theme.dp(2) }
                    width: fast.implicitWidth + Theme.dp(8)
                    height: Theme.dp(15)
                    radius: Theme.dp(5)
                    color: "#FCDD8C"
                    Label { id: fast; anchors.centerIn: parent; text: parent.parent.description; font.pixelSize: Theme.dp(10); font.weight: Font.Bold; color: "#4A3405" }
                }
            }
        }
        Rectangle {
            visible: pinned.count > 0
            Layout.leftMargin: Theme.dp(8)
            Layout.rightMargin: Theme.dp(8)
            Layout.preferredWidth: Math.max(1, Theme.dp(1.2))
            Layout.preferredHeight: Theme.dp(20)
            color: Theme.alpha(root.cream, 0.36)
        }
        // (on both screens: only with it on in Labs)
        Plain {
            id: vsButton
            visible: (Platform.windows || Platform.mac) && Settings.labsVersus && !root.narrow
            iconText: ""
            description: qsTr("VS mode")
            checked: Mirror.active
            onClicked: root.host.openVs(vsButton)
            Label { anchors.centerIn: parent; text: "VS"; font.pixelSize: Theme.dp(13); font.weight: Font.Black; color: root.cream }
        }
        Row {
            Layout.alignment: Qt.AlignVCenter
            HoverHandler { id: volumeHover }
            readonly property bool open: volumeHover.hovered || volumeSlider.pressed || volumeSlider.visualFocus
            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.open ? Theme.dp(98) : 0
                height: Theme.dp(20)
                clip: true
                Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Slider {
                    id: volumeSlider
                    x: Theme.dp(4)
                    width: Theme.dp(86)
                    anchors.verticalCenter: parent.verticalCenter
                    trackColor: Theme.onVideo(root.cream, 0.36)
                    fillColor: root.cream
                    value: Player.muted ? 0 : Math.min(1, Player.volume)
                    wheelAdjusts: true
                    onMoved: (v) => { Player.muted = false; Player.volume = v }
                    Accessible.name: qsTr("Volume")
                }
            }
            Plain {
                iconText: (Player.muted || Player.volume === 0) ? Icons.volume_muted
                          : (Player.volume < 0.33 ? Icons.volume_low : (Player.volume < 0.66 ? Icons.volume_medium : Icons.volume_high))
                description: Player.muted ? qsTr("Unmute") : qsTr("Mute")
                onClicked: Player.muted = !Player.muted
            }
        }
        Plain {
            id: tracksButton
            iconText: Icons.audiosub
            checked: root.ccOpen
            description: qsTr("Subtitles and audio")
            onClicked: root.host.openTracks()
        }
        // every control of the picture, the subtitles and the sound, in one menu
        Drawn {
            glyph: "controls"
            lit: root.host.allOpen
            description: qsTr("All Controls")
            // (open, the press has just closed it: that was it)
            onClicked: if (Date.now() - closedAt > 350) root.host.openNote("all", this)
            property real closedAt: 0
            onLitChanged: if (!lit) closedAt = Date.now()
        }
        Plain {
            id: moreButton
            iconText: Icons.ellipsis
            checked: root.drawer && root.drawer.opened
            description: qsTr("More")
            onClicked: root.host.openDrawer()
        }
        Plain {
            readonly property bool fullscreen: root.host.window && root.host.window.visibility === Window.FullScreen
            iconText: fullscreen ? Icons.defullscreen : Icons.fullscreen
            description: fullscreen ? qsTr("Exit full screen") : qsTr("Full screen")
            onClicked: root.host.toggleFullscreen()
        }
    }
}
