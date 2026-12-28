// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

ListView {
    id: root
    property string name
    property real bottomInset: 0
    signal navigateTo(string page)

    readonly property var show: { Library.revision; return Library.show(name) }
    // the series as the library lists it (its year, its seasons on disk)
    readonly property var entry: { Library.revision; return Library.movies().find(m => m.kind === "show" && m.show === name) || ({}) }
    readonly property var details: { Details.revision; Settings.webDetails; return Details.of("series", name, entry.year || 0, entry.seasonList || []) }
    readonly property bool hasDetails: !!(details && details.name)
    function episodeDetails(e) { Details.revision; return Details.episode(name, entry.year || 0, e.season, e.episode) }
    readonly property int watchedCount: { Library.historyRevision; return episodes.filter(e => Library.isWatched(e.url)).length }
    // flat list: season headers and episodes
    readonly property var rows: {
        const out = []
        for (const s of (show.seasons || [])) {
            out.push({ header: true, season: s.season })
            for (const e of s.episodes) out.push(e)
        }
        return out
    }
    readonly property var episodes: rows.filter(r => !r.header)
    // squares or a list (the library's switch, as an add-on's series): the
    // stills, as many to a line as fit, stretched to its end
    readonly property bool gridMode: Settings.gridView
    readonly property real content: width - 2 * Theme.pageMargin
    readonly property real gridGap: Theme.dp(22)
    readonly property int columns: Math.max(1, Math.floor((content + gridGap) / (Theme.dp(232) + gridGap)))
    readonly property real cellWidth: (content - gridGap * (columns - 1)) / columns
    readonly property var gridRows: {
        const out = []
        for (const s of (show.seasons || [])) {
            out.push({ header: true, season: s.season })
            for (let i = 0; i < s.episodes.length; i += columns)
                out.push({ tiles: s.episodes.slice(i, i + columns), first: out.length })
        }
        return out
    }

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    model: gridMode ? gridRows : rows
    header: Item {
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        implicitHeight: headerColumn.implicitHeight + Theme.dp(40)
        height: implicitHeight
        ColumnLayout {
            id: headerColumn
            y: 0
            width: parent.width
            spacing: Theme.dp(18)
            // the show's page, as a film's: its next episode on the ticket
            FilmSheet {
                id: sheet
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(36)
                Layout.bottomMargin: Theme.dp(10)
                showBottom: false
                pal: Theme.sections.video
                readonly property var d: root.hasDetails ? root.details : ({})
                readonly property var next: root.nextEpisode
                readonly property var nextAt: { Library.historyRevision; return next ? Library.progress(next.url) : ({}) }
                readonly property bool resuming: !!nextAt.started && nextAt.duration > 0
                title: d.name || root.name
                poster: d.poster || ""
                kicker: [(d.genres || [])[0], d.year ? d.year + (d.status === "Returning Series" || d.status === "In Production" ? "–" : "") : ""]
                        .filter(s => s).join(" · ")
                tagline: d.tagline || ""
                description: d.description || ""
                slate: sheet.slateOf({ creator: d.director, year: d.year || (root.entry.year > 0 ? root.entry.year : ""),
                                       seasons: (root.show.seasons || []).filter(x => x.season > 0).length,
                                       episodes: root.episodes.length, language: d.language, rating: d.rating })
                playText: resuming ? qsTr("Resume") : next && root.watchedCount > 0 ? qsTr("Continue") : qsTr("Play")
                playDetail: {
                    const e = next || root.episodes[0]
                    if (!e)
                        return ""
                    if (resuming)
                        return qsTr("%1 left").arg(Theme.formatDuration(nextAt.duration - nextAt.position))
                    const t = root.episodeDetails(e).title || e.title || ""
                    return [e.season > 0 ? qsTr("S%1 · E%2").arg(e.season).arg(e.episode) : "", t].filter(x => x).join(" · ")
                }
                playStub: { const e = next || root.episodes[0]; return e && e.season > 0 ? qsTr("S%1 · E%2").arg(e.season).arg(e.episode).replace(" · ", "\n") : "" }
                progress: resuming ? nextAt.position / nextAt.duration : -1
                canPlay: root.episodes.length > 0
                // the next one to watch, or the first; the rest after it
                onPlay: {
                    const i = Math.max(0, root.episodes.findIndex(e => root.nextEpisode && e.url === root.nextEpisode.url))
                    Player.openAt(root.episodes.map(e => e.url), i)
                }
                actions: [{ text: qsTr("Shuffle"), glyph: Icons.shuffle },
                          { text: root.watchedCount === root.episodes.length ? qsTr("Mark All Unwatched") : qsTr("Mark All Watched"),
                            glyph: root.watchedCount === root.episodes.length ? Icons.close : Icons.check }]
                onAction: (i) => {
                    if (i === 0)
                        Player.open(Theme.shuffled(root.episodes.map(e => e.url)))
                    else
                        Library.setWatchedAll(root.episodes.map(e => e.url), root.watchedCount !== root.episodes.length)
                }
                loading: !root.hasDetails && Settings.webDetails && Details.pending > 0
                year: String(d.year || (root.entry.year > 0 ? root.entry.year : ""))
                // its next episode, large, and the ones after it (a big window)
                readonly property var shown: next || root.episodes[0] || null
                readonly property int shownAt: shown ? root.episodes.findIndex(e => e.url === shown.url) : -1
                function episodeTitle(e, d, full) {
                    return (e.season > 0 ? (full ? qsTr("S%1 · E%2").arg(e.season).arg(e.episode) : qsTr("E%1").arg(e.episode)) + " · " : "")
                           + (d.title || e.title || "")
                }
                upNext: {
                    const e = shown
                    if (!e)
                        return null
                    const ed = root.episodeDetails(e)
                    return { image: ed.thumbnail || Theme.thumbnail(e.url), title: episodeTitle(e, ed, true),
                             detail: [ed.released || "",
                                      resuming ? qsTr("%1 left").arg(Theme.formatDuration(nextAt.duration - nextAt.position))
                                               : e.duration >= 60 ? Theme.formatDuration(e.duration) : ""].filter(s => s).join(" · "),
                             overview: ed.overview || "", progress: resuming ? nextAt.position / nextAt.duration : -1 }
                }
                onUpNextPlay: Player.openAt(root.episodes.map(e => e.url), Math.max(0, shownAt))
                after: shownAt < 0 ? [] : root.episodes.slice(shownAt + 1, shownAt + 13).map(e => {
                    const ed = root.episodeDetails(e)
                    return { image: ed.thumbnail || Theme.thumbnail(e.url), title: episodeTitle(e, ed, e.season !== shown.season),
                             detail: [ed.released || "", e.duration >= 60 ? Theme.formatDuration(e.duration) : ""].filter(s => s).join(" · "),
                             soon: false }
                })
                onAfterPlay: (i) => Player.openAt(root.episodes.map(e => e.url), shownAt + 1 + i)
                trailers: (d.trailers || []).map(t => ({ title: t.title || qsTr("Trailer"), subtitle: "YouTube", image: t.image }))
                onTrailer: (i) => Hosts.openPage("https://www.youtube.com/watch?v=" + d.trailers[i].ytId)
                credits: sheet.creditsOf(d.credits, d.cast, [], [])
                onPerson: (name) => root.navigateTo("person|" + name)
                onOpenPage: (page) => root.navigateTo(page)
            }
        }
    }
    // the first episode not yet watched (after the last one watched)
    readonly property var nextEpisode: {
        Library.historyRevision
        let last = -1
        for (let i = 0; i < episodes.length; ++i)
            if (Library.isWatched(episodes[i].url))
                last = i
        for (let i = last + 1; i < episodes.length; ++i)
            if (!Library.isWatched(episodes[i].url))
                return episodes[i]
        return null
    }
    // its foot: its trailers, its cast (after its episodes)
    footer: Item {
        width: root.width
        height: (tail.there ? tail.implicitHeight + Theme.dp(64) : 0) + root.bottomInset + Theme.dp(28) + land.room
        FilmSheet {
            id: tail
            readonly property var d: root.hasDetails ? root.details : ({})
            readonly property bool there: trailers.length > 0 || credits.length > 0 || people.length > 0
            visible: there
            x: Theme.pageMargin
            y: Theme.dp(64)
            width: root.width - 2 * Theme.pageMargin
            showTop: false
            pal: Theme.sections.video
            // (what the sheet at the top could not show: on a big window its
            // trailers are there, and its end titles too when they fit)
            readonly property var allCredits: tail.creditsOf(d.credits, d.cast, [], [])
            readonly property var head: tail.plan(width, root.episodes.length > 0, allCredits.length)
            trailers: head.ultra ? [] : (d.trailers || []).map(t => ({ title: t.title || qsTr("Trailer"), subtitle: "YouTube", image: t.image }))
            onTrailer: (i) => Hosts.openPage("https://www.youtube.com/watch?v=" + d.trailers[i].ytId)
            credits: head.creditsBeside ? [] : allCredits
            people: tail.peopleOf(d)
            onPerson: (name) => root.navigateTo("person|" + name)
            onOpenPage: (page) => root.navigateTo(page)
        }
    }

    // no width on the Loader: it would stretch the inset row past the edge
    delegate: Loader {
        required property var modelData
        required property int index
        sourceComponent: modelData.header ? seasonHeader : modelData.tiles ? gridRow : episodeRow
        property var item_: modelData
        property int index_: index
    }

    Component {
        id: seasonHeader
        Item {
            id: seasonItem
            readonly property int season: parent.item_.season
            // the season's episodes, seen or not at once
            readonly property var urls: {
                const s = (root.show.seasons || []).find(x => x.season === seasonItem.season)
                return s ? s.episodes.map(e => e.url) : []
            }
            readonly property bool allSeen: { Library.historyRevision; return urls.length > 0 && urls.every(u => Library.isWatched(u)) }
            x: Theme.pageMargin
            width: root.width - 2 * Theme.pageMargin
            implicitHeight: seasonTitle.implicitHeight + (root.gridMode ? Theme.dp(12) : 0)
            height: implicitHeight
            Label {
                id: seasonTitle
                topPadding: Theme.dp(18)
                bottomPadding: Theme.dp(8)
                text: seasonItem.season > 0 ? qsTr("Season %1").arg(seasonItem.season) : qsTr("Episodes")
                font.pixelSize: Theme.fontTitle2
                font.weight: Font.Bold
            }
            // grid or list: a pill, the chosen one a circle in it (on the first season)
            SoftRect {
                id: viewSwitch
                visible: parent.parent.index_ === 0
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.dp(4)
                implicitWidth: viewRow.implicitWidth + Theme.dp(6)
                implicitHeight: Theme.dp(36)
                radius: Theme.pill(height)
                color: Theme.field
                Row {
                    id: viewRow
                    anchors.centerIn: parent
                    ToolButton {
                        size: Theme.dp(30); radius: size / 2
                        iconText: Icons.list; iconSize: Theme.dp(16)
                        iconColor: checked ? Theme.text : Theme.secondary
                        checked: !Settings.gridView
                        description: qsTr("List")
                        onClicked: Settings.gridView = false
                    }
                    ToolButton {
                        size: Theme.dp(30); radius: size / 2
                        iconText: Icons.grid; iconSize: Theme.dp(16)
                        iconColor: checked ? Theme.text : Theme.secondary
                        checked: Settings.gridView
                        description: qsTr("Stills")
                        onClicked: Settings.gridView = true
                    }
                }
            }
            T.AbstractButton {
                id: seasonMark
                // (one season: the header's Mark All does it)
                visible: (root.show.seasons || []).length > 1 && seasonItem.urls.length > 0
                anchors.right: viewSwitch.visible ? viewSwitch.left : parent.right
                anchors.rightMargin: viewSwitch.visible ? Theme.dp(16) : 0
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.dp(10)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                text: seasonItem.allSeen ? qsTr("Mark Season Unwatched") : qsTr("Mark Season Watched")
                Accessible.name: text
                implicitWidth: seasonMarkLabel.implicitWidth
                implicitHeight: seasonMarkLabel.implicitHeight
                onClicked: Library.setWatchedAll(seasonItem.urls, !seasonItem.allSeen)
                contentItem: Label {
                    id: seasonMarkLabel
                    text: seasonMark.text
                    font.weight: Font.DemiBold
                    font.underline: true
                    opacity: seasonMark.hovered || seasonMark.visualFocus ? 1 : 0.85
                }
                background: Item {}
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
        }
    }

    Component {
        id: episodeRow
        T.ItemDelegate {
            id: row
            readonly property var e: parent.item_
            readonly property var d: root.episodeDetails(e)
            readonly property var progress: { Library.historyRevision; return Library.progress(e.url) }
            readonly property bool playing: e.url === Player.url.toString()
            x: Theme.pageMargin - Theme.dp(10)
            width: root.width - 2 * Theme.pageMargin + Theme.dp(20)
            height: row.d.overview ? Theme.dp(108) : Theme.dp(86)
            hoverEnabled: true
            background: SoftRect {
                radius: Theme.dp(10)
                color: row.hovered ? Theme.hover : "transparent"
            }
            contentItem: RowLayout {
                spacing: Theme.dp(14)
                SoftRect {
                    Layout.leftMargin: Theme.dp(10)
                    Layout.preferredWidth: Theme.dp(120)
                    Layout.preferredHeight: Theme.dp(68)
                    radius: Theme.dp(8)
                    color: Theme.tile
                    RoundedImage {
                        id: thumb
                        anchors.fill: parent
                        radius: Theme.dp(8)
                        // the episode's still from the web, or a frame of the file
                        source: row.d.thumbnail || Theme.thumbnail(row.e.url)
                        visible: status === Image.Ready
                        opacity: row.progress.watched ? 0.55 : 1
                    }
                    IconLabel {
                        anchors.centerIn: parent
                        text: row.playing && Player.playing ? Icons.visualization : Icons.play_filled
                        visible: row.hovered || row.playing || thumb.status !== Image.Ready
                        color: "white"
                        font.pixelSize: Theme.dp(20)
                    }
                    // how far, or watched
                    Rectangle {
                        visible: row.progress.started
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.dp(6) }
                        height: Theme.dp(3)
                        radius: height / 2
                        color: Qt.rgba(1, 1, 1, 0.35)
                        SoftRect {
                            width: parent.width * (row.progress.duration > 0 ? row.progress.position / row.progress.duration : 0)
                            height: parent.height
                            radius: parent.radius
                            color: Theme.accent
                        }
                    }
                    Rectangle {
                        visible: row.progress.watched
                        anchors { right: parent.right; top: parent.top; margins: Theme.dp(5) }
                        width: Theme.dp(20); height: width; radius: width / 2
                        color: Theme.accentSurface
                        IconLabel { anchors.centerIn: parent; text: Icons.check; font.pixelSize: Theme.dp(11); color: Theme.inkOnAccentSurface }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(3)
                    Label {
                        text: qsTr("Episode %1").arg(row.e.episode)
                        color: Theme.secondary
                        font.pixelSize: Theme.fontSmall
                    }
                    Label {
                        Layout.fillWidth: true
                        text: row.d.title || row.e.title
                        color: row.playing ? Theme.accent : Theme.text
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.fillWidth: true
                        text: [row.e.duration >= 60 ? Theme.formatDuration(row.e.duration) : "", row.d.released || ""].filter(s => s).join(" · ")
                        color: Theme.secondary
                    }
                    Label {
                        visible: !!row.d.overview
                        Layout.fillWidth: true
                        text: row.d.overview || ""
                        color: Theme.secondary
                        font.pixelSize: Theme.fontSmall
                        elide: Text.ElideRight
                        maximumLineCount: 2
                        wrapMode: Text.Wrap
                    }
                }
            }
            onClicked: Player.openAt(root.episodes.map(x => x.url), root.episodes.findIndex(x => x.url === row.e.url))
            MouseArea {
                anchors.fill: parent
                z: 10
                acceptedButtons: Qt.RightButton
                onClicked: (mouse) => {
                    const i = root.episodes.findIndex(x => x.url === row.e.url)
                    menu.show(row, mouse.x, mouse.y, { urls: [row.e.url], path: row.e.path, video: true,
                                                      upTo: root.episodes.slice(0, i + 1).map(x => x.url) })
                }
            }
        }
    }

    // a line of stills
    Component {
        id: gridRow
        Item {
            id: line
            readonly property var tiles: parent.item_.tiles
            width: root.width
            height: tilesRow.height + Theme.dp(26)
            Row {
                id: tilesRow
                x: Theme.pageMargin
                spacing: root.gridGap
                Repeater {
                    model: line.tiles
                    delegate: EpisodeStill {
                        id: tile
                        required property var modelData
                        required property int index
                        readonly property var d: root.episodeDetails(modelData)
                        readonly property var at: { Library.historyRevision; return Library.progress(modelData.url) }
                        width: root.cellWidth
                        pal: Theme.sections.video
                        place: index
                        // the episode's still from the web, or a frame of the file
                        image: d.thumbnail || Theme.thumbnail(modelData.url)
                        title: (modelData.season > 0 ? qsTr("E%1").arg(modelData.episode) + " · " : "") + (d.title || modelData.title)
                        detail: [at.started && at.duration > 0 && !at.watched ? qsTr("%1 left").arg(Theme.formatDuration(at.duration - at.position))
                                 : modelData.duration >= 60 ? Theme.formatDuration(modelData.duration) : "",
                                 at.watched ? qsTr("Seen") : ""].filter(s => s).join(" · ")
                        progress: at.started && at.duration > 0 ? at.position / at.duration : -1
                        watched: !!at.watched
                        upNext: root.watchedCount > 0 && !!root.nextEpisode && root.nextEpisode.url === modelData.url
                        playing: modelData.url === Player.url.toString()
                        onClicked: Player.openAt(root.episodes.map(x => x.url), root.episodes.findIndex(x => x.url === modelData.url))
                        onContextMenu: (x, y) => {
                            const i = root.episodes.findIndex(e => e.url === modelData.url)
                            menu.show(tile, x, y, { urls: [modelData.url], path: modelData.path, video: true,
                                                    upTo: root.episodes.slice(0, i + 1).map(e => e.url) })
                        }
                    }
                }
            }
        }
    }

    MediaMenu { id: menu }

    // back to the top, once well down
    ValleyFoot { id: land; view: root }
    BackToTop {
        view: root
        bottomMargin: Theme.dp(20)
    }
}
