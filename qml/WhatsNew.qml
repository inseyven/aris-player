// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: what changed in how it looks or is used, once, the first time a new
// version opens (fixes need no note: a version without any shows nothing)
import QtQuick
import QtQuick.Layouts
import VISIV.Core

NoteDialog {
    id: root
    eyebrow: qsTr("What's new")
    title: qsTr("Welcome to %1 %2").arg(Qt.application.displayName).arg(Updater.currentVersion)
    sec: Theme.sections.home

    // per version, the changes to see
    readonly property var notes: ({
        "1.6.0": [
            { glyph: Icons.bookmark, title: qsTr("A whole chapter, ready to read"), text: qsTr("In Translate, at the foot of the page: this chapter or the next one, translated while you do something else.") },
            { glyph: Icons.bookmark, title: qsTr("Put a bubble right"), text: qsTr("With the right button on it, write what it should say. It stays that way.") },
            { glyph: Icons.tv, title: qsTr("TV mode: the filters, in sight"), text: qsTr("At the left of each catalog, with what is chosen.") },
            { glyph: Icons.sparkle, title: qsTr("Give your moods away"), text: qsTr("Share makes a file of your mood. Whoever opens it has it too.") }
        ],
        "1.5.0": [
            { mac: true, glyph: Icons.home, title: qsTr("The top, as on a Mac"), text: qsTr("The way back is always by the window’s buttons. At the right, the search and Aris.") },
            { mac: true, glyph: Icons.bookmark, title: qsTr("Comics in your language"), text: qsTr("The reader translates the bubbles on this Mac, and no page leaves it. It is in Translate, at the foot of the page.") },
            { mac: true, glyph: Icons.topbar_video, title: qsTr("Two monitors, face to face"), text: qsTr("VS mode has a note of its own: what each monitor is, the picture untouched and five test pictures. Turn it on in Settings › Advanced.") },
            { glyph: Icons.topbar_video, title: qsTr("With three monitors, you choose"), text: qsTr("In VS mode’s note, the arrow goes to the next monitor.") }
        ],
        "1.4.0": [
            { glyph: Icons.stream, title: qsTr("Your add-ons, on stalls"), text: qsTr("Take one and drop it where you want it, or put up a stall of your own. The one on top goes first in Discover.") },
            { glyph: Icons.info, title: qsTr("A drawer for NSFW"), text: qsTr("At the foot of the page. It opens with a click, and also when you drag an add-on over it.") },
            { glyph: Icons.settings, title: qsTr("Each one with its page"), text: qsTr("Its settings, and its rows in Discover in the order you like. And to add one, a single note: its address or its .arise file.") }
        ],
        "1.3.0": [
            { glyph: Icons.topbar_network, title: qsTr("Torrents only through your VPN"), text: qsTr("Aris finds the VPN you already have connected and sends torrents only through it. If it disconnects, they stop at once. Turn it on in Settings › Network & Streaming.") }
        ],
        "1.2.0": [
            { glyph: Icons.topbar_discover, title: qsTr("Vigilante, a new add-on"), text: qsTr("Films and series to look through, with their pages and when each episode airs. It is in Add-ons, ready to add. Information only: it brings no videos.") },
            { glyph: Icons.info, title: qsTr("Your TMDB key, in three steps"), text: qsTr("With buttons to create your account and get your key, and a check that it works. In Settings › Library, and in Vigilante.") }
        ],
        "1.1.0": [
            { glyph: Icons.info, title: qsTr("Now it is Aris Player"), text: qsTr("The same app with its whole name. Your settings, your library and your add-ons stay where they were.") },
            { glyph: Icons.topbar_video, title: qsTr("Two monitors, face to face"), text: qsTr("VS mode has a note of its own: what each monitor is, the picture untouched and five test pictures. Turn it on in Settings › Advanced.") }
        ],
        "1.0.0": [
            { glyph: Icons.home, title: qsTr("A new look, everywhere"), text: qsTr("Each section is a place in a valley of cut paper, by day and by night. Home holds what you were watching and what this week brings, and what plays sits at the foot of the page.") },
            { glyph: Icons.topbar_video, title: qsTr("A player that leaves the picture alone"), text: qsTr("Only what you need, over the video. Everything else is one click away, and whatever you use most can be pinned to the row.") },
            { glyph: Icons.bookmark, title: qsTr("A reader to stay in"), text: qsTr("Manga and comics with their light and their backgrounds, and their bubbles in your language, translated on this computer.") },
            { glyph: Icons.tv, title: qsTr("TV mode, made for the big screen"), text: qsTr("What you are going to watch fills the TV, and the poster you choose opens to tell what it is about.") },
            { glyph: Icons.sparkle, title: qsTr("As you like it"), text: qsTr("In Settings › Appearance: moods on paint cards or one of your own, stickers and holidays, and a sober style with none of it.") }
        ]
    })
    // what changed since the version last seen, the newest first (coming from
    // before 1.0.0: from there on, which tells what came until then)
    function newer(a, b) {
        const x = String(a).split(".").map(Number), y = String(b).split(".").map(Number)
        for (let i = 0; i < Math.max(x.length, y.length); ++i)
            if ((x[i] || 0) !== (y[i] || 0))
                return (x[i] || 0) > (y[i] || 0)
        return false
    }
    readonly property var current: {
        const seen = Settings.whatsNewSeen, now = Updater.currentVersion
        const out = []
        for (const v of Object.keys(notes).sort((a, b) => newer(a, b) ? -1 : 1))
            if (!newer(v, now) && (seen === "" || newer(v, seen)))
                // (a note marked linux or mac: only there)
                out.push(...notes[v].filter(n => (!n.linux || !Platform.windows) && (!n.mac || Platform.mac)))
        return out
    }

    // (kept as it opened: closing marks them seen)
    property var shown: []
    // (a new install has the introduction instead)
    function maybeShow(canShow) {
        const v = Updater.currentVersion
        if (Settings.whatsNewSeen === v)
            return
        if (!Settings.introSeen || current.length === 0) {
            Settings.whatsNewSeen = v
            return
        }
        if (canShow && !opened) {
            shown = current
            open()
        }
    }
    onClosed: Settings.whatsNewSeen = Updater.currentVersion

    Repeater {
        model: root.shown
        delegate: RowLayout {
            id: change
            required property var modelData
            required property int index
            readonly property var note: Theme.cycleNote(index)
            Layout.fillWidth: true
            Layout.bottomMargin: Theme.dp(6)
            spacing: Theme.dp(14)
            SoftRect {
                Layout.alignment: Qt.AlignTop
                implicitWidth: Theme.dp(40)
                implicitHeight: Theme.dp(40)
                radius: Theme.dp(12)
                rotation: [-3, 2, -1.5][change.index % 3]
                color: change.note.fill
                IconLabel {
                    anchors.centerIn: parent
                    text: change.modelData.glyph
                    font.pixelSize: Theme.dp(18)
                    color: change.note.onFill
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(2)
                Label {
                    Layout.fillWidth: true
                    text: change.modelData.title
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(15.5)
                    font.weight: Font.Bold
                }
                Label {
                    Layout.fillWidth: true
                    text: change.modelData.text
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(14)
                    lineHeight: 1.12
                    color: Theme.inkSoft
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(8)
        Item { Layout.fillWidth: true }
        PillButton { accent: true; text: qsTr("Got it"); onClicked: root.close() }
    }
}
