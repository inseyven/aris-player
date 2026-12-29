// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: the video, for the controller: just its bar and what each
// button does. A pauses, ← → move along the bar, LB / RB 5 seconds, L3 the
// audio to choose, R3 the subtitles, Y its options (sources among them). B always
// closes the video (where it was is kept for Continue Watching).
import QtQuick
import VISIV.Core

Item {
    id: root
    anchors.fill: parent
    signal closed()
    signal tracksRequested()

    // shown while paused, loading, or for a while after each action
    readonly property bool busy: Player.loadingVideo || Player.buffering
    readonly property bool shown: Player.paused || busy || hideLater.running || scrubbing
    Timer { id: hideLater; interval: 4500 }
    function poke() { hideLater.restart() }

    // a word in the middle, for a moment (volume, a jump)
    property string flash: ""
    // a torrent: its peers and how fast it comes (as on the desktop)
    readonly property bool isTorrent: Player.url.toString().startsWith("visiv-torrent:")
    readonly property var ts: Torrents.status
    function rate(bytes) {
        return bytes >= 1e6 ? qsTr("%1 MB/s").arg((bytes / 1e6).toFixed(1)) : qsTr("%1 KB/s").arg(Math.round((bytes || 0) / 1e3))
    }
    readonly property string torrentLine: {
        if (!isTorrent || !ts.hash) return ""
        if (ts.state === "finished" && !ts.cache) return qsTr("Downloaded")
        if (Vpn.missing) return qsTr("No VPN")
        const peers = ts.peers || 0
        return (Settings.torrentVpn ? "VPN · " : "") + (peers === 1 ? qsTr("1 peer") : qsTr("%1 peers").arg(peers)) + " · ↓ " + rate(ts.downloadRate)
    }
    Timer { id: flashLater; interval: 1400; onTriggered: root.flash = "" }
    function say(t, lasting) { flash = t; flashLater.interval = lasting ? 5000 : 1400; flashLater.restart() }

    signal optionsRequested()
    signal audioRequested()
    signal subtitlesRequested()
    onVisibleChanged: if (visible) poke()

    // ← →: along the bar, faster the longer they are held; it goes there
    // once they rest a moment (and A goes at once)
    property bool scrubbing: false
    property real scrubTo: 0
    property int scrubSteps: 0
    property double scrubLast: 0
    Timer { id: scrubRest; interval: 650; onTriggered: root.commitScrub() }
    function scrub(dir) {
        if (!Player.seekable || Player.duration <= 0)
            return
        if (!scrubbing) { scrubTo = Math.max(0, Math.min(1, Player.position)); scrubSteps = 0; scrubbing = true }
        // (held, the steps grow; pressed again and again, they stay 10 s)
        const now = Date.now()
        scrubSteps = now - scrubLast < 200 ? scrubSteps + 1 : 1
        scrubLast = now
        const secs = scrubSteps < 6 ? 10 : scrubSteps < 16 ? 30 : scrubSteps < 30 ? 60 : 120
        scrubTo = Math.max(0, Math.min(1, scrubTo + dir * secs / Player.duration))
        scrubRest.restart()
    }
    function commitScrub() {
        scrubRest.stop()
        if (!scrubbing)
            return
        Player.seekToPosition(scrubTo)
        scrubbing = false
        poke()
    }
    function seek(s) {
        if (scrubbing) { scrubbing = false; scrubRest.stop() }
        Player.seekRelative(s)
        say((s > 0 ? "+" : "−") + fmt(Math.abs(s)))
    }
    function close() {
        // (paused first: where it was is noted, then it closes)
        scrubbing = false
        Player.setPaused(true)
        Qt.callLater(() => Player.stop())
        root.closed()
    }
    function handle(a) {
        poke()
        switch (a) {
        case "back": close(); return true
        case "accept":
            if (scrubbing) commitScrub()
            else Player.togglePause()
            return true
        case "play": Player.togglePause(); return true
        case "left": case "right": scrub(a === "left" ? -1 : 1); return true
        case "prev": case "next": seek(a === "prev" ? -5 : 5); return true
        case "pageUp": case "pageDown": seek(a === "pageUp" ? -60 : 60); return true
        // (L3 the audio, R3 the subtitles: a list to choose from, on a
        // sheet; ↑ ↓ only show the controls)
        case "search": root.audioRequested(); return true
        case "extra": root.subtitlesRequested(); return true
        case "up": case "down": return true
        case "options": case "menu": root.optionsRequested(); return true
        }
        return false
    }
    function fmt(s) {
        s = Math.max(0, Math.floor(s))
        const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60
        const two = (n) => (n < 10 ? "0" : "") + n
        return h > 0 ? h + ":" + two(m) + ":" + two(sec) : m + ":" + two(sec)
    }

    // (the mouse moves nothing here: TV mode)
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onPositionChanged: root.poke()
        // (a click on the picture pauses or goes on, as on the desktop)
        onClicked: { if (root.shown) Player.togglePause(); root.poke() }
    }

    Item {
        anchors.fill: parent
        opacity: root.shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.InOutSine } }

        Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            height: TvStyle.px(260)
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.onVideo(Qt.rgba(0.04, 0.03, 0.06, 0.78)) }
                GradientStop { position: 1; color: Qt.rgba(0.04, 0.03, 0.06, 0) }
            }
        }
        Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: TvStyle.px(470)
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0.04, 0.03, 0.06, 0) }
                GradientStop { position: 0.45; color: Theme.onVideo(Qt.rgba(0.04, 0.03, 0.06, 0.82)) }
                GradientStop { position: 1; color: Theme.onVideo(Qt.rgba(0.04, 0.03, 0.06, 0.94)) }
            }
        }

        Column {
            x: TvStyle.px(96)
            y: TvStyle.px(60)
            width: parent.width - TvStyle.px(192)
            spacing: TvStyle.px(14)
            Text {
                width: parent.width
                text: Player.title
                color: "#FBF8F3"
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(34)
                font.weight: Font.ExtraBold
                elide: Text.ElideRight
            }
            // what is playing (4K, Dolby Vision, Atmos) and what ARIS does to
            // it (RTX HDR, Super Resolution), and how a torrent is coming
            Row {
                spacing: TvStyle.px(10)
                visible: tagRepeater.count > 0 || statusLine.text.length > 0
                Repeater {
                    id: tagRepeater
                    model: [Player.videoQuality, Player.hdrFormat].concat(Player.audioBadges).filter((b) => b && b.length > 0)
                    delegate: SoftRect {
                        required property string modelData
                        anchors.verticalCenter: parent.verticalCenter
                        width: tagText.implicitWidth + TvStyle.px(20)
                        height: TvStyle.px(32)
                        radius: TvStyle.px(8)
                        color: Theme.onVideo(Qt.rgba(0, 0, 0, 0.2))
                        border.width: Math.max(1, TvStyle.px(1.5))
                        border.color: Qt.rgba(0.98, 0.97, 0.95, 0.7)
                        Text {
                            id: tagText
                            anchors.centerIn: parent
                            text: modelData
                            color: "#FBF8F3"
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(16)
                            font.weight: Font.Bold
                            font.letterSpacing: TvStyle.px(0.6)
                        }
                    }
                }
                Text {
                    id: statusLine
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: tagRepeater.count > 0 ? TvStyle.px(6) : 0
                    visible: text.length > 0
                    text: [Player.enhancementStatus, root.torrentLine].filter((t) => t && t.length > 0).join(" · ")
                    color: "#D6CCE6"
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(18)
                    font.weight: Font.DemiBold
                }
            }
        }

        Column {
            x: TvStyle.px(96)
            width: parent.width - TvStyle.px(192)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: TvStyle.px(56)
            spacing: TvStyle.px(20)
            // where it is (the chapters as gaps); ← → move along it, and
            // where it goes shows before it goes (it goes when they rest)
            Column {
                width: parent.width
                spacing: TvStyle.px(14)
                Item {
                    id: barBox
                    width: parent.width
                    height: TvStyle.px(36)
                    readonly property real at: root.scrubbing ? root.scrubTo : Math.max(0, Math.min(1, Player.position))
                    Rectangle {
                        id: track
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: root.scrubbing ? TvStyle.px(14) : TvStyle.px(9)
                        Behavior on height { NumberAnimation { duration: 140 } }
                        radius: height / 2
                        color: Theme.onVideo(Qt.rgba(1, 1, 1, 0.25))
                        Rectangle {
                            width: parent.width * Math.max(0, Math.min(1, Player.position))
                            height: parent.height
                            radius: parent.radius
                            color: root.scrubbing ? Qt.rgba(1, 1, 1, 0.55) : "#FBF8F3"
                        }
                        Rectangle {
                            visible: root.scrubbing
                            x: Math.min(barBox.at, Player.position) * parent.width
                            width: Math.abs(barBox.at - Player.position) * parent.width
                            height: parent.height
                            radius: parent.radius
                            color: "#FBF8F3"
                        }
                        Repeater {
                            model: Player.chapters
                            delegate: Rectangle {
                                required property var modelData
                                visible: modelData.position > 0.005
                                x: track.width * modelData.position - width / 2
                                width: TvStyle.px(4)
                                height: track.height
                                color: Qt.rgba(0.04, 0.03, 0.06, 1)
                            }
                        }
                    }
                    Rectangle {
                        x: track.width * barBox.at - width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        width: root.scrubbing ? TvStyle.px(32) : TvStyle.px(24); height: width
                        Behavior on width { NumberAnimation { duration: 140 } }
                        radius: width / 2
                        color: "#FBF8F3"
                        border.width: root.scrubbing ? TvStyle.px(4) : 0
                        border.color: Theme.onVideo(Qt.rgba(0.04, 0.03, 0.06, 0.5))
                    }
                    // where it would go, over the knob
                    Rectangle {
                        visible: root.scrubbing
                        x: Math.max(0, Math.min(track.width - width, track.width * barBox.at - width / 2))
                        y: -height - TvStyle.px(14)
                        width: scrubText.implicitWidth + TvStyle.px(28)
                        height: TvStyle.px(44)
                        radius: height / 2
                        color: "#FBF8F3"
                        Text {
                            id: scrubText
                            anchors.centerIn: parent
                            text: root.fmt(root.scrubTo * Player.duration)
                            color: "#1C1830"
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(22)
                            font.weight: Font.ExtraBold
                        }
                    }
                    // (the mouse: a click or a drag goes there)
                    MouseArea {
                        anchors.fill: parent
                        anchors.topMargin: -TvStyle.px(12)
                        anchors.bottomMargin: -TvStyle.px(12)
                        cursorShape: Qt.PointingHandCursor
                        enabled: Player.seekable
                        function to(x) { return Math.max(0, Math.min(1, x / width)) }
                        onPressed: (m) => { root.scrubTo = to(m.x); root.scrubbing = true; scrubRest.stop(); root.poke() }
                        onPositionChanged: (m) => { if (pressed) { root.scrubTo = to(m.x); root.poke() } }
                        onReleased: root.commitScrub()
                    }
                }
                Item {
                    width: parent.width
                    height: now.height
                    Text {
                        id: now
                        text: root.fmt(Player.time)
                        color: "#D6CCE6"
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(21)
                        font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.right: parent.right
                        text: Player.duration > 0 ? "−" + root.fmt(Player.duration - Player.time) : ""
                        color: "#D6CCE6"
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(21)
                        font.weight: Font.DemiBold
                    }
                }
            }

            // what each button does here (each one clickable)
            Flow {
                width: parent.width
                spacing: TvStyle.px(30)
                Repeater {
                    model: [{ a: "accept", t: Player.paused ? qsTr("Play") : qsTr("Pause") },
                            { a: "left", b: "right", t: qsTr("Move along") },
                            { a: "prev", b: "next", t: qsTr("5 seconds") },
                            { a: "search", t: qsTr("Audio") },
                            { a: "extra", t: qsTr("Subtitles") },
                            { a: "options", t: qsTr("Options") },
                            { a: "back", t: qsTr("Close") }]
                    delegate: Item {
                        required property var modelData
                        implicitWidth: legendRow.implicitWidth
                        implicitHeight: legendRow.implicitHeight
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -TvStyle.px(8)
                            radius: height / 2
                            color: Qt.rgba(1, 1, 1, 0.12)
                            visible: legendMouse.containsMouse
                        }
                        Row {
                            id: legendRow
                            spacing: TvStyle.px(8)
                            TvGlyph { anchors.verticalCenter: parent.verticalCenter; action: modelData.a; filled: false; ink: "#D6CCE6"; size: TvStyle.px(30) }
                            TvGlyph { anchors.verticalCenter: parent.verticalCenter; visible: !!modelData.b; action: modelData.b || "accept"; filled: false; ink: "#D6CCE6"; size: TvStyle.px(30) }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                leftPadding: TvStyle.px(4)
                                text: modelData.t
                                color: legendMouse.containsMouse ? "#FBF8F3" : "#D6CCE6"
                                font.family: TvStyle.font
                                font.pixelSize: TvStyle.px(20)
                                font.weight: Font.DemiBold
                            }
                        }
                        MouseArea {
                            id: legendMouse
                            anchors.fill: parent
                            anchors.margins: -TvStyle.px(8)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Gamepad.trigger(modelData.a)
                        }
                    }
                }
            }
        }
    }

    // loading, or a word for a moment
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.42
        visible: root.busy || root.flash.length > 0
        height: TvStyle.px(64)
        width: flashText.implicitWidth + TvStyle.px(64)
        radius: height / 2
        color: Theme.onVideo(Qt.rgba(0.04, 0.03, 0.06, 0.78))
        Text {
            id: flashText
            anchors.centerIn: parent
            text: root.flash.length > 0 ? root.flash : qsTr("Loading…")
            color: "#FBF8F3"
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(26)
            font.weight: Font.Bold
        }
    }
}
