// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the add-ons, a section of the rail's online side — one added by its
// address, then each one there is as a ticket: its stub in its own note
// color (its logo or its initials, its version, a strip of tape), what it
// gives, a perforated line, and its switches (on, in Discover, a tab of
// Video). Grouped by what they give: to watch, to read, links and subtitles.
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
    contentHeight: column.implicitHeight + bottomInset + Theme.dp(56)
    function toTop() { contentY = originY }

    readonly property var sec: Theme.section("addons")
    readonly property color ink: Theme.dark ? sec.deep : sec.onFill
    function reads(a) { return (a.resources || []).indexOf("pages") >= 0 }
    readonly property var all: Addons.installed
    readonly property var toWatch: all.filter(a => !reads(a) && !a.linksOnly && a.hasCatalogs)
    readonly property var toRead: all.filter(a => reads(a))
    readonly property var others: all.filter(a => !reads(a) && (a.linksOnly || !a.hasCatalogs))
    readonly property int columns: width > Theme.dp(1060) ? 2 : 1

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
    }
    // one opened from outside (double-clicked): taken when this page is up
    function takeOpened() {
        const path = NativeAddons.takePendingPackage()
        if (path)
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
        const a = (text === undefined ? address.text : text).trim()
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
            address.text = ""
            // (one of ARIS's own with something to fill in: its settings now)
            if (root.settingsAfter.length > 0) {
                nativeSettings.openFor(root.settingsAfter)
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

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: 0

        HeaderCard {
            Layout.fillWidth: true
            section: "addons"
            showPlus: false
            windowKind: "none"
            cardHeight: Theme.dp(176) + Theme.dp(58)
            eyebrow: root.all.length === 1 ? qsTr("1 add-on") : root.all.length > 1 ? qsTr("%1 add-ons").arg(root.all.length) : ""
            title: qsTr("Add-ons")
            subtitle: qsTr("What you watch and read online comes through them. %1 starts with none, and keeps what you watch to itself.").arg(Theme.appName)

            // its address, pasted, and Add
            // (the other ways in under it, beside the market)
            GridLayout {
                Layout.topMargin: Theme.dp(12)
                columns: 1
                columnSpacing: Theme.dp(10)
                rowSpacing: Theme.dp(10)
            RowLayout {
                spacing: Theme.dp(10)
                SoftRect {
                    Layout.preferredWidth: Math.min(Theme.dp(370), root.width * (0.32))
                    Layout.preferredHeight: Theme.dp(42)
                    radius: Theme.dp(14)
                    color: Theme.alpha(Theme.paper, Theme.dark ? 0.35 : 0.7)
                    border.width: address.activeFocus ? Theme.dp(2) : Math.max(1, Theme.dp(1.5))
                    border.color: Theme.alpha(root.ink, address.activeFocus ? 0.6 : 0.3)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.dp(12)
                        anchors.rightMargin: Theme.dp(12)
                        spacing: Theme.dp(10)
                        SectionGlyph {
                            section: "addons"
                            size: Theme.dp(17)
                            color: root.ink
                        }
                        TextInput {
                            id: address
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            verticalAlignment: TextInput.AlignVCenter
                            clip: true
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.dp(14)
                            color: Theme.ink
                            selectByMouse: true
                            Accessible.role: Accessible.EditableText
                            Accessible.name: qsTr("An add-on's address")
                            onAccepted: root.add()
                            Label {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: address.text.length === 0
                                text: qsTr("Paste an add-on's address (…/manifest.json)")
                                color: Theme.inkSoft
                                font.pixelSize: Theme.dp(14)
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
                InkButton {
                    text: qsTr("Add")
                    enabled: address.text.trim().length > 0 && !Addons.installing
                    onClicked: root.add()
                }
                InkButton {
                    visible: root.clipAddress.length > 0 && address.text.length === 0
                    outlined: true
                    text: qsTr("Add the one you copied")
                    onClicked: root.add(root.clipAddress)
                }
                Item { Layout.fillWidth: true }
            }
            RowLayout {
                spacing: Theme.dp(10)
                // an add-on's file (.arise, or a zip of its folder)
                InkButton {
                    outlined: true
                    text: qsTr("From a file…")
                    onClicked: root.fromFile("")
                    Tip {
                        text: qsTr("Install an Aris add-on from its file (.arise, or a .zip of its folder)")
                        visible: parent.hovered
                        delay: 500
                        y: parent.height + Theme.dp(8)
                    }
                }
                // (a developer's: an ARIS add-on being made, read from its folder)
                InkButton {
                    outlined: true
                    text: qsTr("From a folder…")
                    onClicked: root.fromFolder()
                    Tip {
                        text: qsTr("Add an Aris add-on you are making, read from its folder (for developers)")
                        visible: parent.hovered
                        delay: 500
                        y: parent.height + Theme.dp(8)
                    }
                }
                // the whole set, from and to a file
                InkButton {
                    outlined: true
                    text: qsTr("Import…")
                    onClicked: { root.failed = false; root.configureUrl = ""; root.message = Addons.importSet() }
                }
                InkButton {
                    id: exportButton
                    visible: Addons.installed.length > 0
                    outlined: true
                    text: qsTr("Export…")
                    onClicked: {
                        root.failed = false
                        root.configureUrl = ""
                        if (Addons.installed.some(a => !a.enabled))
                            exportMenu.popupAt(exportButton, 0, exportButton.height + Theme.dp(8))
                        else
                            root.message = Addons.exportSet(false)
                    }
                }
                NsfwButton {
                    Layout.preferredHeight: exportButton.implicitHeight
                    tone: Theme.ink
                    onPicture: true
                }
            }
            }
        }

        // what came of it
        Label {
            visible: root.message.length > 0
            Layout.fillWidth: true
            Layout.topMargin: -Theme.dp(10)
            Layout.bottomMargin: Theme.dp(14)
            Layout.leftMargin: Theme.dp(6)
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(13.5)
            font.weight: root.failed ? Font.DemiBold : Font.Normal
            color: root.failed ? Theme.sections.video.deep : Theme.inkSoft
            text: root.message
        }
        Label {
            visible: root.configureUrl.length > 0
            Layout.leftMargin: Theme.dp(6)
            Layout.bottomMargin: Theme.dp(14)
            text: qsTr("Open its setup page")
            font.pixelSize: Theme.dp(13)
            font.weight: Font.DemiBold
            font.underline: true
            color: root.ink
            Accessible.role: Accessible.Link
            MouseArea {
                anchors.fill: parent
                anchors.margins: -Theme.dp(6)
                cursorShape: Qt.PointingHandCursor
                onClicked: Qt.openUrlExternally(root.configureUrl)
            }
        }

        // ---- paused (safe mode): turned back on all at once, or one by one ----
        SoftRect {
            id: pausedNote
            readonly property var suspects: SafeMode.suspects.filter(id => NativeAddons.paused.indexOf(id) >= 0)
            visible: NativeAddons.paused.length > 0
            Layout.fillWidth: true
            Layout.bottomMargin: Theme.dp(26)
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
                InkButton {
                    visible: pausedNote.suspects.length > 0 && pausedNote.suspects.length < NativeAddons.paused.length
                    outlined: true
                    text: qsTr("All but That One")
                    onClicked: root.resumeAllBut(pausedNote.suspects)
                }
                InkButton {
                    text: qsTr("Turn All Back On")
                    onClicked: NativeAddons.resume("")
                }
            }
        }

        // ---- ready to add: the sample, ARIS's own, the folders read ----
        ColumnLayout {
            visible: root.ready.length > 0 || !Addons.sampleInstalled || !!root.pendingNative
            Layout.fillWidth: true
            Layout.bottomMargin: Theme.dp(26)
            spacing: Theme.dp(14)
            Label {
                text: qsTr("Ready to add")
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(22)
                font.weight: Font.Bold
                color: Theme.ink
            }
            SampleAddonCard {
                visible: !Addons.sampleInstalled
                Layout.fillWidth: true
            }
            GridLayout {
                // (nothing in it: no room kept)
                visible: root.ready.length > 0 || !!root.pendingNative
                Layout.fillWidth: true
                columns: root.columns
                columnSpacing: Theme.dp(18)
                rowSpacing: Theme.dp(16)
                Repeater {
                    model: root.ready
                    delegate: OwnCard {
                        required property var modelData
                        pkg: modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                    }
                }
                // (one from a folder, read just now: asked here)
                OwnCard {
                    visible: !!root.pendingNative && !root.ready.some(p => p.id === root.pendingNative.id)
                    pkg: root.pendingNative || ({})
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                }
            }
        }

        // none yet
        Item {
            visible: root.all.length === 0
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.dp(220)
            EmptyState {
                glyph: Icons.stream
                text: qsTr("An add-on is a web service with catalogs, and with links to play or pages to read. Paste one's address above: its films and series come into Discover, its manga and comics into Read.")
            }
        }

        Group { title: qsTr("To Watch"); tint: Theme.sections.discover; addons: root.toWatch }
        Group { title: qsTr("To Read"); tint: Theme.sections.read; addons: root.toRead }
        Group { title: qsTr("Links and Subtitles"); tint: Theme.sections.music; addons: root.others }

        // what Play takes of their links
        Label {
            visible: root.toWatch.length + root.others.length > 0
            Layout.topMargin: Theme.dp(18)
            text: qsTr("When you press Play")
            font.family: Theme.displayFamily
            font.pixelSize: Theme.dp(20)
            font.weight: Font.Bold
            color: Theme.ink
        }
        Flow {
            visible: root.toWatch.length + root.others.length > 0
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(10)
            spacing: Theme.dp(6)
            Repeater {
                model: [{ v: 3, t: qsTr("Balanced") }, { v: 0, t: qsTr("Best picture") }, { v: 1, t: qsTr("Lighter files") },
                        { v: 2, t: qsTr("Starts at once") }]
                delegate: NoteChip {
                    required property var modelData
                    text: modelData.t
                    selected: Settings.addonPreference === modelData.v
                    Accessible.role: Accessible.RadioButton
                    onClicked: Settings.addonPreference = modelData.v
                }
            }
        }
        Label {
            visible: root.toWatch.length + root.others.length > 0
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(8)
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(13)
            color: Theme.inkSoft
            text: [qsTr("The best picture (4K, HDR, Atmos) with enough people sharing it."),
                   qsTr("1080p or less, the lighter files first."),
                   qsTr("The ones that start at once (direct links) first."),
                   qsTr("Weighs the picture, how many people share it and the size together: good quality that starts well, without huge files.")][Settings.addonPreference] || ""
        }

        // what they are
        Label {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(26)
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(12.5)
            color: Theme.inkSoft
            text: qsTr("%1 starts with no add-ons and draws it all; an add-on sees what you look for and play. Stremio is a trademark of Smart Code OOD; %1 is not affiliated with it.").arg(Theme.appName)
        }
    }

    // ---- a group of tickets ----
    component Group: ColumnLayout {
        id: group
        property string title
        property var tint
        property var addons: []
        visible: addons.length > 0
        Layout.fillWidth: true
        Layout.bottomMargin: Theme.dp(26)
        spacing: Theme.dp(14)
        RowLayout {
            spacing: Theme.dp(10)
            Label {
                text: group.title
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(22)
                font.weight: Font.Bold
                color: Theme.dark ? group.tint.deep : Theme.ink
            }
            Label {
                text: group.addons.length
                font.family: Theme.cineFamily
                font.pixelSize: Theme.dp(15)
                font.weight: Font.Bold
                color: Theme.inkSoft
            }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: root.columns
            columnSpacing: Theme.dp(18)
            rowSpacing: Theme.dp(16)
            Repeater {
                model: group.addons
                delegate: Ticket {
                    required property var modelData
                    addon: modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                }
            }
        }
    }

    // ---- one of ARIS's own (or a folder's), not added: Add, and before it
    // what it may reach ----
    component OwnCard: SoftRect {
        id: own
        property var pkg: ({})
        readonly property bool asking: !!root.pendingNative && root.pendingNative.id === pkg.id
        readonly property bool dev: (pkg.folder || "").length > 0
        readonly property bool fromFile: pkg.installed === true
        readonly property var tint: Theme.sections.lists
        implicitHeight: ownColumn.implicitHeight + Theme.dp(28)
        radius: Theme.dp(18)
        color: Theme.notePaper
        border.width: own.asking ? Theme.dp(2) : 0
        border.color: Theme.alpha(own.tint.deep, 0.5)
        ColumnLayout {
            id: ownColumn
            x: Theme.dp(14)
            y: Theme.dp(14)
            width: parent.width - Theme.dp(28)
            spacing: Theme.dp(10)
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(12)
                SoftRect {
                    Layout.preferredWidth: Theme.dp(46)
                    Layout.preferredHeight: Theme.dp(46)
                    radius: Theme.dp(12)
                    color: ownIcon.status === Image.Ready ? "transparent" : own.tint.fill
                    Label {
                        anchors.centerIn: parent
                        visible: ownIcon.status !== Image.Ready
                        text: String(own.pkg.name || "?").charAt(0).toUpperCase()
                        font.family: Theme.cineFamily
                        font.pixelSize: Theme.dp(24)
                        font.weight: Font.Bold
                        color: own.tint.onFill
                    }
                    RoundedImage {
                        id: ownIcon
                        anchors.fill: parent
                        radius: Theme.dp(12)
                        source: own.pkg.icon || ""
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(1)
                    Label {
                        text: (own.dev ? qsTr("In development") : own.fromFile ? qsTr("From a file") : qsTr("From Aris")).toUpperCase()
                        font.family: Theme.cineFamily
                        font.pixelSize: Theme.dp(11)
                        font.weight: Font.DemiBold
                        font.letterSpacing: Theme.dp(1.2)
                        color: Theme.dark ? own.tint.deep : own.tint.onFill
                    }
                    Label {
                        Layout.fillWidth: true
                        text: own.pkg.name || ""
                        font.pixelSize: Theme.dp(15)
                        font.weight: Font.Bold
                        color: Theme.ink
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: own.pkg.description || ""
                        font.pixelSize: Theme.dp(12.5)
                        color: Theme.inkSoft
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }
                InkButton {
                    visible: !own.asking
                    text: qsTr("Add")
                    enabled: !Addons.installing
                    onClicked: { root.message = ""; root.pendingNative = own.pkg }
                }
                ToolButton {
                    visible: own.dev && !own.asking
                    size: Theme.dp(30)
                    radius: size / 2
                    iconText: Icons.close
                    iconSize: Theme.dp(10)
                    iconColor: Theme.inkSoft
                    description: qsTr("Forget this folder")
                    onClicked: NativeAddons.forgetFolder(own.pkg.id)
                }
                ToolButton {
                    visible: own.fromFile && !own.asking
                    size: Theme.dp(30)
                    radius: size / 2
                    iconText: Icons.close
                    iconSize: Theme.dp(10)
                    iconColor: Theme.inkSoft
                    description: qsTr("Delete its files")
                    onClicked: NativeAddons.removePackage(own.pkg.id)
                }
            }
            // before it is added: what it may reach
            Label {
                visible: own.asking
                Layout.fillWidth: true
                text: qsTr("It runs inside Aris, closed off from your files and programs. It can only:")
                font.pixelSize: Theme.dp(13.5)
                color: Theme.inkSoft
                wrapMode: Text.Wrap
            }
            Repeater {
                model: own.asking ? (own.pkg.permissions || []) : []
                delegate: Label {
                    required property string modelData
                    Layout.fillWidth: true
                    text: "•  " + modelData
                    font.pixelSize: Theme.dp(13.5)
                    font.weight: Font.DemiBold
                    color: Theme.ink
                    wrapMode: Text.Wrap
                }
            }
            RowLayout {
                visible: own.asking
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                Item { Layout.fillWidth: true }
                InkButton {
                    outlined: true
                    text: qsTr("Cancel")
                    onClicked: {
                        // (a folder read for this: not kept)
                        if (root.pendingNative && root.pendingNative.pendingFolder)
                            NativeAddons.forgetFolder(root.pendingNative.id)
                        // (a file installed for this: its files gone)
                        if (root.pendingNative && root.pendingNative.pendingFile)
                            NativeAddons.removePackage(root.pendingNative.id)
                        root.pendingNative = null
                    }
                }
                InkButton {
                    text: qsTr("Add It")
                    enabled: !Addons.installing
                    onClicked: root.addNative(root.pendingNative)
                }
            }
        }
    }

    // ---- one add-on: a ticket ----
    component Ticket: Item {
        id: ticket
        property var addon
        readonly property int index: Addons.installed.findIndex(a => a.url === addon.url)
        readonly property var tint: Theme.addonTint(addon, index)
        readonly property bool on: addon.enabled
        // (one of ARIS's own, paused by safe mode)
        readonly property string nativeId: addon.native ? NativeAddons.idOf(addon.url) : ""
        readonly property bool paused: nativeId.length > 0 && NativeAddons.paused.indexOf(nativeId) >= 0
        readonly property bool watches: !root.reads(addon) && addon.hasCatalogs
        readonly property bool inDiscover: Settings.discoverHidden.indexOf(addon.url) < 0
        readonly property bool inVideo: Addons.tabs.some(t => t.url === addon.url)
        function setInDiscover(v) {
            const list = Settings.discoverHidden.filter(u => u !== addon.url)
            if (!v)
                list.push(addon.url)
            Settings.discoverHidden = list
        }
        readonly property real stubWidth: Theme.dp(96)
        readonly property real sideWidth: Theme.dp(186)
        implicitHeight: Math.max(Theme.dp(118), body.implicitHeight + Theme.dp(28), side.implicitHeight + Theme.dp(24))
        readonly property string initials: {
            const words = String(addon.name || "?").replace(/[^A-Za-z0-9\u00C0-\u024F ]/g, " ").trim().split(/\s+/)
            return (words.length > 1 ? words[0].charAt(0) + words[1].charAt(0) : String(addon.name || "?").slice(0, 2)).toUpperCase()
        }

        Shade {
            target: paper
            cornerRadius: paper.radius
            color: Theme.shadowColor
            strength: ticket.on ? 0.1 : 0.04
            spread: Theme.dp(12)
            offsetY: Theme.dp(5)
        }
        SoftRect {
            id: paper
            anchors.fill: parent
            radius: Theme.dp(18)
            color: ticketHover.hovered ? Theme.mix(Theme.notePaper, Theme.ink, 0.025) : Theme.notePaper
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        HoverHandler { id: ticketHover }

        // its stub: the note color, the logo or initials, the version
        // (off: the stub and what it gives, faded as one; its switches as they are)
        Item {
            id: stub
            width: ticket.stubWidth
            height: parent.height
            opacity: ticket.on ? 1 : 0.42
            layer.enabled: !ticket.on
            Behavior on opacity { NumberAnimation { duration: 180 } }
            SoftRect {
                anchors.fill: parent
                radius: paper.radius
                color: ticket.tint.fill
                // (square where it meets the rest)
                Rectangle {
                    anchors.right: parent.right
                    width: parent.radius
                    height: parent.height
                    color: parent.color
                }
            }
            Column {
                anchors.centerIn: parent
                spacing: Theme.dp(4)
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Theme.dp(46)
                    height: Theme.dp(40)
                    RoundedImage {
                        id: logo
                        anchors.centerIn: parent
                        width: Theme.dp(40)
                        height: width
                        radius: Theme.dp(10)
                        source: ticket.addon.logo || ""
                        fillMode: Image.PreserveAspectFit
                        visible: status === Image.Ready
                    }
                    Label {
                        anchors.centerIn: parent
                        visible: logo.status !== Image.Ready
                        text: ticket.initials
                        font.family: Theme.cineFamily
                        font.pixelSize: Theme.dp(30)
                        font.weight: Font.Bold
                        font.letterSpacing: Theme.dp(1)
                        color: ticket.tint.onFill
                    }
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: (ticket.addon.version || "").length > 0
                    text: "v" + ticket.addon.version
                    font.family: Theme.cineFamily
                    font.pixelSize: Theme.dp(11)
                    font.weight: Font.DemiBold
                    font.letterSpacing: Theme.dp(0.8)
                    color: Theme.alpha(ticket.tint.onFill, 0.75)
                }
            }
            // a strip of tape across its top
            Rectangle {
                visible: !Theme.sober
                x: Theme.dp(18)
                y: -Theme.dp(7)
                width: Theme.dp(54)
                height: Theme.dp(17)
                radius: Theme.dp(2)
                rotation: -5
                antialiasing: true
                color: Theme.alpha(Theme.dark ? "#F4E8C8" : "#FFFFFF", Theme.dark ? 0.3 : 0.55)
            }
        }

        // what it is and gives
        ColumnLayout {
            id: body
            x: ticket.stubWidth + Theme.dp(16)
            width: ticket.width - ticket.stubWidth - ticket.sideWidth - Theme.dp(32)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.dp(5)
            opacity: ticket.on ? 1 : 0.55
            Behavior on opacity { NumberAnimation { duration: 180 } }
            // (its name, or anywhere on it: its page)
            MouseArea {
                id: bodyArea
                parent: ticket
                x: body.x
                y: body.y
                width: body.width
                height: body.height
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.navigateTo("aset|" + ticket.addon.url)
            }
            Label {
                Layout.fillWidth: true
                text: ticket.addon.name
                font.underline: bodyArea.containsMouse
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(18)
                font.weight: Font.ExtraBold
                color: Theme.ink
                elide: Text.ElideRight
            }
            Label {
                Layout.fillWidth: true
                text: ticket.addon.linksOnly ? qsTr("Links to play, for the films and series of the others")
                      : (ticket.addon.description || "")
                visible: text.length > 0
                maximumLineCount: 2
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                font.pixelSize: Theme.dp(12.5)
                color: Theme.inkSoft
            }
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(2)
                spacing: Theme.dp(6)
                Repeater {
                    model: root.givesOf(ticket.addon)
                    delegate: Rectangle {
                        required property string modelData
                        width: pillText.implicitWidth + Theme.dp(18)
                        height: Theme.dp(22)
                        radius: height / 2
                        color: Theme.alpha(Theme.ink, 0.07)
                        Label {
                            id: pillText
                            anchors.centerIn: parent
                            text: parent.modelData
                            font.pixelSize: Theme.dp(11.5)
                            font.weight: Font.Bold
                            color: Theme.inkSoft
                        }
                    }
                }
            }
        }

        // the perforated line: its dashes, and a bite out of each edge
        Item {
            x: ticket.width - ticket.sideWidth
            width: 1
            height: parent.height
            Column {
                y: Theme.dp(14)
                spacing: Theme.dp(5)
                Repeater {
                    model: Math.max(0, Math.floor((ticket.height - Theme.dp(28)) / Theme.dp(11)))
                    delegate: Rectangle { width: Theme.dp(2); height: Theme.dp(6); radius: Theme.dp(1); color: Theme.alpha(Theme.ink, 0.14) }
                }
            }
            Rectangle { x: -Theme.dp(9); y: -Theme.dp(9); width: Theme.dp(18); height: width; radius: width / 2; color: Theme.sheetSeen }
            Rectangle { x: -Theme.dp(9); y: ticket.height - Theme.dp(9); width: Theme.dp(18); height: width; radius: width / 2; color: Theme.sheetSeen }
        }

        // its switches, and the rest in a menu
        ColumnLayout {
            id: side
            x: ticket.width - ticket.sideWidth + Theme.dp(16)
            width: ticket.sideWidth - Theme.dp(26)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.dp(7)
            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true
                    text: ticket.paused ? qsTr("Paused") : ticket.on ? qsTr("On") : qsTr("Off")
                    font.family: Theme.cineFamily
                    font.pixelSize: Theme.dp(12)
                    font.weight: Font.DemiBold
                    font.letterSpacing: Theme.dp(1)
                    font.capitalization: Font.AllUppercase
                    color: ticket.on ? (Theme.dark ? ticket.tint.deep : ticket.tint.onFill) : Theme.inkSoft
                }
                // its own settings (asked for after it is added): at hand
                PillButton {
                    visible: !!ticket.addon.configurable
                    implicitHeight: Theme.dp(26)
                    text: qsTr("Set up")
                    onClicked: root.setUp(ticket.addon)
                }
                ToolButton {
                    id: moreButton
                    size: Theme.dp(28)
                    radius: size / 2
                    iconText: Icons.ellipsis
                    iconSize: Theme.dp(14)
                    iconColor: Theme.inkSoft
                    description: qsTr("More")
                    onClicked: {
                        rowMenu.addon = ticket.addon
                        rowMenu.index = ticket.index
                        rowMenu.popupAt(moreButton, 0, moreButton.height + Theme.dp(4))
                    }
                }
            }
            InkButton {
                visible: ticket.paused
                Layout.topMargin: Theme.dp(2)
                text: qsTr("Turn Back On")
                onClicked: NativeAddons.resume(ticket.nativeId)
            }
            Switch {
                visible: !ticket.paused
                text: qsTr("Turned on")
                checked: ticket.on
                tint: ticket.tint
                onFlip: Addons.setEnabled(ticket.addon.url, !ticket.on)
            }
            Switch {
                visible: ticket.on && ticket.watches && !ticket.paused
                text: qsTr("In Discover")
                checked: ticket.inDiscover
                tint: ticket.tint
                onFlip: ticket.setInDiscover(!ticket.inDiscover)
            }
            // (no tab in Video any more: Video is your files alone)
            Switch {
                visible: false
                text: qsTr("A tab in Video")
                checked: ticket.inVideo
                tint: ticket.tint
                onFlip: Addons.setTab(ticket.addon.url, !ticket.inVideo)
            }
        }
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
    // its settings: ARIS's own (a sheet here), or its page on the web
    // its settings: on its page (one of the web: its page of the web)
    function setUp(a) {
        if (a.native)
            root.navigateTo("aset|" + a.url)
        else
            Qt.openUrlExternally(Addons.configureUrl(a.url))
    }
    // what an add-on gives, in words
    function givesOf(a) {
        const out = []
        const r = a.resources || []
        const types = a.types || []
        if (reads(a))
            out.push(qsTr("Pages to read"))
        if (types.indexOf("movie") >= 0) out.push(qsTr("Films"))
        if (types.indexOf("series") >= 0) out.push(qsTr("Series"))
        if (types.indexOf("tv") >= 0 || types.indexOf("channel") >= 0) out.push(qsTr("TV"))
        if (r.indexOf("stream") >= 0) out.push(qsTr("Links to play"))
        if (r.indexOf("subtitles") >= 0) out.push(qsTr("Subtitles"))
        const n = Addons.catalogs.filter(c => c.addonUrl === a.url).length
        if (n === 1) out.push(qsTr("1 catalog"))
        else if (n > 1) out.push(qsTr("%1 catalogs").arg(n))
        if (Addons.catalogs.some(c => c.addonUrl === a.url && c.searchable)) out.push(qsTr("Search"))
        if (a.nsfw) out.push("NSFW")
        return out
    }

    // a switch with its name, in the add-on's note
    component Switch: T.AbstractButton {
        id: sw
        property var tint
        signal flip()
        Layout.fillWidth: true
        implicitHeight: Theme.dp(24)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        checkable: false
        Accessible.role: Accessible.CheckBox
        Accessible.name: text
        Accessible.checked: checked
        onClicked: flip()
        contentItem: RowLayout {
            spacing: Theme.dp(9)
            SoftRect {
                Layout.preferredWidth: Theme.dp(36)
                Layout.preferredHeight: Theme.dp(21)
                radius: Theme.pill(height)
                color: sw.checked ? (sw.tint ? sw.tint.fill : Theme.ink) : Theme.alpha(Theme.ink, 0.16)
                Behavior on color { ColorAnimation { duration: 140 } }
                border.width: sw.visualFocus ? Theme.dp(2) : 0
                border.color: Theme.ink
                SoftRect {
                    width: parent.height - Theme.dp(6)
                    height: width
                    radius: Theme.disc(width)
                    y: Theme.dp(3)
                    x: sw.checked ? parent.width - width - Theme.dp(3) : Theme.dp(3)
                    Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    color: sw.checked ? (sw.tint ? sw.tint.onFill : Theme.paper) : Theme.notePaper
                }
            }
            Label {
                Layout.fillWidth: true
                text: sw.text
                font.pixelSize: Theme.dp(12.5)
                font.weight: Font.Bold
                color: sw.hovered ? Theme.ink : Theme.inkSoft
                elide: Text.ElideRight
            }
        }
    }
    // a button in ink (or its outline)
    component InkButton: T.AbstractButton {
        id: ib
        property bool outlined: false
        implicitHeight: Theme.dp(42)
        implicitWidth: ibLabel.implicitWidth + Theme.dp(34)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        opacity: enabled ? 1 : 0.5
        background: SoftRect {
            radius: Theme.pill(height)
            color: ib.outlined ? (Theme.keyPaper(ib.hovered))
                               : (ib.hovered ? Theme.mix(Theme.ink, Theme.paper, 0.15) : Theme.ink)
            border.width: ib.outlined && (ib.visualFocus ? Theme.dp(2) : 0)
            border.color: ib.outlined ? Theme.alpha(Theme.ink, 0.3) : Theme.accent
        }
        contentItem: Label {
            id: ibLabel
            text: ib.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: Theme.dp(14)
            font.weight: Font.Bold
            color: ib.outlined ? Theme.ink : Theme.paper
        }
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
    // an add-on's: its order, its settings, away with it
    GlassMenu {
        id: rowMenu
        parent: T.Overlay.overlay
        themed: true
        width: Theme.dp(220)
        property var addon: null
        property int index: -1
        GlassMenu.Entry {
            text: qsTr("Open Its Page")
            onClicked: root.navigateTo("aset|" + rowMenu.addon.url)
        }
        GlassMenu.Separator { }
        // (past the next of its own group: the ones between, of the others,
        // are not seen there)
        readonly property var group: !addon ? [] : [root.toWatch, root.toRead, root.others].find(g => g.some(a => a.url === addon.url)) || []
        readonly property int spot: group.findIndex(a => a.url === (addon ? addon.url : ""))
        function put(at) { Addons.move(index, Addons.installed.findIndex(a => a.url === group[at].url)) }
        GlassMenu.Entry {
            visible: rowMenu.spot > 1
            text: qsTr("Put it first")
            onClicked: rowMenu.put(0)
        }
        GlassMenu.Entry {
            visible: rowMenu.spot > 0
            text: qsTr("Move up")
            onClicked: rowMenu.put(rowMenu.spot - 1)
        }
        GlassMenu.Entry {
            visible: rowMenu.spot >= 0 && rowMenu.spot < rowMenu.group.length - 1
            text: qsTr("Move down")
            onClicked: rowMenu.put(rowMenu.spot + 1)
        }
        GlassMenu.Entry {
            visible: !!rowMenu.addon && rowMenu.addon.hasCatalogs
            text: qsTr("Mark as NSFW")
            checked: !!rowMenu.addon && rowMenu.addon.nsfw
            enabled: !!rowMenu.addon && !rowMenu.addon.adult
            onClicked: Addons.setNsfw(rowMenu.addon.url, !rowMenu.addon.nsfw)
        }
        GlassMenu.Entry {
            visible: !!rowMenu.addon && (rowMenu.addon.configurable || rowMenu.addon.native)
            text: rowMenu.addon && rowMenu.addon.native ? qsTr("Settings…") : qsTr("Set it up again…")
            onClicked: root.setUp(rowMenu.addon)
        }
        GlassMenu.Separator { }
        GlassMenu.Entry {
            text: qsTr("Remove")
            onClicked: { root.message = ""; Addons.remove(rowMenu.addon.url) }
        }
    }
    NativeAddonSettings { id: nativeSettings }
}
