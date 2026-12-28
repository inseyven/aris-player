// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a menu to pick one of many (Discover's add-ons when they are more
// than ten, its genres): the first entry always "All", then the others; with
// a field to look for one by name when the list is long. With `multi`, some
// at once (Read's genres): each entry checked on or off, the menu stays open.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

GlassMenu {
    id: root
    // [{ key, text }]; the "All" entry is the menu's own (key "")
    property var items: []
    property string allText: qsTr("All")
    property string current: ""
    // several at once: the ones checked ([] all), told by `toggled`
    property bool multi: false
    property var chosen: []
    // (as many as it takes; more: the last one checked goes in place of the first)
    property int limit: 0
    signal changed(var keys)
    // one can write one that is not in the list: offered as it is typed
    property bool custom: false
    readonly property string typed: field.text.trim().substring(0, 60)
    readonly property bool writes: custom && typed.length > 0 && !rows.some(i => i.text.toLowerCase() === typed.toLowerCase())
    // genres: the main ones, each with its subgenres under it (isekai under
    // fantasy, mecha under science fiction…), as far as they are known here;
    // one not known stands as a main one
    property bool genreGroups: false
    readonly property var parentOf: ({
        "martial arts": "action", "wuxia": "action", "superhero": "action", "superheroes": "action", "military": "action",
        "samurai": "action", "war": "action", "gun action": "action",
        "survival": "adventure", "western": "adventure",
        "anime": "animation", "cartoon": "animation",
        "parody": "comedy", "gag": "comedy", "gag humor": "comedy", "sitcom": "comedy", "stand-up": "comedy", "romantic comedy": "comedy",
        "heist": "crime", "detective": "crime", "police": "crime", "gangster": "crime", "true crime": "crime",
        "biography": "documentary", "nature": "documentary",
        "slice of life": "drama", "tragedy": "drama", "melodrama": "drama", "medical": "drama", "school life": "drama",
        "coming of age": "drama", "psychological": "drama", "philosophical": "drama", "historical": "drama", "history": "drama",
        "isekai": "fantasy", "magic": "fantasy", "magical girls": "fantasy", "supernatural": "fantasy", "mythology": "fantasy",
        "reincarnation": "fantasy", "vampires": "fantasy", "demons": "fantasy", "monster girls": "fantasy", "fairy tale": "fantasy",
        "zombies": "horror", "gore": "horror", "ghosts": "horror", "monsters": "horror", "survival horror": "horror",
        "suspense": "mystery",
        "boys' love": "romance", "girls' love": "romance", "boys love": "romance", "girls love": "romance", "shoujo ai": "romance",
        "shounen ai": "romance", "yaoi": "romance", "yuri": "romance", "harem": "romance", "reverse harem": "romance",
        "mecha": "sci-fi", "cyberpunk": "sci-fi", "space": "sci-fi", "time travel": "sci-fi", "aliens": "sci-fi",
        "post-apocalyptic": "sci-fi", "virtual reality": "sci-fi",
        "musical": "music"
    })
    // ("Science Fiction", "Sci-Fi & Fantasy": one name for the main one)
    function mainKey(g) {
        const k = String(g).toLowerCase().trim()
        if (k === "science fiction" || k === "sci-fi" || k === "scifi" || k === "sci fi") return "sci-fi"
        return k
    }
    // (the field shows from this many on)
    property int searchFrom: 10
    readonly property bool searchable: custom || items.length > searchFrom
    signal picked(string key)

    themed: true
    width: Theme.dp(280)
    // the rows: [{ key, text, sub, under }]
    readonly property var rows: written.concat(listed)
    // (those written before, still chosen: first)
    readonly property var written: (multi ? chosen : [current]).filter(k => k && !items.some(i => i.key === k)).map(k => ({ key: k, text: k, sub: false, under: "" }))
    readonly property var listed: {
        if (!genreGroups)
            return items
        const byKey = {}
        for (const i of items)
            byKey[mainKey(i.key)] = i
        const mains = [], subsOf = {}
        for (const i of items) {
            const p = parentOf[mainKey(i.key)]
            if (p && byKey[p]) {
                (subsOf[p] = subsOf[p] || []).push(i)
            } else {
                mains.push(i)
            }
        }
        const out = []
        for (const m of mains.sort((a, b) => a.text.localeCompare(b.text))) {
            out.push({ key: m.key, text: m.text, sub: false, under: "" })
            for (const s of (subsOf[mainKey(m.key)] || []).sort((a, b) => a.text.localeCompare(b.text)))
                out.push({ key: s.key, text: s.text, sub: true, under: m.text })
        }
        return out
    }
    readonly property var shown: {
        const q = field.text.trim().toLowerCase()
        return q ? rows.filter(i => i.text.toLowerCase().indexOf(q) >= 0 || (i.under || "").toLowerCase().indexOf(q) >= 0) : rows
    }
    onOpened: {
        field.text = ""
        if (searchable)
            field.forceActiveFocus()
    }
    function choose(key) {
        if (multi) {
            if (key === "") {
                changed([])
                return
            }
            let keys = chosen.indexOf(key) >= 0 ? chosen.filter(k => k !== key) : chosen.concat([key])
            if (limit > 0 && keys.length > limit)
                keys = keys.slice(keys.length - limit)
            changed(keys)
            return
        }
        picked(key)
        close()
    }

    // look for one
    Rectangle {
        visible: root.searchable
        Layout.fillWidth: true
        Layout.bottomMargin: Theme.dp(4)
        implicitHeight: Theme.dp(38)
        radius: height / 2
        color: Theme.alpha(Theme.ink, 0.06)
        border.width: field.activeFocus ? Theme.dp(1.5) : 0
        border.color: Theme.alpha(Theme.ink, 0.3)
        IconLabel {
            id: lens
            x: Theme.dp(12)
            anchors.verticalCenter: parent.verticalCenter
            text: Icons.search
            font.pixelSize: Theme.dp(14)
            color: Theme.inkSoft
        }
        TextInput {
            id: field
            anchors.left: lens.right
            anchors.leftMargin: Theme.dp(8)
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(12)
            anchors.verticalCenter: parent.verticalCenter
            clip: true
            font.family: Theme.fontFamily
            font.pixelSize: Theme.dp(14)
            color: Theme.ink
            selectByMouse: true
            Accessible.role: Accessible.EditableText
            Accessible.name: qsTr("Search")
            // (Enter: the first found)
            // (or, where one can write one's own, what is written, unless one begins so)
            onAccepted: {
                const q = root.typed.toLowerCase()
                const found = root.custom ? root.shown.find(i => q && i.text.toLowerCase().startsWith(q)) : root.shown[0]
                if (found)
                    root.choose(found.key)
                else if (root.writes)
                    root.choose(root.typed)
                else
                    return
                if (root.custom)
                    text = ""
            }
            Keys.onEscapePressed: root.close()
            Label {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: field.text.length === 0
                text: !root.custom ? qsTr("Search") : root.items.length > 0 ? qsTr("Search, or write your own") : qsTr("Write one…")
                elide: Text.ElideRight
                color: Theme.inkSoft
                font.pixelSize: Theme.dp(14)
            }
        }
    }
    GlassMenu.Entry {
        visible: root.writes
        text: qsTr("Add “%1”").arg(root.typed)
        closeOnClick: false
        onClicked: { root.choose(root.typed); field.text = "" }
    }
    GlassMenu.Entry {
        text: root.allText
        checked: root.multi ? root.chosen.length === 0 : root.current === ""
        closeOnClick: false
        onClicked: root.choose("")
    }
    GlassMenu.Separator { visible: root.rows.length > 0 }
    // (a long list scrolls inside the menu)
    ListView {
        id: list
        Layout.fillWidth: true
        // (as many as the window holds, the rest by scrolling)
        Layout.preferredHeight: Math.min(contentHeight, Math.max(Theme.dp(34) * 6, root.maxHeight - Theme.dp(140)), Theme.dp(34) * 16)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: root.shown
        delegate: GlassMenu.Entry {
            required property var modelData
            width: list.width
            text: modelData.text
            // (a subgenre under its main one; found by a search, its main one beside it)
            leftPadding: modelData.sub && !field.text ? Theme.dp(30) : Theme.dp(12)
            trailingText: modelData.sub && field.text ? modelData.under : ""
            checked: root.multi ? root.chosen.indexOf(modelData.key) >= 0 : root.current === modelData.key
            closeOnClick: false
            onClicked: root.choose(modelData.key)
        }
    }
    Label {
        visible: root.searchable && !root.custom && root.shown.length === 0
        Layout.fillWidth: true
        Layout.margins: Theme.dp(10)
        text: qsTr("Nothing found for “%1”.").arg(field.text.trim())
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(13)
        color: Theme.inkSoft
    }
}
