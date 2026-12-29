// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the controls over the video, on frosted glass
//  (‹ Library) Title                               ( ⧉  ⋯ )(– □ ×)
//              [4K] [Dolby Vision] [Dolby Atmos]
//  ╭────────────────────────────────────────────────────────────╮
//  │ ━━━━━━━━━━━━━━━━━━━━━━━━━━━━●━━━━━━━━━━━━━━━━━━━━━━━━━━━━━ │
//  │ (⏸) ⟲10 10⟳ (1×) ⟲  1:02:10 / 1:40:15        🔊 💬 ☰ ⛶     │
//  ╰────────────────────────────────────────────────────────────╯
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window
import VISIV.Core

Item {
    id: root

    property Window window: null      // the main window (fullscreen, move)
    // a narrow window, the bar smaller: what plays and what is set stays on
    // it, the rest goes to the menus (the speed, repeating and the TV to the
    // … one; super resolution and smooth motion to its Video Quality)
    readonly property bool slim: width < Theme.dp(1060)
    // (narrower still: the ten seconds back and on are the arrow keys, Close
    // is its cross)
    readonly property bool tiny: width < Theme.dp(860)
    property bool pip: false

    signal backRequested()
    // stop it and go back (the video goes, not to the small note)
    signal closeRequested()
    signal pictureInPictureRequested()
    // the sound without the picture (it rests, the library comes back)
    signal listenOnlyRequested()
    // Play on a TV
    signal castRequested()
    signal moreRequested(Item button)
    // the settings window, at one of its pages
    signal settingsRequested(int page)

    // liquid glass over the video: the tint takes the picture's colors (a frame
    // sampled every few seconds) and gets denser over bright scenes, so the
    // controls stay legible; the rim catches the light and the pointer
    property color glassColor: {
        const a = Player.ambientColor
        const k = Settings.reduceTransparency ? 0 : 0.34
        const alpha = Settings.reduceTransparency ? 0.94
                      : Math.min(0.94, 0.8 - 0.4 * Theme.transparency + 0.16 * Player.ambientLuma)
        return Theme.onVideo(Qt.rgba(30/255 * (1 - k) + a.r * 0.45 * k, 30/255 * (1 - k) + a.g * 0.45 * k,
                       34/255 * (1 - k) + a.b * 0.45 * k, alpha))
    }
    Behavior on glassColor { ColorAnimation { duration: 900; easing.type: Easing.InOutSine } }
    property color glassLight: {
        const a = Player.ambientColor
        return Qt.rgba(0.72 + 0.28 * a.r, 0.72 + 0.28 * a.g, 0.72 + 0.28 * a.b, 0.6)
    }
    Behavior on glassLight { ColorAnimation { duration: 900; easing.type: Easing.InOutSine } }
    readonly property color glassEdge: Qt.rgba(1, 1, 1, 0.10)
    // ARIS: frost — the paper, faint, over the picture's dark
    readonly property color frostColor: {
        const a = Player.ambientColor
        const dark = Settings.reduceTransparency ? 0.86 : Math.min(0.62, 0.3 + 0.32 * Player.ambientLuma)
        const base = Qt.rgba(0.11 * 0.7 + a.r * 0.3 * 0.45, 0.09 * 0.7 + a.g * 0.3 * 0.45, 0.17 * 0.7 + a.b * 0.3 * 0.45, dark)
        return Theme.onVideo(Qt.tint(base, Theme.alpha(Theme.cream, 0.14)))
    }
    readonly property color textColor: "#F5F5F7"
    readonly property color secondaryColor: Qt.rgba(1, 1, 1, 0.8)

    readonly property bool allOpen: videoMenu.opened
    readonly property bool menuOpen: tracksMenu.opened || allSubsMenu.opened || speedMenu.opened || chaptersMenu.opened
                                     || videoMenu.opened || outputsMenu.opened || pictureMenu.opened || enhanceMenu.opened || sleepMenu.opened || queueMenu.opened
                                     || infoPanel.opened || jumpPopup.opened || subsMenu.opened || lookMenu.opened || equalizerMenu.opened || drawer.opened || vsNote.opened

    // ---- torrents: how it is coming ----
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

    function showOsd(text) { osd.show(text) }
    // smooth motion on or off; on, without RIFE here (Windows), its best
    // quality offered: once, or again while it is chosen but not there
    function toggleSmoothMotion() {
        Settings.frameInterpolation = !Settings.frameInterpolation
        osd.show(Settings.frameInterpolation ? qsTr("Smooth motion on") : qsTr("Smooth motion off"))
        if (Settings.frameInterpolation && Motion.supported && Motion.state !== "ready" && Motion.state !== "installing"
                && (Settings.motionAi || !Settings.motionAiOffered))
            motionNote.open()
    }
    MotionNote { id: motionNote }
    function showMediaInfo() { infoPanel.open() }
    function showJump() { jumpPopup.open() }
    function showMenuAt(x, y) { if (!pip) openDrawerAt(x, y); else videoMenu.popupAt(root, x, y) }

    // ---- the drawer, and the notes that open from it ----
    // (where it was opened: at the pointer, or over "More")
    property point _drawerAt: Qt.point(-1, -1)
    function openDrawerAt(x, y) { _drawerAt = Qt.point(x, y); drawer.popupAt(root, x, y) }
    function openDrawer() {
        if (!bare.item)
            return
        _drawerAt = Qt.point(-1, -1)
        const p = bare.item.more.mapToItem(root, bare.item.more.width / 2, 0)
        drawer.popupAbove(p.x, barTop - Theme.dp(12), Theme.dp(76))
    }
    function openTracks() {
        const p = tracksPoint()
        tracksMenu.popupAbove(p.x, barTop - Theme.dp(12), Theme.dp(76))
    }
    function tracksPoint() {
        if (!bare.item)
            return Qt.point(width / 2, barTop)
        const b = bare.item.tracks
        return b.mapToItem(root, b.width / 2, 0)
    }
    function openNote(kind, from) {
        const menu = ({ speed: speedMenu, equalizer: equalizerMenu, sleep: sleepMenu, queue: queueMenu, chapters: chaptersMenu,
                        quality: enhanceMenu, picture: pictureMenu, all: videoMenu })[kind]
        const fromDrawer = drawer.opened
        drawer.close()
        if (!menu)
            return
        if (from || !fromDrawer || _drawerAt.x < 0) {
            const b = from || bare.item.more, p = b.mapToItem(root, b.width / 2, 0)
            menu.popupAbove(p.x, barTop - Theme.dp(12), Theme.dp(76))
        } else {
            menu.popupAt(root, _drawerAt.x, _drawerAt.y)
        }
    }
    readonly property PlayerDrawer drawerNote: drawer
    PlayerDrawer { id: drawer; host: root }
    // (VS mode's note, over its button)
    VsNote { id: vsNote; host: root }
    function openVs(from) {
        const p = from.mapToItem(root, from.width / 2, 0)
        vsNote.popupAbove(p.x, barTop - Theme.dp(12), Theme.dp(76))
    }

    // ---- auto hide, like the TV app ----
    property bool _idle: false
    property real _pointerY: 0
    property int _hoverCount: 0
    // the position and the time, held while nothing shows them: a change,
    // even unseen, redraws the whole window (many times a second)
    readonly property bool _liveShowing: visible && (shown || pip)
    property real livePosition: 0
    property real liveTime: 0
    function _catchUp() { livePosition = Player.position; liveTime = Player.time }
    on_LiveShowingChanged: if (_liveShowing) _catchUp()
    Connections {
        target: Player
        enabled: root._liveShowing
        function onTimeChanged() { root._catchUp() }
    }
    readonly property bool shown: !Player.playing || Player.loadingVideo || menuOpen || _hoverCount > 0 || !_idle

    // how much of the foot the panel takes, with some air over it
    readonly property real barRoom: height - (bare.item ? bare.item.wordsTop : barTop) + Theme.dp(16)
    readonly property real barTop: bare.item ? bare.item.barTop : height

    function wake() {
        _idle = false
        idleTimer.restart()
    }

    Timer {
        id: idleTimer
        interval: 1100
        onTriggered: root._idle = true
    }

    Component.onCompleted: { _catchUp(); wake() }

    // the pointer goes with the controls, still over the picture (set on the
    // window too: the handler's cursor would only change with a movement)
    readonly property bool _pointerHidden: visible && !shown && pointerHover.hovered
    on_PointerHiddenChanged: Platform.setPointerHidden(root.Window.window, _pointerHidden)
    Component.onDestruction: if (_pointerHidden) Platform.setPointerHidden(root.Window.window, false)

    // Qt re-delivers hover events when the scene changes under a still cursor,
    // so only real movement counts
    HoverHandler {
        id: pointerHover
        property point last: Qt.point(-1, -1)
        cursorShape: root.shown ? Qt.ArrowCursor : Qt.BlankCursor
        onHoveredChanged: if (!hovered) Theme.leavePointer(root.Window.window)
        onPointChanged: {
            const p = point.scenePosition
            Theme.trackPointer(root.Window.window, p)
            if (Math.abs(p.x - last.x) + Math.abs(p.y - last.y) < 2)
                return
            last = p
            root._pointerY = pointerHover.point.position.y
            root.wake()
        }
    }

    // right click: the video menu
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: (eventPoint) => {
            root.wake()
            if (!root.pip)
                root.openDrawerAt(eventPoint.position.x, eventPoint.position.y)
            else
                videoMenu.popupAt(root, eventPoint.position.x, eventPoint.position.y)
        }
    }

    // the glass light follows the pointer during drags too (the seek bar)
    Item {
        anchors.fill: parent
        z: 1000
        PointHandler {
            acceptedButtons: Qt.AllButtons
            onPointChanged: if (active) Theme.trackPointer(root.Window.window, point.scenePosition)
        }
    }

    // ---- gestures on the picture ----
    // wheel: volume; horizontal swipe (touchpad) or Shift+wheel: seek
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real seekAccum: 0
        onWheel: (event) => {
            root.wake()
            const dx = event.angleDelta.x !== 0 ? event.angleDelta.x : ((event.modifiers & Qt.ShiftModifier) ? event.angleDelta.y : 0)
            if (dx !== 0 && Player.seekable) {
                seekAccum += dx
                if (Math.abs(seekAccum) >= 120) {
                    const step = seekAccum > 0 ? -5 : 5
                    seekAccum = 0
                    Player.seekRelative(step)
                    osd.show(step > 0 ? qsTr("+5 s") : qsTr("−5 s"))
                }
                return
            }
            if (event.angleDelta.y !== 0) {
                Player.muted = false
                Player.volume = Math.max(0, Math.min(Player.maxVolume, Player.volume + (event.angleDelta.y > 0 ? 0.05 : -0.05)))
                osd.show(qsTr("Volume %1%").arg(Math.round(Player.volume * 100)))
            }
        }
    }
    // pinch (touchpad, touch screen): zoom into the picture
    PinchHandler {
        target: null
        property real startPanscan: 0
        onActiveChanged: if (active) startPanscan = Number(Player.tuning.panscan) || 0
        onActiveScaleChanged: {
            const v = Math.max(0, Math.min(1, startPanscan + (activeScale - 1) * 1.5))
            Player.setOption("panscan", v)
        }
    }
    // press and hold: double speed while held (like the phone apps)
    property bool _boost: false
    property real _speedBefore: 1
    function endBoost() {
        if (!_boost)
            return
        _boost = false
        Player.speed = _speedBefore
        osd.show(qsTr("%1×").arg(+_speedBefore.toFixed(2)))
    }

    // click toggles play, double click toggles fullscreen
    TapHandler {
        id: tapHandler
        longPressThreshold: 0.45
        // a click that closes a menu or a panel only closes it (and is not
        // half of a double click either)
        property bool dismissing: false
        property int dismissedAt: 0
        onLongPressed: {
            if (!Player.playing || dismissing || root.inTitleStrip(tapHandler.point.position))
                return
            root._speedBefore = Player.speed
            root._boost = true
            Player.speed = 2
            osd.show(qsTr("2× ▸▸"))
        }
        onPressedChanged: {
            if (pressed)
                dismissing = Date.now() - Theme.popupClosedAt < 250
            else
                root.endBoost()
        }
        onCanceled: root.endBoost()
        onTapped: {
            // (the top is the window's title bar: its double click maximizes,
            // and a click there does not pause)
            if (root.inTitleStrip(tapHandler.point.position))
                return
            const n = tapHandler.tapCount
            if (dismissing) {
                dismissedAt = n
                return
            }
            if (n === 1)
                dismissedAt = 0
            if (n - (dismissedAt > 0 && dismissedAt < n ? dismissedAt : 0) >= 2) {
                singleClick.stop()
                if (root.pip)
                    root.pictureInPictureRequested()   // back to the window
                else
                    root.toggleFullscreen()
            } else {
                singleClick.restart()
            }
        }
    }

    Timer {
        id: singleClick
        interval: 260
        onTriggered: Player.togglePause()
    }

    function inTitleStrip(p) {
        return root.window && root.window.visibility !== Window.FullScreen && !root.pip && root.shown && p.y < Theme.dp(76)
    }

    function toggleFullscreen() {
        if (window.visibility === Window.FullScreen)
            window.showNormal()
        else
            window.showFullScreen()
    }

    // the controls with no panel (PlayerBare)
    DragArea {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.dp(76)
        window: root.window
        visible: !!bare.item && root.shown && !root.pip && root.window && root.window.visibility !== Window.FullScreen
    }
    Loader {
        id: bare
        anchors.fill: parent
        opacity: root.shown ? 1 : 0
        visible: opacity > 0 && !root.pip
        Behavior on opacity { NumberAnimation { duration: Theme.durationLong; easing.type: Easing.InOutSine } }
        sourceComponent: PlayerBare {
            host: root
            drawer: root.drawerNote
            ccOpen: tracksMenu.opened || lookMenu.opened || allSubsMenu.opened || subsMenu.opened
            pointerY: root._pointerY
        }
    }


    // ---- picture in picture: a small window of its own ----------------------
    // the picture: a veil and the few controls a small window needs; listening
    // only: a strip in the light of a still of the video, with its controls

    // the still: where the picture was left
    property real _stillAt: 0
    Connections {
        target: Player
        function onListenOnlyChanged() { if (Player.listenOnly) root._stillAt = Math.floor(Player.time) }
    }
    readonly property string stillImage: Player.url.toString().startsWith("file:")
                                         ? Theme.seekPreview(Player.url, _stillAt) : ""

    component PipButton: ToolButton {
        size: Theme.dp(32)
        iconSize: Theme.dp(16)
        radius: size / 2
        hoverColor: Theme.alpha(Theme.cream, 0.16)
        checkedColor: Theme.alpha(Theme.cream, 0.24)
        iconColor: Theme.cream
    }
    component PipPlay: T.AbstractButton {
        id: pipPlay
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: Player.playing ? qsTr("Pause") : qsTr("Play")
        onClicked: Player.togglePause()
        background: Rectangle {
            radius: width / 2
            color: pipPlay.hovered ? "white" : Theme.cream
            scale: pipPlay.pressed ? 0.92 : 1
            Behavior on scale { NumberAnimation { duration: 120 } }
            border.width: pipPlay.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.lightSections.video.fill
        }
        contentItem: IconLabel {
            text: Player.playing ? Icons.pause_filled : Icons.play_filled
            font.pixelSize: Math.round(pipPlay.width * 0.42)
            color: "#1F1838"
        }
    }
    component PipSeek: Slider {
        height: Theme.dp(14)
        thickness: Theme.dp(3)
        hoverThickness: Theme.dp(5)
        trackColor: Theme.alpha(Theme.cream, 0.25)
        fillColor: Theme.lightSections.video.fill
        knobColor: Theme.cream
        knobSize: Theme.dp(12)
        value: root.livePosition
        // (a stream: what is already downloaded, lighter, ahead of it)
        bufferValue: Player.buffered
        enabled: Player.seekable
        onMoved: (v) => Player.seekToPosition(v)
        onReleased: (v) => Player.seekToPosition(v, true)
        Accessible.name: qsTr("Position")
    }

    // the picture
    Item {
        id: pipChrome
        anchors.fill: parent
        visible: root.pip && !Player.listenOnly
        opacity: root.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durationLong; easing.type: Easing.InOutSine } }

        // a small window is moved by any of it
        DragHandler {
            target: null
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            onActiveChanged: if (active && root.window) root.window.startSystemMove()
        }
        Scrim {
            anchors.fill: parent
            topAlpha: 0.42
            middleAlpha: 0.2
            middleAt: 0.45
            bottomAlpha: 0.55
        }
        Row {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.dp(8)
            spacing: Theme.dp(2)
            PipButton {
                iconText: Icons.headphones
                description: qsTr("Listen only (B): the picture rests, the sound goes on")
                onClicked: root.listenOnlyRequested()
            }
            PipButton {
                iconText: Icons.pip
                checked: true
                description: qsTr("Back to the window")
                onClicked: root.pictureInPictureRequested()
            }
        }
        Row {
            anchors.centerIn: parent
            spacing: Theme.dp(14)
            PipButton {
                anchors.verticalCenter: parent.verticalCenter
                size: Theme.dp(38); iconSize: Theme.dp(20)
                iconText: Icons.skip_back
                description: qsTr("Back 10 seconds")
                onClicked: Player.seekRelative(-10)
            }
            PipPlay { width: Theme.dp(46); height: Theme.dp(46) }
            PipButton {
                anchors.verticalCenter: parent.verticalCenter
                size: Theme.dp(38); iconSize: Theme.dp(20)
                iconText: Icons.skip_for
                description: qsTr("Forward 10 seconds")
                onClicked: Player.seekRelative(10)
            }
        }
        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.dp(12)
            spacing: Theme.dp(8)
            Label {
                text: Theme.formatTime(root.liveTime)
                font.pixelSize: Theme.dp(11)
                color: Theme.alpha(Theme.cream, 0.88)
            }
            PipSeek { Layout.fillWidth: true }
            Label {
                text: Player.duration > 0 ? "−" + Theme.formatTime(Math.max(0, Player.duration - root.liveTime)) : ""
                font.pixelSize: Theme.dp(11)
                color: Theme.alpha(Theme.cream, 0.88)
            }
        }
    }

    // listening only: the strip
    Item {
        id: pipStrip
        anchors.fill: parent
        visible: root.pip && Player.listenOnly

        Rectangle { anchors.fill: parent; color: Theme.night }
        RoomGlow {
            anchors.fill: parent
            cover: root.stillImage
            base0: "#A8503C"
            base1: "#D49A5C"
            base2: "#4E2846"
        }
        // moved by any of it; a double click goes back to the window
        MouseArea {
            anchors.fill: parent
            property point from
            onPressed: (mouse) => from = Qt.point(mouse.x, mouse.y)
            onPositionChanged: (mouse) => {
                if (pressed && root.window && Math.abs(mouse.x - from.x) + Math.abs(mouse.y - from.y) > 4)
                    root.window.startSystemMove()
            }
            onDoubleClicked: root.pictureInPictureRequested()
        }

        // the still, in a printed frame, under the headphones
        Item {
            id: stillWindow
            x: Theme.dp(18)
            y: Theme.dp(18)
            width: Theme.dp(100)
            height: Theme.dp(56)
            SoftRect {
                anchors.fill: parent
                anchors.margins: -Theme.dp(4.5)
                radius: Theme.dp(14.5)
                color: "transparent"
                border.width: Math.max(1, Theme.dp(1.4))
                border.color: Theme.alpha(Theme.cream, 0.32)
            }
            SoftRect {
                anchors.fill: parent
                radius: Theme.dp(10)
                color: "#1C2340"
                RoundedImage {
                    anchors.fill: parent
                    visible: status === Image.Ready
                    source: root.stillImage
                    radius: Theme.dp(10)
                    opacity: 0.6
                }
                IconLabel {
                    anchors.centerIn: parent
                    text: Icons.headphones_filled
                    font.pixelSize: Theme.dp(22)
                    color: Theme.cream
                }
            }
        }

        ColumnLayout {
            anchors.left: stillWindow.right
            anchors.leftMargin: Theme.dp(14)
            anchors.right: stripButtons.left
            anchors.rightMargin: Theme.dp(6)
            anchors.verticalCenter: stillWindow.verticalCenter
            spacing: Theme.dp(2)
            Label {
                Layout.fillWidth: true
                text: Player.title
                font.pixelSize: Theme.dp(15)
                font.weight: Font.DemiBold
                color: Theme.cream
            }
            Label {
                Layout.fillWidth: true
                textFormat: Text.StyledText
                text: Theme.formatTime(root.liveTime) + (Player.duration > 0
                      ? " <font color=\"" + Theme.alpha(Theme.cream, 0.5) + "\">/ " + Theme.formatTime(Player.duration) + "</font>" : "")
                font.pixelSize: Theme.dp(12)
                color: Theme.alpha(Theme.cream, 0.8)
            }
        }
        Row {
            id: stripButtons
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(10)
            anchors.top: parent.top
            anchors.topMargin: Theme.dp(10)
            spacing: Theme.dp(2)
            PipButton {
                iconText: Icons.headphones_filled
                checked: true
                description: qsTr("Show the picture again (B)")
                onClicked: Player.listenOnly = false
            }
            PipButton {
                iconText: Icons.pip
                description: qsTr("Back to the window")
                onClicked: root.pictureInPictureRequested()
            }
        }

        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: Theme.dp(12)
            anchors.rightMargin: Theme.dp(18)
            anchors.bottomMargin: Theme.dp(14)
            height: Theme.dp(40)
            spacing: Theme.dp(6)
            PipButton {
                iconText: Icons.skip_back
                iconSize: Theme.dp(18)
                description: qsTr("Back 10 seconds")
                onClicked: Player.seekRelative(-10)
            }
            PipPlay { Layout.preferredWidth: Theme.dp(40); Layout.preferredHeight: Theme.dp(40) }
            PipButton {
                iconText: Icons.skip_for
                iconSize: Theme.dp(18)
                description: qsTr("Forward 10 seconds")
                onClicked: Player.seekRelative(10)
            }
            PipSeek {
                Layout.fillWidth: true
                Layout.leftMargin: Theme.dp(8)
            }
            Label {
                text: Player.duration > 0 ? "−" + Theme.formatTime(Math.max(0, Player.duration - root.liveTime)) : ""
                font.pixelSize: Theme.dp(11)
                color: Theme.alpha(Theme.cream, 0.8)
            }
        }
    }

    // the window's glass edge, over the video (Windows: the controls' window)
    WindowRim {
        window: root.window
        visible: Platform.windows && root.window && root.window.visibility === Window.Windowed && !Settings.reduceTransparency
        opacity: bare.opacity * 0.6 + 0.4
        glassLight: root.glassLight
    }

    // the video is opening, or waits for data: what it waits for
    Item {
        id: waitingPill
        readonly property bool shown: Player.loadingVideo || Player.buffering
        anchors.centerIn: parent
        width: waitRow.implicitWidth + Theme.dp(40)
        height: Theme.dp(46)
        z: 40
        opacity: shown ? 1 : 0
        visible: opacity > 0
        // not for a blink: only when it lasts
        Behavior on opacity { NumberAnimation { duration: waitingPill.shown ? 260 : 160 } }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Theme.onVideo(Qt.tint(Qt.rgba(0.08, 0.06, 0.14, 0.78), Theme.alpha(Theme.cream, 0.1)))
            border.width: 1
            border.color: Theme.alpha(Theme.cream, 0.18)
        }
        Row {
            id: waitRow
            anchors.centerIn: parent
            spacing: Theme.dp(12)
            LoadingDots { anchors.verticalCenter: parent.verticalCenter; color: "#F5F5F7"; running: waitingPill.visible }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                color: "#F5F5F7"
                font.weight: Font.Medium
                text: {
                    const what = Player.loadingVideo ? qsTr("Opening") : qsTr("Buffering")
                    if (!root.isTorrent || !root.ts.hash) return what
                    if (Vpn.missing) return qsTr("Waiting for your VPN")
                    if ((root.ts.peers || 0) === 0) return what + " · " + qsTr("looking for peers")
                    return what + " · " + root.rate(root.ts.downloadRate) + " · "
                           + (root.ts.peers === 1 ? qsTr("1 peer") : qsTr("%1 peers").arg(root.ts.peers))
                }
            }
        }
    }

    // a button on the dark glass of the player (light theme or not)
    component DarkPill: T.AbstractButton {
        id: dp
        implicitHeight: Theme.dp(34)
        implicitWidth: dpLabel.implicitWidth + Theme.dp(28)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: text
        background: SoftRect {
            radius: Theme.pill(height)
            color: dp.hovered ? Theme.cream : Theme.alpha(Theme.cream, 0.16)
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        contentItem: Label {
            id: dpLabel
            text: dp.text
            color: dp.hovered ? "#1F1838" : Theme.cream
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    // ---- playing on a TV: said over the picture here (paused) ----
    Item {
        id: castCard
        visible: opacity > 0 && !root.pip
        opacity: Cast.device !== "" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        anchors.centerIn: parent
        z: 40
        width: castColumn.implicitWidth + Theme.dp(64)
        height: castColumn.implicitHeight + Theme.dp(48)
        SoftRect {
            anchors.fill: parent
            radius: Theme.dp(28)
            color: root.frostColor
            border.width: 1
            border.color: Theme.alpha(Theme.cream, 0.3)
        }
        Column {
            id: castColumn
            anchors.centerIn: parent
            spacing: Theme.dp(8)
            IconLabel {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Cast.deviceKind === "chromecast" ? Icons.renderer : Icons.tv
                font.pixelSize: Theme.dp(40)
                color: Theme.lightSections.video.fill
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Playing on %1").arg(Cast.deviceName)
                font.family: Theme.displayFamily
                color: Theme.cream
                font.pixelSize: Theme.dp(18)
                font.weight: Font.DemiBold
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Cast.state === "error" ? Cast.error : (Cast.duration > 0 ? Theme.formatTime(Cast.time) + " / " + Theme.formatTime(Cast.duration) : "")
                color: Cast.state === "error" ? "#FF8A8A" : "#A1A1A6"
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                topPadding: Theme.dp(6)
                spacing: Theme.dp(10)
                DarkPill { text: qsTr("Controls"); onClicked: root.castRequested() }
                DarkPill { text: qsTr("Play Here"); onClicked: Cast.stop() }
            }
        }
    }

    OsdPill {
        id: osd
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.dp(84)
        z: 50
    }

    // ---- Skip Intro: a chapter named like one (an intro, an opening, a recap) ----
    readonly property var _chapterNow: Player.chapter >= 0 && Player.chapter < Player.chapters.length ? Player.chapters[Player.chapter] : null
    readonly property string _chapterTitle: _chapterNow ? String(_chapterNow.title || "").trim() : ""
    readonly property bool inRecap: /^(recap|previously)/i.test(_chapterTitle)
    readonly property bool inIntro: Player.hasVideo && Player.chapter + 1 < Player.chapters.length
                                    && (inRecap || /^(intro|opening|op\b|opening credits|title sequence|main titles?)/i.test(_chapterTitle))
    readonly property bool inCredits: /(credits|ending|outro|^ed\b|^end\b)/i.test(_chapterTitle) && !/^opening/i.test(_chapterTitle)
    // an intro learned from the earlier episodes (skipped by hand twice)
    readonly property var _learned: Player.learnedIntro
    readonly property bool inLearnedIntro: Player.hasVideo && _learned.end !== undefined && !inIntro
                                           && Player.time >= Math.max(0, _learned.start - 3) && Player.time < _learned.end - 4
    // the credits with more after them (a scene after the credits), and no next episode to go to
    readonly property bool inSkippableCredits: Player.hasVideo && inCredits && !nextUp && Player.chapter + 1 < Player.chapters.length
    // above the bar while it shows, near the corner when it does not
    property real _cornerBottom: root.shown ? root.height - root.barTop + Theme.dp(16) : Theme.dp(36)
    Behavior on _cornerBottom { NumberAnimation { duration: Theme.durationLong; easing.type: Easing.OutCubic } }

    T.AbstractButton {
        id: skipIntro
        visible: opacity > 0 && !root.pip
        opacity: (root.inIntro || root.inLearnedIntro || root.inSkippableCredits) && !nextCard.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        anchors.right: parent.right
        anchors.rightMargin: Theme.dp(44)
        y: root.height - root._cornerBottom - height
        z: 45
        implicitHeight: Theme.dp(44)
        implicitWidth: skipLabel.implicitWidth + Theme.dp(44)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: skipLabel.text
        HoverHandler { onHoveredChanged: root._hoverCount += hovered ? 1 : -1 }
        onClicked: {
            if (root.inLearnedIntro) {
                Player.jumpTo(root._learned.end)
                return
            }
            const next = Player.chapters[Player.chapter + 1]
            if (next) Player.jumpTo(next.time)
        }
        background: SoftRect {
            radius: Theme.pill(height)
            color: skipIntro.hovered ? Theme.cream : root.frostColor
            Behavior on color { ColorAnimation { duration: 140 } }
            border.width: 1
            border.color: Theme.alpha(Theme.cream, 0.3)
        }
        contentItem: Label {
            id: skipLabel
            text: root.inSkippableCredits ? qsTr("Skip Credits") : root.inRecap ? qsTr("Skip Recap") : qsTr("Skip Intro")
            color: skipIntro.hovered ? "#1F1838" : Theme.cream
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    // ---- it went on from where it was left: where, and the way back to its start ----
    Item {
        id: resumePill
        property bool shown: false
        property bool hovered: resumeHover.hovered
        visible: opacity > 0 && !root.pip
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        anchors.left: parent.left
        anchors.leftMargin: Theme.dp(44)
        y: root.height - root._cornerBottom - height + (shown ? 0 : Theme.dp(8))
        Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        z: 45
        width: resumeRow.implicitWidth + Theme.dp(26)
        height: Theme.dp(44)
        HoverHandler { id: resumeHover; onHoveredChanged: root._hoverCount += hovered ? 1 : -1 }
        Connections {
            target: Player
            function onResumedFromChanged() {
                if (Player.resumedFrom > 0) {
                    resumePill.shown = true
                    resumeTimer.restart()
                } else {
                    resumePill.shown = false
                }
            }
        }
        Timer {
            id: resumeTimer
            interval: 9000
            onTriggered: if (resumePill.hovered) restart(); else resumePill.shown = false
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: root.frostColor
            border.width: 1
            border.color: Theme.alpha(Theme.cream, 0.3)
        }
        Row {
            id: resumeRow
            anchors.verticalCenter: parent.verticalCenter
            x: Theme.dp(20)
            spacing: Theme.dp(14)
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Continuing from %1").arg(Theme.formatTime(Player.resumedFrom))
                color: Theme.cream
                font.weight: Font.Medium
            }
            DarkPill {
                id: startOver
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Start Over")
                onClicked: {
                    Player.jumpTo(0)
                    resumePill.shown = false
                }
            }
        }
    }

    // ---- the next episode: near the end (or in the credits), a card with a
    // countdown; a local one waits in the queue, an add-on's is looked for ----
    readonly property var nextUp: {
        if (!Player.hasVideo)
            return null
        const q = Player.queue, i = Player.queuePosition
        if (i >= 0 && i + 1 < q.length) {
            Library.revision
            const now = Library.info(Player.url.toString()), nx = Library.info(q[i + 1].url)
            if (now.kind !== "episode" || nx.kind !== "episode" || nx.show !== now.show)
                return null
            Details.revision
            const d = Details.episode(nx.show, nx.year || 0, nx.season, nx.episode)
            return { addon: false, show: nx.show, season: nx.season, episode: nx.episode,
                     title: d.title || nx.title, image: d.thumbnail || Theme.thumbnail(nx.url) }
        }
        const a = Addons.nextEpisode
        if (a && a.videoId)
            return { addon: true, show: a.name, season: a.season, episode: a.episode, title: a.title || "", image: a.thumbnail || "" }
        return null
    }
    function goNext() {
        nextCard.close()
        if (!root.nextUp)
            return
        if (root.nextUp.addon) Addons.playNextEpisode()
        else Player.next()
    }
    Connections {
        target: Player
        function onFileLoaded() { nextCard.close(); nextCard.held = false }
    }
    Timer {
        // once a second while it plays (the bar's time is not kept when it hides)
        interval: 1000
        repeat: true
        // (the controls shown: the window's, or the small one's)
        running: root.visible && Player.hasVideo && Player.playing && !root.pip && root.nextUp !== null
        onTriggered: {
            const left = Player.duration - Player.time
            if (!(Player.duration > 300) || !(left >= 0))
                return
            if (root.nextUp.addon && left < 90)
                Addons.prepareNextEpisode()
            const due = root.inCredits || left <= 22
            if (!nextCard.shown) {
                if (due && !nextCard.held)
                    nextCard.open(Settings.autoNextEpisode ? Math.max(1, Math.min(10, Math.floor(left) - 1)) : -1)
                return
            }
            if (!due && left > 40) {
                nextCard.close() // (sought back)
                return
            }
            if (nextCard.count > 0 && --nextCard.count === 0)
                root.goNext()
        }
    }

    Item {
        id: nextCard
        property bool shown: false
        property bool held: false     // dismissed: not again for this video
        property int count: -1        // seconds to go (-1: no countdown)
        property int countFrom: 10
        function open(seconds) { count = seconds; countFrom = Math.max(1, seconds); shown = true }
        function close() { shown = false; count = -1 }
        visible: opacity > 0 && !root.pip
        opacity: shown && root.nextUp ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        transform: Translate { y: (1 - nextCard.opacity) * Theme.dp(14) }
        anchors.right: parent.right
        anchors.rightMargin: Theme.dp(44)
        y: root.height - root._cornerBottom - height
        z: 46
        width: Math.min(Theme.dp(410), root.width - Theme.dp(60))
        height: (paperNote.item ? paperNote.item.implicitHeight : 0)
        // (a photograph of what comes)
        Loader {
            id: paperNote
            width: parent.width
            active: root.nextUp !== null && root.nextUp !== undefined
            sourceComponent: NextNote {
                next: root.nextUp
                count: nextCard.count
                countFrom: nextCard.countFrom
                running: nextCard.shown
                onPlayRequested: root.goNext()
                onStayRequested: nextCard.stay()
            }
        }
        function stay() {
            held = true
            close()
            if (root.nextUp && root.nextUp.addon)
                Addons.holdNextEpisode()
        }
        HoverHandler { onHoveredChanged: root._hoverCount += hovered ? 1 : -1 }

    }


    VideoMenu {
        id: videoMenu
        fromTop: true
        night: true
        slim: root.slim
        onCastRequested: root.castRequested()
        onMediaInfoRequested: infoPanel.open()
        onJumpRequested: jumpPopup.open()
        onOsd: (text) => osd.show(text)
        onOutputsRequested: (from) => root.openSubmenu(outputsMenu, from)
        onSubmenuRequested: (from, kind) => root.openSubmenu(kind === "speed" ? speedMenu : kind === "sleep" ? sleepMenu : kind === "equalizer" ? equalizerMenu
                                                                  : kind === "enhance" ? enhanceMenu : pictureMenu, from)
    }
    // ---- Up Next: the queue, reorderable ----
    GlassMenu {
        night: true
        id: queueMenu
        width: Math.min(Theme.dp(420), root.width - Theme.dp(32))
        readonly property int rowHeight: Theme.dp(62)
        property int dragFrom: -1
        property int dropAt: -1

        Item {
            Layout.fillWidth: true
            implicitHeight: Theme.dp(40)
            opacity: queueMenu.revealAt(y)
            Label {
                id: queueTitle
                anchors.left: parent.left
                anchors.leftMargin: Theme.dp(12)
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Up Next")
                color: queueMenu.ink
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(20)
                font.weight: Font.Bold
            }
            Label {
                anchors.left: queueTitle.right
                anchors.leftMargin: Theme.dp(8)
                anchors.baseline: queueTitle.baseline
                readonly property int n: Player.queue.length
                text: n === 1 ? qsTr("1 item") : qsTr("%1 items").arg(n)
                color: queueMenu.ink2
            }
            T.AbstractButton {
                id: clearQueueButton
                anchors.right: parent.right
                anchors.rightMargin: Theme.dp(6)
                anchors.verticalCenter: parent.verticalCenter
                visible: Player.queue.length > 1
                hoverEnabled: true
                implicitHeight: Theme.dp(26)
                implicitWidth: clearLabel.implicitWidth + Theme.dp(18)
                background: SoftRect { radius: Theme.pill(height); color: clearQueueButton.hovered ? queueMenu.highlightColor : "transparent" }
                contentItem: Label { id: clearLabel; text: qsTr("Clear"); color: queueMenu.printColor; font.weight: Font.DemiBold; font.underline: true; horizontalAlignment: Text.AlignHCenter }
                onClicked: Player.clearQueue()
                Accessible.name: qsTr("Clear the queue")
            }
        }

        ListView {
            id: queueList
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(contentHeight, Math.max(queueMenu.rowHeight * 2, root.height * 0.5))
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height
            model: Player.queue
            opacity: queueMenu.revealAt(y)
            // the current item in view when the panel opens
            Connections {
                target: queueMenu
                function onOpened() { queueList.positionViewAtIndex(Math.max(0, Player.queuePosition), ListView.Contain) }
            }

            delegate: T.ItemDelegate {
                id: row
                required property var modelData
                required property int index
                readonly property bool current: modelData.index === Player.queuePosition
                readonly property var known: { Library.revision; return Library.info(modelData.url) }
                readonly property bool dragging: queueMenu.dragFrom === index
                width: ListView.view.width
                height: queueMenu.rowHeight
                hoverEnabled: true
                leftPadding: Theme.dp(8)
                rightPadding: Theme.dp(6)
                opacity: dragging ? 0.45 : 1

                background: SoftRect {
                    radius: Theme.dp(14)
                    color: row.current ? Theme.alpha(queueMenu.printColor, 0.1) : (row.hovered ? Theme.alpha(queueMenu.printColor, 0.06) : "transparent")
                    Behavior on color { ColorAnimation { duration: 120 } }
                }

                contentItem: RowLayout {
                    spacing: Theme.dp(12)
                    // the frame of the video (or the cover)
                    SquircleRect {
                        Layout.preferredWidth: Theme.dp(80)
                        Layout.preferredHeight: Theme.dp(45)
                        radius: Theme.dp(6)
                        color: Theme.alpha(queueMenu.ink, 0.08)
                        RoundedImage {
                            id: rowThumb
                            anchors.fill: parent
                            radius: Theme.dp(6)
                            // (an add-on's episode: its still)
                            source: row.modelData.image || Theme.thumbnail(row.modelData.url)
                            visible: status === Image.Ready
                        }
                        SquircleRect {
                            anchors.fill: parent
                            radius: Theme.dp(6)
                            visible: row.current
                            color: Qt.rgba(0, 0, 0, 0.45)
                        }
                        IconLabel {
                            anchors.centerIn: parent
                            visible: row.current || rowThumb.status !== Image.Ready
                            text: row.current ? (Player.playing ? Icons.visualization : Icons.pause_filled) : Icons.topbar_video
                            font.pixelSize: Theme.dp(18)
                            color: row.current ? "white" : queueMenu.ink2
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(2)
                        Label {
                            Layout.fillWidth: true
                            text: row.current ? Player.title : (row.known.title || row.modelData.title)
                            elide: Text.ElideRight
                            color: queueMenu.ink
                            font.pixelSize: Theme.dp(14)
                            font.weight: Font.DemiBold
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: text.length > 0
                            text: {
                                const k = row.known
                                const parts = []
                                if (row.current)
                                    parts.push(qsTr("Now Playing"))
                                if (row.modelData.detail)
                                    parts.push(row.modelData.detail)
                                else if (k.show)
                                    parts.push(k.season > 0 ? qsTr("S%1 E%2").arg(k.season).arg(k.episode) : k.show)
                                if (k.duration > 0)
                                    parts.push(Theme.formatDuration(k.duration))
                                else if (k.artist)
                                    parts.push(k.artist)
                                return parts.join(" · ")
                            }
                            color: row.current ? queueMenu.printColor : queueMenu.ink2
                            font.pixelSize: Theme.dp(12)
                        }
                    }
                    ToolButton {
                        visible: !row.current && (row.hovered || hovered)
                        size: Theme.dp(28); radius: size / 2
                        iconText: Icons.close
                        iconColor: queueMenu.ink2
                        hoverColor: Theme.alpha(queueMenu.ink, 0.08)
                        description: qsTr("Remove from queue")
                        onClicked: Player.removeFromQueue(row.index)
                    }
                    // drag to reorder
                    IconLabel {
                        Layout.preferredWidth: Theme.dp(22)
                        horizontalAlignment: Text.AlignHCenter
                        text: Icons.ic_fluent_arrow_move
                        font.pixelSize: Theme.dp(15)
                        color: Theme.alpha(queueMenu.ink, row.hovered ? 0.6 : 0.25)
                        HoverHandler { cursorShape: Qt.SizeVerCursor }
                        DragHandler {
                            target: null
                            xAxis.enabled: false
                            onActiveChanged: {
                                if (active) {
                                    queueMenu.dragFrom = row.index
                                    queueMenu.dropAt = row.index
                                } else {
                                    const from = queueMenu.dragFrom, at = queueMenu.dropAt
                                    queueMenu.dragFrom = -1
                                    queueMenu.dropAt = -1
                                    if (from >= 0 && at >= 0 && at !== from && at !== from + 1)
                                        Player.moveInQueue(from, at > from ? at - 1 : at)
                                }
                            }
                            onCentroidChanged: {
                                if (!active)
                                    return
                                const p = parent.mapToItem(queueList.contentItem, centroid.position.x, centroid.position.y)
                                queueMenu.dropAt = Math.max(0, Math.min(queueList.count, Math.round(p.y / queueMenu.rowHeight)))
                            }
                        }
                    }
                }

                onClicked: Player.playIndex(index)
            }

            // where a dragged item will go
            Rectangle {
                visible: queueMenu.dragFrom >= 0 && queueMenu.dropAt >= 0
                parent: queueList.contentItem
                z: 100
                x: Theme.dp(8)
                width: queueList.width - Theme.dp(16)
                y: queueMenu.dropAt * queueMenu.rowHeight - height / 2
                height: Theme.dp(3)
                radius: height / 2
                color: queueMenu.printColor
                Behavior on y { SpringAnimation { spring: 8; damping: 0.5 } }
            }
        }

        GlassMenu.Separator { }
        GlassMenu.Entry {
            text: qsTr("Add to Queue…")
            onClicked: {
                const urls = Platform.pickMedia(qsTr("Add to the queue"))
                if (urls.length > 0) {
                    Player.enqueue(urls)
                    osd.show(urls.length === 1 ? qsTr("Added to the queue") : qsTr("%1 added to the queue").arg(urls.length))
                }
            }
        }
    }

    // next to the entry of the ⋯ menu that opened it
    function openSubmenu(menu, from) {
        const p = from.mapToItem(root, 0, 0)
        menu.x = Math.max(Theme.dp(8), p.x - menu.width - Theme.dp(6))
        menu.y = Math.max(Theme.dp(8), Math.min(root.height - menu.implicitHeight - Theme.dp(8), p.y))
        menu.open()
    }
    GlassMenu {
        night: true
        id: pictureMenu
        width: Theme.dp(300)
        readonly property var t: Player.tuning
        GlassMenu.Header { text: qsTr("Picture") }
        GlassMenu.Choices {
            plain: true
            text: qsTr("Rotate")
            model: [ { text: qsTr("Auto"), value: "auto" }, { text: "0°", value: "0" }, { text: "90°", value: "90" },
                     { text: "180°", value: "180" }, { text: "270°", value: "270" } ]
            value: Settings.autoRotate ? "auto" : String(Number(pictureMenu.t.rotation) || 0)
            onPicked: (v) => osd.show(Player.rotateTo(v))
        }
        Repeater {
            model: [ { name: "brightness", text: qsTr("Brightness") }, { name: "contrast", text: qsTr("Contrast") },
                     { name: "saturation", text: qsTr("Saturation") }, { name: "gamma", text: qsTr("Gamma") } ]
            delegate: GlassMenu.Stepper {
                required property var modelData
                readonly property real value: Number(pictureMenu.t[modelData.name]) || 0
                text: modelData.text
                valueText: (value > 0 ? "+" : "") + Math.round(value)
                isDefault: Math.abs(value) < 0.5
                onDecrease: Player.setOption(modelData.name, Math.max(-100, Math.round(value) - 5))
                onIncrease: Player.setOption(modelData.name, Math.min(100, Math.round(value) + 5))
                onReset: Player.setOption(modelData.name, 0)
            }
        }
        GlassMenu.Separator { }
        GlassMenu.Entry {
            text: qsTr("Reset")
            closeOnClick: false
            onClicked: {
                for (const n of ["brightness", "contrast", "saturation", "gamma"])
                    Player.setOption(n, 0)
                // (turned by hand: as the file has it again)
                if (!Settings.autoRotate)
                    Player.rotateTo("0")
            }
        }
        GlassMenu.Entry {
            id: qualityEntry
            text: qsTr("Video Quality")
            trailingText: {
                const on = []
                if (Settings.superResolution && Settings.upscaler > 0) on.push(["", "FSR", "ArtCNN", "Anime4K"][Settings.upscaler])
                else if (Platform.windows && Settings.superResolution) on.push(qsTr("VSR"))
                else if (Platform.mac && Settings.superResolution) on.push("MetalFX")
                if ((Platform.mac || Platform.windows) && Settings.frameInterpolation) on.push(qsTr("Smooth motion"))
                if (Settings.sharpen) on.push(qsTr("Sharpened"))
                if (Platform.windows && Settings.rtxHdr) on.push(qsTr("RTX HDR"))
                return on.join(" · ")
            }
            hasSubmenu: true
            closeOnClick: false
            onClicked: root.openSubmenu(enhanceMenu, qualityEntry)
        }
    }
    // the video settings, at hand while watching (the same as in Settings › Video):
    // a printed note with a little window onto the film
    GlassMenu {
        night: true
        id: enhanceMenu
        width: Math.min(Theme.dp(440), root.width - Theme.dp(32))
        windowed: true
        padding: Theme.dp(10)
        GlassMenu.Title { eyebrow: qsTr("Picture"); text: qsTr("Video Quality") }
        GlassMenu.Toggle {
            // on: its dynamic metadata, scene by scene; off: the HDR10 (or
            // HLG) base layer of the same video, to compare
            visible: Player.dolbyVisionProfile >= 0
            enabled: Player.dolbyVisionSwitchable
            text: qsTr("Dolby Vision")
            detail: !Player.dolbyVisionSwitchable ? qsTr("Profile %1 · always on").arg(Player.dolbyVisionProfile)
                    : qsTr("Off shows the %1 base layer").arg(Player.hdrFormat && Player.hdrFormat !== "Dolby Vision" ? Player.hdrFormat : "HDR10")
            checked: Settings.dolbyVision || !Player.dolbyVisionSwitchable
            onClicked: {
                Settings.dolbyVision = !Settings.dolbyVision
                osd.show(Settings.dolbyVision ? qsTr("Dolby Vision on") : qsTr("Dolby Vision off: %1 base layer").arg(Player.hdrFormat || "HDR10"))
            }
        }
        GlassMenu.Choices {
            text: qsTr("HDR")
            model: [ { text: qsTr("Fit Display"), value: 0 }, { text: qsTr("As Mastered"), value: 1 } ]
            value: Settings.hdrMode
            onPicked: (v) => {
                Settings.hdrMode = v
                osd.show(v === 1 ? qsTr("HDR as mastered") : qsTr("HDR fitted to the display"))
            }
        }
        GlassMenu.Toggle {
            visible: Platform.windows || (Platform.mac && Platform.enhancementsSupported)
            text: qsTr("Super Resolution")
            checked: Settings.superResolution
            onClicked: {
                Settings.superResolution = !Settings.superResolution
                osd.show(Settings.superResolution ? qsTr("Super Resolution on") : qsTr("Super Resolution off"))
            }
        }
        GlassMenu.Toggle {
            visible: Platform.mac || Platform.windows
            text: qsTr("Smooth motion")
            checked: Settings.frameInterpolation
            onClicked: root.toggleSmoothMotion()
        }
        GlassMenu.Toggle {
            visible: Platform.windows
            text: qsTr("RTX Video HDR")
            checked: Settings.rtxHdr
            onClicked: {
                Settings.rtxHdr = !Settings.rtxHdr
                osd.show(Settings.rtxHdr ? qsTr("RTX Video HDR on") : qsTr("RTX Video HDR off"))
            }
        }
        GlassMenu.Choices {
            text: qsTr("Upscaling")
            model: [ { text: qsTr("Auto"), value: 0 }, { text: "FSR", value: 1 }, { text: "ArtCNN", value: 2 }, { text: "Anime4K", value: 3 } ]
            value: Settings.superResolution ? Settings.upscaler : -1
            onPicked: (v) => {
                Settings.upscaler = v
                Settings.superResolution = true
                osd.show([qsTr("Upscaling: automatic"), qsTr("Upscaling: FSR"), qsTr("Upscaling: ArtCNN"), qsTr("Upscaling: Anime4K")][v])
            }
        }
        GlassMenu.Toggle {
            text: qsTr("Sharpen")
            detail: qsTr("AMD contrast adaptive sharpening, SDR only")
            checked: Settings.sharpen
            onClicked: {
                Settings.sharpen = !Settings.sharpen
                osd.show(Settings.sharpen ? qsTr("Sharpening on") : qsTr("Sharpening off"))
            }
        }
        GlassMenu.Toggle {
            text: qsTr("Hardware Decoding")
            checked: Settings.hardwareDecoding
            onClicked: {
                Settings.hardwareDecoding = !Settings.hardwareDecoding
                osd.show(Settings.hardwareDecoding ? qsTr("Decoding on the GPU") : qsTr("Decoding on the CPU"))
            }
        }
        // what is in effect right now, and the rest in Settings
        Item {
            Layout.fillWidth: true
            implicitHeight: Math.max(Theme.dp(46), inEffect.implicitHeight + Theme.dp(22))
            opacity: enhanceMenu.revealAt(y)
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: Theme.dp(14); rightMargin: Theme.dp(14) }
                height: 1
                color: enhanceMenu.lineColor
            }
            Label {
                id: inEffect
                anchors.left: parent.left
                anchors.right: settingsLink.left
                anchors.leftMargin: Theme.dp(14)
                anchors.rightMargin: Theme.dp(12)
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: Theme.dp(2)
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(13)
                color: enhanceMenu.ink2
                text: [Player.hdrFormat, Player.enhancementStatus].filter((t) => t.length > 0).join(" · ")
                      || (Platform.windows && !Platform.enhancementsSupported
                          ? qsTr("Enhancements not available on this GPU") : qsTr("Nothing to enhance in this video"))
            }
            Label {
                id: settingsLink
                anchors.right: parent.right
                anchors.rightMargin: Theme.dp(14)
                anchors.verticalCenter: inEffect.verticalCenter
                text: qsTr("Settings")
                font.pixelSize: Theme.dp(13)
                font.weight: Font.DemiBold
                font.underline: true
                color: enhanceMenu.printColor
                Accessible.role: Accessible.Link
                Accessible.name: qsTr("Video Settings")
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Theme.dp(6)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { enhanceMenu.close(); videoMenu.close(); root.settingsRequested(4) }
                }
            }
        }
    }
    GlassMenu {
        night: true
        id: equalizerMenu
        width: Theme.dp(240)
        GlassMenu.Header { text: qsTr("Equalizer") }
        GlassMenu.Entry {
            text: qsTr("Off")
            checked: !Settings.equalizer
            onClicked: { Settings.equalizer = false; osd.show(qsTr("Equalizer off")); videoMenu.close() }
        }
        Repeater {
            model: Player.equalizerPresets.filter(p => p.id !== "flat")
            delegate: GlassMenu.Entry {
                required property var modelData
                text: modelData.name
                checked: Settings.equalizer && Settings.equalizerPreset === modelData.id
                onClicked: {
                    Player.setEqualizerPreset(modelData.id)
                    osd.show(qsTr("Equalizer: %1").arg(modelData.name))
                    videoMenu.close()
                }
            }
        }
        GlassMenu.Entry {
            visible: Settings.equalizerPreset === "custom"
            text: qsTr("Custom")
            checked: Settings.equalizer && Settings.equalizerPreset === "custom"
            onClicked: { Settings.equalizer = true; videoMenu.close() }
        }
    }
    GlassMenu {
        night: true
        id: sleepMenu
        width: Theme.dp(260)
        GlassMenu.Header { text: qsTr("Pause After") }
        Repeater {
            model: [ { text: qsTr("Off"), minutes: 0 }, { text: qsTr("15 minutes"), minutes: 15 },
                     { text: qsTr("30 minutes"), minutes: 30 }, { text: qsTr("45 minutes"), minutes: 45 },
                     { text: qsTr("1 hour"), minutes: 60 }, { text: qsTr("1 hour 30 minutes"), minutes: 90 },
                     { text: qsTr("End of this video"), minutes: -1 } ]
            delegate: GlassMenu.Entry {
                required property var modelData
                text: modelData.text
                checked: modelData.minutes === 0 ? Player.sleepTimer === 0
                                                 : (modelData.minutes < 0 ? Player.sleepTimer < 0 : root._sleepChoice === modelData.minutes && Player.sleepTimer > 0)
                onClicked: {
                    root._sleepChoice = modelData.minutes
                    Player.setSleepTimer(modelData.minutes)
                    videoMenu.close()
                    osd.show(modelData.minutes === 0 ? qsTr("Sleep timer off") : qsTr("Pauses after %1").arg(modelData.text.toLowerCase()))
                }
            }
        }
    }
    property int _sleepChoice: 0
    Connections {
        target: Player
        function onSleepTimerFired() { osd.show(qsTr("Sleep timer: paused")) }
        // (RIFE at work: said once, as it starts)
        function onMotionModeChanged() { if (Player.motionMode === 2) osd.show(qsTr("Smooth motion: %1 fps (RIFE)").arg(Math.round(Player.motionFps))) }
    }
    // why RIFE did not start, when it happens (not only in Settings)
    Connections {
        target: Motion
        function onNoteChanged() { if (Motion.note && Settings.frameInterpolation) osd.show(Motion.note) }
    }
    GlassMenu {
        night: true
        id: outputsMenu
        width: Theme.dp(300)
        GlassMenu.Header { text: qsTr("Audio Output") }
        Repeater {
            model: videoMenu.outputs
            delegate: GlassMenu.Entry {
                required property var modelData
                text: modelData.name === "auto" ? qsTr("System default") : modelData.description
                checked: (Player.tuning.audioDevice || "auto") === modelData.name
                onClicked: { Settings.audioDevice = modelData.name; videoMenu.close() }
            }
        }
    }
    // ---- every subtitle of the file, in its own note (from Subtitles › All) ----
    function openAllSubtitles() {
        tracksMenu.close()
        const p = root.tracksPoint()
        allSubsMenu.popupAbove(p.x, root.barTop - Theme.dp(12), Theme.dp(76))
    }
    GlassMenu {
        night: true
        id: allSubsMenu
        width: Theme.dp(330)
        GlassMenu.Entry {
            text: qsTr("Back")
            iconText: Icons.ic_fluent_chevron_left_24
            closeOnClick: false
            onClicked: {
                allSubsMenu.close()
                const p = root.tracksPoint()
                tracksMenu.popupAbove(p.x, root.barTop - Theme.dp(12), Theme.dp(76))
            }
        }
        GlassMenu.Separator { }
        GlassMenu.Header { text: qsTr("All Subtitles") }
        GlassMenu.Entry {
            text: qsTr("Off")
            checked: !Player.subtitleTracks.some((t) => t.selected)
            onClicked: Player.setSubtitleTrack(0)
        }
        Repeater {
            model: Player.subtitleTracks
            delegate: GlassMenu.Entry {
                required property var modelData
                text: modelData.title
                checked: modelData.selected
                onClicked: Player.setSubtitleTrack(modelData.id)
            }
        }
    }

    // the subtitles' two notes, as tabs: which, and how they look
    component LookTabs: RowLayout {
        id: lookTabs
        property bool look: false
        Layout.fillWidth: true
        Layout.margins: Theme.dp(4)
        spacing: Theme.dp(6)
        Repeater {
            model: [ { t: qsTr("Tracks"), look: false }, { t: qsTr("How they look"), look: true } ]
            delegate: T.AbstractButton {
                id: lookTab
                required property var modelData
                readonly property bool on: modelData.look === lookTabs.look
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: Theme.dp(38)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.t
                background: SoftRect { radius: Theme.dp(14); color: lookTab.on ? (Theme.sober ? "#C4D6E8" : "#FCDD8C") : Theme.alpha("#FFFDF6", lookTab.hovered ? 0.2 : 0.1) }
                contentItem: Label { text: lookTab.modelData.t; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; font.pixelSize: Theme.dp(13.5); font.weight: Font.Bold; color: lookTab.on ? "#3A2A08" : "#FFFDF6" }
                onClicked: {
                    if (on)
                        return
                    if (modelData.look) {
                        root.openSubtitleLook()
                    } else {
                        lookMenu.close()
                        root.openTracks()
                    }
                }
            }
        }
    }
    // ---- how the subtitles look, seen at once on the ones shown ----
    function openSubtitleLook() {
        tracksMenu.close()
        const p = root.tracksPoint()
        lookMenu.popupAbove(p.x, root.barTop - Theme.dp(12), Theme.dp(76))
    }
    GlassMenu {
        night: true
        id: lookMenu
        width: Theme.dp(380)
        LookTabs { visible: true; look: true }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.dp(10)
            Layout.rightMargin: Theme.dp(10)
            Layout.topMargin: Theme.dp(6)
            Layout.bottomMargin: Theme.dp(4)
            spacing: Theme.dp(10)
            SubtitleStyleTile { ink2: lookMenu.night ? "#FCDD8C" : Theme.ink; words: lookMenu.ink; Layout.fillWidth: true; Layout.preferredWidth: 1; look: "outline"; text: qsTr("Outline") }
            SubtitleStyleTile { ink2: lookMenu.night ? "#FCDD8C" : Theme.ink; words: lookMenu.ink; Layout.fillWidth: true; Layout.preferredWidth: 1; look: "box"; text: qsTr("Box") }
            SubtitleStyleTile { ink2: lookMenu.night ? "#FCDD8C" : Theme.ink; words: lookMenu.ink; Layout.fillWidth: true; Layout.preferredWidth: 1; look: "bubble"; text: qsTr("Bubble") }
        }
        GlassMenu.Choices {
            text: ""
            model: [ { text: qsTr("Sans"), value: "sans" }, { text: qsTr("Serif"), value: "serif" },
                     { text: qsTr("Typewriter"), value: "mono" }, { text: qsTr("Comic"), value: "comic" } ]
            value: Settings.subtitleFont
            onPicked: (v) => Settings.subtitleFont = v
        }
        GlassMenu.Stepper {
            text: qsTr("Size")
            valueText: Settings.subtitleSize + " %"
            isDefault: Settings.subtitleSize === 100
            onDecrease: Settings.subtitleSize = Math.max(50, Settings.subtitleSize - 10)
            onIncrease: Settings.subtitleSize = Math.min(200, Settings.subtitleSize + 10)
            onReset: Settings.subtitleSize = 100
        }
        GlassMenu.Stepper {
            text: qsTr("Height")
            valueText: Settings.subtitleRise === 0 ? "0" : "+" + Settings.subtitleRise
            isDefault: Settings.subtitleRise === 0
            onDecrease: Settings.subtitleRise = Math.max(0, Settings.subtitleRise - 2)
            onIncrease: Settings.subtitleRise = Math.min(80, Settings.subtitleRise + 2)
            onReset: Settings.subtitleRise = 0
        }
        // (on an HDR picture: neither dazzling nor dull)
        GlassMenu.Stepper {
            readonly property int most: Settings.subtitleStyle === "bubble" ? 100 : 300
            text: qsTr("Brightness")
            valueText: Math.min(most, Settings.subtitleLight) + " %"
            isDefault: Settings.subtitleLight === 100
            onDecrease: Settings.subtitleLight = Math.max(20, Math.min(most, Settings.subtitleLight) - 10)
            onIncrease: Settings.subtitleLight = Math.min(most, Settings.subtitleLight + 10)
            onReset: Settings.subtitleLight = 100
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.dp(38)
            Layout.rightMargin: Theme.dp(8)
            Layout.preferredHeight: Theme.dp(40)
            spacing: Theme.dp(2)
            Label { Layout.fillWidth: true; text: qsTr("Color"); color: lookMenu.ink; elide: Text.ElideRight }
            Repeater {
                model: [ { c: "#FFFFFF", t: qsTr("White") }, { c: "#FFF1CF", t: qsTr("Cream") }, { c: "#FFE45C", t: qsTr("Yellow") },
                         { c: "#A9E1FF", t: qsTr("Sky") }, { c: "#FFC4DD", t: qsTr("Pink") }, { c: "#BDF3D2", t: qsTr("Mint") },
                         { c: "#1F1B24", t: qsTr("Ink") } ]
                delegate: T.AbstractButton {
                    id: swatch
                    required property var modelData
                    readonly property bool selected: Settings.subtitleColor.toUpperCase() === modelData.c
                    implicitWidth: Theme.dp(32)
                    implicitHeight: Theme.dp(32)
                    hoverEnabled: true
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: modelData.t
                    Accessible.checked: selected
                    background: SoftRect {
                        radius: Theme.dp(11)
                        color: swatch.selected ? lookMenu.ink : swatch.hovered || swatch.visualFocus ? Theme.alpha(lookMenu.ink, 0.25) : "transparent"
                        SoftRect {
                            anchors.fill: parent
                            anchors.margins: Theme.dp(3)
                            radius: Theme.dp(9)
                            color: swatch.modelData.c
                            border.width: 1
                            border.color: Qt.rgba(0, 0, 0, 0.18)
                        }
                    }
                    onClicked: Settings.subtitleColor = modelData.c
                }
            }
        }
        GlassMenu.Choices {
            visible: Settings.subtitleStyle !== "outline"
            plain: true
            text: qsTr("Behind")
            model: [ { text: qsTr("Dark"), value: "dark" }, { text: qsTr("Black"), value: "black" }, { text: qsTr("Paper"), value: "paper" } ]
            value: Settings.subtitleBack
            onPicked: (v) => Settings.subtitleBack = v
        }
        GlassMenu.Toggle {
            text: qsTr("Also on tracks with their own look")
            detail: qsTr("Most anime. The signs translated on the picture stay as they are.")
            checked: !Settings.subtitleOwnLook
            onClicked: Settings.subtitleOwnLook = !Settings.subtitleOwnLook
        }
    }

    // ---- subtitles from the web: the add-ons' and OpenSubtitles' ----
    function openSubtitleSearch(from) {
        tracksMenu.close()
        if (Subtitles.results.length === 0 && !Subtitles.searching)
            Subtitles.search()
        const p = root.tracksPoint()
        subsMenu.popupAbove(p.x, root.barTop - Theme.dp(12), Theme.dp(76))
    }
    Connections {
        target: Subtitles
        function onAdded(language) { osd.show(qsTr("%1 subtitles on").arg(language)) }
        function onFailed(why) { osd.show(why) }
    }
    GlassMenu {
        night: true
        id: subsMenu
        width: Math.min(Theme.dp(440), root.width - Theme.dp(32))
        GlassMenu.Header { text: qsTr("Subtitles Online") }
        // what it looks for; another name can be typed
        Item {
            Layout.fillWidth: true
            implicitHeight: Theme.dp(40)
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: Theme.dp(6)
                anchors.rightMargin: Theme.dp(6)
                radius: height / 2
                color: Theme.alpha(subsMenu.ink, queryInput.activeFocus ? 0.1 : 0.06)
                IconLabel {
                    id: queryGlyph
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.dp(12)
                    anchors.verticalCenter: parent.verticalCenter
                    text: Icons.search
                    color: subsMenu.ink2
                }
                TextInput {
                    id: queryInput
                    anchors.left: queryGlyph.right
                    anchors.leftMargin: Theme.dp(8)
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.dp(12)
                    anchors.verticalCenter: parent.verticalCenter
                    color: subsMenu.ink
                    selectionColor: Theme.alpha(Theme.sections.video.deep, 0.3)
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    clip: true
                    text: Subtitles.lookedFor
                    onAccepted: Subtitles.search(text === Subtitles.lookedFor ? "" : text)
                    Keys.onEscapePressed: subsMenu.close()
                }
            }
        }
        RowLayout {
            visible: Subtitles.searching
            Layout.fillWidth: true
            Layout.leftMargin: Theme.dp(14)
            Layout.topMargin: Theme.dp(6)
            Layout.bottomMargin: Theme.dp(6)
            spacing: Theme.dp(10)
            LoadingDots { color: Theme.sections.video.deep; running: parent.visible }
            Label { text: qsTr("Looking…"); color: subsMenu.ink2 }
        }
        Label {
            visible: !Subtitles.searching && Subtitles.results.length === 0 && Subtitles.status.length > 0
            Layout.fillWidth: true
            Layout.margins: Theme.dp(12)
            text: Subtitles.status
            color: subsMenu.ink2
            wrapMode: Text.Wrap
        }
        Repeater {
            model: Subtitles.results.slice(0, 60)
            delegate: GlassMenu.Entry {
                id: subRow
                required property var modelData
                implicitHeight: Theme.dp(52)
                closeOnClick: false
                readonly property bool lit: hovered || visualFocus
                readonly property color fg: subsMenu.ink
                onClicked: { Subtitles.choose(modelData.index); subsMenu.close() }
                contentItem: Item {
                    implicitHeight: subColumn.implicitHeight
                    ColumnLayout {
                        id: subColumn
                        anchors.left: parent.left
                        anchors.right: subSide.left
                        anchors.rightMargin: Theme.dp(10)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.dp(1)
                        RowLayout {
                            spacing: Theme.dp(6)
                            Label {
                                text: subRow.modelData.language
                                color: subRow.fg
                                font.weight: Font.DemiBold
                            }
                            Repeater {
                                model: [subRow.modelData.hashMatch ? qsTr("Matches") : "", subRow.modelData.hearingImpaired ? "SDH" : "",
                                        subRow.modelData.machine ? qsTr("Machine") : ""].filter((t) => t)
                                delegate: Rectangle {
                                    required property string modelData
                                    implicitWidth: chipText.implicitWidth + Theme.dp(10)
                                    implicitHeight: Theme.dp(17)
                                    radius: Theme.dp(4)
                                    color: "transparent"
                                    border.width: 1
                                    border.color: Qt.rgba(subRow.fg.r, subRow.fg.g, subRow.fg.b, 0.5)
                                    Label {
                                        id: chipText
                                        anchors.centerIn: parent
                                        text: parent.modelData
                                        color: subRow.fg
                                        font.pixelSize: Theme.dp(10)
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: text.length > 0
                            text: subRow.modelData.name
                            color: Qt.rgba(subRow.fg.r, subRow.fg.g, subRow.fg.b, 0.7)
                            font.pixelSize: Theme.dp(12)
                            elide: Text.ElideMiddle
                        }
                    }
                    Row {
                      id: subSide
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Theme.dp(8)
                      LoadingDots {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: Subtitles.downloading === subRow.modelData.index
                        running: visible
                        color: subRow.fg
                      }
                      Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: subRow.modelData.provider + (subRow.modelData.downloads > 0
                              ? " · " + (subRow.modelData.downloads >= 1000 ? (subRow.modelData.downloads / 1000).toFixed(subRow.modelData.downloads >= 10000 ? 0 : 1) + "K"
                                                                            : subRow.modelData.downloads) : "")
                        color: Qt.rgba(subRow.fg.r, subRow.fg.g, subRow.fg.b, 0.6)
                        font.pixelSize: Theme.dp(12)
                      }
                    }
                }
            }
        }
    }
    MediaInfoPanel { id: infoPanel }
    JumpPopup { id: jumpPopup }

    // ---- menus ----
    GlassMenu {
        night: true
        id: speedMenu
        width: Theme.dp(160)

        GlassMenu.Header { text: qsTr("Speed") }
        Repeater {
            model: [0.5, 0.75, 1, 1.25, 1.5, 2]
            delegate: GlassMenu.Entry {
                required property real modelData
                text: modelData + "×"
                checked: Math.abs(Player.speed - modelData) < 0.01
                onClicked: Player.speed = modelData
            }
        }
    }

    GlassMenu {
        night: true
        id: chaptersMenu
        width: Theme.dp(320)

        GlassMenu.Header { text: qsTr("Chapters") }
        Repeater {
            model: Player.chapters
            delegate: GlassMenu.Entry {
                required property var modelData
                text: modelData.title
                trailingText: Theme.formatTime(modelData.time)
                checked: Player.chapter === modelData.index
                onClicked: Player.setChapter(modelData.index)
            }
        }
    }

    GlassMenu {
        night: true
        id: tracksMenu
        width: Theme.dp(330)

        // (a film with thirty subtitles: here the ones in the wanted
        // languages and the one on, the rest one step away, so the audio
        // stays in reach)
        readonly property var allSubs: Player.subtitleTracks
        readonly property bool longSubs: allSubs.length > 8
        readonly property var shownSubs: {
            if (!longSubs)
                return allSubs
            let picked = allSubs.filter((t) => t.preferred >= 0 || t.selected)
            picked.sort((a, b) => (a.preferred < 0 ? 99 : a.preferred) - (b.preferred < 0 ? 99 : b.preferred) || a.id - b.id)
            if (picked.length === 0)
                picked = allSubs.slice(0, 3)
            picked = picked.slice(0, 5)
            const on = allSubs.find((t) => t.selected)
            if (on && !picked.some((t) => t.id === on.id))
                picked[picked.length - 1] = on
            return picked.sort((a, b) => a.id - b.id)
        }

        LookTabs { visible: true; look: false }
        GlassMenu.Header { text: qsTr("Subtitles") }
        GlassMenu.Entry {
            text: qsTr("Off")
            checked: !Player.subtitleTracks.some((t) => t.selected)
            onClicked: Player.setSubtitleTrack(0)
        }
        Repeater {
            model: tracksMenu.shownSubs
            delegate: GlassMenu.Entry {
                required property var modelData
                text: modelData.title
                checked: modelData.selected
                onClicked: Player.setSubtitleTrack(modelData.id)
            }
        }
        GlassMenu.Entry {
            visible: tracksMenu.longSubs
            text: qsTr("All Subtitles")
            trailingText: tracksMenu.allSubs.length
            hasSubmenu: true
            closeOnClick: false
            onClicked: root.openAllSubtitles()
        }
        GlassMenu.Entry {
            text: qsTr("Find Online…")
            hasSubmenu: true
            closeOnClick: false
            onClicked: root.openSubtitleSearch(this)
        }
        GlassMenu.Entry {
            text: qsTr("Load file…")
            onClicked: {
                const url = Platform.pickSubtitle(qsTr("Choose a subtitle file"))
                if (url.toString().length > 0)
                    Player.addSubtitle(url)
            }
        }


        GlassMenu.Separator { }

        GlassMenu.Header { text: qsTr("Audio") }
        Repeater {
            model: Player.audioTracks
            delegate: GlassMenu.Entry {
                required property var modelData
                text: modelData.title
                checked: modelData.selected
                onClicked: Player.setAudioTrack(modelData.id)
            }
        }
        SpeakersChoice { onOsd: (text) => osd.show(text) }
    }
}
