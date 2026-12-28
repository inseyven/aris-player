// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the player's drawer — everything there is to do while a video
// plays, by what it is for, on dark glass; each with a pin that keeps it in
// the row of controls. From "More", or at the pointer with the right button.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

GlassMenu {
    id: root
    // the player's controls (VideoControls), which do things
    property Item host
    night: true
    width: Theme.dp(414)
    padding: Theme.dp(16)

    readonly property var t: Player.tuning
    readonly property var keys: ["sharp", "smooth", "hdr", "frame", "speed", "repeat", "night", "equalizer", "tv", "pip", "listen", "sleep", "queue", "chapters", "jump", "shot"]
    readonly property bool enhances: Platform.windows || (Platform.mac && Platform.enhancementsSupported)
    readonly property string fit: t.keepaspect === false ? "stretch" : (Number(t.panscan) > 0.5 ? "fill" : "fit")
    // what each is called, whether it is on, whether it is there
    function named(k) {
        switch (k) {
        case "sharp": return qsTr("Sharper")
        case "smooth": return qsTr("Smoother")
        case "hdr": return "RTX HDR"
        case "frame": return fit === "fill" ? qsTr("Fill") : fit === "stretch" ? qsTr("Stretch") : qsTr("Fit")
        case "speed": return Math.abs(Player.speed - 1) > 0.01 ? (+Player.speed.toFixed(2)) + "×" : qsTr("Speed")
        case "repeat": return Player.repeatMode === 1 ? qsTr("Repeat all") : qsTr("Repeat")
        case "night": return qsTr("Night Mode")
        case "equalizer": return qsTr("Equalizer")
        case "tv": return Cast.device !== "" ? Cast.deviceName : qsTr("On the TV")
        case "pip": return qsTr("Small window")
        case "listen": return qsTr("Listen only")
        case "sleep": return Player.sleepTimer > 0 ? qsTr("%1 min").arg(Player.sleepTimer) : qsTr("Sleep in…")
        case "queue": return qsTr("Up Next")
        case "chapters": return qsTr("Chapters")
        case "jump": return qsTr("Go to minute")
        case "shot": return qsTr("Snapshot")
        }
        return ""
    }
    function isOn(k) {
        switch (k) {
        case "sharp": return Settings.superResolution
        case "smooth": return Settings.frameInterpolation
        case "hdr": return Settings.rtxHdr
        case "frame": return fit !== "fit"
        case "speed": return Math.abs(Player.speed - 1) > 0.01
        case "repeat": return Player.repeatMode !== 0
        case "night": return Settings.nightMode
        case "equalizer": return Settings.equalizer
        case "tv": return Cast.device !== ""
        case "sleep": return Player.sleepTimer !== 0
        }
        return false
    }
    function there(k) {
        return k === "sharp" || k === "smooth" ? enhances : k === "hdr" ? Platform.windows : k === "chapters" ? Player.chapters.length > 0
               : k === "jump" ? Player.seekable : true
    }
    // (`from`: the button pressed, when it is one of the row's)
    function run(k, from) {
        const say = (text) => host.showOsd(text)
        switch (k) {
        case "sharp":
            Settings.superResolution = !Settings.superResolution
            say(Settings.superResolution ? qsTr("Super Resolution on") : qsTr("Super Resolution off"))
            return
        case "smooth": host.toggleSmoothMotion(); return
        case "hdr":
            Settings.rtxHdr = !Settings.rtxHdr
            say(Settings.rtxHdr ? qsTr("RTX Video HDR on") : qsTr("RTX Video HDR off"))
            return
        case "frame": {
            const v = fit === "fit" ? "fill" : fit === "fill" ? "stretch" : "fit"
            Player.setOption("keepaspect", v !== "stretch")
            Player.setOption("panscan", v === "fill" ? 1.0 : 0.0)
            say(v === "fill" ? qsTr("Fill the window") : (v === "stretch" ? qsTr("Stretch") : qsTr("Fit in the window")))
            return
        }
        case "repeat":
            Player.repeatMode = Player.repeatMode === 0 ? 2 : (Player.repeatMode === 2 ? 1 : 0)
            say(Player.repeatMode === 2 ? qsTr("Repeat this video") : (Player.repeatMode === 1 ? qsTr("Repeat all") : qsTr("Repeat off")))
            return
        case "night":
            Settings.nightMode = !Settings.nightMode
            say(Settings.nightMode ? qsTr("Night mode: quiet dialogue louder, loud scenes softer") : qsTr("Night mode off"))
            return
        case "tv": close(); host.castRequested(); return
        case "pip": close(); host.pictureInPictureRequested(); return
        case "listen": close(); host.listenOnlyRequested(); return
        case "jump": close(); host.showJump(); return
        case "shot":
            close()
            if (Player.screenshot(true))
                say(qsTr("Screenshot saved to Pictures/ARIS"))
            return
        }
        host.openNote(k, from || null)
    }
    readonly property var pins: Settings.playerPins
    function pin(k) {
        const list = pins.slice(), i = list.indexOf(k)
        if (i >= 0) list.splice(i, 1)
        else list.push(k)
        Settings.playerPins = list
    }

    component Tile: T.AbstractButton {
        id: tile
        required property string modelData
        readonly property bool on: root.isOn(modelData)
        readonly property bool pinned: root.pins.indexOf(modelData) >= 0
        readonly property color fg: on ? (Theme.sober ? "#1B2733" : "#4A3405") : Theme.cream
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: Theme.dp(70)
        enabled: root.there(modelData)
        opacity: enabled ? 1 : 0.35
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: root.named(modelData)
        Accessible.checkable: true
        Accessible.checked: on
        scale: pressed ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 110 } }
        background: SoftRect {
            radius: Theme.dp(18)
            color: tile.on ? (Theme.sober ? (tile.hovered ? "#D6E4F1" : "#C4D6E8") : tile.hovered ? "#FFE8AE" : "#FCDD8C") : Theme.alpha(Theme.cream, tile.hovered ? 0.18 : 0.09)
            border.width: tile.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.cream
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        contentItem: Item {
            Glyph { name: tile.modelData; size: Theme.dp(22); color: tile.fg; anchors.horizontalCenter: parent.horizontalCenter; y: Theme.dp(12) }
            Label {
                y: Theme.dp(41)
                x: Theme.dp(4)
                width: parent.width - 2 * x
                horizontalAlignment: Text.AlignHCenter
                text: root.named(tile.modelData)
                elide: Text.ElideRight
                font.pixelSize: Theme.dp(12)
                font.weight: Font.DemiBold
                color: tile.fg
            }
        }
        onClicked: root.run(modelData, null)
        // its pin: kept in the row
        T.AbstractButton {
            id: pinButton
            anchors.right: parent.right
            anchors.top: parent.top
            width: Theme.dp(27)
            height: Theme.dp(27)
            hoverEnabled: true
            focusPolicy: Qt.NoFocus
            Accessible.name: tile.pinned ? qsTr("Take it out of the row") : qsTr("Keep it in the row")
            opacity: tile.pinned || hovered ? 1 : tile.hovered ? 0.7 : 0.4
            Behavior on opacity { NumberAnimation { duration: 120 } }
            contentItem: Item {
                Glyph { anchors.centerIn: parent; name: "pin"; size: Theme.dp(13); color: tile.on ? (Theme.sober ? "#1B2733" : "#4A3405") : tile.pinned ? (Theme.sober ? "#A9C1DA" : "#F3BE62") : Theme.cream }
            }
            onClicked: root.pin(tile.modelData)
            Tip { text: pinButton.Accessible.name; visible: pinButton.hovered; delay: 300 }
        }
    }
    component Group: ColumnLayout {
        id: group
        property string name
        property var items: []
        Layout.fillWidth: true
        Layout.bottomMargin: Theme.dp(8)
        spacing: Theme.dp(6)
        Label { text: group.name; font.pixelSize: Theme.dp(12.5); font.weight: Font.Bold; color: Theme.alpha(Theme.cream, 0.86); Layout.leftMargin: Theme.dp(2) }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(6)
            Repeater { model: group.items; delegate: Tile { } }
        }
    }
    component Foot: T.AbstractButton {
        id: footButton
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: Theme.dp(36)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: text
        background: SoftRect { radius: Theme.dp(13); color: Theme.alpha(Theme.cream, footButton.hovered ? 0.24 : 0.14); border.width: footButton.visualFocus ? Theme.dp(2) : 0; border.color: Theme.cream }
        contentItem: Label { text: footButton.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; font.pixelSize: Theme.dp(12.5); font.weight: Font.Bold; color: Theme.cream }
    }

    Group { name: qsTr("Picture"); items: root.enhances ? ["sharp", "smooth", "hdr", "frame"] : ["frame"] }
    Group { name: qsTr("Sound and pace"); items: ["speed", "repeat", "night", "equalizer"] }
    Group { name: qsTr("Watch it another way"); items: ["tv", "pip", "listen", "sleep"] }
    Group { name: qsTr("Go to"); items: ["queue", "chapters", "jump", "shot"] }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(2)
        spacing: Theme.dp(6)
        Foot { text: qsTr("Video Quality"); onClicked: root.host.openNote("quality", null) }
        Foot { text: qsTr("Adjustments"); onClicked: root.host.openNote("picture", null) }
        Foot { text: qsTr("Everything else"); onClicked: root.host.openNote("all", null) }
    }
}
