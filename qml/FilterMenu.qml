// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Filters for a page of films and series (an add-on's catalogs, Newest, the
// library's videos): films or series, the genre, the years, and the order.
// The page shows apply(what it has); `label` names what is chosen.
import QtQuick
import VISIV.Core

GlassMenu {
    id: root
    themed: true
    width: Theme.dp(260)

    // what is filtered (for the choices: its genres, whether both kinds are in it)
    property var items: []
    // the genres to choose from (a catalog's own); null: those of the items
    property var genreChoices: null
    // the add-on is asked for the genre itself: apply() leaves it be
    property bool genreAsked: false
    // its add-on orders it itself (CatalogFilters): what is chosen here is left be
    property bool orderAsked: false
    // (nor the years, when it is asked for them)
    property bool yearsAsked: false
    readonly property string yearsHere: yearsAsked ? "" : years
    readonly property string orderHere: orderAsked ? "" : order
    // a catalog that needs a genre: no "all"
    property string requiredGenre: ""
    // the library: "recently added" is an order too
    property bool hasAdded: false
    // films or series to choose from (the library has its own chips for it)
    property bool offerKinds: true

    // what this menu offers (a page may give some of them menus of their own)
    property var sections: ["kind", "genre", "years", "order"]
    function offers(section) { return sections.indexOf(section) >= 0 && !(orderAsked && section === "order") && !(yearsAsked && section === "years") }
    // (nothing left to choose: the page leaves its chip out)
    readonly property bool offersAny: (mixedKinds && offers("kind")) || (genres.length > 0 && offers("genre")) || offers("years") || offers("order")

    property string kind: ""     // "movie" / "series", or "" both
    property string genre: ""
    property string years: ""    // "y2026", "d2010" (the 2010s), "before1990", or "" any
    property string order: ""    // "newest", "oldest", "added", "title", or "" as it comes

    function reset() {
        kind = ""
        genre = ""
        years = ""
        order = ""
    }
    // only what this menu offers
    function clearOffered() {
        if (offers("kind")) kind = ""
        if (offers("genre")) genre = ""
        if (offers("years")) years = ""
        if (offers("order")) order = ""
    }
    readonly property bool active: kind.length > 0 || genre.length > 0 || yearsHere.length > 0 || orderHere.length > 0
    readonly property bool activeHere: (offers("kind") && kind.length > 0) || (offers("genre") && genre.length > 0)
                                       || (offers("years") && years.length > 0) || (offers("order") && order.length > 0)

    // ---- the choices ----
    function kindOf(m) { return m.type || (m.kind === "show" ? "series" : "movie") }
    readonly property bool mixedKinds: offerKinds && items.some(m => kindOf(m) === "movie") && items.some(m => kindOf(m) === "series")
    readonly property var genres: {
        if (genreChoices !== null)
            return genreChoices
        const seen = {}
        for (const m of items)
            for (const g of (m.genres || []))
                seen[g] = true
        return Object.keys(seen).sort((a, b) => a.localeCompare(b))
    }
    readonly property int thisYear: new Date().getFullYear()
    readonly property var yearChoices: [
        { text: qsTr("Any Year"), value: "" },
        { text: String(thisYear), value: "y" + thisYear },
        { text: String(thisYear - 1), value: "y" + (thisYear - 1) },
        { text: qsTr("2020s"), value: "d2020" },
        { text: qsTr("2010s"), value: "d2010" },
        { text: qsTr("2000s"), value: "d2000" },
        { text: qsTr("1990s"), value: "d1990" },
        { text: qsTr("Before 1990"), value: "before1990" }
    ]
    readonly property var orderChoices: [
        { text: qsTr("As It Comes"), value: "" },
        { text: qsTr("Newest First"), value: "newest" },
        { text: qsTr("Oldest First"), value: "oldest" }
    ].concat(hasAdded ? [{ text: qsTr("Recently Added"), value: "added" }] : [])
     .concat([{ text: qsTr("Title"), value: "title" }])

    // what is chosen, in a few words ("Drama · 2010s · Newest First"), or "Filter"
    readonly property string genreShown: genre.length > 0 ? genre : requiredGenre
    readonly property string orderShown: { const o = orderChoices.find(c => c.value === orderHere && c.value.length > 0); return o ? o.text : "" }
    function words(all) {
        const parts = []
        if (kind.length > 0 && (all || offers("kind")))
            parts.push(kind === "series" ? qsTr("Series") : qsTr("Films"))
        if (genreShown.length > 0 && (all || offers("genre")))
            parts.push(genreShown)
        const y = yearChoices.find(c => c.value === yearsHere && c.value.length > 0)
        if (y && (all || offers("years")))
            parts.push(y.text)
        if (orderShown.length > 0 && (all || offers("order")))
            parts.push(orderShown)
        return parts
    }
    // what this menu has chosen ("Filter" when nothing)
    readonly property string label: { const w = words(false); return w.length > 0 ? w.join(" · ") : qsTr("Filter") }
    // everything chosen, wherever ("" when nothing)
    readonly property string fullLabel: words(true).join(" · ")

    // ---- what passes, in its order ----
    function yearOf(m) {
        const n = parseInt(String(m.year || "").substring(0, 4))
        return n > 0 ? n : 0
    }
    function whenOf(m) {
        if (m.released) {
            const t = Date.parse(m.released)
            if (!isNaN(t))
                return t
        }
        const y = yearOf(m)
        return y > 0 ? Date.UTC(y, 0, 1) : 0
    }
    function yearsPass(y) {
        if (yearsHere.length === 0)
            return true
        if (y === 0)
            return false
        if (years.startsWith("y"))
            return y === parseInt(years.substring(1))
        if (years.startsWith("d")) {
            const d = parseInt(years.substring(1))
            return y >= d && y < d + 10
        }
        return y < 1990
    }
    function apply(list) {
        let out = list.filter(m => (kind.length === 0 || kindOf(m) === kind)
                                   && (genreAsked || genre.length === 0 || (m.genres || []).indexOf(genre) >= 0)
                                   && yearsPass(yearOf(m)))
        if (orderHere === "newest" || orderHere === "oldest") {
            const sign = orderHere === "newest" ? -1 : 1
            // (without a date: last either way)
            out = out.map((m, i) => ({ m: m, i: i, t: whenOf(m) }))
                     .sort((a, b) => (a.t === 0) !== (b.t === 0) ? (a.t === 0 ? 1 : -1)
                                                                  : (a.t !== b.t ? sign * (a.t - b.t) : a.i - b.i))
                     .map(e => e.m)
        } else if (orderHere === "added") {
            out = out.slice().sort((a, b) => (b.added || 0) - (a.added || 0))
        } else if (orderHere === "title") {
            out = out.slice().sort((a, b) => String(a.name || a.title).localeCompare(String(b.name || b.title)))
        }
        return out
    }

    // ---- the menu ----
    GlassMenu.Header {
        visible: root.mixedKinds && root.offers("kind")
        text: qsTr("Show")
    }
    Repeater {
        model: root.mixedKinds && root.offers("kind") ? [{ text: qsTr("Films & Series"), value: "" }, { text: qsTr("Films"), value: "movie" },
                                  { text: qsTr("Series"), value: "series" }] : []
        delegate: GlassMenu.Entry {
            required property var modelData
            text: modelData.text
            checked: root.kind === modelData.value
            closeOnClick: false
            onClicked: root.kind = modelData.value
        }
    }
    GlassMenu.Separator { visible: root.mixedKinds && root.offers("kind") }
    GlassMenu.Header {
        visible: root.genres.length > 0 && root.offers("genre")
        text: qsTr("Genre")
    }
    GlassMenu.Entry {
        visible: root.genres.length > 0 && root.requiredGenre.length === 0 && root.offers("genre")
        text: qsTr("All Genres")
        checked: root.genre.length === 0
        closeOnClick: false
        onClicked: root.genre = ""
    }
    Repeater {
        model: root.offers("genre") ? root.genres : []
        delegate: GlassMenu.Entry {
            required property string modelData
            text: modelData
            checked: root.genreShown === modelData
            closeOnClick: false
            onClicked: root.genre = modelData
        }
    }
    GlassMenu.Separator { visible: root.genres.length > 0 && root.offers("genre") && root.offers("years") }
    GlassMenu.Header { visible: root.offers("years"); text: qsTr("Year") }
    Repeater {
        model: root.offers("years") ? root.yearChoices : []
        delegate: GlassMenu.Entry {
            required property var modelData
            text: modelData.text
            checked: root.years === modelData.value
            closeOnClick: false
            onClicked: root.years = modelData.value
        }
    }
    GlassMenu.Separator { visible: root.offers("order") && (root.offers("years") || root.offers("genre") || root.offers("kind")) }
    GlassMenu.Header { visible: root.offers("order"); text: qsTr("Order") }
    Repeater {
        model: root.offers("order") ? root.orderChoices : []
        delegate: GlassMenu.Entry {
            required property var modelData
            text: modelData.text
            checked: root.order === modelData.value
            closeOnClick: false
            onClicked: root.order = modelData.value
        }
    }
    GlassMenu.Separator { visible: root.activeHere }
    GlassMenu.Entry {
        visible: root.activeHere
        text: qsTr("Clear Filters")
        onClicked: root.clearOffered()
    }
}
