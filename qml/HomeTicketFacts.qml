// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: what was left last on Home (HomePage.hero), in words: its picture,
// its name, its line, how far and how much is left (-1: not begun)
import QtQuick
import VISIV.Core

QtObject {
    id: facts
    property var page
    readonly property var g: facts.page.hero
    readonly property var d: g ? g.d : null
    readonly property string k: g ? g.k : ""
    readonly property var half: k === "series" && d && d.halfway ? d.halfway : null
    readonly property var ep: !d ? null : k === "series" ? (half ? null : d.next) : k === "next" ? d.episode : null
    // (while the ticket changes hands its parts change one after another: a part not there yet is -1)
    readonly property real remain: {
        if (!d)
            return -1
        const v = k === "film" ? d.left : k === "video" ? d.duration - d.position
                : half ? half.duration - half.position : -1
        return v === undefined || v === null ? -1 : v
    }
    readonly property string picture: !d ? "" : k === "film" || k === "next" ? (d.picture || "")
             : k === "series" ? ((!half && d.next && d.next.thumbnail) || d.background || d.poster || "")
             : (Theme.seekPreview(d.url, Math.floor(d.position)) || (d.show ? "" : facts.page.filmArt(d.name, d.year))
                || (d.kind === "stream" ? (Addons.playedFrom(d.url).background || Addons.playedFrom(d.url).poster) : "") || "")
    readonly property var spares: !d ? [] : k === "series" ? [d.background, d.poster]
                                  : k === "film" && d.addon ? [d.item.background, d.item.poster]
                                  : d.kind === "stream" ? [Addons.playedFrom(d.url).background, Addons.playedFrom(d.url).poster] : []
    readonly property string title: !d ? "" : (k === "series" ? d.name : k === "next" ? d.show : d.title) || ""
    readonly property string line: {
        if (!d)
            return ""
        const se = (e, t) => qsTr("S%1 · E%2").arg(e.season).arg(e.episode) + (t ? " · " + t : "")
        if (k === "film")
            return qsTr("Film") + " · " + facts.page.leftText(remain)
        if (k === "video")
            return [d.subtitle, facts.page.leftText(remain)].filter(t => t).join(" · ")
        if (half)
            return se(half, half.episodeTitle)
        if (k === "next" && !d.episode)
            return ""
        if (k === "next")
            return se(d.episode, d.title)
        if (!d.next)
            return ""
        return se(d.next, d.next.title) + (d.toWatch > 1 ? " · " + qsTr("%n to watch", "", d.toWatch) : "")
    }
    readonly property real progress: {
        if (!d)
            return -1
        const v = k === "film" ? d.progress : k === "video" ? d.position / Math.max(1, d.duration)
                : half ? half.position / Math.max(1, half.duration) : -1
        return v === undefined || v === null ? -1 : v
    }
}
