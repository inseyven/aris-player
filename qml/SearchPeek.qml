// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: under the search above the sheet, while typing — a couple of
// results (yours, an add-on's, the music), and Enter for all of them on the
// sheet. A link typed or pasted: open it (an add-on's: add it).
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root
    // what is typed (the field keeps the keys: this never takes them)
    property string query: ""
    signal navigateRequested(string page)
    signal allRequested()
    signal linkRequested(string link)
    signal listRequested(string link)
    // a work's page on a website: with the add-on that knows it
    signal addonLinkRequested(string link, string addonUrl)
    // a list of YouTube's: it can be kept as a playlist
    readonly property bool isList: isLink && Hosts.listAddress(q).length > 0

    // (an item over the sheet, under the band's search: never the keys)
    property bool opened: false
    function open() { opened = true }
    function close() { opened = false }
    readonly property real padding: Theme.dp(8)
    implicitWidth: Theme.dp(440)
    height: list.implicitHeight + 2 * padding
    visible: opacity > 0.01
    opacity: opened ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutQuad } }
    transform: Translate { y: root.opened ? 0 : -Theme.dp(6); Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } } }
    // (presses on it stay on it)
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }

    Item {
        anchors.fill: parent
        PaperNote {
            id: face
            readonly property real radius: Theme.dp(18)
            anchors.fill: parent
            cornerRadius: radius
            printColor: Theme.sections.discover.deep
        }
    }

    readonly property string q: query.trim()
    // (the ink on Discover's sky, light or dark)
    readonly property color ink: Theme.dark ? Theme.sections.discover.deep : Theme.sections.discover.onFill
    readonly property bool isLink: /^(https?:\/\/|magnet:\?)\S+$/i.test(q)
    readonly property bool isAddon: /^[a-z][a-z0-9+.-]*:\/\/\S+\/manifest\.json(\?\S*)?$/i.test(q)

    // the add-ons: asked a moment after the typing stops
    property var addonGroups: []
    property int addonRequest: 0
    onQChanged: { addonGroups = []; current = -1; addonTimer.restart() }
    Timer {
        id: addonTimer
        interval: 320
        onTriggered: if (Addons.canSearch && root.q.length > 1 && !root.isLink) root.addonRequest = Addons.search(root.q)
    }
    Connections {
        target: Addons
        function onSearchReady(r, groups, done) {
            if (r === root.addonRequest)
                root.addonGroups = groups
        }
    }

    // a few, one of each kind first: {title, subtitle, image, poster, round, glyph, page, run}
    readonly property var results: {
        const q = root.q
        if (q.length === 0 || root.isLink)
            return []
        Library.revision; Library.playlistRevision; Details.revision
        const firsts = [], rest = []
        // what you are watching, from the add-ons (once each)
        const words = q.toLowerCase().split(/\s+/).filter(w => w.length > 0)
        const seen = {}
        for (const p of Addons.continueWatching) {
            const name = String(p.name || "")
            if (seen[p.metaId] || !words.every(w => name.toLowerCase().indexOf(w) >= 0))
                continue
            seen[p.metaId] = true
            ;(Object.keys(seen).length === 1 ? firsts : rest).push({
                title: name, subtitle: qsTr("Continue watching") + (p.season > 0 ? " · " + qsTr("S%1 · E%2").arg(p.season).arg(p.episode) : ""),
                image: p.poster || "", poster: true, glyph: p.type === "series" ? Icons.tv : Icons.topbar_video,
                page: "addon|" + p.type + "|" + p.metaId + "|" + (p.addonUrl || "") })
        }
        // someone of the casts known (first: the reason a name was typed)
        const people = Details.peopleMatching(q)
        if (people.length > 0) {
            const p = people[0]
            firsts.unshift({ title: p.name, subtitle: (p.job === "director" ? qsTr("Director") : qsTr("Actor")) + " · " + qsTr("%n of theirs", "", p.count),
                          image: p.picture || "", round: true, glyph: Icons.artist, page: "person|" + p.name })
        }
        const films = Details.findInLibrary(q)
        films.forEach((f, i) => {
            const show = f.item.kind === "show"
            ;(i === 0 ? firsts : rest).push({ title: f.item.title, subtitle: (show ? qsTr("Show") : qsTr("Film")) + " · " + qsTr("Yours"),
                        image: f.poster || Theme.thumbnail(f.item.url), poster: !!f.poster, glyph: show ? Icons.tv : Icons.topbar_video,
                        page: show ? "show|" + f.item.show : "film|" + f.item.url })
        })
        let n = 0
        for (const g of root.addonGroups)
            for (const it of g.items.slice(0, 2)) {
                ;(n++ === 0 ? firsts : rest).push({ title: it.name, subtitle: (Addons.reading(it.type) ? qsTr("Read") : it.type === "series" ? qsTr("Series") : qsTr("Film")) + " · " + g.addon,
                            image: it.poster || "", poster: true, glyph: it.type === "series" ? Icons.tv : Icons.topbar_video,
                            page: "addon|" + it.type + "|" + it.id + "|" + it.addonUrl })
            }
        const lib = Library.search(q)
        const music = []
        for (const a of (lib.artists || []).slice(0, 2))
            music.push({ title: a.name, subtitle: qsTr("Artist"), image: Theme.thumbnail(a.cover || ""), round: true, glyph: Icons.artist, page: "artist|" + a.name })
        for (const a of (lib.albums || []).slice(0, 2))
            music.push({ title: a.title, subtitle: qsTr("Album") + " · " + a.artist, image: Theme.thumbnail(a.cover || ""), glyph: Icons.album_cover, page: "album|" + a.key })
        for (const s of (lib.songs || []).slice(0, 2))
            music.push({ title: s.title, subtitle: qsTr("Song") + " · " + s.artist, image: Theme.thumbnail(s.url), glyph: Icons.topbar_music, run: () => Player.openUrl(s.url) })
        if (music.length > 0)
            firsts.push(music.shift())
        return firsts.concat(rest, music).slice(0, 3)
    }
    // the rows: the results, then the way to all of them (a link: open it)
    readonly property var rows: {
        const known = root.isLink && !root.isAddon ? Addons.linkAddons(root.q) : []
        if (known.length > 0)
            return known.map(a => ({ kind: "with", addonUrl: a.url, name: a.name })).concat([{ kind: "link" }])
        if (root.isLink)
            return root.isList ? (/[?&]v=|youtu\.be\//.test(root.q) ? [{ kind: "link" }, { kind: "list" }] : [{ kind: "list" }, { kind: "link" }]) : [{ kind: "link" }]
        return results.map(r => Object.assign({ kind: "item" }, r)).concat([{ kind: "all" }])
    }
    property int current: -1
    function move(step) {
        const n = rows.length
        if (n === 0)
            return
        current = current < 0 ? (step > 0 ? 0 : n - 1) : (current + step + n) % n
    }
    // Enter: the row chosen, or all of them
    function activate() {
        const r = current >= 0 ? rows[current] : null
        if (!r || r.kind === "all") {
            if (root.isLink && root.rows[0].kind === "with")
                root.addonLinkRequested(root.q, root.rows[0].addonUrl)
            else if (root.isLink && root.rows[0].kind === "list")
                root.listRequested(root.q)
            else if (root.isLink)
                root.linkRequested(root.q)
            else
                root.allRequested()
        } else if (r.kind === "with") {
            root.addonLinkRequested(root.q, r.addonUrl)
        } else if (r.kind === "list") {
            root.listRequested(root.q)
        } else if (r.kind === "link") {
            root.linkRequested(root.q)
        } else if (r.run) {
            r.run()
        } else {
            root.navigateRequested(r.page)
        }
    }

    ColumnLayout {
        id: list
        x: root.padding
        y: root.padding
        width: root.width - 2 * root.padding
        spacing: Theme.dp(2)
        Repeater {
            model: root.rows
            delegate: T.AbstractButton {
                id: row
                required property var modelData
                required property int index
                readonly property bool on: root.current === index || hovered
                Layout.fillWidth: true
                implicitHeight: modelData.kind === "item" ? Theme.dp(52) : Theme.dp(40)
                hoverEnabled: true
                focusPolicy: Qt.NoFocus
                Accessible.name: label.text
                onClicked: { root.current = index; root.activate() }
                background: SoftRect {
                    radius: Theme.dp(12)
                    color: row.modelData.kind !== "item" ? Theme.alpha(Theme.sections.discover.fill, row.on ? 0.55 : 0.32)
                                                       : row.on ? Theme.alpha(Theme.ink, 0.07) : "transparent"
                }
                // the line between the results and the way to all of them
                Rectangle {
                    visible: row.modelData.kind === "all" && row.index > 0
                    x: Theme.dp(6)
                    y: -Theme.dp(4)
                    width: row.width - Theme.dp(12)
                    height: 1
                    color: Theme.alpha(Theme.ink, 0.08)
                }
                contentItem: RowLayout {
                    spacing: Theme.dp(12)
                    Item {
                        visible: row.modelData.kind === "item"
                        Layout.preferredWidth: Theme.dp(36)
                        Layout.preferredHeight: Theme.dp(40)
                        Layout.leftMargin: Theme.dp(4)
                        Rectangle {
                            anchors.centerIn: parent
                            width: row.modelData.poster ? Theme.dp(28) : Theme.dp(36)
                            height: row.modelData.poster ? Theme.dp(40) : Theme.dp(36)
                            radius: row.modelData.round ? width / 2 : Theme.dp(7)
                            color: Theme.alpha(Theme.ink, 0.07)
                            IconLabel {
                                anchors.centerIn: parent
                                visible: thumb.status !== Image.Ready
                                text: row.modelData.glyph || Icons.search
                                font.pixelSize: Theme.dp(15)
                                color: Theme.inkSoft
                            }
                            RoundedImage {
                                id: thumb
                                anchors.fill: parent
                                radius: parent.radius
                                source: row.modelData.image || ""
                                fillMode: Image.PreserveAspectCrop
                                visible: status === Image.Ready
                            }
                        }
                    }
                    IconLabel {
                        visible: row.modelData.kind !== "item"
                        Layout.leftMargin: Theme.dp(10)
                        text: row.modelData.kind === "with" ? Icons.bookmark : row.modelData.kind === "list" ? Icons.playlist : row.modelData.kind === "link" ? Icons.stream : Icons.search
                        font.pixelSize: Theme.dp(15)
                        color: root.ink
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Label {
                            id: label
                            Layout.fillWidth: true
                            text: row.modelData.kind === "all" ? qsTr("See all the results for “%1”").arg(root.q)
                                  : row.modelData.kind === "with" ? qsTr("Open it with %1").arg(row.modelData.name)
                                  : row.modelData.kind === "list" ? qsTr("Make a playlist of it")
                                  : row.modelData.kind === "link" ? (root.isAddon ? qsTr("Add this add-on") : qsTr("Open this link"))
                                  : row.modelData.title
                            font.pixelSize: Theme.dp(13.5)
                            font.weight: row.modelData.kind === "item" ? Font.Bold : Font.ExtraBold
                            color: row.modelData.kind === "item" ? Theme.ink : root.ink
                            elide: Text.ElideRight
                        }
                        Label {
                            visible: row.modelData.kind === "item" && (row.modelData.subtitle || "").length > 0
                            Layout.fillWidth: true
                            text: row.modelData.subtitle || ""
                            font.pixelSize: Theme.dp(12)
                            color: Theme.inkSoft
                            elide: Text.ElideRight
                        }
                    }
                    // Enter
                    SoftRect {
                        visible: row.modelData.kind !== "item" && (!root.isLink || row.index === 0)
                        Layout.rightMargin: Theme.dp(8)
                        implicitWidth: keyLabel.implicitWidth + Theme.dp(12)
                        implicitHeight: Theme.dp(20)
                        radius: Theme.dp(6)
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.alpha(root.ink, 0.4)
                        Label {
                            id: keyLabel
                            anchors.centerIn: parent
                            text: qsTr("Enter")
                            font.pixelSize: Theme.dp(10.5)
                            font.weight: Font.Bold
                            color: root.ink
                        }
                    }
                }
            }
        }
    }
}
