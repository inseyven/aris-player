// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Folders: the folders the user added, browsed in place
// root: the added folders (+ Add Folder); inside: sub folders and playable
// files, as a grid (MediaTile, like the library) or a list (like Songs)
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root

    property string path: ""            // "" = the added folders
    property real bottomInset: 0
    // Local Network uses the same page with network shares
    property bool network: false
    readonly property var roots: network ? Settings.networkFolders : Settings.folders
    readonly property string rootTitle: network ? qsTr("Local Network") : qsTr("Folders")
    signal openFolder(string path)
    signal navigateTo(string page)

    function addRoot(f) {
        if (f === "")
            return
        f = f.replace(/\\/g, "/")
        if (network) {
            if (!Settings.networkFolders.includes(f))
                Settings.networkFolders = Settings.networkFolders.concat([f])
        } else {
            Settings.addFolder(f)
        }
    }
    function removeRoot(f) {
        if (network)
            Settings.networkFolders = Settings.networkFolders.filter(x => x !== f)
        else
            Settings.removeFolder(f)
    }

    readonly property bool atRoot: path === ""
    property var entries: []
    readonly property var places: roots.map(f => ({
        name: f.substring(f.lastIndexOf("/", f.length - 2) + 1).replace(/\/$/, "") || f,
        path: f, kind: "folder", dir: true, missing: !Folders.exists(f)
    }))
    readonly property var media: entries.filter(e => e.kind === "video" || e.kind === "audio")
    // the added folder this path is in: the breadcrumb starts there
    readonly property string rootFolder: {
        let best = ""
        for (const f of roots)
            if ((path === f || path.startsWith(f.endsWith("/") ? f : f + "/")) && f.length > best.length)
                best = f
        return best
    }
    readonly property var crumbs: atRoot ? [] : Folders.crumbs(path).filter(c => c.path.length >= rootFolder.length)

    function reload() {
        // (not `atRoot`: this runs from onPathChanged, before that binding updates)
        if (path !== "") {
            // (shown again with the same contents: as it was, where it was)
            const fresh = Folders.entries(path)
            if (JSON.stringify(fresh) !== JSON.stringify(entries))
                entries = fresh
            Settings.lastFolder = path
        } else {
            entries = []
        }
    }
    onPathChanged: reload()
    // (another folder starts at its top: SectionHost)
    function toTop() {
        if (!view.moving)
            view.contentY = view.originY
        if (!list.moving)
            list.contentY = list.originY
    }
    onVisibleChanged: if (visible) reload()
    Component.onCompleted: reload()

    function addFolder() {
        root.addRoot(Platform.pickFolder(network ? qsTr("Add a network folder") : qsTr("Add a folder to Aris")))
    }

    function showMenu(item, x, y, e) {
        if (root.atRoot) {
            menu.show(item, x, y, { urls: Folders.mediaIn(e.path), path: e.path, folder: true,
                                    removeText: network ? qsTr("Remove from Local Network") : qsTr("Remove from Folders"),
                                    onRemove: () => root.removeRoot(e.path) })
        } else if (e.dir) {
            menu.show(item, x, y, { urls: Folders.mediaIn(e.path), path: e.path, folder: true })
        } else {
            menu.show(item, x, y, { urls: [e.url], path: e.path })
        }
    }

    NamePrompt {
        id: addressPrompt
        placeholder: Platform.windows ? "\\\\server\\share" : Platform.mac ? "/Volumes/…" : "/run/user/1000/gvfs/…"
        acceptText: qsTr("Add")
    }

    MediaMenu {
        id: menu
        onOpenFolderRequested: (p) => root.openFolder(p)
    }

    function glyphFor(kind) {
        switch (kind) {
        case "folder": return Icons.folder
        case "video": return Icons.topbar_video
        case "audio": return Icons.topbar_music
        case "playlist": return Icons.playlist
        case "home": return Icons.home
        case "download": return Icons.ic_fluent_arrow_download_24_regular
        case "music": return Icons.topbar_music
        case "desktop": return Icons.grid
        case "drive": return Icons.folder
        default: return Icons.folder
        }
    }

    function formatSize(bytes) {
        if (bytes < 0) return ""
        const units = ["B", "KB", "MB", "GB", "TB"]
        let i = 0
        while (bytes >= 1000 && i < units.length - 1) { bytes /= 1000; ++i }
        return (i === 0 ? bytes : bytes.toFixed(bytes < 10 ? 1 : 0)) + " " + units[i]
    }

    function subtitleOf(e) {
        if (e.dir) return qsTr("Folder")
        return e.ext + (e.size >= 0 ? " · " + formatSize(e.size) : "")
    }

    // play the files of the same kind as `entry`, starting with it
    function play(entry) {
        if (entry.kind === "playlist") {
            Player.openUrl(entry.url)
            return
        }
        const same = media.filter(e => e.kind === entry.kind)
        Player.openAt(same.map(e => e.url), same.findIndex(e => e.path === entry.path))
    }

    function activate(e) {
        if (e.dir) root.openFolder(e.path)
        else root.play(e)
    }

    // ---- header: title, breadcrumb, actions ------------------------------------

    Component {
        id: headerComponent

        ColumnLayout {
            width: view.width - 2 * Theme.pageMargin
            x: Theme.pageMargin
            spacing: Theme.dp(14)

            PageHeader {
                Layout.fillWidth: true
                title: root.atRoot ? root.rootTitle : root.crumbs[root.crumbs.length - 1].name
                plusDescription: root.network ? qsTr("Add a network folder") : qsTr("Add a folder")
                plus: () => root.addFolder()
            }

            // breadcrumb
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: -Theme.dp(6)
                visible: !root.atRoot
                spacing: Theme.dp(4)

                Crumb { text: root.rootTitle; onClicked: root.openFolder("") }
                Repeater {
                    model: root.crumbs
                    delegate: Row {
                        required property var modelData
                        required property int index
                        spacing: Theme.dp(4)
                        IconLabel {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Icons.ic_fluent_chevron_right_24
                            font.pixelSize: Theme.dp(11)
                            color: Theme.secondary
                        }
                        Crumb {
                            text: modelData.name
                            current: index === root.crumbs.length - 1
                            onClicked: root.openFolder(modelData.path)
                        }
                    }
                }
            }

            Row {
                visible: !root.atRoot
                spacing: Theme.dp(10)
                PillButton {
                    accent: true
                    enabled: root.media.length > 0
                    opacity: enabled ? 1 : 0.5
                    iconText: Icons.play_filled
                    text: qsTr("Play")
                    onClicked: Player.open(root.media.map(e => e.url))
                }
                PillButton {
                    enabled: root.media.length > 1
                    opacity: enabled ? 1 : 0.5
                    iconText: Icons.shuffle
                    text: qsTr("Shuffle")
                    onClicked: {
                        const urls = root.media.map(e => e.url)
                        for (let i = urls.length - 1; i > 0; --i) {
                            const j = Math.floor(Math.random() * (i + 1));
                            [urls[i], urls[j]] = [urls[j], urls[i]]
                        }
                        Player.open(urls)
                    }
                }
                PillButton {
                    iconText: Icons.folder
                    text: Platform.windows ? qsTr("Show in Explorer") : Platform.mac ? qsTr("Show in Finder") : qsTr("Open Folder")
                    onClicked: Folders.reveal(root.path)
                }
            }

            Row {
                visible: root.atRoot
                spacing: Theme.dp(10)
                PillButton {
                    accent: true
                    iconText: Icons.add
                    text: root.network ? qsTr("Add Network Folder…") : qsTr("Add Folder…")
                    onClicked: root.addFolder()
                }
                PillButton {
                    visible: root.network
                    iconText: Icons.topbar_network
                    text: qsTr("Enter Address…")
                    onClicked: addressPrompt.ask(qsTr("Network folder"), (a) => root.addRoot(a))
                }
                PillButton {
                    visible: !root.network && Settings.folders.length > 0
                    iconText: Icons.ic_fluent_arrow_sync_24_regular
                    enabled: !Library.scanning
                    opacity: enabled ? 1 : 0.5
                    text: Library.scanning ? qsTr("Updating… %1/%2").arg(Library.scanDone).arg(Library.scanTotal) : qsTr("Update Library")
                    onClicked: Library.rescan()
                }
            }

            Item { Layout.preferredHeight: Theme.dp(4) }
        }
    }

    // ---- grid ----------------------------------------------------------------

    GridView {
        id: view

        anchors.fill: parent
        visible: root.atRoot || Settings.gridView
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        header: headerComponent
        footer: Item { width: 1; height: root.bottomInset + Theme.dp(28) }

        model: root.atRoot ? root.places : root.entries

        readonly property real avail: width - 2 * Theme.pageMargin
        readonly property real gap: Theme.dp(24)
        readonly property int columns: Math.max(1, Math.floor((avail + gap) / (Theme.dp(150) + gap)))
        readonly property real tile: (avail - (columns - 1) * gap) / columns

        leftMargin: Theme.pageMargin
        cellWidth: tile + gap
        cellHeight: tile + Theme.dp(62)

        delegate: Item {
            required property var modelData
            width: view.cellWidth
            height: view.cellHeight

            MediaTile {
                id: tile
                width: view.tile
                title: modelData.name
                subtitle: root.atRoot ? (modelData.missing ? qsTr("Not available") : modelData.path)
                                      : root.subtitleOf(modelData)
                glyph: root.glyphFor(modelData.kind)
                image: !root.atRoot && (modelData.kind === "video" || modelData.kind === "audio") ? Theme.thumbnail(modelData.url) : ""
                showPlay: !root.atRoot && !modelData.dir
                opacity: modelData.missing ? 0.5 : 1
                onClicked: root.atRoot ? root.openFolder(modelData.path) : root.activate(modelData)
                onContextMenuRequested: (x, y) => root.showMenu(tile, x, y, modelData)
            }
        }

        Empty { visible: !root.atRoot && root.entries.length === 0 }
        NoFolders { visible: root.atRoot && root.roots.length === 0 }
    }

    // ---- list ----------------------------------------------------------------

    ListView {
        id: list

        anchors.fill: parent
        visible: !view.visible
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        header: Item {
            width: list.width
            height: listHeader.implicitHeight
            Loader {
                id: listHeader
                sourceComponent: headerComponent
                // the header component sizes itself from `view`
            }
        }
        footer: Item { width: 1; height: root.bottomInset + Theme.dp(28) }
        model: root.atRoot ? [] : root.entries

        delegate: Item {
            // ListView places its delegates at x = 0 (Qt 6.5+): the row is inset inside
            id: slot
            required property var modelData
            required property int index
            width: ListView.view ? ListView.view.width : 0
            height: row.height

            T.ItemDelegate {
                id: row
                readonly property var modelData: slot.modelData
                readonly property int index: slot.index

                x: Theme.pageMargin - Theme.dp(10)
                width: list.width - 2 * Theme.pageMargin + Theme.dp(20)
                height: Theme.dp(44)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus

                background: SoftRect {
                    radius: Theme.dp(8)
                    color: row.hovered ? Theme.hover : (row.index % 2 ? "transparent" : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.025))
                    border.width: row.visualFocus ? Theme.dp(2) : 0
                    border.color: Theme.accent
                }

                contentItem: RowLayout {
                    spacing: Theme.dp(12)

                    SoftRect {
                        Layout.leftMargin: Theme.dp(10)
                        Layout.preferredWidth: Theme.dp(30)
                        Layout.preferredHeight: Theme.dp(30)
                        radius: Theme.dp(6)
                        color: Theme.tile
                        IconLabel {
                            anchors.centerIn: parent
                            text: row.hovered && !row.modelData.dir ? Icons.play_filled : root.glyphFor(row.modelData.kind)
                            font.pixelSize: Theme.dp(15)
                            color: row.hovered && !row.modelData.dir ? Theme.accent : Theme.secondary
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        text: row.modelData.name
                        elide: Text.ElideRight
                        font.weight: row.modelData.dir ? Font.Medium : Font.Normal
                    }
                    Label {
                        Layout.preferredWidth: Theme.dp(70)
                        text: row.modelData.dir ? qsTr("Folder") : row.modelData.ext
                        color: Theme.secondary
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.preferredWidth: Theme.dp(80)
                        horizontalAlignment: Text.AlignRight
                        text: root.formatSize(row.modelData.size)
                        color: Theme.secondary
                    }
                    Label {
                        Layout.preferredWidth: Theme.dp(110)
                        Layout.rightMargin: Theme.dp(10)
                        horizontalAlignment: Text.AlignRight
                        text: Qt.formatDate(row.modelData.modified, Locale.ShortFormat)
                        color: Theme.secondary
                    }
                }

                onClicked: root.activate(modelData)
                MouseArea {
                    anchors.fill: parent
                    z: 10
                    acceptedButtons: Qt.RightButton
                    onClicked: (mouse) => root.showMenu(row, mouse.x, mouse.y, row.modelData)
                }
            }
        }

        Empty { visible: !root.atRoot && root.entries.length === 0 }
    }

    component Empty: Column {
        anchors.centerIn: parent
        spacing: Theme.dp(10)
        IconLabel {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Icons.folder
            font.pixelSize: Theme.dp(44)
            color: Theme.secondary
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("No videos or music in this folder")
            color: Theme.secondary
            font.pixelSize: Theme.dp(15)
        }
    }

    component NoFolders: Column {
        anchors.centerIn: parent
        spacing: Theme.dp(10)
        IconLabel {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Icons.folder
            font.pixelSize: Theme.dp(44)
            color: Theme.secondary
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.network ? (Platform.windows ? qsTr("Add shared folders of your network, like \\\\NAS\\Movies")
                                                   : qsTr("Add shared folders of your network (mounted shares)"))
                               : qsTr("Add the folders where you keep videos and music. They also fill Albums, Songs, Movies & Shows…")
            color: Theme.secondary
            font.pixelSize: Theme.dp(15)
        }
    }

    component Crumb: Label {
        id: crumb
        property bool current: false
        signal clicked()
        color: current ? Theme.text : (crumbMouse.containsMouse ? Theme.accent : Theme.secondary)
        font.weight: current ? Font.Medium : Font.Normal
        MouseArea {
            id: crumbMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: !crumb.current
            cursorShape: Qt.PointingHandCursor
            onClicked: crumb.clicked()
        }
    }
}
