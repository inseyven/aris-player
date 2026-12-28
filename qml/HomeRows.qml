// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Home's rows under the valley — what to go on with (the last one
// big, the rest as photographs), what is new this week, your albums, what
// came into your folders, what played lately. What is in them is the page's.
import QtQuick
import QtQuick.Layouts
import VISIV.Core

ColumnLayout {
    id: rows
    // the page (HomePage)
    property var page
    property var mediaMenu
    signal goingMenu(var entry, Item from, real x, real y)

    readonly property real gap: Theme.dp(20)
    // (a row that does not fill the page: its photographs grow a little and
    // the big one takes the rest, up to a point)
    readonly property int goingCount: page ? page.goingShown.length : 0
    readonly property bool hasBig: !!page && page.hero !== null
    readonly property real photo: {
        const room = width - (hasBig ? bigLeast + gap : 0)
        return goingCount === 0 ? Theme.dp(168) : Math.max(Theme.dp(168), Math.min(Theme.dp(width >= Theme.dp(1300) ? 256 : 212), (room - (goingCount - 1) * gap) / goingCount))
    }
    readonly property real bigLeast: Math.min(width, width < Theme.dp(760) ? Theme.dp(320) : Theme.dp(384))
    readonly property real tall: Theme.dp(220)
    readonly property real bigWidth: Math.max(bigLeast, Math.min(width >= Theme.dp(1300) ? Theme.dp(820) : Theme.dp(480), width - goingCount * (photo + gap)))
    // room around the rows that slide (tilts, tape, shadows)
    readonly property real room: Theme.dp(28)
    spacing: Theme.dp(34)

    component Heading: Label {
        font.family: Theme.displayFamily
        font.weight: Font.Bold
        font.pixelSize: Theme.dp(22)
        font.letterSpacing: -0.02 * Theme.dp(22)
        color: Theme.ink
        elide: Text.ElideRight
        Accessible.role: Accessible.Heading
    }
    function episodeLine(e, title) {
        return qsTr("S%1 · E%2").arg(e.season).arg(e.episode) + (title ? " · " + title : "")
    }
    // one of the row's, in a photograph's terms
    function photoOf(g) {
        const d = g.d
        if (g.k === "series") {
            const half = d.halfway || null, next = half ? null : d.next || null
            return { title: d.name, line: half ? episodeLine(half, half.episodeTitle) : next ? episodeLine(next, next.title) : "",
                     image: (next && next.thumbnail) || d.background || d.poster || "", spares: [d.background, d.poster],
                     progress: half ? half.position / Math.max(1, half.duration) : -1,
                     tag: next && d.toWatch > 1 ? qsTr("%n to watch", "", d.toWatch) : "", glyph: Icons.tv, plays: !!(half || next),
                     remove: qsTr("Stop following") }
        }
        if (g.k === "next")
            return { title: d.show, line: episodeLine(d.episode, d.title), image: d.picture || "", spares: [Theme.thumbnail(d.episode.url)], progress: -1,
                     tag: d.left > 1 ? qsTr("%n to watch", "", d.left) : "", glyph: Icons.tv, plays: true, remove: "" }
        return { title: d.title || "", line: page.leftText(d.left), image: d.picture || "", spares: d.addon ? [d.item.background, d.item.poster] : [Theme.thumbnail(d.url)], progress: d.progress, tag: "",
                 glyph: Icons.topbar_video, plays: true, remove: qsTr("Remove from Your films") }
    }
    function openPhoto(g) {
        if (g.k === "series")
            page.navigateTo("addon|series|" + g.d.metaId + "|" + g.d.addonUrl)
        else if (g.k === "next")
            page.navigateTo("show|" + g.d.show)
        else if (page.filmPage(g.d))
            page.navigateTo(page.filmPage(g.d))
        else
            page.playFilm(g.d)
    }
    // on with it, straight from its picture
    function playPhoto(g) {
        if (g.k === "series")
            page.playEpisode(g.d, g.d.halfway ? page.halfwayEpisode(g.d.halfway) : g.d.next)
        else if (g.k === "next")
            Player.openUrl(g.d.episode.url)
        else
            page.playFilm(g.d)
    }
    function removePhoto(g) {
        if (g.k === "series")
            Addons.unfollow(g.d.metaId)
        else if (g.d.addon)
            Addons.forget(g.d.item.videoId)
        else
            page.hideFromContinue(page.filmKey(g.d.url, g.d.left))
    }

    // ---- sober: what to go on with and these days, in one strip ----
    Loader {
        active: Theme.sober
        visible: active && !!item && item.any
        Layout.fillWidth: true
        sourceComponent: HomeStrip {
            page: rows.page
            base: rows
            mediaMenu: rows.mediaMenu
            onGoingMenu: (entry, from, x, y) => rows.goingMenu(entry, from, x, y)
        }
    }

    // ---- to go on with ----
    ColumnLayout {
        visible: !Theme.sober && (rows.page.hero !== null || rows.page.goingShown.length > 0)
        Layout.fillWidth: true
        spacing: Theme.dp(18)
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(14)
            Heading { text: qsTr("Continue watching") }
            Row {
                visible: rows.page.goingMixed
                spacing: Theme.dp(6)
                Repeater {
                    model: [{ key: "all", text: qsTr("All") }, { key: "series", text: qsTr("Series") }, { key: "films", text: qsTr("Films") }]
                    delegate: NoteChip {
                        required property var modelData
                        implicitHeight: Theme.dp(30)
                        text: modelData.text
                        selected: rows.page.goingKind === modelData.key
                        Accessible.role: Accessible.RadioButton
                        onClicked: rows.page.goingKind = modelData.key
                    }
                }
            }
            Item { Layout.fillWidth: true }
        }
        Item {
            Layout.fillWidth: true
            implicitHeight: rows.tall
            BigCard {
                id: big
                visible: rows.page.hero !== null
                width: rows.bigWidth
                height: rows.tall
                // (its words: the ticket's of the other look)
                readonly property var g: rows.page.hero
                readonly property var t: ticket
                HomeTicketFacts { id: ticket; page: rows.page }
                pal: g && g.fresh ? Theme.sections.lists : Theme.sections.home
                image: ticket.picture
                spares: ticket.spares
                kicker: !g ? "" : g.fresh ? qsTr("New episode") + " · " + rows.page.ago(g.out, true) : rows.page.ago(g.when)
                title: ticket.title
                line: ticket.line
                progress: ticket.progress
                playText: ticket.remain >= 0 ? qsTr("Resume") : qsTr("Play")
                onPlay: rows.page.playHero()
                onClicked: rows.page.openHero()
                onMenuRequested: (x, y) => { if (g && g.k === "series") rows.goingMenu(g.d, big, x, y) }
            }
            // (the holiday's one sticker of the page, on its corner)
            FestiveSticker {
                visible: Theme.festiveOn && Theme.stickers && big.visible
                name: Theme.festiveSet.hero
                size: Theme.dp(72)
                tilt: 9
                x: big.width - width * 0.72
                y: -height * 0.34
                z: 3
            }
            ListView {
                id: photos
                readonly property real start: big.visible ? big.width + rows.gap : 0
                visible: count > 0
                x: start - rows.room
                y: -rows.room
                width: parent.width - x + rows.room
                height: parent.height + 2 * rows.room
                orientation: ListView.Horizontal
                leftMargin: rows.room
                rightMargin: rows.room
                spacing: rows.gap
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                layer.enabled: true
                layer.effect: EdgeFade { strip: photos; fade: rows.room + Theme.dp(24) }
                model: rows.page.goingShown
                delegate: Item {
                    id: slot
                    required property var modelData
                    required property int index
                    readonly property var p: rows.photoOf(modelData)
                    width: rows.photo
                    height: photos.height
                    PhotoCard {
                        id: photoCard
                        y: rows.room + Theme.dp(8)
                        width: parent.width
                        ratio: (width - Theme.dp(16)) / (rows.tall - Theme.dp(8 + 8 + 9 + 38 + 12 + 4))
                        place: slot.index
                        title: slot.p.title
                        subtitle: slot.p.line
                        image: slot.p.image
                        spares: slot.p.spares
                        glyph: slot.p.glyph
                        progress: slot.p.progress
                        plays: slot.p.plays
                        playText: slot.p.progress >= 0 ? qsTr("Resume") : qsTr("Play")
                        onPlayRequested: rows.playPhoto(slot.modelData)
                        tape: slot.modelData.fresh ? qsTr("New") : ""
                        tapePal: slot.modelData.fresh ? Theme.sections.lists : Theme.cycleNote(slot.index + 2)
                        tag: slot.p.tag
                        removable: slot.p.remove.length > 0
                        removeText: slot.p.remove
                        onRemoveRequested: rows.removePhoto(slot.modelData)
                        onClicked: rows.openPhoto(slot.modelData)
                        onMenuRequested: (x, y) => {
                            const g = slot.modelData
                            if (g.k === "series")
                                rows.goingMenu(g.d, photoCard, x, y)
                            else if (g.k === "next")
                                rows.mediaMenu.show(photoCard, x, y, { urls: [g.d.episode.url], path: g.d.episode.path, video: true })
                        }
                    }
                }
            }
            Label {
                visible: rows.page.goingShown.length === 0 && rows.page.goingMixed && rows.page.goingKind !== "all"
                x: photos.start + Theme.dp(8)
                width: parent.width - x
                anchors.verticalCenter: parent.verticalCenter
                wrapMode: Text.Wrap
                text: rows.page.goingKind === "films" ? qsTr("No other films to go on with.") : qsTr("No other series to go on with.")
                font.pixelSize: Theme.dp(14)
                color: Theme.inkSoft
            }
        }
    }

    // ---- new this week (a very wide window's; else, Discover's) ----
    Loader {
        // (sober has it in its strip)
        active: rows.page.weekAbove && rows.page.veryWide
        visible: active
        Layout.fillWidth: true
        sourceComponent: WeekRow { page: rows.page }
    }

    // ---- your playlists (the player's) ----
    HomeLists {
        visible: !rows.page.online && lists.length > 0
        Layout.fillWidth: true
        page: rows.page
    }

    // ---- to listen ----
    ColumnLayout {
        visible: rows.page.listenAlbums.length > 0
        Layout.fillWidth: true
        spacing: Theme.dp(12)
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(6)
            Heading { Layout.rightMargin: Theme.dp(8); text: qsTr("To Listen") }
            NoteChip {
                implicitHeight: Theme.dp(30)
                text: qsTr("Lately")
                selected: rows.page.listenOrder === "lately"
                Accessible.role: Accessible.RadioButton
                onClicked: rows.page.listenOrder = "lately"
            }
            NoteChip {
                implicitHeight: Theme.dp(30)
                text: qsTr("Shuffle")
                selected: rows.page.listenOrder === "shuffle"
                Accessible.role: Accessible.RadioButton
                onClicked: { rows.page.listenOrder = "shuffle"; rows.page.shuffleSeed++ }
            }
            Item { Layout.fillWidth: true }
            PillButton { implicitHeight: Theme.dp(32); text: qsTr("All your music"); onClicked: rows.page.navigateTo("albums") }
        }
        QuietRow {
            model: rows.page.listenAlbums
            delegate: SmallTile {
                required property var modelData
                required property int index
                width: parent.tile
                record: true
                pal: Theme.cycleNote(index)
                title: modelData.title
                subtitle: modelData.artist || modelData.albumArtist || ""
                image: Theme.thumbnail(modelData.cover)
                glyph: Icons.album_cover
                onClicked: rows.page.navigateTo("album|" + modelData.key)
            }
        }
    }

    // ---- new in your folders ----
    ColumnLayout {
        visible: !Theme.sober && rows.page.newVideos.length > 0
        Layout.fillWidth: true
        spacing: Theme.dp(18)
        RowLayout {
            Layout.fillWidth: true
            Heading { Layout.fillWidth: true; text: qsTr("New in Your Folders") }
            PillButton { implicitHeight: Theme.dp(32); text: qsTr("All your videos"); onClicked: rows.page.navigateTo("movies") }
        }
        Item {
            Layout.fillWidth: true
            implicitHeight: newRow.height + Theme.dp(8)
            Row {
                id: newRow
                y: Theme.dp(4)
                width: parent.width
                readonly property real cell: Theme.dp(206)
                readonly property int fits: Math.max(1, Math.floor((width + rows.gap) / (cell + rows.gap)))
                spacing: rows.gap
                Repeater {
                    model: rows.page.newVideos.slice(0, newRow.fits)
                    delegate: PhotoCard {
                        required property var modelData
                        required property int index
                        readonly property bool show: modelData.kind === "show"
                        width: newRow.cell
                        ratio: 16 / 9
                        place: index + 1
                        title: show ? modelData.show : modelData.title
                        subtitle: show ? (modelData.seasons === 1 ? qsTr("1 season") : qsTr("%1 seasons").arg(modelData.seasons))
                                       : (modelData.year > 0 ? String(modelData.year) : "")
                        image: modelData.url ? Theme.thumbnail(modelData.url) : ""
                        glyph: show ? Icons.tv : Icons.topbar_video
                        onClicked: rows.page.navigateTo(show ? "show|" + modelData.show : "film|" + modelData.url)
                    }
                }
            }
        }
    }

    // ---- played lately ----
    ColumnLayout {
        visible: rows.page.recents.length > 0 && Settings.homeRecents
        Layout.fillWidth: true
        spacing: Theme.dp(12)
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(10)
            Heading { Layout.fillWidth: true; text: qsTr("Recently played") }
            // (out of the way in one click; Settings brings it back)
            ToolButton {
                id: hide
                size: Theme.dp(32)
                radius: Theme.dp(11)
                description: qsTr("Hide from Home. Settings › General shows it again.")
                onClicked: Settings.homeRecents = false
                EyeOffIcon {
                    anchors.centerIn: parent
                    width: Theme.dp(17)
                    height: width
                    stroke: Theme.dp(1.6)
                    color: Theme.ink
                }
            }
            PillButton { implicitHeight: Theme.dp(32); text: qsTr("See all"); onClicked: rows.page.navigateTo("recents") }
        }
        QuietRow {
            model: rows.page.recents
            delegate: SmallTile {
                id: tile
                required property var modelData
                readonly property bool audio: modelData.kind === "audio"
                function forget() {
                    Library.removeFromHistory(modelData.url)
                    Settings.removeRecent(modelData.url)
                    Addons.forgetPlayed(modelData.url)
                }
                width: parent.tile
                record: audio
                pal: Theme.section(audio ? "music" : "video")
                glyph: audio ? Icons.topbar_music : Icons.topbar_video
                title: modelData.title || ""
                subtitle: modelData.time ? rows.page.ago(modelData.time.getTime()) : modelData.subtitle || ""
                image: Theme.recentArt(modelData)
                removable: true
                removeText: qsTr("Remove from Recents")
                onRemoveRequested: forget()
                onClicked: Player.openUrl(modelData.url)
                onMenuRequested: (x, y) => rows.mediaMenu.show(tile, x, y, { urls: [modelData.url], path: modelData.path || "",
                                                                       removeText: qsTr("Remove from Recents"), onRemove: () => forget() })
            }
        }
    }

    // a row of small ones: as many as fit, sharing the width
    component QuietRow: Item {
        id: quiet
        property var model: []
        property Component delegate
        Layout.fillWidth: true
        implicitHeight: Theme.dp(66)
        Row {
            width: parent.width
            spacing: Theme.dp(16)
            readonly property int fits: Math.max(1, Math.floor((width + spacing) / (Theme.dp(204) + spacing)))
            readonly property real tile: (width - (fits - 1) * spacing) / fits
            Repeater {
                model: quiet.model.slice(0, parent.fits)
                delegate: quiet.delegate
            }
        }
    }
}
