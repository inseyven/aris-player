// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode, 2.0: what is known of the thing looked at, whatever it is (an
// add-on's film, an episode, a file of yours): its words, its pictures. What
// its catalog does not say is asked for once it has been looked at a moment.
import QtQuick
import VISIV.Core

QtObject {
    id: facts
    property var item: null
    readonly property string kind: item ? item.kind || "" : ""
    // which add-on's, if any
    readonly property var ref: !item ? null
        : kind === "meta" && item.m ? { type: item.m.type, id: item.m.id, addonUrl: item.m.addonUrl }
        : kind === "addonSeries" && item.d ? { type: item.d.type || "series", id: item.d.metaId, addonUrl: item.d.addonUrl }
        : kind === "episode" && item.e ? { type: "series", id: item.e.metaId, addonUrl: item.e.addonUrl }
        : kind === "film" && item.item ? { type: "movie", id: item.item.metaId, addonUrl: item.item.addonUrl } : null
    readonly property string key: ref ? ref.type + "|" + ref.id : ""
    property var known: ({})
    readonly property var given: !item ? ({}) : (kind === "meta" ? item.m : kind === "addonSeries" ? item.d : kind === "episode" ? item.e
        : kind === "film" ? item.item : null) || ({})
    readonly property var own: {
        Details.revision
        if (!item || ref)
            return ({})
        if (kind === "next" || kind === "show")
            return Details.of("series", item.show, 0, []) || ({})
        if (kind === "film" || kind === "movie")
            return item.show ? ({}) : Details.of("movie", item.name || item.title || "", item.year || 0) || ({})
        return ({})
    }
    readonly property var full: known[key] || own || ({})
    readonly property string title: item ? item.title || "" : ""
    readonly property string sub: item ? item.sub || "" : ""
    readonly property string about: full.description || given.description || ""
    readonly property string logo: full.logo || given.logo || ""
    readonly property string rating: String(full.rating || given.rating || "")
    readonly property string runtime: full.runtime || ""
    readonly property string line: [full.year || full.releaseInfo || given.year || given.releaseInfo, runtime, (full.genres || given.genres || []).slice(0, 2).join(", ")].filter(t => t).join("  ·  ")
    readonly property string poster: (item && item.poster) || full.poster || given.poster || ""
    readonly property string wide: full.background || given.background || (item && item.wide) || (item && !ref && item.picture && kind !== "album" && kind !== "work" ? item.picture : "") || ""

    property int request: -1
    property string asking: ""
    property Timer wait: Timer {
        interval: 380
        onTriggered: {
            if (!facts.key || facts.known[facts.key])
                return
            facts.asking = facts.key
            facts.request = Addons.meta(facts.ref.type, facts.ref.id, facts.ref.addonUrl || "")
        }
    }
    onKeyChanged: if (key && !known[key]) wait.restart(); else wait.stop()
    property Connections hears: Connections {
        target: Addons
        function onMetaReady(r, m, err) {
            if (r !== facts.request || !m || !m.name)
                return
            const all = Object.assign({}, facts.known)
            all[facts.asking] = m
            facts.known = all
        }
    }
}
