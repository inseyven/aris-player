// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// in a holiday, a row of Discover with what goes with it, from the
// user's own add-ons: what they find by its name, and their catalogs of the
// genres it is about. With nothing found, there is no row.
import QtQuick
import QtQuick.Layouts
import VISIV.Core

PosterShelf {
    id: root
    // Discover's (it knows the catalogs, and opens what is clicked)
    property var feed
    readonly property var plans: ({
        halloween: { word: "halloween", genres: /horror|terror|thriller|supernatural|sobrenatural|grusel|orrore|épouvante|groaz/i },
        christmas: { word: "christmas", genres: /christmas|navidad|holiday|family|familia|famille|famiglia/i },
        easter: { word: "easter", genres: /family|familia|famille|famiglia|animation|animaci|animaz|kids|infantil/i }
    })
    readonly property var plan: plans[Theme.festive] || null
    readonly property var shelves: !feed ? [] : feed.browsable.filter(c => c.type === "movie" || c.type === "series" || c.type === "anime")
    // (asked: { request: is it by its name })
    property var asked: ({})
    property var parts: ({})             // what each of them has given
    readonly property var named: Object.keys(parts).filter(k => k[0] === "n").reduce((all, k) => all.concat(parts[k]), [])
    readonly property var themed: Object.keys(parts).filter(k => k[0] === "t").reduce((all, k) => all.concat(parts[k]), [])
    // { "n|<catalog>" (what is named after it) or "t|<catalog>" (what goes with it): what to ask }
    readonly property var wanted: {
        const out = {}
        if (!plan)
            return out
        for (const c of shelves.filter(c => c.searchable).slice(0, 3))
            out["n|" + c.key] = { search: plan.word }
        let n = 0
        for (const c of shelves) {
            const g = (c.genres || []).find(g => plan.genres.test(g))
            if (g && n++ < 3)
                out["t|" + c.key] = { genre: g }
        }
        return out
    }
    // (a search answers with much else: the ones it names)
    function pick(k, list) {
        return (k[0] === "n" ? list.filter(m => new RegExp(plan.word + "|navidad|noël|natal|weihnacht|crăciun|santa|pascua|pâques|pasqua|ostern", "i").test(m.name)) : list).slice(0, 12)
    }
    // as it was the last time, at once
    function before() {
        const now = {}
        for (const k in wanted)
            now[k] = pick(k, Addons.kept(k.slice(2), wanted[k]))
        parts = now
    }
    readonly property var items: {
        const out = [], had = {}
        const add = (m) => {
            const k = String(m.name).toLowerCase()
            if (had[k] || !m.poster || out.length >= 22) return
            had[k] = true
            out.push(m)
        }
        // (one of each kind in turn: the ones named after it first)
        for (let i = 0; i < Math.max(named.length, themed.length); ++i) {
            if (named[i]) add(named[i])
            if (themed[i]) add(themed[i])
        }
        return out
    }
    readonly property string key: (plan ? Theme.festive : "") + shelves.map(c => c.key).join("\n")
    onKeyChanged: { before(); later.restart() }
    Component.onCompleted: { before(); later.restart() }
    Timer {
        id: later
        interval: 1200
        onTriggered: {
            const now = {}
            for (const k in root.wanted)
                now[Addons.catalog(k.slice(2), root.wanted[k])] = k
            root.asked = now
        }
    }
    Connections {
        target: Addons
        function onCatalogReady(r, list, err) {
            const k = root.asked[r]
            if (!k || (err && list.length === 0))
                return
            const got = root.pick(k, list)
            if (JSON.stringify(got) === JSON.stringify(root.parts[k]))
                return
            const now = Object.assign({}, root.parts)
            now[k] = got
            root.parts = now
        }
    }

    readonly property bool there: items.length > 3
    visible: there
    title: Theme.festive === "halloween" ? qsTr("To watch with the lights off") : Theme.festive === "christmas" ? qsTr("For these holidays") : qsTr("For a long spring weekend")
    tileWidth: Theme.dp(112)
    count: items.length
    extra: Image {
        width: Theme.dp(34)
        height: width
        source: Theme.festiveOn ? "qrc:/stickers/" + Theme.festiveSet.hero + ".png" : ""
        sourceSize: Qt.size(96, 96)
        smooth: true
        mipmap: true
        rotation: -8
    }
    Repeater {
        // (kept while the page is out of sight: made again each time one came
        // back from the player, the row was seen to empty and fill)
        model: root.there ? root.perPage : 0
        delegate: Poster {
            required property int index
            readonly property var m: root.items[root.offset + index] || null
            visible: m !== null
            width: root.tileSize
            place: root.offset + index
            enabled: !!m
            title: m ? m.name : ""
            subtitle: m ? [m.year, m.rating ? "★ " + m.rating : ""].filter(s => s).join(" · ") : ""
            image: m ? m.poster : ""
            glyph: m && m.type === "series" ? Icons.tv : Icons.topbar_video
            onClicked: root.feed.open(m)
        }
    }
}
