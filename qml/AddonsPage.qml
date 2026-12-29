// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the add-ons, a section of the rail's online side: a market. Each
// group is a stall (to watch, to read, links and subtitles, and the ones put
// up by hand) with its add-ons on slips one takes and moves, within it or to
// another; at the foot, the drawer of the NSFW ones. The order is Discover's,
// and the one they are asked in. A click on a slip opens its note.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    signal navigateTo(string page)
    signal settingsRequested(int page)
    property real bottomInset: 0

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.y + column.implicitHeight + bottomInset + Theme.dp(30)
    function toTop() { contentY = originY }

    // ---- who is where ----
    function reads(a) { return (a.resources || []).indexOf("pages") >= 0 }
    readonly property var all: Addons.installed
    readonly property var byUrl: {
        const o = {}
        for (const a of all)
            o[a.url] = a
        return o
    }
    readonly property bool firstDay: all.length === 0
    readonly property var tones: ["#E2705A", "#5E8A5F", "#6E8FC0", "#B9739A", "#8F7FC2", "#C9943A", "#4F9AA2"]
    function kindOf(a) { return reads(a) ? "read" : a.linksOnly || !a.hasCatalogs ? "more" : "watch" }
    // the stalls, in their order (the three it comes with always among them)
    readonly property var kept: {
        let list = []
        try { list = JSON.parse(Settings.addonStalls || "[]") } catch (e) { }
        list = (Array.isArray(list) ? list : []).filter(s => s && s.id)
        for (const id of ["watch", "read", "more"])
            if (!list.some(s => s.id === id))
                list.push({ id: id, name: "" })
        return list
    }
    function keep(list) { Settings.addonStalls = JSON.stringify(list.map(s => ({ id: s.id, name: s.name || "", tone: s.tone || 0 }))) }
    function stallOf(a) { return a.nsfw ? "nsfw" : a.stall && kept.some(s => s.id === a.stall) ? a.stall : kindOf(a) }
    readonly property var stalls: kept.map(s => {
        const own = ["watch", "read", "more"].indexOf(s.id)
        return {
            id: s.id, own: own < 0, name: s.name || "",
            title: s.name || [qsTr("To Watch"), qsTr("To Read"), qsTr("Links and Subtitles")][own] || "",
            words: [qsTr("Films, series and channels. They come into Discover and the search."),
                    qsTr("Manga and comics. They come into Read, beside your own files."),
                    qsTr("They complete the others: where to watch it, and with which subtitles.")][own] || qsTr("Bring here the ones you want together."),
            color: String(tones[own >= 0 ? own : s.tone || 3]),
            urls: all.filter(a => stallOf(a) === s.id).map(a => a.url)
        }
    })
    readonly property var drawerUrls: all.filter(a => a.nsfw).map(a => a.url)
    // (what each stall is made of, only when it changes: the slips stay)
    readonly property string stallsTold: JSON.stringify(stalls)
    property var shownStalls: []
    onStallsToldChanged: {
        const ids = stalls.map(s => s.id)
        if (ids.join("\n") !== shownStalls.join("\n"))
            shownStalls = ids
    }
    function isPaused(a) { return !!a.native && NativeAddons.paused.indexOf(NativeAddons.idOf(a.url)) >= 0 }
    // what it gives, in a line
    function wordsOf(a) {
        if (!a.url)
            return ""
        const types = a.types || [], r = a.resources || [], out = []
        if (types.indexOf("movie") >= 0) out.push(qsTr("Films"))
        if (types.indexOf("series") >= 0) out.push(qsTr("Series"))
        if (types.indexOf("tv") >= 0 || types.indexOf("channel") >= 0) out.push(qsTr("TV"))
        const kinds = reads(a) ? [qsTr("Pages to read")] : a.linksOnly && r.indexOf("stream") >= 0 ? [qsTr("Links to play")]
                    : !a.hasCatalogs && r.indexOf("subtitles") >= 0 ? [qsTr("Subtitles")] : out
        return [kinds.join(", "), isPaused(a) ? qsTr("Paused") : !a.enabled ? qsTr("Off") : ""].filter(x => x).join(" · ")
    }

    // ---- moving one ----
    property string taken: ""
    property string aimStall: ""
    property int aimAt: 0
    property point holdAt           // where in the slip it is held
    property point pointer          // (in the window)
    property string focusUrl: ""
    // a place for every one: {stall: [urls]} → the add-ons' order
    function placed(url, stall, at) {
        const out = []
        for (const s of stalls.concat([{ id: "nsfw", urls: drawerUrls }])) {
            const list = s.urls.filter(u => u !== url)
            if (s.id === stall)
                list.splice(Math.max(0, Math.min(list.length, at)), 0, url)
            for (const u of list)
                out.push({ url: u, stall: u === url && stall !== "nsfw" ? stall : byUrl[u].stall || "" })
        }
        return out
    }
    function place(url, stall, at) {
        const a = byUrl[url]
        if (!a)
            return
        if (a.adult && stall !== "nsfw") {
            message = qsTr("“%1” says itself that it is NSFW: it stays in its drawer.").arg(a.name)
            failed = true
            return
        }
        message = ""
        Addons.arrange(placed(url, stall, at))
        if (a.nsfw !== (stall === "nsfw"))
            Addons.setNsfw(url, stall === "nsfw")
    }
    // (by the keyboard: up and down, or to the stall beside)
    function shift(url, dx, dy) {
        const here = stallOf(byUrl[url]), ids = stalls.map(s => s.id).concat(["nsfw"])
        const list = here === "nsfw" ? drawerUrls : stalls.find(s => s.id === here).urls
        const to = ids[ids.indexOf(here) + dx]
        const at = list.indexOf(url) + dy
        if (!to || at < 0 || (!dx && at >= list.length))
            return
        focusUrl = url
        if (to === "nsfw")
            drawer.shut = false
        place(url, to, at)
    }
    function take(url, slip, at) {
        const p = slip.mapFromItem(null, at.x, at.y)
        holdAt = p
        ghost.width = slip.width
        pointer = at
        const s = stallOf(byUrl[url])
        aimStall = s
        aimAt = (s === "nsfw" ? drawerUrls : stalls.find(x => x.id === s).urls).indexOf(url)
        taken = url
    }
    function shelfOf(id) {
        if (id === "nsfw")
            return drawer.shelf
        for (let i = 0; i < stallsAgain.count; ++i)
            if (stallsAgain.itemAt(i) && stallsAgain.itemAt(i).stall.id === id)
                return stallsAgain.itemAt(i).shelf
        return null
    }
    // the stall under a point of the window ("" none)
    function stallUnder(p) {
        const inside = (item) => { const q = item.mapFromItem(null, p.x, p.y); return q.x >= 0 && q.y >= 0 && q.x < item.width && q.y < item.height }
        if (inside(drawer))
            return "nsfw"
        for (let i = 0; i < stallsAgain.count; ++i)
            if (inside(stallsAgain.itemAt(i)))
                return stallsAgain.itemAt(i).stall.id
        return ""
    }
    function carry(at) {
        pointer = at
        const id = stallUnder(at) || aimStall
        const shelf = shelfOf(id)
        if (!shelf)
            return
        if (id === "nsfw")
            drawer.shut = false
        const middle = Qt.point(at.x - holdAt.x + ghost.width / 2, at.y - holdAt.y + Theme.dp(31))
        aimStall = id
        aimAt = shelf.slotAt(middle)
    }
    function drop() {
        const url = taken, stall = aimStall, at = aimAt
        letGo()
        const list = stall === "nsfw" ? drawerUrls : stalls.find(s => s.id === stall).urls
        if (list.indexOf(url) !== at)
            place(url, stall, at)
    }
    function letGo() { taken = ""; aimStall = "" }
    // (held near an edge: the page follows)
    Timer {
        interval: 16
        repeat: true
        running: root.taken.length > 0
        onTriggered: {
            const y = root.mapFromItem(null, root.pointer.x, root.pointer.y).y, edge = Theme.dp(64)
            const push = y < edge ? y - edge : y > root.height - edge ? y - root.height + edge : 0
            const to = Math.max(0, Math.min(Math.max(0, root.contentHeight - root.height), root.contentY + push * 0.2))
            if (push && to !== root.contentY) {
                root.contentY = to
                root.carry(root.pointer)
            }
        }
    }

    // ---- the stalls themselves ----
    property string pendingStall: ""
    // one just added: to the stall it was asked from
    function settle() {
        const stall = pendingStall, a = all[all.length - 1]
        pendingStall = ""
        if (stall && a && stallOf(a) !== stall)
            place(a.url, stall, 999)
    }
    function newStall() {
        namePrompt.placeholder = qsTr("Its name")
        namePrompt.acceptText = qsTr("Create")
        namePrompt.ask(Theme.sober ? qsTr("New group") : qsTr("Another stall"), (name) => {
            const used = kept.filter(s => s.tone).map(s => s.tone)
            const free = [3, 4, 5, 6].find(t => used.indexOf(t) < 0) || 3 + kept.length % 4
            keep(kept.concat([{ id: "s" + Date.now().toString(36), name: name, tone: free }]))
        })
    }
    function openNote(url) { note.show(url) }
    function openAdd(stall) { pendingStall = stall || ""; message = ""; failed = false; configureUrl = ""; addNote.open() }
    function openMenu(from, url) { rowMenu.url = url; rowMenu.popupAt(from, from.width - Theme.dp(220), from.height + Theme.dp(4)) }
    function openStallMenu(from, stall, index) { stallMenu.stall = stall; stallMenu.index = index; stallMenu.popupAt(from, 0, from.height + Theme.dp(4)) }

    // ---- what is ready to add ----
    readonly property var offered: {
        const out = NativeAddons.packages.map(p => ({ id: p.id, name: p.name, description: p.description, picture: p.icon, pkg: p, stall: offeredStall(p.resources || []),
                                                      added: all.some(a => a.url === p.url) }))
        out.unshift({ id: "sample", sample: true, stall: "watch", name: qsTr("Free Classics"), picture: "qrc:/sample/logo.png",
                      description: qsTr("Films in the public domain, to watch now"), added: Addons.sampleInstalled })
        return out.sort((a, b) => (a.added ? 1 : 0) - (b.added ? 1 : 0))
    }
    function offeredStall(resources) {
        const r = Array.from(resources).map(x => typeof x === "string" ? x : x.name)
        return r.indexOf("pages") >= 0 ? "read" : r.indexOf("catalog") >= 0 || r.indexOf("meta") >= 0 ? "watch" : "more"
    }
    function accept(offer) {
        message = ""
        failed = false
        if (offer.sample) {
            Addons.install(Addons.sampleUrl)
        } else {
            pendingNative = offer.pkg
            addNote.open()
        }
    }
    // not that one, after all
    function callOff() {
        const p = pendingNative
        pendingNative = null
        if (p && p.pendingFolder)
            NativeAddons.forgetFolder(p.id)
        if (p && p.pendingFile)
            NativeAddons.removePackage(p.id)
    }
    function importList() { failed = false; configureUrl = ""; message = Addons.importSet(); if (message) addNote.close() }
    function exportList(from) {
        failed = false
        configureUrl = ""
        if (all.some(a => !a.enabled))
            exportMenu.popupAt(from, 0, from.height + Theme.dp(8))
        else
            message = Addons.exportSet(false)
    }

    // ---- adding one ----
    property string message: ""
    property bool failed: false
    property string configureUrl: ""
    // one of ARIS's own (or a developer's, read from its folder), to be added
    // once what it may reach is read; its settings opened after, if it has any
    property var pendingNative: null
    property string settingsAfter: ""
    // ARIS's own that come with it, and the folders read, not added yet
    readonly property var ready: NativeAddons.packages.filter(p => !Addons.installed.some(a => a.url === p.url))
    function fromFolder() {
        failed = false
        configureUrl = ""
        const folder = Platform.pickFolder(qsTr("The folder of an Aris add-on"))
        if (folder === "")
            return
        const seen = NativeAddons.inspectFolder(folder)
        if (seen.error) {
            message = qsTr("That folder holds no Aris add-on: %1").arg(seen.error)
            failed = true
            return
        }
        // (one read from this folder before: kept if this is called off)
        const known = NativeAddons.packages.some(x => x.id === seen.id)
        const error = NativeAddons.addFolder(folder)
        if (error.length > 0) {
            message = error
            failed = true
            return
        }
        // (added already: read again; otherwise, asked first)
        if (Addons.installed.some(a => a.url === seen.url)) {
            message = qsTr("“%1” read again from its folder.").arg(seen.name)
            return
        }
        const p = NativeAddons.packages.find(x => x.id === seen.id)
        pendingNative = Object.assign({ pendingFolder: !known }, p)
        message = ""
        addNote.open()
    }
    // an add-on's file (.arise, or a .zip of its folder): installed into
    // ARIS's own folder; `path` given (a double click on it), or chosen
    function fromFile(path) {
        failed = false
        configureUrl = ""
        const file = path || Platform.pickAddonFile(qsTr("An Aris add-on’s file"))
        if (!file)
            return
        const r = NativeAddons.installPackage(file)
        if (r.error) {
            message = qsTr("That file was not installed: %1").arg(r.error)
            failed = true
            return
        }
        // (added already: its new files from now on; otherwise, asked first)
        if (Addons.installed.some(a => a.url === r.url)) {
            message = r.older ? qsTr("“%1” is now %2, older than the %3 it replaces.").arg(r.name).arg(r.version).arg(r.previous)
                    : r.previous && r.previous !== r.version ? qsTr("“%1” updated from %2 to %3.").arg(r.name).arg(r.previous).arg(r.version)
                    : qsTr("“%1” installed again from its file.").arg(r.name)
            failed = r.older
            return
        }
        const p = NativeAddons.packages.find(x => x.id === r.id)
        pendingNative = Object.assign({ pendingFile: r.isNew }, p)
        message = r.older ? qsTr("“%1” is now %2, older than the %3 it replaces.").arg(r.name).arg(r.version).arg(r.previous) : ""
        failed = r.older
        addNote.open()
    }
    // one opened from outside (double-clicked): taken when this page is up
    function takeOpened() {
        const path = NativeAddons.takePendingPackage()
        if (!path)
            return
        // (let go over a stall: there)
        pendingStall = Theme.fileDrop ? stallUnder(Theme.fileDrop) : ""
        Theme.fileDrop = null
        fromFile(path)
    }
    Component.onCompleted: Qt.callLater(takeOpened)
    Connections {
        target: NativeAddons
        function onPackageOpened() { if (root.visible) Qt.callLater(root.takeOpened) }
    }
    onVisibleChanged: if (visible) Qt.callLater(takeOpened)
    function addNative(p) {
        pendingNative = null
        if (p.settings && p.settings.length > 0)
            settingsAfter = p.id
        add(p.url)
    }
    function add(text) {
        const a = String(text || "").trim()
        if (a.length === 0)
            return
        message = qsTr("Asking it what it offers…")
        failed = false
        configureUrl = ""
        Addons.install(a)
    }
    Connections {
        target: Addons
        function onInstalled(name) {
            const reads = Addons.readingSources.some(s => s.name === name)
            root.message = reads ? qsTr("“%1” is in. Its works are in Read.").arg(name)
                                 : qsTr("“%1” is in. Its catalogs are in Discover.").arg(name)
            root.failed = false
            root.settle()
            addNote.close()
            // (one of ARIS's own with something to fill in: its settings now)
            if (root.settingsAfter.length > 0) {
                root.navigateTo("aset|" + (Addons.installed.find(a => a.native && NativeAddons.idOf(a.url) === root.settingsAfter) || { url: "" }).url)
                root.settingsAfter = ""
            }
        }
        function onInstallFailed(error, configureUrl) { root.message = error; root.configureUrl = configureUrl; root.failed = true; root.settingsAfter = "" }
    }
    // an add-on's address on the clipboard (not one already added)
    readonly property string clipAddress: {
        const t = Platform.clipboardText
        if (!/^[a-z][a-z0-9+.-]*:\/\/\S+\/manifest\.json(\?\S*)?$/i.test(t))
            return ""
        const https = t.replace(/^[a-z][a-z0-9+.-]*:/i, "https:")
        return Addons.installed.some(a => a.url === https || a.url === t) ? "" : t
    }

    Component.onDestruction: letGo()

    readonly property var plays: [
        { v: 3, t: qsTr("Balanced"), w: qsTr("Weighs the picture, how many people share it and the size together: good quality that starts well, without huge files.") },
        { v: 0, t: qsTr("Best picture"), w: qsTr("The best picture (4K, HDR, Atmos) with enough people sharing it.") },
        { v: 1, t: qsTr("Lighter files"), w: qsTr("1080p or less, the lighter files first.") },
        { v: 2, t: qsTr("Starts at once"), w: qsTr("The ones that start at once (direct links) first.") }]
    readonly property var play: plays.find(p => p.v === Settings.addonPreference) || plays[0]

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        y: Theme.dp(24)
        width: root.width - 2 * Theme.pageMargin
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.minimumHeight: Theme.dp(42)
            spacing: Theme.dp(8)
            Label {
                text: qsTr("Add-ons")
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(33)
                font.weight: Font.ExtraBold
                font.letterSpacing: -Theme.dp(0.6)
                color: Theme.ink
                Accessible.role: Accessible.Heading
            }
            Label {
                Layout.fillWidth: true
                Layout.leftMargin: Theme.dp(8)
                Layout.topMargin: Theme.dp(8)
                text: root.firstDay ? qsTr("%1 comes with none on.").arg(Theme.appName) : qsTr("The one on top goes first: in Discover, and when Aris asks.")
                font.pixelSize: Theme.dp(14)
                color: Theme.inkSoft
                elide: Text.ElideRight
            }
            PillButton {
                id: playButton
                iconText: Icons.chevron_down
                iconRight: true
                text: qsTr("On Play: %1").arg(root.play.t.toLowerCase())
                onClicked: playMenu.popupAt(playButton, 0, playButton.height + Theme.dp(6))
            }
            PillButton {
                accent: true
                iconText: Icons.add
                text: qsTr("Add")
                onClicked: root.openAdd("")
            }
            ToolButton {
                id: moreButton
                size: Theme.dp(38)
                radius: Theme.pill(size)
                iconText: Icons.ellipsis
                iconSize: Theme.dp(15)
                SoftRect { z: -1; anchors.fill: parent; radius: parent.radius; color: Theme.keyPaper(parent.hovered) }
                description: qsTr("More")
                onClicked: moreMenu.popupAt(moreButton, moreButton.width - Theme.dp(260), moreButton.height + Theme.dp(6))
            }
        }

        // what came of it
        Label {
            visible: root.message.length > 0 && !addNote.opened
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(8)
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(13.5)
            font.weight: root.failed ? Font.DemiBold : Font.Normal
            color: root.failed ? Theme.sections.video.deep : Theme.inkSoft
            text: root.message
        }

        // ---- paused (safe mode): turned back on all at once, or one by one ----
        SoftRect {
            id: pausedNote
            readonly property var suspects: SafeMode.suspects.filter(id => NativeAddons.paused.indexOf(id) >= 0)
            visible: NativeAddons.paused.length > 0
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(20)
            implicitHeight: pausedRow.implicitHeight + Theme.dp(32)
            radius: Theme.dp(18)
            color: Theme.notePaper
            border.width: 1
            border.color: Theme.alpha(Theme.sections.settings.deep, 0.35)
            // (taped on, like the notes)
            Rectangle {
                x: Theme.dp(40)
                y: -Theme.dp(8)
                width: Theme.dp(58)
                height: Theme.dp(18)
                radius: Theme.dp(3)
                rotation: -3
                antialiasing: true
                color: Theme.alpha(Theme.sections.settings.fill, 0.9)
            }
            RowLayout {
                id: pausedRow
                x: Theme.dp(20)
                y: Theme.dp(16)
                width: parent.width - Theme.dp(40)
                spacing: Theme.dp(16)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(3)
                    Label {
                        text: qsTr("Safe mode").toUpperCase()
                        font.family: Theme.cineFamily
                        font.pixelSize: Theme.dp(11)
                        font.weight: Font.DemiBold
                        font.letterSpacing: Theme.dp(1.2)
                        color: Theme.dark ? Theme.sections.settings.deep : Theme.sections.settings.onFill
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Your Aris add-ons are paused")
                        font.pixelSize: Theme.dp(16)
                        font.weight: Font.Bold
                        color: Theme.ink
                        wrapMode: Text.Wrap
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(13)
                        color: Theme.inkSoft
                        text: (pausedNote.suspects.length > 0
                               ? qsTr("%1 was working when Aris stopped answering: leave it for last.").arg(root.namesOf(pausedNote.suspects)) + " "
                               : "")
                              + qsTr("Their scripts do not run until you turn them back on, here or one by one in their tickets.")
                    }
                }
                PillButton {
                    visible: pausedNote.suspects.length > 0 && pausedNote.suspects.length < NativeAddons.paused.length
                    text: qsTr("All but That One")
                    onClicked: root.resumeAllBut(pausedNote.suspects)
                }
                PillButton {
                    accent: true
                    text: qsTr("Turn All Back On")
                    onClicked: NativeAddons.resume("")
                }
            }
        }

        GridLayout {
            id: market
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(20)
            // (one row of stalls: as tall as the page)
            readonly property bool oneRow: root.shownStalls.length <= columns
            Layout.minimumHeight: oneRow ? Math.max(0, root.height - root.bottomInset - column.y - y - Theme.dp(20) - drawer.implicitHeight - Theme.dp(50) - (root.firstDay ? Theme.dp(100) : 0)) : 0
            columns: Math.max(1, Math.min(Math.max(3, root.shownStalls.length), Math.floor((column.width + columnSpacing) / (Theme.dp(300) + columnSpacing))))
            columnSpacing: Theme.dp(22)
            rowSpacing: Theme.dp(22)
            Repeater {
                id: stallsAgain
                model: root.shownStalls
                delegate: AddonStall {
                    required property string modelData
                    required property int index
                    market: root
                    spot: index
                    stall: root.stalls.find(s => s.id === modelData) || ({ id: modelData, urls: [] })
                    last: index === root.shownStalls.length - 1
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                }
            }
        }

        // ---- the NSFW ones: a drawer, shut until it is opened ----
        SoftRect {
            id: drawer
            property bool shut: true
            readonly property alias shelf: drawerShelf
            readonly property bool aimed: root.taken.length > 0 && root.aimStall === "nsfw"
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(20)
            implicitHeight: Theme.dp(54) + (shut ? 0 : drawerBody.implicitHeight + Theme.dp(16))
            Behavior on implicitHeight { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            radius: Theme.dp(20)
            clip: true
            color: Theme.alpha(Theme.ink, aimed ? 0.14 : 0.08)
            Behavior on color { ColorAnimation { duration: 140 } }
            T.AbstractButton {
                id: pull
                width: parent.width
                height: Theme.dp(54)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                text: "NSFW"
                Accessible.name: "NSFW, " + root.drawerUrls.length
                Accessible.description: drawer.shut ? qsTr("Open the drawer") : qsTr("Shut the drawer")
                onClicked: drawer.shut = !drawer.shut
                background: SoftRect {
                    radius: drawer.radius
                    color: Theme.alpha(Theme.ink, pull.hovered ? 0.05 : 0)
                    border.width: pull.visualFocus ? Theme.dp(2) : 0
                    border.color: Theme.ink
                }
                contentItem: Item {
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.dp(20)
                        anchors.rightMargin: Theme.dp(10)
                        spacing: Theme.dp(10)
                        Label {
                            text: "NSFW"
                            font.family: Theme.displayFamily
                            font.pixelSize: Theme.dp(17)
                            font.weight: Font.Bold
                            color: Theme.ink
                        }
                        Label {
                            text: root.drawerUrls.length
                            font.pixelSize: Theme.dp(14)
                            font.weight: Font.Bold
                            color: Theme.inkSoft
                        }
                        // (its handle)
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Rectangle {
                                anchors.centerIn: parent
                                width: Theme.dp(64)
                                height: Theme.dp(7)
                                radius: height / 2
                                color: Theme.alpha(Theme.ink, pull.hovered ? 0.36 : 0.22)
                            }
                        }
                        NsfwButton { visible: root.drawerUrls.length > 0 && !drawer.shut; implicitHeight: Theme.dp(32); onPicture: true }
                        IconLabel {
                            text: Icons.chevron_down
                            font.pixelSize: Theme.dp(14)
                            color: Theme.inkSoft
                            rotation: drawer.shut ? 0 : 180
                            Behavior on rotation { NumberAnimation { duration: 180 } }
                            Layout.rightMargin: Theme.dp(8)
                        }
                    }
                }
            }
            Column {
                id: drawerBody
                visible: !drawer.shut
                x: Theme.dp(16)
                y: Theme.dp(56)
                width: parent.width - Theme.dp(32)
                Label {
                    visible: root.drawerUrls.length === 0 && !drawer.aimed
                    width: parent.width
                    leftPadding: Theme.dp(4)
                    bottomPadding: Theme.dp(8)
                    text: qsTr("Drag here the ones you want out of sight. They stay out of Discover, Home and the search until you press NSFW.")
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(14)
                    color: Theme.inkSoft
                }
                AddonShelf {
                    id: drawerShelf
                    width: parent.width
                    market: root
                    stall: "nsfw"
                    told: root.drawerUrls
                    across: Math.max(1, Math.floor(width / Theme.dp(300)))
                }
            }
        }

        // the first day: making them
        SoftRect {
            visible: root.firstDay
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(20)
            implicitHeight: makeRow.implicitHeight + Theme.dp(36)
            radius: Theme.dp(22)
            color: Theme.notePaper
            RowLayout {
                id: makeRow
                x: Theme.dp(26)
                y: Theme.dp(18)
                width: parent.width - Theme.dp(46)
                spacing: Theme.dp(8)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Label { text: qsTr("Do you make your own?"); font.pixelSize: Theme.dp(17); font.weight: Font.Bold; color: Theme.ink }
                    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Two files are enough. The guide takes you to the first one in ten minutes."); font.pixelSize: Theme.dp(14); color: Theme.inkSoft }
                }
                PillButton { accent: true; text: qsTr("Read the guide"); onClicked: Qt.openUrlExternally(root.guide) }
                PillButton { text: qsTr("Open its folder…"); onClicked: root.fromFolder() }
            }
        }
        Label {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(18)
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(12.5)
            color: Theme.inkSoft
            text: qsTr("An add-on sees what you look for in it and what of it you open. Stremio is a trademark of Smart Code OOD; %1 is not affiliated with it.").arg(Theme.appName)
        }
    }

    // the one taken, under the pointer
    Shade {
        visible: ghost.visible
        z: 99
        target: ghost
        rotation: ghost.rotation
        cornerRadius: ghost.radius
        color: Theme.shadowColor
        strength: 0.34
        spread: Theme.dp(22)
        offsetY: Theme.dp(12)
    }
    AddonSlip {
        id: ghost
        ghost: true
        visible: root.taken.length > 0
        z: 100
        readonly property point at: { root.contentY; return root.contentItem.mapFromItem(null, root.pointer.x, root.pointer.y) }
        x: at.x - root.holdAt.x
        y: at.y - root.holdAt.y
        addon: root.byUrl[root.taken] || ({})
        words: root.wordsOf(addon)
        paused: root.isPaused(addon)
        rotation: Theme.tilt(-2)
    }

    readonly property string guide: "https://github.com/inseyven/aris-player/blob/main/docs/" + (Qt.locale().name.substring(0, 2) === "es" ? "es/primer-addon.md" : "en/first-addon.md")
    AddonNote {
        id: note
        paused: !!addon && root.isPaused(addon)
        onSettingsWanted: root.navigateTo("aset|" + url)
        onMessage: (text) => root.message = text
    }
    AddonAddNote { id: addNote; market: root }
    NamePrompt { id: namePrompt }

    GlassMenu {
        id: playMenu
        parent: T.Overlay.overlay
        themed: true
        width: Theme.dp(280)
        GlassMenu.Header { text: qsTr("When you press Play") }
        Repeater {
            model: root.plays
            delegate: GlassMenu.Entry {
                required property var modelData
                readonly property var menu: playMenu
                text: modelData.t
                checked: Settings.addonPreference === modelData.v
                closeOnClick: false
                onClicked: Settings.addonPreference = modelData.v
            }
        }
        Label {
            Layout.fillWidth: true
            leftPadding: Theme.dp(12)
            rightPadding: Theme.dp(12)
            topPadding: Theme.dp(6)
            bottomPadding: Theme.dp(8)
            wrapMode: Text.Wrap
            text: root.play.w
            font.pixelSize: Theme.dp(12.5)
            color: Theme.inkSoft
        }
    }
    GlassMenu {
        id: moreMenu
        parent: T.Overlay.overlay
        themed: true
        width: Theme.dp(260)
        GlassMenu.Entry { text: qsTr("Import a list…"); onClicked: root.importList() }
        GlassMenu.Entry { visible: root.all.length > 0; text: qsTr("Export my list…"); onClicked: Qt.callLater(() => root.exportList(moreButton)) }
        GlassMenu.Separator { }
        GlassMenu.Entry { text: qsTr("One of mine, from its folder…"); onClicked: root.fromFolder() }
        GlassMenu.Entry { text: qsTr("How to make one"); onClicked: Qt.openUrlExternally(root.guide) }
    }
    // what goes to the file
    GlassMenu {
        id: exportMenu
        parent: T.Overlay.overlay
        themed: true
        width: Theme.dp(240)
        readonly property int on: Addons.installed.filter(a => a.enabled).length
        GlassMenu.Entry {
            text: qsTr("The ones turned on (%1)").arg(exportMenu.on)
            onClicked: root.message = Addons.exportSet(true)
        }
        GlassMenu.Entry {
            text: qsTr("All of them (%1)").arg(Addons.installed.length)
            onClicked: root.message = Addons.exportSet(false)
        }
    }
    // a stall's
    GlassMenu {
        id: stallMenu
        parent: T.Overlay.overlay
        themed: true
        width: Theme.dp(230)
        property var stall: ({})
        property int index: 0
        function go(by) {
            const list = root.kept.slice(), s = list.splice(index, 1)[0]
            list.splice(index + by, 0, s)
            root.keep(list)
            Addons.arrange(root.placed("", "", 0))
        }
        GlassMenu.Entry {
            text: qsTr("Rename…")
            onClicked: {
                const id = stallMenu.stall.id
                namePrompt.acceptText = qsTr("Rename")
                namePrompt.placeholder = qsTr("Its name")
                namePrompt.ask(qsTr("Rename"), (name) => root.keep(root.kept.map(s => s.id === id ? Object.assign({}, s, { name: name }) : s)), stallMenu.stall.title)
            }
        }
        GlassMenu.Entry { visible: stallMenu.index > 0; text: qsTr("Move before"); onClicked: stallMenu.go(-1) }
        GlassMenu.Entry { visible: stallMenu.index < root.stalls.length - 1; text: qsTr("Move after"); onClicked: stallMenu.go(1) }
        GlassMenu.Separator { visible: (stallMenu.stall.urls || []).length > 0 }
        GlassMenu.Entry {
            visible: (stallMenu.stall.urls || []).some(u => !(root.byUrl[u] || {}).enabled)
            text: qsTr("Turn all on")
            onClicked: stallMenu.stall.urls.forEach(u => Addons.setEnabled(u, true))
        }
        GlassMenu.Entry {
            visible: (stallMenu.stall.urls || []).some(u => (root.byUrl[u] || {}).enabled)
            text: qsTr("Turn all off")
            onClicked: stallMenu.stall.urls.forEach(u => Addons.setEnabled(u, false))
        }
        GlassMenu.Separator { visible: !!stallMenu.stall.own }
        GlassMenu.Entry {
            visible: !!stallMenu.stall.own
            text: Theme.sober ? qsTr("Undo the group") : qsTr("Take the stall down")
            // (its add-ons go back where they were)
            onClicked: root.keep(root.kept.filter(s => s.id !== stallMenu.stall.id))
        }
    }
    // an add-on's, with the right button
    GlassMenu {
        id: rowMenu
        parent: T.Overlay.overlay
        themed: true
        width: Theme.dp(220)
        property string url: ""
        readonly property var addon: root.byUrl[url] || null
        readonly property string here: addon ? root.stallOf(addon) : ""
        readonly property var beside: here === "nsfw" ? root.drawerUrls : (root.stalls.find(s => s.id === here) || { urls: [] }).urls
        readonly property int spot: beside.indexOf(url)
        GlassMenu.Entry { text: qsTr("Settings"); onClicked: root.navigateTo("aset|" + rowMenu.url) }
        GlassMenu.Separator { }
        GlassMenu.Entry { visible: rowMenu.spot > 0; text: qsTr("Put it first"); onClicked: root.place(rowMenu.url, rowMenu.here, 0) }
        GlassMenu.Entry { visible: rowMenu.spot > 0; text: qsTr("Move up"); onClicked: root.place(rowMenu.url, rowMenu.here, rowMenu.spot - 1) }
        GlassMenu.Entry { visible: rowMenu.spot >= 0 && rowMenu.spot < rowMenu.beside.length - 1; text: qsTr("Move down"); onClicked: root.place(rowMenu.url, rowMenu.here, rowMenu.spot + 1) }
        Repeater {
            model: root.stalls
            delegate: GlassMenu.Entry {
                required property var modelData
                readonly property var menu: rowMenu
                visible: modelData.id !== rowMenu.here && !(rowMenu.addon && rowMenu.addon.adult)
                text: qsTr("To “%1”").arg(modelData.title)
                onClicked: root.place(rowMenu.url, modelData.id, 999)
            }
        }
        GlassMenu.Entry { visible: rowMenu.here !== "nsfw"; text: qsTr("To the NSFW drawer"); onClicked: root.place(rowMenu.url, "nsfw", 999) }
        GlassMenu.Separator { }
        GlassMenu.Entry { text: qsTr("Remove"); onClicked: { root.message = ""; Addons.remove(rowMenu.url) } }
    }
    // ARIS's own add-ons by their ids: their names, as shown
    function namesOf(ids) {
        return ids.map(id => (NativeAddons.packages.find(p => p.id === id) || { name: id }).name).join(", ")
    }
    function resumeAllBut(ids) {
        for (const id of Array.from(NativeAddons.paused))
            if (ids.indexOf(id) < 0)
                NativeAddons.resume(id)
    }
}
