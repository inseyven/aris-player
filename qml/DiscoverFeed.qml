// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Discover, on Home below what you were watching: the add-ons and kinds
// to choose with (a bar that stays at the top while its rows go by), then a
// row of posters per catalog (See all opens it in full). With no add-on yet:
// how to add one, on a note right here.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root

    signal navigateTo(string page)
    signal backToTop()

    // the page it is on, where it starts in it, and the page's side margin
    // (the bar, stuck at the top, spans the whole page)
    property Flickable view
    property real startY: 0
    property real sideRoom: 0
    // where its title is, in the page (Discover in the rail scrolls there)
    readonly property real anchorY: startY + barSlot.y
    readonly property bool stuck: catalogAddons.length > 0 && view !== null && view.contentY > anchorY + Theme.dp(4)

    implicitHeight: column.implicitHeight

    // ---- what is shown ----
    property string addonFilter: ""
    property real chipsWidth: 0
    property string kind: ""               // "", "movie", "series"
    // (an add-on may be kept out of here: its links still play)
    // (only films and series: an add-on of manga or comics is Read's)
    readonly property var catalogAddons: Addons.installed.filter(a => a.enabled && a.hasCatalogs && Settings.discoverHidden.indexOf(a.url) < 0
                                                                 && Addons.nsfwHidden.indexOf(a.url) < 0
                                                                 && Addons.catalogs.some(c => c.addonUrl === a.url && !c.reading))
    onCatalogAddonsChanged: if (addonFilter.length > 0 && !catalogAddons.find(a => a.url === addonFilter)) addonFilter = ""
    readonly property var browsable: Addons.catalogs.filter(c => c.browsable && !c.reading && Settings.discoverHidden.indexOf(c.addonUrl) < 0
                                                         && Settings.catalogsHidden.indexOf(c.key) < 0 && Addons.nsfwHidden.indexOf(c.addonUrl) < 0)
    // the kinds: films, series, and TV (channels, as IPTV's are) as one; others as they are
    function kindOf(type) { return type === "channel" || type === "tv" ? "tv" : type }
    readonly property var addonShelves: browsable.filter(c => !addonFilter || c.addonUrl === addonFilter)
    readonly property var kinds: {
        const order = ["movie", "series", "tv"]
        const seen = []
        for (const c of addonShelves) {
            const k = kindOf(c.type)
            if (seen.indexOf(k) < 0)
                seen.push(k)
        }
        return seen.sort((a, b) => (order.indexOf(a) < 0 ? 9 : order.indexOf(a)) - (order.indexOf(b) < 0 ? 9 : order.indexOf(b)))
    }
    onKindsChanged: if (kind && kinds.indexOf(kind) < 0) kind = ""
    readonly property bool bothKinds: kinds.length > 1
    // a genre to look for: the catalogs that have it, asked for it
    property string genre: ""
    readonly property var kindShelves: addonShelves.filter(c => !kind || kindOf(c.type) === kind)
    // (a catalog "by year" lists years as its genres: those are not genres)
    function isYear(g) { return /^\s*\d{4}\s*$/.test(String(g)) }
    function yearly(c) { const g = c.genres || []; return g.length > 0 && g.filter(x => isYear(x)).length * 2 > g.length }
    readonly property var genres: {
        const seen = {}, out = []
        for (const c of kindShelves) {
            if (yearly(c))
                continue
            for (const g of (c.genres || [])) {
                if (isYear(g))
                    continue
                const k = String(g).toLowerCase()
                if (!seen[k]) { seen[k] = true; out.push(String(g)) }
            }
        }
        return out.sort((a, b) => a.localeCompare(b))
    }
    onGenresChanged: if (genre && !genres.some(g => g.toLowerCase() === genre.toLowerCase())) genre = ""
    function hasGenre(c) { return !yearly(c) && (c.genres || []).some(g => String(g).toLowerCase() === genre.toLowerCase()) }
    readonly property var shelves: genre ? kindShelves.filter(c => hasGenre(c)) : kindShelves
    // (the add-ons: always one chip, a menu to pick with)
    readonly property bool manyAddons: catalogAddons.length > 1
    // (an add-on with dozens of catalogs: a few rows first, more when asked;
    // every row at once, each asking and decoding, stalled the whole app)
    readonly property int shelfStep: 8
    property int shownShelves: shelfStep
    onShelvesChanged: shownShelves = shelfStep
    readonly property var shownList: shelves.slice(0, shownShelves)
    // what is new this week (taped down on the rows)
    readonly property var freshIds: {
        const o = {}
        for (const m of Notices.newThisWeek)
            o[m.type + "|" + m.id] = true
        return o
    }

    // an add-on's own note color (a tab's, or one in turn)
    function addonTint(url) {
        const i = catalogAddons.findIndex(a => a.url === url)
        if (i < 0)
            return null
        const a = catalogAddons[i]
        return Theme.addonTint(a, i)
    }
    function addonName(url) {
        const a = Addons.installed.find(x => x.url === url)
        return a ? a.name : ""
    }
    function typeName(type) {
        return ({ movie: qsTr("Films"), series: qsTr("Series"), channel: qsTr("Channels"), tv: qsTr("TV"),
                  anime: qsTr("Anime"), other: qsTr("Other") })[type]
               || (type ? type.charAt(0).toUpperCase() + type.slice(1) : "")
    }
    // "Popular films", "New series" (as the add-on calls them, with the kind)
    function shelfName(s) {
        const k = typeName(s.type)
        return s.name.toLowerCase().indexOf(k.toLowerCase()) >= 0 ? s.name : s.name + " " + k.toLowerCase()
    }
    function open(m) { root.navigateTo("addon|" + m.type + "|" + m.id + "|" + m.addonUrl) }
    function play(m) {
        Addons.playBest({ type: "movie", id: m.id, videoId: m.id, name: m.name, title: m.name,
                          poster: m.poster, background: m.background, addonUrl: m.addonUrl })
    }

    // the page has glided in (its rows ask for their catalogs after that)
    property bool settled: false
    Timer { interval: 340; running: true; onTriggered: root.settled = true }

    // what is new here counts as seen once it has been on screen a moment
    Timer {
        id: seenTimer
        interval: 2500
        running: root.visible && !!root.view && root.view.contentY + root.view.height > root.anchorY + Theme.dp(200)
        onTriggered: Notices.sawDiscover(root.addonFilter)
    }
    onAddonFilterChanged: seenTimer.restart()

    // ---- with no add-on: adding one here ----
    readonly property string clipAddress: {
        const t = Platform.clipboardText
        if (!/^[a-z][a-z0-9+.-]*:\/\/\S+\/manifest\.json(\?\S*)?$/i.test(t))
            return ""
        const https = t.replace(/^[a-z][a-z0-9+.-]*:/i, "https:")
        return Addons.installed.some(a => a.url === https || a.url === t) ? "" : t
    }
    property string installMessage: ""
    property bool installFailed: false
    function install(address) {
        const a = address.trim()
        if (a.length === 0)
            return
        installMessage = qsTr("Asking it what it offers…")
        installFailed = false
        Addons.install(a)
    }
    Connections {
        target: Addons
        function onInstalled(name) { root.installMessage = ""; firstAddress.text = "" }
        function onInstallFailed(error, configureUrl) { root.installMessage = error; root.installFailed = true }
    }

    ColumnLayout {
        id: column
        width: root.width
        spacing: 0

        // (the lookout, where yours ends — what to see is chosen on
        // it, the bar lies at its foot. The sober style, with nothing drawn:
        // the bar alone, with its name)
        Item {
            id: lookout
            // (`there`, not `visible`: that one is also false with the whole
            // page out of sight, and the page would be laid out anew each time)
            readonly property bool there: !Theme.sober && root.catalogAddons.length > 0
            visible: there
            Layout.fillWidth: true
            implicitHeight: Theme.dp(72) + bar.baseHeight + Theme.dp(16)
            Valley {
                anchors.fill: parent
                place: "discover"
                words: bar.inset + (chips.there ? root.chipsWidth : 0)
            }
            Label {
                x: bar.inset
                y: Theme.dp(20)
                text: qsTr("Discover")
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(32)
                font.letterSpacing: -0.025 * Theme.dp(32)
                color: Theme.ink
                Accessible.role: Accessible.Heading
            }
        }

        // ---- the title, the add-ons, the kinds (the bar takes its place) ----
        Item {
            id: barSlot
            Layout.fillWidth: true
            Layout.topMargin: lookout.there ? -(bar.baseHeight + Theme.dp(16)) : 0
            Layout.bottomMargin: Theme.dp(lookout.there ? 16 + 22 : 22)
            implicitHeight: bar.baseHeight
        }

        // ---- the first time: a note on how ----
        Item {
            visible: root.catalogAddons.length === 0
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(6)
            implicitHeight: first.implicitHeight + Theme.dp(70)

            Shade {
                target: firstFace
                cornerRadius: firstFace.cornerRadius
                color: Theme.sections.video.deep
                strength: 0.16
                spread: Theme.dp(18)
                offsetY: Theme.dp(10)
            }
            Face {
                id: firstFace
                anchors.fill: parent
                anchors.topMargin: Theme.dp(12)
                color: Theme.sections.video.soft
                printColor: Theme.sections.video.deep
                cornerRadius: Theme.dp(26)
                guilloche: "tile"
                guillocheStrength: 0.6
            }
            Rectangle {
                x: parent.width / 2 - width / 2
                y: 0
                width: Theme.dp(84)
                height: Theme.dp(22)
                radius: Theme.dp(3)
                rotation: -2
                antialiasing: true
                color: Theme.alpha(Theme.sections.explore.fill, 0.9)
            }

            ColumnLayout {
                id: first
                anchors.horizontalCenter: parent.horizontalCenter
                y: Theme.dp(46)
                width: Math.min(parent.width - Theme.dp(64), Theme.dp(860))
                spacing: 0

                // a few posters, fanned
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: Theme.dp(380)
                    implicitHeight: Theme.dp(150)
                    Repeater {
                        model: [{ x: 26, y: 20, r: -9, z: 1, n: 0 }, { x: 96, y: 6, r: -4, z: 2, n: 1 },
                                { x: 160, y: 0, r: 1, z: 3, n: 2 }, { x: 224, y: 8, r: 5, z: 2, n: 3 }, { x: 290, y: 22, r: 10, z: 1, n: 4 }]
                        delegate: Item {
                            required property var modelData
                            readonly property var note: Theme.cycleNote(modelData.n)
                            x: Theme.dp(modelData.x)
                            y: Theme.dp(modelData.y)
                            z: modelData.z
                            width: Theme.dp(78)
                            height: width * 1.45
                            rotation: modelData.r
                            Shade {
                                target: fanFace
                                cornerRadius: fanFace.radius
                                color: parent.note.deep
                                strength: 0.2
                                spread: Theme.dp(10)
                                offsetY: Theme.dp(6)
                            }
                            SoftRect {
                                id: fanFace
                                anchors.fill: parent
                                radius: Theme.dp(12)
                                antialiasing: true
                                color: parent.note.fill
                                IconLabel {
                                    anchors.centerIn: parent
                                    text: parent.parent.modelData.n % 2 === 0 ? Icons.topbar_video : Icons.tv
                                    font.pixelSize: parent.width * 0.32
                                    color: parent.parent.note.onFill
                                }
                            }
                        }
                    }
                }
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: Theme.dp(22)
                    text: qsTr("Films and series from the web")
                    font.family: Theme.displayFamily
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(28)
                    font.letterSpacing: -0.025 * Theme.dp(28)
                    color: Theme.ink
                }
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: Theme.dp(8)
                    Layout.maximumWidth: Theme.dp(540)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    lineHeight: 1.2
                    font.pixelSize: Theme.dp(14.5)
                    color: Theme.sections.video.deep
                    text: Addons.installed.length > 0
                          ? qsTr("Your add-ons give links to play, not catalogs to browse. Add one with catalogs of films and series: they show up here and on Home, and Play takes the best of all the links.")
                          : qsTr("Add an add-on and its catalogs show up here and on Home: what is popular, what is new this week, the series you follow. Play picks the best of its links.")
                }

                // found on the clipboard
                SoftRect {
                    visible: root.clipAddress.length > 0 && root.installMessage.length === 0
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: Theme.dp(20)
                    Layout.preferredWidth: Math.min(Theme.dp(560), first.width)
                    implicitHeight: Theme.dp(62)
                    radius: Theme.dp(20)
                    color: Theme.alpha(Theme.sections.explore.fill, Theme.dark ? 0.22 : 0.55)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.dp(12)
                        anchors.rightMargin: Theme.dp(10)
                        spacing: Theme.dp(12)
                        Rectangle {
                            implicitWidth: Theme.dp(40)
                            implicitHeight: Theme.dp(40)
                            radius: width / 2
                            color: Theme.sections.explore.fill
                            IconLabel {
                                anchors.centerIn: parent
                                text: Icons.ic_fluent_document_copy_24_regular
                                font.pixelSize: Theme.dp(17)
                                color: Theme.sections.explore.onFill
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(1)
                            Label {
                                text: qsTr("Found on your clipboard").toUpperCase()
                                font.pixelSize: Theme.dp(11)
                                font.weight: Font.ExtraBold
                                font.letterSpacing: Theme.dp(11) * 0.08
                                color: Theme.sections.explore.deep
                            }
                            Label {
                                Layout.fillWidth: true
                                text: root.clipAddress.replace(/^[a-z][a-z0-9+.-]*:\/\//i, "")
                                elide: Text.ElideMiddle
                                font.pixelSize: Theme.dp(13.5)
                                font.weight: Font.DemiBold
                                color: Theme.ink
                            }
                        }
                        CardButton {
                            filled: true
                            text: qsTr("Add it")
                            enabled: !Addons.installing
                            onClicked: root.install(root.clipAddress)
                        }
                    }
                }

                // the address
                SoftRect {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: root.clipAddress.length > 0 && root.installMessage.length === 0 ? Theme.dp(10) : Theme.dp(20)
                    Layout.preferredWidth: Math.min(Theme.dp(560), first.width)
                    implicitHeight: Theme.dp(50)
                    radius: Theme.dp(25)
                    color: Theme.alpha(Theme.notePaper, Theme.dark ? 0.5 : 0.85)
                    border.width: firstAddress.activeFocus ? Theme.dp(2) : Math.max(1, Theme.dp(1.5))
                    border.color: firstAddress.activeFocus ? Theme.sections.video.deep : Theme.alpha(Theme.sections.video.deep, 0.3)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.dp(18)
                        anchors.rightMargin: Theme.dp(6)
                        spacing: Theme.dp(10)
                        IconLabel { text: Icons.stream; font.pixelSize: Theme.dp(16); color: Theme.sections.video.deep }
                        TextInput {
                            id: firstAddress
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            verticalAlignment: TextInput.AlignVCenter
                            clip: true
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.dp(14.5)
                            color: Theme.ink
                            selectByMouse: true
                            selectionColor: Theme.alpha(Theme.sections.video.fill, 0.9)
                            selectedTextColor: Theme.ink
                            Accessible.role: Accessible.EditableText
                            Accessible.name: qsTr("Add-on address")
                            onAccepted: root.install(text)
                            Label {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: firstAddress.text.length === 0
                                text: qsTr("Paste an add-on’s address: https://…/manifest.json")
                                elide: Text.ElideRight
                                color: Theme.inkSoft
                                font.pixelSize: Theme.dp(14.5)
                            }
                        }
                        CardButton {
                            filled: firstAddress.text.trim().length > 0
                            text: Addons.installing ? qsTr("Adding…") : qsTr("Add")
                            enabled: !Addons.installing && firstAddress.text.trim().length > 0
                            onClicked: root.install(firstAddress.text)
                        }
                    }
                }
                Label {
                    visible: root.installMessage.length > 0
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: Theme.dp(10)
                    Layout.maximumWidth: Theme.dp(540)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(13)
                    font.weight: root.installFailed ? Font.DemiBold : Font.Normal
                    color: root.installFailed ? Theme.sections.video.deep : Theme.inkSoft
                    text: root.installMessage
                }
                // or a whole set at once: a file exported from ARIS or VISIV
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: Theme.dp(10)
                    text: qsTr("Or import a set of add-ons from a file…")
                    font.pixelSize: Theme.dp(13.5)
                    font.weight: Font.DemiBold
                    font.underline: true
                    color: Theme.sections.video.deep
                    Accessible.role: Accessible.Link
                    Accessible.name: text
                    Accessible.description: qsTr("Add the add-ons of a file exported from Aris or VISIV, a list of addresses, or Stremio's collection")
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -Theme.dp(6)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { root.installFailed = false; root.installMessage = Addons.importSet() }
                    }
                }

                // the three steps, as little notes
                GridLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(34)
                    columns: first.width > Theme.dp(680) ? 3 : 1
                    columnSpacing: Theme.dp(20)
                    rowSpacing: Theme.dp(16)
                    Repeater {
                        model: [{ t: qsTr("Paste its address"), d: qsTr("The add-on’s page gives it to you, ending in manifest.json.") },
                                { t: qsTr("Browse its catalogs"), d: qsTr("Here, on Home and, if you like, as a tab of Video.") },
                                { t: qsTr("Press Play"), d: qsTr("%1 picks the link and remembers where you left it.").arg(Theme.appName) }]
                        delegate: Item {
                            id: step
                            required property var modelData
                            required property int index
                            readonly property var note: Theme.cycleNote(index * 2 + 1)
                            Layout.fillWidth: true
                            implicitHeight: stepRow.implicitHeight + Theme.dp(34)
                            rotation: Theme.tilt([-0.8, 0.6, -0.4][index])
                            SoftRect {
                                anchors.fill: parent
                                radius: Theme.dp(18)
                                antialiasing: true
                                color: Theme.alpha(step.note.fill, Theme.dark ? 0.16 : 0.42)
                            }
                            RowLayout {
                                id: stepRow
                                x: Theme.dp(16)
                                y: Theme.dp(17)
                                width: parent.width - Theme.dp(32)
                                spacing: Theme.dp(12)
                                Rectangle {
                                    Layout.alignment: Qt.AlignTop
                                    implicitWidth: Theme.dp(30)
                                    implicitHeight: Theme.dp(30)
                                    radius: width / 2
                                    rotation: -8
                                    color: step.note.fill
                                    Label {
                                        anchors.centerIn: parent
                                        text: step.index + 1
                                        font.pixelSize: Theme.dp(14)
                                        font.weight: Font.ExtraBold
                                        color: step.note.onFill
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.dp(3)
                                    Label { text: step.modelData.t; font.pixelSize: Theme.dp(15); font.weight: Font.Bold; color: Theme.ink }
                                    Label {
                                        Layout.fillWidth: true
                                        text: step.modelData.d
                                        wrapMode: Text.Wrap
                                        font.pixelSize: Theme.dp(13)
                                        color: Theme.inkSoft
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- what is new this week ----
        Loader {
            active: root.catalogAddons.length > 0 && !(root.view && root.view.weekAbove) && root.addonFilter === "" && root.kind === "" && root.genre === ""
            readonly property bool there: active && item !== null && item.list.length > 0
            visible: there
            Layout.fillWidth: true
            Layout.bottomMargin: there ? Theme.dp(34) : 0
            sourceComponent: WeekRow { page: root.view }
        }

        // ---- the holiday's row ----
        Loader {
            active: Theme.festiveOn && root.settled && root.catalogAddons.length > 0 && root.addonFilter === "" && root.kind === "" && root.genre === ""
            readonly property bool there: active && item !== null && item.items.length > 3
            visible: there
            Layout.fillWidth: true
            Layout.bottomMargin: there ? Theme.dp(34) : 0
            sourceComponent: FestiveRow { feed: root }
        }

        // ---- a row per catalog ----
        Repeater {
            model: root.catalogAddons.length > 0 ? root.shownList : []
            delegate: CatalogShelf {}
        }
        PillButton {
            visible: root.catalogAddons.length > 0 && root.shelves.length > root.shownShelves
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Theme.dp(6)
            Layout.bottomMargin: Theme.dp(30)
            iconText: Icons.chevron_down
            text: qsTr("%n more catalog(s)", "", root.shelves.length - root.shownShelves)
            onClicked: root.shownShelves += root.shelfStep * 2
        }

        Label {
            visible: root.catalogAddons.length > 0 && root.shelves.length === 0
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(30)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: Theme.inkSoft
            font.pixelSize: Theme.dp(15)
            text: root.kind.length > 0 ? qsTr("No catalogs of %1 here.").arg((root.kind === "tv" ? qsTr("TV") : root.typeName(root.kind)).toLowerCase())
                                        : qsTr("This add-on has no catalogs to browse.")
        }
    }

    // one catalog's row: asked for as it comes near the screen
    component CatalogShelf: PosterShelf {
        id: cs
        required property var modelData
        required property int index
        property var items: []
        property bool asked: false
        property bool answered: false
        property int request: -1
        // (the whole row drawn as its first is: posters, or channels' logos)
        readonly property string shape: items.length > 0 && items[0].posterShape ? items[0].posterShape : "poster"
        readonly property bool near: !!root.view && root.view.contentY + root.view.height + Theme.dp(700) > cs.y + column.y + root.startY
        onNearChanged: ask()
        Component.onCompleted: ask()
        // (one after another, once the page has settled: all at once, their
        // pictures decoding together, stalled the page coming in)
        function ask() {
            if (asked || !near)
                return
            asked = true
            // (at once, as it was the last time; the add-on is asked after)
            const before = Addons.kept(modelData.key, wanted())
            if (before.length > 0) {
                items = before
                answered = true
            }
            askLater.interval = root.settled ? 60 + index * 90 : 360 + index * 140
            askLater.restart()
        }
        function wanted() {
            const g = root.genre ? ((modelData.genres || []).find(x => String(x).toLowerCase() === root.genre.toLowerCase()) || root.genre)
                                 : modelData.requiredGenre
            return g ? { genre: g } : {}
        }
        Timer {
            id: askLater
            onTriggered: cs.request = Addons.catalog(cs.modelData.key, cs.wanted())
        }
        Connections {
            target: Addons
            function onCatalogReady(r, list, err) {
                if (r !== cs.request)
                    return
                // (no answer: what it had the last time stays)
                if ((list.length > 0 || !err) && JSON.stringify(list) !== JSON.stringify(cs.items))
                    cs.items = list
                cs.answered = true
            }
        }
        // (an empty catalog goes)
        readonly property bool there: !answered || items.length > 0
        visible: there
        Layout.bottomMargin: there ? Theme.dp(34) : 0
        title: root.shelfName(modelData)
        source: root.addonFilter.length > 0 || root.catalogAddons.length < 2 ? "" : modelData.addon
        tileWidth: channels ? Theme.dp(232) : Theme.dp(112)
        // (channels as cards, what each one says of itself beside its logo)
        readonly property bool channels: (modelData.type === "tv" || modelData.type === "channel")
        maxPerPage: channels ? 6 : 11
        linkText: qsTr("See all")
        onLinkClicked: root.navigateTo("discover|" + modelData.key)
        count: items.length
        // (the posters stay as the row pages or the items come: only what
        // each shows changes, so no picture is decoded twice)
        Repeater {
            model: cs.channels ? cs.perPage : 0
            delegate: ChannelCard {
                required property int index
                readonly property var m: cs.answered && cs.offset + index < cs.items.length ? cs.items[cs.offset + index] : null
                visible: !cs.answered || m !== null
                width: cs.tileSize
                place: cs.offset + index
                enabled: !!m
                title: m ? m.name : ""
                line: m ? String(m.description || "").split("\n")[0] || (m.genres || [])[0] || "" : ""
                image: m ? m.logo || m.poster : ""
                now: m && m.now && m.now.title ? m.now : null
                next: m && m.next && m.next.title ? m.next : null
                onClicked: root.open(m)
            }
        }
        Repeater {
            model: cs.channels ? 0 : cs.perPage
            delegate: Poster {
                required property int index
                readonly property var m: cs.answered && cs.offset + index < cs.items.length ? cs.items[cs.offset + index] : null
                readonly property bool fresh: !!m && !!root.freshIds[m.type + "|" + m.id]
                visible: !cs.answered || m !== null
                width: cs.tileSize
                place: cs.offset + index + cs.index * 3
                placeholder: !m
                enabled: !!m
                title: m ? m.name : ""
                subtitle: m ? [m.year, m.rating ? "★ " + m.rating : "", fresh ? qsTr("New") : ""].filter(s => s).join(" · ") : ""
                image: m ? m.poster : ""
                shape: cs.shape
                glyph: m && (m.type === "series" || m.type === "tv") ? Icons.tv : Icons.topbar_video
                taped: fresh
                onClicked: root.open(m)
            }
        }
    }

    AddonsNote { id: addonsNote }

    // the bar: in its place, and once scrolled past, held at the top of the
    // page with a way back up and to the add-ons
    Rectangle {
        id: bar
        readonly property real baseHeight: Math.max(Theme.dp(40), chips.there ? chips.implicitHeight : 0)
        readonly property real rowHeight: baseHeight + (root.stuck ? Theme.dp(24) : 0)
        z: 5
        // (on the lookout: in from its edge, short of what is drawn on it)
        readonly property real inset: lookout.there ? Theme.dp(28) : 0
        x: root.stuck ? -root.sideRoom : inset
        width: root.stuck ? root.width + 2 * root.sideRoom : lookout.there ? Math.max(Theme.dp(420), root.width * 0.56) : root.width
        y: root.stuck ? root.view.contentY - root.startY : barSlot.y
        height: rowHeight
        color: root.stuck ? Theme.sheetSeen : "transparent"
        Shade {
            z: 4
            visible: root.stuck
            target: bar
            parent: bar.parent
            cornerRadius: 0
            strength: 0.08
            spread: Theme.dp(14)
            offsetY: Theme.dp(6)
        }
        RowLayout {
            id: barRow
            anchors.fill: parent
            anchors.leftMargin: root.stuck ? root.sideRoom : 0
            anchors.rightMargin: root.stuck ? root.sideRoom : 0
            spacing: Theme.dp(10)
            T.AbstractButton {
                id: upButton
                visible: root.stuck
                implicitWidth: Theme.dp(34)
                implicitHeight: Theme.dp(34)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: qsTr("Back to Continue watching")
                scale: pressed ? 0.92 : 1
                Behavior on scale { NumberAnimation { duration: 120 } }
                onClicked: root.backToTop()
                background: SoftRect {
                    radius: Theme.disc(width)
                    color: upButton.hovered ? Theme.sections.home.fill : Theme.alpha(Theme.sections.home.fill, 0.75)
                    border.width: upButton.visualFocus ? Theme.dp(2) : 0
                    border.color: Theme.sections.home.deep
                }
                contentItem: IconLabel {
                    text: Icons.chevron_up
                    font.pixelSize: Theme.dp(15)
                    color: Theme.sections.home.onFill
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                Tip { visible: upButton.hovered; delay: 400; text: qsTr("Back to Continue watching"); y: parent.height + Theme.dp(8) }
            }
            Label {
                visible: root.stuck || !lookout.there
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: Theme.dp(6)
                text: qsTr("Discover")
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(22)
                font.letterSpacing: -0.02 * Theme.dp(22)
            }
            Flow {
                id: chips
                onChildrenRectChanged: Qt.callLater(() => { root.chipsWidth = chips.childrenRect.width })
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: Theme.dp(6)
                readonly property bool there: root.catalogAddons.length > 0 || Addons.hasNsfw
                visible: there
                NoteChip {
                    visible: root.catalogAddons.length > 1 && !root.manyAddons
                    text: qsTr("All")
                    selected: root.addonFilter.length === 0
                    onClicked: root.addonFilter = ""
                }
                // (many: the one chosen, and a menu with the others)
                NoteChip {
                    id: addonPick
                    visible: root.manyAddons
                    menu: true
                    readonly property var chosen: root.catalogAddons.find(a => a.url === root.addonFilter) || null
                    text: chosen ? chosen.name : qsTr("All Add-ons")
                    tint: chosen ? root.addonTint(chosen.url) : null
                    selected: true
                    onClicked: addonMenu.popupAt(addonPick, 0, addonPick.height + Theme.dp(6))
                }
                Repeater {
                    model: root.catalogAddons.length > 1 && !root.manyAddons ? root.catalogAddons : []
                    delegate: NoteChip {
                        required property var modelData
                        text: modelData.name
                        tint: root.addonTint(modelData.url)
                        selected: root.addonFilter === modelData.url
                        onClicked: root.addonFilter = selected ? "" : modelData.url
                    }
                }
                Item {
                    visible: root.catalogAddons.length > 1 && root.bothKinds
                    width: Theme.dp(17)
                    height: Theme.dp(32)
                    Rectangle { anchors.centerIn: parent; width: 1; height: Theme.dp(18); color: Theme.alpha(Theme.ink, 0.16) }
                }
                Repeater {
                    model: root.bothKinds ? [{ k: "", t: root.kinds.every(k => k === "movie" || k === "series") ? qsTr("Films & series") : qsTr("All Kinds") }]
                                            .concat(root.kinds.map(k => ({ k: k, t: k === "tv" ? qsTr("TV") : root.typeName(k) }))) : []
                    delegate: NoteChip {
                        required property var modelData
                        outlined: true
                        text: modelData.t
                        selected: root.kind === modelData.k
                        onClicked: root.kind = modelData.k
                    }
                }
                // a genre: the catalogs that have it
                NoteChip {
                    id: genrePick
                    visible: root.genres.length > 0
                    outlined: true
                    menu: true
                    text: root.genre || qsTr("Genre")
                    selected: root.genre !== ""
                    onClicked: genreMenu.popupAt(genrePick, 0, genrePick.height + Theme.dp(6))
                }
                // NSFW add-ons: shown or not
                NsfwButton {
                    visible: Addons.hasNsfw
                    onPicture: true
                    height: Theme.dp(32)
                }
            }
            Item { Layout.fillWidth: true; visible: !chips.there }
            // (the add-ons have a page of their own, in the rail)
        }
    }

    // (over the window: the feed is taller than it)
    PickerMenu {
        id: addonMenu
        parent: T.Overlay.overlay
        allText: qsTr("All Add-ons")
        current: root.addonFilter
        items: root.catalogAddons.map(a => ({ key: a.url, text: a.name }))
        onPicked: (key) => root.addonFilter = key
    }
    PickerMenu {
        id: genreMenu
        parent: T.Overlay.overlay
        allText: qsTr("All Genres")
        genreGroups: true
        current: root.genre
        items: root.genres.map(g => ({ key: g, text: g }))
        onPicked: (key) => root.genre = key
    }
}
