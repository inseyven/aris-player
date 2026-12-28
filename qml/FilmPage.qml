// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a film of the library, on a film's page (FilmSheet): its poster,
// line, synopsis, trailers and cast from the web (Details), Play or Resume,
// where it was left
import QtQuick
import VISIV.Core

Flickable {
    id: root
    // the film's url
    property string key
    property real bottomInset: 0
    signal navigateTo(string page)

    readonly property var film: { Library.revision; return Library.info(key) }
    readonly property string title: film.title || ""
    readonly property int year: film.year || 0
    readonly property var details: { Details.revision; Settings.webDetails; return Details.of("movie", title, year) }
    readonly property bool hasDetails: !!(details && details.name)
    readonly property var progress: { Library.historyRevision; return Library.progress(key) }

    contentHeight: column.implicitHeight + Theme.dp(80) + bottomInset + land.room
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    contentWidth: width
    // the film's page, from what the library and the web know of it
    FilmSheet {
        id: column
        x: Theme.pageMargin
        y: Theme.dp(36)
        width: root.width - 2 * Theme.pageMargin
        pal: Theme.sections.video
        readonly property var d: root.hasDetails ? root.details : ({})
        title: d.name || root.title
        // (no poster of its own: one set in type, not a frame cut to its shape)
        poster: d.poster || ""
        kicker: [(d.genres || [])[0], d.year || (root.year > 0 ? root.year : "")].filter(s => s).join(" · ")
        year: String(d.year || (root.year > 0 ? root.year : ""))
        tagline: d.tagline || ""
        description: d.description || ""
        slate: column.slateOf({ director: d.director, year: d.year || (root.year > 0 ? root.year : ""),
                                runtime: d.runtime || (root.film.duration > 0 ? Math.round(root.film.duration / 60) : ""),
                                language: d.language, rating: d.rating })
        playText: root.progress.started ? qsTr("Resume") : qsTr("Play")
        playDetail: root.progress.started && root.progress.duration > 0
                    ? qsTr("%1 left").arg(Theme.formatDuration(root.progress.duration - root.progress.position))
                    : root.film.duration > 0 ? qsTr("From the start · %1").arg(Theme.formatDuration(root.film.duration)) : ""
        playStub: root.film.width >= 3800 ? "4K" : root.film.width >= 1900 ? "1080" : root.film.width >= 1200 ? "720" : ""
        progress: root.progress.started && root.progress.duration > 0 ? root.progress.position / root.progress.duration : -1
        onPlay: Player.openUrl(root.key)
        actions: (root.progress.started ? [{ text: qsTr("From the Start"), glyph: Icons.previous }] : [])
                 .concat([{ text: root.progress.watched ? qsTr("Mark as Unwatched") : qsTr("Mark as Watched"),
                            glyph: root.progress.watched ? Icons.close : Icons.check }])
        onAction: (i) => {
            if (root.progress.started && i === 0) {
                Library.setWatched(root.key, false)
                Player.openUrl(root.key)
            } else {
                Library.setWatched(root.key, !root.progress.watched)
            }
        }
        loading: !root.hasDetails && Settings.webDetails && Details.pending > 0
        trailers: (d.trailers || []).map(t => ({ title: t.title || qsTr("Trailer"), subtitle: "YouTube", image: t.image }))
        onTrailer: (i) => Hosts.openPage("https://www.youtube.com/watch?v=" + d.trailers[i].ytId)
        credits: column.creditsOf(d.credits, d.cast, d.director, [])
        people: column.peopleOf(d)
        onPerson: (name) => root.navigateTo("person|" + name)
        onOpenPage: (page) => root.navigateTo(page)
        footnote: root.film.path || ""
    }

    ValleyFoot { id: land; view: root }
    BackToTop {
        view: root
        bottomMargin: Theme.dp(20)
    }
}
