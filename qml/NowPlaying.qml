// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the music, playing — a dark room lit by the cover's colors; the
// song's note (lilac, printed, the cover seen through its round window, its
// name set around it in micro print, the track number in the corner); the
// song beside it, the controls, and what plays next on frosted glass
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window
import VISIV.Core

FocusScope {
    id: root

    // the position and the time, held while nothing shows them: a change,
    // even unseen, redraws the whole window (many times a second)
    readonly property bool _liveShowing: visible
    property real livePosition: 0
    property real liveTime: 0
    function _catchUp() { livePosition = Player.position; liveTime = Player.time }
    on_LiveShowingChanged: if (_liveShowing) _catchUp()
    Component.onCompleted: _catchUp()
    Connections {
        target: Player
        enabled: root._liveShowing
        function onTimeChanged() { root._catchUp() }
    }


    property Window window: null
    property int tab: 1         // 1 up next, 2 played before (0, lyrics, shows up next)

    signal closeRequested()
    signal moreRequested(Item button)

    readonly property color paper: Theme.cream
    readonly property color soft: Theme.alpha(Theme.cream, 0.72)
    readonly property color gold: "#E9B872"
    readonly property var sec: Theme.lightSections.music   // (the note stays lilac paper)

    // what the library knows of the song
    readonly property var known: { Library.revision; return Player.url.toString() ? Library.info(Player.url.toString()) : ({}) }
    readonly property var albumInfo: { Library.revision; return known.albumKey ? Library.album(known.albumKey) : ({}) }
    readonly property int trackNumber: known.track || (Player.queue.length > 1 ? Player.queuePosition + 1 : 0)
    readonly property int trackCount: albumInfo.songs ? albumInfo.songs.length : (Player.queue.length > 1 ? Player.queue.length : 0)
    readonly property string formatLine: {
        const parts = []
        if (Player.format) parts.push(Player.format.toUpperCase())
        for (const b of Player.audioBadges) parts.push(b.toUpperCase())
        return parts.join(" · ")
    }
    readonly property string albumLine: [Player.artist, known.year > 0 ? String(known.year) : "", known.genre || ""]
                                        .filter(t => t).join(" · ")
    readonly property string ringText: {
        const parts = []
        for (const t of [Player.title, Player.album, Player.artist])
            if (t && parts.indexOf(t) < 0)
                parts.push(t)
        if (trackNumber > 0 && trackCount > 0)
            parts.push(qsTr("Track %1 of %2").arg(two(trackNumber)).arg(two(trackCount)))
        return parts.join(" · ").toUpperCase()
    }
    function two(n) { return String(n).padStart(2, "0") }

    // ---- the room ----
    // (the valley, in place of all that follows)
    Loader {
        anchors.fill: parent
        focus: active
        sourceComponent: NowPlayingValley { host: root }
    }

    // ---- the top: back to the library, the window ----
    Item {
        id: topBar
        visible: false
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.dp(78)

        DragArea { anchors.fill: parent; window: root.window }

        FrostButton {
            x: Theme.dp(28)
            y: Theme.dp(20)
            glyph: Icons.ic_fluent_chevron_left_24
            glyphSize: Theme.dp(16)
            text: qsTr("Library")
            description: qsTr("Close player")
            onClicked: root.closeRequested()
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(20)
            y: Theme.dp(20)
            height: Theme.dp(38)
            spacing: Theme.dp(12)
            FrostButton {
                id: moreButton
                glyph: Icons.ellipsis
                description: qsTr("More")
                onClicked: root.moreRequested(moreButton)
            }
            WindowButtons {
                anchors.verticalCenter: parent.verticalCenter
                window: root.window
                color: Theme.alpha(Theme.cream, 0.8)
                hoverColor: Theme.alpha(Theme.cream, 0.12)
                visible: !Platform.mac && root.window && root.window.visibility !== Window.FullScreen
            }
        }
    }


    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: (event) => {
            if (event.angleDelta.y !== 0)
                Player.volume = Math.max(0, Math.min(Player.maxVolume, Player.volume + (event.angleDelta.y > 0 ? 0.05 : -0.05)))
        }
    }
}
