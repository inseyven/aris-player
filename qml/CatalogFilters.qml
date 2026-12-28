// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: what an add-on's catalog says it can be asked for besides its genres —
// its orders (`sort`) and filters of its own — with their menus, and what is
// chosen of them. The page draws a chip for each of `menus`, opens them with
// popup(), and asks for the catalog with extra() when `changed` says so.
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root
    // an entry of Addons.catalogs, or null
    property var catalog: null
    // the genre too, among them (a catalog where one can write one's own)
    property bool withGenre: false
    // chosen: "" / {} as the add-on has it
    property string sort: ""
    property var picks: ({})
    signal changed()

    readonly property var sorts: (catalog && catalog.sorts) || []
    readonly property var filters: (withGenre && catalog ? [{ name: "genre", title: qsTr("Genre"), custom: !!catalog.genreCustom, limit: catalog.genreLimit || 1,
                                                              options: (catalog.genres || []).map(g => ({ value: g, title: g })) }] : [])
                                   .concat((catalog && catalog.filters) || [])
                                   .concat(catalog && catalog.years ? [{ name: "year", title: qsTr("Year"), custom: false, limit: 1, options: yearOptions }] : [])
    // this decade a year at a time, the others whole
    readonly property var yearOptions: {
        const out = [], now = new Date().getFullYear(), decade = now - now % 10
        for (let y = now; y >= decade; --y)
            out.push({ value: String(y), title: String(y) })
        for (let d = decade - 10; d >= 1950; d -= 10)
            out.push({ value: d + "-" + (d + 9), title: qsTr("%1s").arg(d) })
        out.push({ value: "-1949", title: qsTr("Before %1").arg(1950) })
        return out
    }
    readonly property bool active: sort !== "" || Object.keys(picks).length > 0
    readonly property string sortText: {
        const o = sorts.find(s => s.value === (sort || (catalog ? catalog.sortDefault : "")))
        return o ? o.title : ""
    }
    function chosen(name) { return picks[name] || [] }
    function titleOf(f, value) { const o = f.options.find(x => x.value === value); return o ? o.title : value }
    // [{ text, on }]: the order first, then the filters
    readonly property var menus: (sorts.length > 0 ? [{ text: sortText || qsTr("Order"), on: false, filter: -1 }] : [])
        .concat(filters.map((f, i) => {
            const c = chosen(f.name)
            return { text: c.length === 0 ? f.title : c.length < 3 ? c.map(v => titleOf(f, v)).join(", ") : f.title + " · " + c.length, on: c.length > 0, filter: i }
        }))
    function popup(i, chip) {
        const m = menus[i]
        if (m.filter < 0) {
            sortMenu.popupAt(chip, 0, chip.height + Theme.dp(6))
            return
        }
        filterMenu.at = m.filter
        filterMenu.popupAt(chip, 0, chip.height + Theme.dp(6))
    }
    // added to what the page asks with
    function extra(into) {
        const out = into || {}
        if (sort !== "")
            out.sort = sort
        for (const f of filters) {
            const c = chosen(f.name)
            if (c.length > 0)
                out[f.name] = f.limit > 1 ? c : c[0]
        }
        return out
    }
    // (another catalog: said by the page, which asks by itself)
    property bool _quiet: false
    function reset() {
        _quiet = true
        sort = ""
        picks = {}
        _quiet = false
    }
    onSortChanged: if (!_quiet) changed()
    onPicksChanged: if (!_quiet) changed()
    function pick(name, values) {
        const p = Object.assign({}, picks)
        if (values.length > 0)
            p[name] = values
        else
            delete p[name]
        picks = p
    }

    GlassMenu {
        id: sortMenu
        parent: T.Overlay.overlay
        themed: true
        width: Theme.dp(230)
        Repeater {
            model: root.sorts
            delegate: GlassMenu.Entry {
                required property var modelData
                text: modelData.title
                checked: modelData.value === (root.sort || root.catalog.sortDefault)
                // (its first order is what comes unasked)
                onClicked: root.sort = modelData.value === root.catalog.sortDefault ? "" : modelData.value
            }
        }
    }
    PickerMenu {
        id: filterMenu
        parent: T.Overlay.overlay
        property int at: 0
        readonly property var filter: root.filters[at] || ({ name: "", options: [], limit: 1, custom: false })
        multi: filter.limit > 1
        limit: filter.limit
        custom: !!filter.custom
        genreGroups: filter.name === "genre"
        chosen: root.chosen(filter.name)
        current: root.chosen(filter.name)[0] || ""
        items: filter.options.map(o => ({ key: o.value, text: o.title }))
        onPicked: (key) => root.pick(filter.name, key ? [key] : [])
        onChanged: (keys) => root.pick(filter.name, keys)
    }
}
