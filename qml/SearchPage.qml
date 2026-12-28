// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// results across the library for the sidebar search
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    property string query
    property real bottomInset: 0
    signal navigateTo(string page)

    readonly property var results: { Library.revision; Library.playlistRevision; return Library.search(query) }
    // your films and shows, found by their names or (from the web) their people and genres
    readonly property var films: { Library.revision; Details.revision; return Details.findInLibrary(query) }
    // the people of the casts known whose name it is: [{name, picture, job, count}]
    readonly property var people: { Library.revision; Details.revision; return Details.peopleMatching(query) }
    function jobWord(p) { return p.job === "director" ? qsTr("Director") : qsTr("Actor") }
    readonly property var filmUrls: films.filter(f => f.item.kind !== "show").map(f => f.item.url)
    // what played that is not in the library (streams, add-ons)
    readonly property var played: {
        Library.historyRevision
        const words = query.toLowerCase().split(/\s+/).filter(w => w.length > 0)
        if (words.length === 0) return []
        return Library.recents().filter(r => r.kind === "stream"
                                        && words.every(w => (r.title || "").toLowerCase().indexOf(w) >= 0)).slice(0, 8)
    }
    // what you are watching from the add-ons, by its name (once each)
    readonly property var watching: {
        const words = query.toLowerCase().split(/\s+/).filter(w => w.length > 0)
        if (words.length === 0) return []
        const seen = {}, out = []
        for (const p of Addons.continueWatching) {
            const name = String(p.name || "").toLowerCase()
            if (seen[p.metaId] || !words.every(w => name.indexOf(w) >= 0))
                continue
            seen[p.metaId] = true
            out.push(p)
        }
        return out
    }
    readonly property bool emptyHere: !results.songs ? watching.length + people.length === 0 : (people.length + watching.length + results.songs.length + results.videos.length + results.albums.length
                                                        + results.artists.length + results.playlists.length
                                                        + films.length + played.length === 0)

    // the best match, first and larger: a name said whole beats one begun
    readonly property var topResult: {
        const q = query.trim().toLowerCase()
        if (!q || !results.songs)
            return null
        const all = []
        Details.revision
        for (const a of (results.artists || []).slice(0, 3))
            all.push({ name: a.name, kind: qsTr("Artist"), round: true,
                       image: (a.name.toLowerCase() === q ? Details.artist(a.name).image : "") || Theme.thumbnail(a.cover || ""),
                       page: "artist|" + a.name, play: () => Player.open(Library.artist(a.name).songs.map(s => s.url)) })
        for (const p of people.slice(0, 2))
            all.push({ name: p.name, kind: jobWord(p) + " · " + qsTr("%n of theirs", "", p.count), round: true,
                       image: p.picture || "", page: "person|" + p.name })
        for (const f of films.slice(0, 3)) {
            const show = f.item.kind === "show"
            all.push({ name: f.item.title, kind: show ? qsTr("Show") : qsTr("Film"), image: f.poster || Theme.thumbnail(f.item.url),
                       poster: !!f.poster, page: show ? "show|" + f.item.show : "film|" + f.item.url,
                       play: show ? null : () => Player.openUrl(f.item.url), why: f.why })
        }
        for (const p of watching.slice(0, 2))
            all.push({ name: p.name, kind: qsTr("Continue watching") + (p.season > 0 ? " · " + qsTr("S%1 · E%2").arg(p.season).arg(p.episode) : ""),
                       image: p.poster, poster: true, page: "addon|" + p.type + "|" + p.metaId + "|" + (p.addonUrl || "") })
        for (const a of (results.albums || []).slice(0, 3))
            all.push({ name: a.title, kind: qsTr("Album") + " · " + a.artist, image: Theme.thumbnail(a.cover || ""),
                       page: "album|" + a.key, play: () => Player.open(Library.album(a.key).songs.map(s => s.url)) })
        for (const g of addonGroups)
            for (const it of g.items.slice(0, 2))
                all.push({ name: it.name, kind: typeName(it.type).replace(/s$/, "") + " · " + g.addon, image: it.poster, poster: true,
                           page: "addon|" + it.type + "|" + it.id + "|" + it.addonUrl })
        for (const s of (results.songs || []).slice(0, 2))
            all.push({ name: s.title, kind: qsTr("Song") + " · " + s.artist, image: Theme.thumbnail(s.url), play: () => Player.openUrl(s.url) })
        let best = null, bestScore = 0
        for (const c of all) {
            const n = (c.name || "").toLowerCase()
            const score = n === q ? 3 : (n.startsWith(q) ? 2 : (c.why ? 0.5 : 1))
            if (score > bestScore) { best = c; bestScore = score }
        }
        return best
    }
    readonly property bool empty: emptyHere && works.length === 0 && addonGroups.length === 0 && !addonSearching

    // the add-ons that search: asked a moment after the typing stops
    property var addonGroups: []
    property bool addonSearching: false
    property int addonRequest: 0
    // (only some of it — to watch, to listen to, to read, people)
    property string scope: "all"
    readonly property var works: {
        const words = query.toLowerCase().split(/\s+/).filter(w => w.length > 0)
        if (words.length === 0)
            return []
        const hidden = Reader.showNsfw ? [] : Reader.nsfwKeys
        return Reader.shelf.filter(w => hidden.indexOf(w.key) < 0 && words.every(x => String(w.name || "").toLowerCase().indexOf(x) >= 0))
    }
    readonly property var scopes: {
        const out = ["all"]
        if (films.length + watching.length + played.length + addonGroups.length + (results.videos || []).length > 0) out.push("watch")
        if ((results.songs || []).length + (results.albums || []).length + (results.artists || []).length + (results.playlists || []).length > 0) out.push("listen")
        if (works.length > 0) out.push("read")
        if (people.length > 0) out.push("people")
        return out
    }
    onScopesChanged: if (scopes.indexOf(scope) < 0) scope = "all"
    function sees(k) { return scope === "all" || scope === k }
    onQueryChanged: { addonGroups = []; addonSearching = Addons.canSearch && query.trim().length > 1; addonTimer.restart() }
    Timer {
        id: addonTimer
        interval: 380
        onTriggered: {
            if (Addons.canSearch && root.query.trim().length > 1)
                root.addonRequest = Addons.search(root.query)
        }
    }
    Connections {
        target: Addons
        function onSearchReady(r, groups, done) {
            if (r !== root.addonRequest)
                return
            root.addonGroups = groups
            root.addonSearching = !done
        }
    }
    function typeName(type) {
        return ({ movie: qsTr("Films"), series: qsTr("Series"), channel: qsTr("Channels"), tv: qsTr("TV"),
                  anime: qsTr("Anime"), other: qsTr("Other") })[type]
               || (type ? type.charAt(0).toUpperCase() + type.slice(1) : "")
    }

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentHeight: column.implicitHeight + bottomInset + Theme.dp(40)

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        y: 0
        width: root.width - 2 * Theme.pageMargin
        spacing: Theme.dp(16)

        // (what was asked and, beside it, what of it to see)
        Flow {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(26)
            spacing: Theme.dp(6)
            Label {
                rightPadding: Theme.dp(14)
                height: Theme.dp(36)
                verticalAlignment: Text.AlignVCenter
                width: Math.min(implicitWidth, column.width)
                text: qsTr("“%1”").arg(root.query)
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(32)
                font.letterSpacing: -0.025 * Theme.dp(32)
                color: Theme.ink
                elide: Text.ElideRight
                Accessible.role: Accessible.Heading
            }
            Repeater {
                model: [{ k: "all", t: qsTr("All") }, { k: "watch", t: qsTr("Watch") }, { k: "listen", t: qsTr("Listen") },
                                   { k: "read", t: qsTr("Read") }, { k: "people", t: qsTr("People") }].filter(c => root.scopes.length > 2 && root.scopes.indexOf(c.k) >= 0)
                delegate: NoteChip {
                    required property var modelData
                    implicitHeight: Theme.dp(36)
                    text: modelData.t
                    selected: root.scope === modelData.k
                    Accessible.role: Accessible.RadioButton
                    onClicked: root.scope = modelData.k
                }
            }
        }

        Section { title: qsTr("Top Result"); visible: root.topResult !== null && root.scope === "all" }
        T.AbstractButton {
            id: top
            visible: root.topResult !== null && root.scope === "all"
            Layout.preferredWidth: Math.min(Theme.dp(460), column.width)
            implicitHeight: Theme.dp(168)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: root.topResult ? root.topResult.name : ""
            onClicked: if (root.topResult && root.topResult.page) root.navigateTo(root.topResult.page)
            scale: top.pressed ? 0.99 : (top.hovered ? 1.01 : 1)
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            // a note of its own, in the colors of Explore
            background: Face {
                color: Theme.sections.explore.soft
                printColor: Theme.sections.explore.deep
                cornerRadius: Theme.dp(22)
                guilloche: "tile"
                guillocheStrength: 0.6
            }
            contentItem: Item {
                SquircleRect {
                    id: topArt
                    x: Theme.dp(16)
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.dp(136)
                    width: root.topResult && root.topResult.poster ? Math.round(height * 2 / 3) : height
                    radius: root.topResult && root.topResult.round ? height / 2 : Theme.dp(10)
                    color: Theme.field
                    RoundedImage {
                        anchors.fill: parent
                        radius: parent.radius
                        source: root.topResult ? root.topResult.image || "" : ""
                        fillMode: Image.PreserveAspectCrop
                        visible: status === Image.Ready
                    }
                }
                ColumnLayout {
                    anchors.left: topArt.right
                    anchors.leftMargin: Theme.dp(18)
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.dp(16)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.dp(4)
                    Label {
                        Layout.fillWidth: true
                        text: root.topResult ? root.topResult.name : ""
                        font.pixelSize: Theme.dp(24)
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                        maximumLineCount: 2
                        wrapMode: Text.Wrap
                    }
                    Label {
                        Layout.fillWidth: true
                        text: root.topResult ? root.topResult.kind + (root.topResult.why ? " · " + root.topResult.why : "") : ""
                        color: Theme.secondary
                        elide: Text.ElideRight
                    }
                    PillButton {
                        Layout.topMargin: Theme.dp(10)
                        visible: root.topResult !== null && !!root.topResult.play
                        accent: true
                        iconText: Icons.play_filled
                        text: qsTr("Play")
                        onClicked: root.topResult.play()
                    }
                }
            }
        }

        Section { title: qsTr("Continue watching"); visible: root.watching.length > 0 && root.sees("watch") }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.dp(20)
            visible: root.watching.length > 0 && root.sees("watch")
            Repeater {
                model: !root.sees("watch") ? [] : root.watching.slice(0, 12)
                delegate: MediaTile {
                    required property var modelData
                    width: Theme.dp(130)
                    aspect: 2 / 3
                    showPlay: false
                    title: modelData.name
                    subtitle: modelData.season > 0 ? qsTr("S%1 · E%2").arg(modelData.season).arg(modelData.episode) : ""
                    image: modelData.poster || ""
                    glyph: modelData.type === "series" ? Icons.tv : Icons.topbar_video
                    onClicked: root.navigateTo("addon|" + modelData.type + "|" + modelData.metaId + "|" + (modelData.addonUrl || ""))
                }
            }
        }

        // (one, already the top result: not twice)
        readonly property bool peopleShown: root.scope === "people" || root.sees("people") && root.people.length > 1
                                            || (root.scope === "all" && root.people.length === 1 && !(root.topResult && root.topResult.page === "person|" + root.people[0].name))
        Section { title: qsTr("People"); visible: column.peopleShown }
        CastFaces {
            visible: column.peopleShown
            Layout.fillWidth: true
            people: root.people.map(p => ({ name: p.name, picture: p.picture, role: root.jobWord(p) + " · " + qsTr("%n of theirs", "", p.count) }))
            onPerson: (name) => root.navigateTo("person|" + name)
        }

        // (from your shelf)
        Section { title: qsTr("To Read"); visible: root.works.length > 0 && root.sees("read") }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.dp(20)
            visible: root.works.length > 0 && root.sees("read")
            Repeater {
                model: root.works.slice(0, 18)
                delegate: MediaTile {
                    required property var modelData
                    width: Theme.dp(130)
                    aspect: 2 / 3
                    showPlay: false
                    title: modelData.name || ""
                    subtitle: modelData.chapterCount > 0 ? (modelData.chapterCount === 1 ? qsTr("1 chapter") : qsTr("%n chapters", "", modelData.chapterCount)) : ""
                    image: modelData.poster || ""
                    glyph: Icons.bookmark
                    onClicked: root.navigateTo("rwork|" + (modelData.local ? "local|" + modelData.id + "|" : modelData.type + "|" + modelData.id + "|" + (modelData.addonUrl || "")))
                }
            }
        }

        Section { title: qsTr("Artists"); visible: (root.results.artists || []).length > 0 && root.sees("listen") }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.dp(20)
            visible: (root.results.artists || []).length > 0 && root.sees("listen")
            Repeater {
                model: !root.sees("listen") ? [] : (root.results.artists || []).slice(0, 12)
                delegate: MediaTile {
                    required property var modelData
                    width: Theme.dp(130)
                    round: true
                    centered: true
                    showPlay: false
                    title: modelData.name
                    image: Theme.thumbnail(modelData.cover)
                    glyph: Icons.artist
                    onClicked: root.navigateTo("artist|" + modelData.name)
                }
            }
        }

        Section { title: qsTr("Albums"); visible: (root.results.albums || []).length > 0 && root.sees("listen") }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.dp(20)
            visible: (root.results.albums || []).length > 0 && root.sees("listen")
            Repeater {
                model: !root.sees("listen") ? [] : (root.results.albums || []).slice(0, 12)
                delegate: MediaTile {
                    required property var modelData
                    width: Theme.dp(150)
                    title: modelData.title
                    subtitle: modelData.artist
                    image: Theme.thumbnail(modelData.cover)
                    glyph: Icons.album_cover
                    onClicked: root.navigateTo("album|" + modelData.key)
                }
            }
        }

        Section { title: qsTr("Films & Shows"); visible: root.films.length > 0 && root.sees("watch") }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.dp(20)
            visible: root.films.length > 0 && root.sees("watch")
            Repeater {
                model: !root.sees("watch") ? [] : root.films.slice(0, 18)
                delegate: MediaTile {
                    required property var modelData
                    readonly property bool show: modelData.item.kind === "show"
                    width: modelData.poster ? Theme.dp(130) : Theme.dp(220)
                    aspect: modelData.poster ? 2 / 3 : 16 / 9
                    showPlay: false
                    title: modelData.item.title
                    subtitle: modelData.why || (show ? Theme.items(modelData.item.count) : (modelData.item.year > 0 ? String(modelData.item.year) : ""))
                    image: modelData.poster || Theme.thumbnail(modelData.item.url)
                    glyph: show ? Icons.tv : Icons.topbar_video
                    onClicked: root.navigateTo(show ? "show|" + modelData.item.show : "film|" + modelData.item.url)
                }
            }
        }

        Section { title: qsTr("Songs"); visible: (root.results.songs || []).length > 0 && root.sees("listen") }
        Repeater {
            model: !root.sees("listen") ? [] : (root.results.songs || []).slice(0, 30)
            delegate: ResultRow {
                required property var modelData
                required property int index
                title: modelData.title
                subtitle: modelData.artist + " · " + modelData.album
                url: modelData.url
                onClicked: Player.openAt(root.results.songs.map(s => s.url), index)
            }
        }

        readonly property var otherVideos: (root.results.videos || []).filter(v => root.filmUrls.indexOf(v.url) < 0)
        Section { title: qsTr("Episodes and Clips"); visible: column.otherVideos.length > 0 && root.sees("watch") }
        Repeater {
            model: !root.sees("watch") ? [] : column.otherVideos.slice(0, 30)
            delegate: ResultRow {
                required property var modelData
                video: true
                title: modelData.show ? modelData.show + " · " + modelData.title : modelData.title
                subtitle: modelData.duration > 0 ? Theme.formatDuration(modelData.duration) : ""
                url: modelData.url
                onClicked: Player.openUrl(modelData.url)
            }
        }

        // from the add-ons: their films and series
        Repeater {
            model: root.sees("watch") ? root.addonGroups : []
            delegate: ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.dp(12)
                Section { title: root.typeName(modelData.type) + " · " + modelData.addon }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.dp(20)
                    Repeater {
                        model: modelData.items.slice(0, 18)
                        delegate: MediaTile {
                            required property var modelData
                            width: Theme.dp(130)
                            aspect: 2 / 3
                            showPlay: false
                            title: modelData.name
                            subtitle: modelData.year || ""
                            image: modelData.poster
                            glyph: modelData.type === "series" ? Icons.tv : Icons.topbar_video
                            onClicked: root.navigateTo("addon|" + modelData.type + "|" + modelData.id + "|" + modelData.addonUrl)
                        }
                    }
                }
            }
        }
        LoadingDots {
            visible: root.addonSearching
            running: visible
            color: Theme.sections.explore.deep
            Layout.topMargin: Theme.dp(8)
        }

        Section { title: qsTr("Played Before"); visible: root.played.length > 0 && root.sees("watch") }
        Repeater {
            model: !root.sees("watch") ? [] : root.played
            delegate: ResultRow {
                required property var modelData
                video: true
                title: modelData.title
                subtitle: modelData.subtitle || qsTr("Stream")
                url: ""
                onClicked: Player.openUrl(modelData.url)
            }
        }

        Section { title: qsTr("Playlists"); visible: (root.results.playlists || []).length > 0 && root.sees("listen") }
        Repeater {
            model: !root.sees("listen") ? [] : root.results.playlists || []
            delegate: ResultRow {
                required property var modelData
                title: modelData.name
                subtitle: Theme.items(modelData.count)
                url: modelData.cover || ""
                onClicked: root.navigateTo("playlist|" + modelData.name)
            }
        }
    }

    EmptyState {
        parent: root
        visible: root.empty
        glyph: Icons.search
        text: Settings.folders.length === 0 ? qsTr("Add folders in Folders to search your videos and music")
                                            : qsTr("Nothing found for “%1”").arg(root.query)
    }

    component Section: Label {
        property string title
        Layout.topMargin: Theme.dp(8)
        text: title
        font.pixelSize: Theme.fontTitle2
        font.weight: Font.Bold
    }

    component ResultRow: SoftRect {
        id: rr
        property string title
        property string subtitle
        property string url
        property bool video: false
        signal clicked()
        Layout.fillWidth: true
        implicitHeight: Theme.dp(52)
        radius: Theme.dp(10)
        color: mouse.containsMouse ? Theme.hover : "transparent"
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.dp(8)
            anchors.rightMargin: Theme.dp(8)
            spacing: Theme.dp(12)
            SoftRect {
                Layout.preferredWidth: rr.video ? Theme.dp(68) : Theme.dp(38)
                Layout.preferredHeight: Theme.dp(38)
                radius: Theme.dp(6)
                color: Theme.tile
                RoundedImage {
                    id: img
                    anchors.fill: parent
                    radius: Theme.dp(6)
                    source: rr.url ? Theme.thumbnail(rr.url) : ""
                    visible: status === Image.Ready
                }
                IconLabel {
                    anchors.centerIn: parent
                    visible: img.status !== Image.Ready
                    text: rr.video ? Icons.topbar_video : Icons.topbar_music
                    color: Theme.secondary
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(2)
                Label { Layout.fillWidth: true; text: rr.title; font.weight: Font.Medium }
                Label { Layout.fillWidth: true; text: rr.subtitle; color: Theme.secondary; visible: text.length > 0 }
            }
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: rr.clicked()
        }
    }

    // back to the top, once well down
    BackToTop {
        view: root
        bottomMargin: Theme.dp(20)
    }
}
