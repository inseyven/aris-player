// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// How a page of local videos is laid out: in what order, and in which groups
// (Clips; the films and shows of the library). The page passes its items
// through arrange() and gives the grid groupName as its groupOf.
import QtQuick
import VISIV.Core

GlassMenu {
    id: root
    themed: true
    width: Theme.dp(240)

    // [{ value, text }]; "" in groups is "None"
    property var sorts: []
    property var groups: []
    property string sort: ""
    property string group: ""
    signal sortPicked(string value)
    signal groupPicked(string value)

    readonly property string label: {
        const g = groups.find(o => o.value === group && o.value.length > 0)
        if (sorts.length === 0)
            return g ? qsTr("By %1").arg(g.text.toLowerCase()) : qsTr("Groups")
        const s = sorts.find(o => o.value === sort)
        return [s ? s.text : qsTr("Order"), g ? qsTr("by %1").arg(g.text.toLowerCase()) : ""].filter(t => t).join(" · ")
    }

    // ---- the order and the groups ----
    function folderOf(m) {
        const p = String(m.path || "")
        const i = Math.max(p.lastIndexOf("/"), p.lastIndexOf("\\"))
        return i > 0 ? p.substring(0, i) : ""
    }
    function folderName(dir) {
        const i = Math.max(dir.lastIndexOf("/"), dir.lastIndexOf("\\"))
        return i >= 0 ? dir.substring(i + 1) : dir
    }
    function monthKey(m) {
        const d = new Date(m.added || 0)
        return m.added > 0 ? d.getFullYear() * 100 + d.getMonth() : 0
    }
    // "Mar 2025": when it was added (the scroll bar's words)
    function monthLabel(m) {
        if (!(m.added > 0))
            return ""
        const d = new Date(m.added)
        return Qt.locale().monthName(d.getMonth(), Locale.ShortFormat) + " " + d.getFullYear()
    }
    function yearAdded(m) { return m.added > 0 ? String(new Date(m.added).getFullYear()) : "" }
    readonly property var lengthNames: [qsTr("Under 30 seconds"), qsTr("Under 2 minutes"), qsTr("2 to 10 minutes"),
                                        qsTr("10 to 40 minutes"), qsTr("Over 40 minutes")]
    function lengthBand(m) {
        const d = m.duration || 0
        return d < 30 ? 0 : d < 120 ? 1 : d < 600 ? 2 : d < 2400 ? 3 : 4
    }
    // (a group's place: an order of its own, before the items' order)
    function groupKey(m) {
        switch (group) {
        case "folder": return folderOf(m).toLowerCase()
        case "month": return -monthKey(m)
        case "length": return lengthBand(m)
        case "kind": return m.kind === "show" ? 1 : 0
        case "year": return -(m.year || 0)
        }
        return 0
    }
    // what a group is called (the grid's groupOf)
    function groupName(m) {
        switch (group) {
        case "folder": { const f = folderOf(m); return f.length > 0 ? folderName(f) : qsTr("Series") }
        case "month": return m.added > 0 ? Qt.locale().standaloneMonthName(new Date(m.added).getMonth()) + " " + new Date(m.added).getFullYear()
                                         : qsTr("Unknown date")
        case "length": return lengthNames[lengthBand(m)]
        case "kind": return m.kind === "show" ? qsTr("Shows") : qsTr("Movies")
        case "year": return m.year > 0 ? String(m.year) : qsTr("Unknown year")
        }
        return ""
    }
    function compareItems(a, b) {
        switch (sort) {
        case "added": return (b.added || 0) - (a.added || 0)
        case "oldest": return (a.added || 0) - (b.added || 0)
        case "longest": return (b.duration || 0) - (a.duration || 0)
        case "shortest": return (a.duration || 0) - (b.duration || 0)
        }
        return String(a.title || "").localeCompare(String(b.title || ""), undefined, { numeric: true, sensitivity: "base" })
    }
    // only into groups, keeping the order the items came in (the page's own)
    function groupOnly(items) {
        if (group.length === 0)
            return items || []
        const list = (items || []).map((m, i) => ({ m: m, i: i, k: groupKey(m) }))
        list.sort((a, b) => a.k < b.k ? -1 : a.k > b.k ? 1 : a.i - b.i)
        return list.map(o => o.m)
    }
    function arrange(items) {
        const list = (items || []).slice()
        const grouping = group.length > 0
        list.sort((a, b) => {
            if (grouping) {
                const ka = groupKey(a), kb = groupKey(b)
                if (ka < kb) return -1
                if (ka > kb) return 1
            }
            return compareItems(a, b)
        })
        return list
    }

    GlassMenu.Header { visible: root.sorts.length > 0; text: qsTr("Order") }
    Repeater {
        model: root.sorts
        delegate: GlassMenu.Entry {
            required property var modelData
            text: modelData.text
            checked: root.sort === modelData.value
            onClicked: root.sortPicked(modelData.value)
        }
    }
    GlassMenu.Separator { visible: root.sorts.length > 0 && root.groups.length > 0 }
    GlassMenu.Header { visible: root.groups.length > 0; text: qsTr("Groups") }
    Repeater {
        model: root.groups
        delegate: GlassMenu.Entry {
            required property var modelData
            text: modelData.text
            checked: root.group === modelData.value
            onClicked: root.groupPicked(modelData.value)
        }
    }
}
