// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the add-ons — one found on the clipboard, one added by its address,
// the ones there are (each a note of its own color: on or off, a tab of
// Video, their order, set up again, removed) and what Play takes of their
// links
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

NoteDialog {
    id: root
    eyebrow: qsTr("Add-ons")
    title: reading ? qsTr("Manga and comics from the web") : qsTr("Films and series from the web")

    // (opened from Read: the same add-ons, told for the pages they bring)
    property bool reading: false
    function readsPages(a) { return (a.resources || []).indexOf("pages") >= 0 }
    readonly property var shown: reading ? Addons.installed.filter(a => readsPages(a)) : Addons.installed

    property string message: ""
    property string configureUrl: ""
    property bool failed: false
    // one of ARIS's own, to be added once what it may reach is read: a
    // package (NativeAddons.packages), and its settings opened after
    property var pendingNative: null
    property string settingsAfter: ""
    // (one with a tab of its own: kept as a tab of Video once it is in)
    property string tabAfter: ""
    // (opened to see the ones there are: the address waits)
    property bool _toList: false
    function openList() {
        _toList = true
        open()
    }

    onOpened: {
        address.text = ""; message = ""; configureUrl = ""; failed = false; pendingNative = null
        if (!_toList)
            address.forceActiveFocus()
        _toList = false
    }

    // a strip of tape holding the note
    background: Item {
        PaperNote {
            anchors.fill: parent
            printColor: root.sec.deep
        }
        Rectangle {
            visible: !Theme.sober
            x: parent.width / 2 - width / 2
            y: -Theme.dp(11)
            width: Theme.dp(84)
            height: Theme.dp(24)
            radius: Theme.dp(3)
            rotation: -2
            antialiasing: true
            color: Theme.alpha(Theme.sections.explore.fill, 0.9)
        }
    }

    // an add-on's address on the clipboard (not one already added)
    readonly property string clipAddress: {
        const t = Platform.clipboardText
        if (!/^[a-z][a-z0-9+.-]*:\/\/\S+\/manifest\.json(\?\S*)?$/i.test(t))
            return ""
        const https = t.replace(/^[a-z][a-z0-9+.-]*:/i, "https:")
        return Addons.installed.some(a => a.url === https || a.url === t) ? "" : t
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
            root.failed = false; address.text = ""
            if (root.tabAfter.length > 0) {
                Addons.setTab(root.tabAfter, true)
                root.message = qsTr("“%1” is in, with a tab of its own in Video.").arg(name)
                root.tabAfter = ""
            }
            // (one of ARIS's own with something to fill in: its settings now)
            if (root.settingsAfter.length > 0) {
                nativeSettings.openFor(root.settingsAfter)
                root.settingsAfter = ""
            }
        }
        function onInstallFailed(error, configureUrl) { root.message = error; root.configureUrl = configureUrl; root.failed = true }
    }
    // an add-on's own note color (a tab's, or one in turn)
    function tintOf(a, i) { return Theme.addonTint(a, i) }

    Label {
        Layout.fillWidth: true
        Layout.topMargin: -Theme.dp(6)
        wrapMode: Text.Wrap
        lineHeight: 1.2
        font.pixelSize: Theme.dp(14)
        color: Theme.inkSoft
        text: root.reading
              ? qsTr("An add-on is a web service with catalogs of manga and comics and their pages. Its works show up in Read, and Aris lays the pages out itself, with no web page in between. Each add-on says where its pages come from.")
              : qsTr("An add-on is a web service with catalogs of films and series and where they play. They show up in Video › Discover and on Home. Most add-ons made for Stremio work: catalogs, details, streams and subtitles.")
    }

    // found on the clipboard
    SoftRect {
        visible: root.clipAddress.length > 0
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(4)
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
            InkPill {
                filled: true
                text: qsTr("Add it")
                enabled: !Addons.installing
                onClicked: root.add(root.clipAddress)
            }
        }
    }

    // the address
    SoftRect {
        Layout.fillWidth: true
        implicitHeight: Theme.dp(50)
        radius: Theme.dp(25)
        color: Theme.alpha(root.sec.soft, 0.6)
        border.width: address.activeFocus ? Theme.dp(2) : Math.max(1, Theme.dp(1.5))
        border.color: address.activeFocus ? root.sec.deep : Theme.alpha(Theme.ink, 0.16)
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.dp(18)
            anchors.rightMargin: Theme.dp(6)
            spacing: Theme.dp(10)
            Label {
                text: qsTr("Add")
                font.pixelSize: Theme.dp(14.5)
                font.weight: Font.Bold
                color: Theme.ink
            }
            TextInput {
                id: address
                Layout.fillWidth: true
                Layout.fillHeight: true
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                font.family: Theme.fontFamily
                font.pixelSize: Theme.dp(14.5)
                color: Theme.ink
                selectionColor: Theme.alpha(root.sec.fill, 0.9)
                selectedTextColor: Theme.ink
                selectByMouse: true
                Accessible.role: Accessible.EditableText
                Accessible.name: qsTr("Add-on address")
                onAccepted: root.add()
                Keys.onEscapePressed: root.close()
                Label {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: address.text.length === 0
                    text: root.clipAddress.length > 0 ? qsTr("or paste an add-on’s address: https://…/manifest.json")
                                                       : qsTr("paste an add-on’s address: https://…/manifest.json")
                    elide: Text.ElideRight
                    color: Theme.inkSoft
                    font.pixelSize: Theme.dp(14.5)
                }
            }
            InkPill {
                filled: address.text.trim().length > 0
                text: Addons.installing ? qsTr("Adding…") : qsTr("Add")
                enabled: address.text.trim().length > 0 && !Addons.installing
                onClicked: root.add()
            }
        }
    }
    // the sample, until it is added
    SampleAddonCard {
        visible: !Addons.sampleInstalled && !root.reading
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(2)
    }
    // ARIS's own that come with it (or a developer's), not added yet
    Repeater {
        model: NativeAddons.packages.filter(p => !Addons.installed.some(a => a.url === p.url)
                                                 && (!root.reading || (p.types || []).some(t => Addons.reading(t))))
        delegate: SoftRect {
            id: own
            required property var modelData
            visible: !root.pendingNative || root.pendingNative.id !== modelData.id
            Layout.fillWidth: true
            implicitHeight: ownRow.implicitHeight + Theme.dp(20)
            radius: Theme.dp(20)
            color: Theme.alpha(Theme.sections.lists.fill, Theme.dark ? 0.22 : 0.5)
            RowLayout {
                id: ownRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Theme.dp(12)
                anchors.rightMargin: Theme.dp(10)
                spacing: Theme.dp(12)
                SoftRect {
                    Layout.preferredWidth: Theme.dp(40)
                    Layout.preferredHeight: Theme.dp(40)
                    radius: Theme.dp(12)
                    color: ownIcon.status === Image.Ready ? "transparent" : Theme.alpha(Theme.sections.lists.fill, Theme.dark ? 0.9 : 0.75)
                    // (none of its own: its first letter)
                    Label {
                        anchors.centerIn: parent
                        visible: ownIcon.status !== Image.Ready
                        text: (own.modelData.name || "?").charAt(0).toUpperCase()
                        font.pixelSize: Theme.dp(16)
                        font.weight: Font.ExtraBold
                        color: Theme.sections.lists.onFill
                    }
                    RoundedImage {
                        id: ownIcon
                        anchors.fill: parent
                        radius: Theme.dp(12)
                        source: own.modelData.icon
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(1)
                    Label {
                        text: (own.modelData.folder.length > 0 ? qsTr("In development") : own.modelData.installed ? qsTr("From a file") : qsTr("From Aris")).toUpperCase()
                        font.pixelSize: Theme.dp(11)
                        font.weight: Font.ExtraBold
                        font.letterSpacing: Theme.dp(11) * 0.08
                        color: Theme.sections.lists.deep
                    }
                    Label {
                        Layout.fillWidth: true
                        text: own.modelData.name
                        font.pixelSize: Theme.dp(14.5)
                        font.weight: Font.Bold
                        color: Theme.ink
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.fillWidth: true
                        text: own.modelData.description
                        font.pixelSize: Theme.dp(12.5)
                        color: Theme.inkSoft
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }
                InkPill {
                    text: qsTr("Add")
                    onClicked: root.pendingNative = own.modelData
                }
                ToolButton {
                    visible: own.modelData.folder.length > 0
                    size: Theme.dp(30)
                    radius: size / 2
                    iconText: Icons.close
                    iconSize: Theme.dp(10)
                    iconColor: Theme.inkSoft
                    description: qsTr("Forget this folder")
                    onClicked: NativeAddons.forgetFolder(own.modelData.id)
                }
                ToolButton {
                    visible: own.modelData.installed === true
                    size: Theme.dp(30)
                    radius: size / 2
                    iconText: Icons.close
                    iconSize: Theme.dp(10)
                    iconColor: Theme.inkSoft
                    description: qsTr("Delete its files")
                    onClicked: NativeAddons.removePackage(own.modelData.id)
                }
            }
        }
    }
    // before one of ARIS's own is added: what it may reach
    SoftRect {
        visible: !!root.pendingNative
        Layout.fillWidth: true
        implicitHeight: askColumn.implicitHeight + Theme.dp(32)
        radius: Theme.dp(20)
        color: Theme.alpha(Theme.sections.lists.fill, Theme.dark ? 0.3 : 0.6)
        ColumnLayout {
            id: askColumn
            x: Theme.dp(18)
            y: Theme.dp(16)
            width: parent.width - Theme.dp(36)
            spacing: Theme.dp(6)
            Label {
                Layout.fillWidth: true
                text: root.pendingNative ? qsTr("Add “%1”?").arg(root.pendingNative.name) : ""
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(18)
                font.weight: Font.Bold
                color: Theme.ink
                wrapMode: Text.Wrap
            }
            Label {
                Layout.fillWidth: true
                text: qsTr("It runs inside Aris, closed off from your files and programs. It can only:")
                font.pixelSize: Theme.dp(13.5)
                color: Theme.inkSoft
                wrapMode: Text.Wrap
            }
            Repeater {
                model: root.pendingNative ? root.pendingNative.permissions : []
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
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(6)
                spacing: Theme.dp(8)
                Item { Layout.fillWidth: true }
                InkPill {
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
                InkPill {
                    filled: true
                    text: qsTr("Add It")
                    enabled: !Addons.installing
                    onClicked: {
                        const p = root.pendingNative
                        root.pendingNative = null
                        if (p.settings && p.settings.length > 0)
                            root.settingsAfter = p.id
                        root.tabAfter = p.tab ? p.url : ""
                        root.add(p.url)
                    }
                }
            }
        }
    }
    // what came of it
    Label {
        visible: root.message.length > 0
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(6)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(13)
        font.weight: root.failed ? Font.DemiBold : Font.Normal
        color: root.failed ? Theme.sections.video.deep : Theme.inkSoft
        text: root.message
    }
    Label {
        visible: root.configureUrl.length > 0
        Layout.leftMargin: Theme.dp(6)
        text: qsTr("Open its setup page")
        font.pixelSize: Theme.dp(13)
        font.weight: Font.DemiBold
        font.underline: true
        color: root.sec.deep
        Accessible.role: Accessible.Link
        MouseArea {
            anchors.fill: parent
            anchors.margins: -Theme.dp(6)
            cursorShape: Qt.PointingHandCursor
            onClicked: Qt.openUrlExternally(root.configureUrl)
        }
    }

    // the ones there are (and the whole set, to and from a file)
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(8)
        spacing: Theme.dp(10)
        Label {
            visible: Addons.installed.length > 0
            text: qsTr("Yours")
            font.family: Theme.displayFamily
            font.pixelSize: Theme.dp(18)
            font.weight: Font.Bold
            color: Theme.ink
        }
        Label {
            Layout.fillWidth: true
            text: Addons.installed.length > 1 && !root.reading ? qsTr("their links are tried in this order") : ""
            font.pixelSize: Theme.dp(13)
            color: Theme.inkSoft
            elide: Text.ElideRight
        }
        // an add-on's file (.arise, or a zip of its folder)
        SetLink {
            text: qsTr("From a file…")
            description: qsTr("Install an Aris add-on from its file (.arise, or a .zip of its folder)")
            onClicked: {
                root.failed = false
                root.configureUrl = ""
                const file = Platform.pickAddonFile(qsTr("An Aris add-on’s file"))
                if (!file)
                    return
                const r = NativeAddons.installPackage(file)
                if (r.error) {
                    root.message = qsTr("That file was not installed: %1").arg(r.error)
                    root.failed = true
                    return
                }
                const older = r.older ? qsTr("“%1” is now %2, older than the %3 it replaces.").arg(r.name).arg(r.version).arg(r.previous) : ""
                if (Addons.installed.some(a => a.url === r.url)) {
                    root.message = older || (r.previous && r.previous !== r.version ? qsTr("“%1” updated from %2 to %3.").arg(r.name).arg(r.previous).arg(r.version)
                                                                                     : qsTr("“%1” installed again from its file.").arg(r.name))
                    root.failed = r.older
                    return
                }
                const p = NativeAddons.packages.find(x => x.id === r.id)
                root.pendingNative = Object.assign({ pendingFile: r.isNew }, p)
                root.message = older
                root.failed = r.older
            }
        }
        // (a developer's: an ARIS add-on being made, read from its folder)
        SetLink {
            text: qsTr("From a folder…")
            description: qsTr("Add an Aris add-on you are making, read from its folder (for developers)")
            onClicked: {
                root.failed = false
                root.configureUrl = ""
                const folder = Platform.pickFolder(qsTr("The folder of an Aris add-on"))
                if (folder === "")
                    return
                const seen = NativeAddons.inspectFolder(folder)
                if (seen.error) {
                    root.message = qsTr("That folder holds no Aris add-on: %1").arg(seen.error)
                    root.failed = true
                    return
                }
                // (one read from this folder before: kept if this is called off)
                const known = NativeAddons.packages.some(x => x.id === seen.id)
                const error = NativeAddons.addFolder(folder)
                if (error.length > 0) {
                    root.message = error
                    root.failed = true
                    return
                }
                // (added already: read again; otherwise, asked first)
                if (Addons.installed.some(a => a.url === seen.url)) {
                    root.message = qsTr("“%1” read again from its folder.").arg(seen.name)
                    return
                }
                const p = NativeAddons.packages.find(x => x.id === seen.id)
                root.pendingNative = Object.assign({ pendingFolder: !known }, p)
            }
        }
        SetLink {
            text: Addons.installed.length > 0 ? qsTr("Import…") : qsTr("Import a set of add-ons…")
            description: qsTr("Add the add-ons of a file exported from Aris or VISIV, a list of addresses, or Stremio's collection")
            onClicked: { root.failed = false; root.configureUrl = ""; root.message = Addons.importSet() }
        }
        SetLink {
            id: exportLink
            visible: Addons.installed.length > 0
            text: qsTr("Export…")
            description: qsTr("Save them to a file, to bring them to another computer: the ones turned on, or all")
            // (some turned off: which ones go, asked; all on: all of them)
            onClicked: {
                root.failed = false
                root.configureUrl = ""
                if (Addons.installed.some(a => !a.enabled))
                    exportMenu.popupAt(exportLink, 0, exportLink.height + Theme.dp(8))
                else
                    root.message = Addons.exportSet(false)
            }
        }
    }
    ListView {
        id: list
        visible: count > 0
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, Math.max(Theme.dp(116), root.bodyRoom - Theme.dp(380)))
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        spacing: Theme.dp(8)
        model: root.shown
        delegate: SoftRect {
            id: row
            required property var modelData
            // (its place among all of them: the order, and its color)
            readonly property int index: Addons.installed.findIndex(a => a.url === modelData.url)
            readonly property var tint: root.tintOf(modelData, index)
            readonly property bool inRail: Addons.tabs.some(t => t.url === modelData.url)
            readonly property bool inDiscover: Settings.discoverHidden.indexOf(modelData.url) < 0
            function setInDiscover(on) {
                const list = Settings.discoverHidden.filter(u => u !== modelData.url)
                if (!on)
                    list.push(modelData.url)
                Settings.discoverHidden = list
            }
            width: list.width
            height: Theme.dp(56)
            radius: Theme.dp(18)
            color: !modelData.enabled ? Theme.alpha(Theme.ink, 0.05)
                   : Theme.alpha(tint.fill, (Theme.dark ? 0.2 : 0.42) + (rowHover.hovered ? 0.08 : 0))
            HoverHandler { id: rowHover }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.dp(10)
                anchors.rightMargin: Theme.dp(6)
                spacing: Theme.dp(12)
                SoftRect {
                    Layout.preferredWidth: Theme.dp(36)
                    Layout.preferredHeight: Theme.dp(36)
                    radius: Theme.dp(11)
                    color: row.modelData.enabled ? Theme.alpha(row.tint.fill, Theme.dark ? 0.9 : 0.75) : Theme.alpha(Theme.ink, 0.08)
                    Label {
                        anchors.centerIn: parent
                        visible: logo.status !== Image.Ready
                        text: (row.modelData.name || "?").charAt(0).toUpperCase()
                        font.pixelSize: Theme.dp(15)
                        font.weight: Font.ExtraBold
                        color: row.modelData.enabled ? row.tint.onFill : Theme.inkSoft
                    }
                    RoundedImage {
                        id: logo
                        anchors.fill: parent
                        anchors.margins: Theme.dp(4)
                        source: row.modelData.logo
                        radius: Theme.dp(8)
                        fillMode: Image.PreserveAspectFit
                        visible: status === Image.Ready
                        opacity: row.modelData.enabled ? 1 : 0.5
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(1)
                    Label {
                        Layout.fillWidth: true
                        text: row.modelData.name
                        font.pixelSize: Theme.dp(14.5)
                        font.weight: Font.Bold
                        color: row.modelData.enabled ? Theme.ink : Theme.inkSoft
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.fillWidth: true
                        text: !row.modelData.enabled ? qsTr("Off")
                              : row.modelData.linksOnly ? qsTr("Links to play, for the films and series of the others")
                              : (row.modelData.description || row.modelData.resources.join(" · "))
                        font.pixelSize: Theme.dp(12.5)
                        color: row.modelData.enabled ? (Theme.dark ? row.tint.deep : row.tint.onFill) : Theme.inkSoft
                        elide: Text.ElideRight
                    }
                }
                // its catalogs in Discover and on Home (off: it only plays)
                NoteToggle {
                    visible: row.modelData.hasCatalogs && row.modelData.enabled && !root.reading
                    tint: row.tint
                    on: row.inDiscover
                    text: qsTr("In Discover")
                    onClicked: row.setInDiscover(!row.inDiscover)
                }
                // (a tab of its own in Video: no more — Video is your files alone;
                // an add-on's catalogs are in Discover)
                T.AbstractButton {
                    id: railChip
                    visible: false
                    implicitHeight: Theme.dp(30)
                    implicitWidth: chipRow.implicitWidth + Theme.dp(24)
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.name: qsTr("In the rail")
                    Accessible.checked: row.inRail
                    onClicked: Addons.setTab(row.modelData.url, !row.inRail)
                    background: SoftRect {
                        radius: Theme.pill(height)
                        color: row.inRail ? Theme.alpha(row.tint.fill, Theme.dark ? 0.55 : 0.9)
                                          : (railChip.hovered ? Theme.alpha(Theme.ink, 0.06) : "transparent")
                        border.width: railChip.visualFocus ? Theme.dp(2) : (row.inRail ? 0 : Math.max(1, Theme.dp(1.5)))
                        border.color: railChip.visualFocus ? Theme.ink : Theme.alpha(Theme.dark ? row.tint.deep : row.tint.onFill, 0.4)
                    }
                    contentItem: Item {
                        Row {
                            id: chipRow
                            anchors.centerIn: parent
                            spacing: Theme.dp(6)
                            IconLabel {
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.inRail ? Icons.check : Icons.add
                                font.pixelSize: Theme.dp(10)
                                color: Theme.dark ? (row.inRail ? Theme.ink : row.tint.deep) : row.tint.onFill
                            }
                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                text: qsTr("In the rail")
                                font.pixelSize: Theme.dp(12.5)
                                font.weight: Font.Bold
                                color: Theme.dark ? (row.inRail ? Theme.ink : row.tint.deep) : row.tint.onFill
                            }
                        }
                    }
                }
                // on or off
                T.AbstractButton {
                    id: toggle
                    implicitWidth: Theme.dp(44)
                    implicitHeight: Theme.dp(26)
                    checkable: true
                    checked: row.modelData.enabled
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.role: Accessible.CheckBox
                    Accessible.name: row.modelData.name
                    Accessible.checked: checked
                    onToggled: Addons.setEnabled(row.modelData.url, checked)
                    background: SoftRect {
                        radius: Theme.pill(height)
                        color: toggle.checked ? Theme.ink : Theme.alpha(Theme.ink, 0.18)
                        border.width: toggle.visualFocus ? Theme.dp(2) : 0
                        border.color: root.sec.deep
                        Behavior on color { ColorAnimation { duration: 140 } }
                        SoftRect {
                            width: parent.height - Theme.dp(6)
                            height: width
                            radius: Theme.disc(width)
                            y: Theme.dp(3)
                            x: toggle.checked ? parent.width - width - Theme.dp(3) : Theme.dp(3)
                            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            color: toggle.checked ? Theme.paper : Theme.notePaper
                        }
                    }
                }
                ToolButton {
                    id: moreButton
                    size: Theme.dp(30)
                    radius: size / 2
                    iconText: Icons.ellipsis
                    iconSize: Theme.dp(15)
                    iconColor: Theme.inkSoft
                    description: qsTr("More")
                    onClicked: {
                        rowMenu.addon = row.modelData
                        rowMenu.index = row.index
                        rowMenu.popupAt(moreButton, 0, moreButton.height + Theme.dp(4))
                    }
                }
            }
        }
    }

    // what Play takes of their links
    Label {
        visible: Addons.installed.length > 0 && !root.reading
        Layout.topMargin: Theme.dp(10)
        text: qsTr("When you press Play")
        font.family: Theme.displayFamily
        font.pixelSize: Theme.dp(18)
        font.weight: Font.Bold
        color: Theme.ink
    }
    Flow {
        visible: Addons.installed.length > 0 && !root.reading
        Layout.fillWidth: true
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
        visible: Addons.installed.length > 0 && !root.reading
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(13)
        color: Theme.inkSoft
        text: [qsTr("The best picture (4K, HDR, Atmos) with enough people sharing it."),
               qsTr("1080p or less, the lighter files first."),
               qsTr("The ones that start at once (direct links) first."),
               qsTr("Weighs the picture, how many people share it and the size together: good quality that starts well, without huge files.")][Settings.addonPreference] || ""
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(12)
        spacing: Theme.dp(12)
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(12.5)
            color: Theme.inkSoft
            text: root.reading
                  ? qsTr("%1 starts with no add-ons and no works; an add-on sees what you look for and read.").arg(Theme.appName)
                  : qsTr("%1 starts with no add-ons and draws it all; an add-on sees what you look for and play. Stremio is a trademark of Smart Code OOD; %1 is not affiliated with it.").arg(Theme.appName)
        }
        InkPill { filled: true; text: qsTr("Done"); onClicked: root.close() }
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

    // an add-on's: its order, its setup page, away with it
    GlassMenu {
        id: rowMenu
        parent: T.Overlay.overlay
        themed: true
        width: Theme.dp(220)
        property var addon: null
        property int index: -1
        GlassMenu.Entry {
            visible: rowMenu.index > 0
            text: qsTr("Move up")
            onClicked: Addons.move(rowMenu.index, rowMenu.index - 1)
        }
        GlassMenu.Entry {
            visible: rowMenu.index >= 0 && rowMenu.index < Addons.installed.length - 1
            text: qsTr("Move down")
            onClicked: Addons.move(rowMenu.index, rowMenu.index + 1)
        }
        GlassMenu.Entry {
            visible: !!rowMenu.addon && (rowMenu.addon.configurable || rowMenu.addon.native)
            text: rowMenu.addon && rowMenu.addon.native ? qsTr("Settings…") : qsTr("Set it up again…")
            onClicked: {
                if (rowMenu.addon.native)
                    nativeSettings.openFor(NativeAddons.idOf(rowMenu.addon.url))
                else
                    Qt.openUrlExternally(Addons.configureUrl(rowMenu.addon.url))
            }
        }
        GlassMenu.Separator { }
        GlassMenu.Entry {
            text: qsTr("Remove")
            onClicked: { root.message = ""; Addons.remove(rowMenu.addon.url) }
        }
    }

    NativeAddonSettings { id: nativeSettings }

    // a chip that is on or off, in an add-on's color
    component NoteToggle: T.AbstractButton {
        id: nt
        property var tint: null
        property bool on: false
        implicitHeight: Theme.dp(30)
        implicitWidth: ntRow.implicitWidth + Theme.dp(24)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: text
        Accessible.checked: on
        background: SoftRect {
            radius: Theme.pill(height)
            color: nt.on ? Theme.alpha(nt.tint.fill, Theme.dark ? 0.55 : 0.9)
                         : (nt.hovered ? Theme.alpha(Theme.ink, 0.06) : "transparent")
            border.width: nt.visualFocus ? Theme.dp(2) : (nt.on ? 0 : Math.max(1, Theme.dp(1.5)))
            border.color: nt.visualFocus ? Theme.ink : Theme.alpha(Theme.dark ? nt.tint.deep : nt.tint.onFill, 0.4)
        }
        contentItem: Item {
            Row {
                id: ntRow
                anchors.centerIn: parent
                spacing: Theme.dp(6)
                IconLabel {
                    anchors.verticalCenter: parent.verticalCenter
                    text: nt.on ? Icons.check : Icons.add
                    font.pixelSize: Theme.dp(10)
                    color: Theme.dark ? (nt.on ? Theme.ink : nt.tint.deep) : nt.tint.onFill
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: nt.text
                    font.pixelSize: Theme.dp(12.5)
                    font.weight: Font.Bold
                    color: Theme.dark ? (nt.on ? Theme.ink : nt.tint.deep) : nt.tint.onFill
                }
            }
        }
    }

    // a pill in ink (the one to press) or a soft one
    // a word to click (the set to and from a file)
    component SetLink: Label {
        id: link
        signal clicked()
        property string description
        font.pixelSize: Theme.dp(13)
        font.weight: Font.DemiBold
        font.underline: true
        color: root.sec.deep
        Accessible.role: Accessible.Link
        MouseArea {
            id: linkArea
            anchors.fill: parent
            anchors.margins: -Theme.dp(6)
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: link.clicked()
        }
        Tip { visible: linkArea.containsMouse && link.description.length > 0; delay: 500; text: link.description }
    }

    component InkPill: T.AbstractButton {
        id: pill
        property bool filled: false
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        implicitHeight: Theme.dp(38)
        implicitWidth: pillLabel.implicitWidth + Theme.dp(34)
        opacity: enabled ? 1 : 0.5
        Accessible.name: text
        scale: pressed ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 120 } }
        background: SoftRect {
            radius: Theme.pill(height)
            color: pill.filled ? (pill.hovered ? Qt.tint(Theme.ink, Theme.alpha(Theme.paper, 0.12)) : Theme.ink)
                               : (pill.hovered ? Theme.alpha(Theme.ink, 0.12) : Theme.alpha(Theme.ink, 0.07))
            border.width: pill.visualFocus ? Theme.dp(2) : 0
            border.color: root.sec.deep
        }
        contentItem: Label {
            id: pillLabel
            text: pill.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: Theme.dp(14)
            font.weight: Font.Bold
            color: pill.filled ? Theme.paper : Theme.ink
        }
    }
}
