// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// context menu of a media item (tiles, rows): play, queue, reveal, remove
import QtQuick
import VISIV.Core

GlassMenu {
    id: root

    themed: true
    width: Theme.dp(230)

    property var urls: []          // what Play / Queue act on
    property string path: ""       // local file or folder to reveal
    property string removeText: "" // e.g. "Remove from Recents"
    property var onRemove: null
    property bool isFolder: false
    // videos: Mark as Watched / Unwatched (`video` in the options)
    property bool isVideo: false
    readonly property bool allWatched: { Library.historyRevision; return urls.length > 0 && urls.every(u => Library.isWatched(String(u))) }
    // a show's episodes up to this one (`upTo`): Mark Watched Up to Here
    property var upTo: []
    // details from the web (`details`: { kind, title, year })
    property var details: null
    signal openFolderRequested(string path)

    // `options`: { urls, path, folder, removeText, onRemove, video, details }
    function show(item, x, y, options) {
        urls = options.urls || []
        path = options.path || ""
        isFolder = !!options.folder
        isVideo = !!options.video
        details = options.details || null
        upTo = options.upTo || []
        removeText = options.removeText || ""
        onRemove = options.onRemove || null
        popupAt(item, x, y)
    }

    GlassMenu.Entry {
        visible: root.isFolder
        text: qsTr("Open")
        onClicked: root.openFolderRequested(root.path)
    }
    GlassMenu.Entry {
        enabled: root.urls.length > 0
        text: qsTr("Play")
        onClicked: Player.open(root.urls)
    }
    GlassMenu.Entry {
        visible: root.isVideo && root.urls.length > 0
        text: root.allWatched ? qsTr("Mark as Unwatched") : qsTr("Mark as Watched")
        onClicked: Library.setWatchedAll(root.urls, !root.allWatched)
    }
    GlassMenu.Entry {
        visible: root.isVideo && root.upTo.length > 1
        text: qsTr("Mark Watched Up to Here")
        onClicked: Library.setWatchedAll(root.upTo, true)
    }
    GlassMenu.Entry {
        visible: root.isVideo && root.details !== null && Settings.webDetails
        text: qsTr("Look Up Details Again")
        onClicked: Details.refresh(root.details.kind, root.details.title, root.details.year || 0, root.details.seasons || [])
    }
    GlassMenu.Entry {
        enabled: root.urls.length > 0
        text: qsTr("Play Next")
        onClicked: Player.playNext(root.urls)
    }
    GlassMenu.Entry {
        enabled: root.urls.length > 0
        text: qsTr("Add to Queue")
        onClicked: Player.enqueue(root.urls)
    }
    GlassMenu.Entry {
        id: addEntry
        enabled: root.urls.length > 0
        text: qsTr("Add to Playlist")
        hasSubmenu: true
        closeOnClick: false
        onClicked: {
            const p = addEntry.mapToItem(root.parent, addEntry.width, 0)
            chooser.urls = root.urls
            chooser.x = Math.min(root.parent.width - chooser.width - Theme.dp(8), root.x + root.width - Theme.dp(4))
            chooser.y = Math.max(Theme.dp(8), Math.min(root.parent.height - chooser.implicitHeight - Theme.dp(8), p.y))
            chooser.open()
        }
    }
    GlassMenu.Entry {
        // songs and videos of the library (an album or a show: all of them)
        readonly property var files: root.urls.filter(u => String(u).startsWith("file:"))
        visible: !root.isFolder && files.length > 0 && files.length === root.urls.length
        text: files.length > 1 ? qsTr("Get Info for %n Items…", "", files.length) : qsTr("Get Info…")
        onClicked: Tags.openEditor(files.map(u => String(u)))
    }
    GlassMenu.Separator { visible: root.path.length > 0 || root.removeText.length > 0 }
    GlassMenu.Entry {
        visible: root.path.length > 0
        text: Platform.windows ? qsTr("Show in Explorer") : Platform.mac ? qsTr("Show in Finder") : qsTr("Show in File Manager")
        onClicked: Folders.reveal(root.path)
    }
    // (played there, it counts for who made it)
    GlassMenu.Entry {
        visible: root.urls.length === 1 && /^https:\/\/(www\.)?youtube\.com\/watch/.test(String(root.urls[0] || ""))
        text: qsTr("Watch on YouTube")
        onClicked: Qt.openUrlExternally(root.urls[0])
    }
    GlassMenu.Entry {
        visible: root.removeText.length > 0
        text: root.removeText
        onClicked: if (root.onRemove) root.onRemove()
    }
    // the files themselves, to the recycle bin (asked first)
    GlassMenu.Entry {
        id: trashEntry
        readonly property var files: root.urls.filter(u => String(u).startsWith("file:"))
        visible: !root.isFolder && files.length > 0 && files.length === root.urls.length
        text: Platform.windows ? qsTr("Move to Recycle Bin…") : qsTr("Move to Trash…")
        onClicked: {
            const files = trashEntry.files.map(u => String(u))
            const name = decodeURIComponent(files[0].split("/").pop())
            trash.ask(files.length, name, () => root.trashFiles(files))
        }
    }

    // playlists to add to
    GlassMenu {
        id: chooser
        property var urls: []
        parent: root.parent
        themed: true
        width: Theme.dp(220)
        GlassMenu.Entry {
            text: qsTr("New Playlist…")
            onClicked: {
                const urls = chooser.urls
                root.close()
                prompt.ask(qsTr("New Playlist"), (name) => Library.savePlaylist(name, urls))
            }
        }
        GlassMenu.Separator { visible: chooserList.count > 0 }
        Repeater {
            id: chooserList
            model: { Library.playlistRevision; return Library.playlists() }
            delegate: GlassMenu.Entry {
                required property var modelData
                text: modelData.name
                onClicked: { Library.appendToPlaylist(modelData.name, chooser.urls); root.close() }
            }
        }
    }
    NamePrompt { id: prompt }
    TrashPrompt { id: trash }
    function trashFiles(files) {
        // (what plays is let go first: a file in use cannot be moved, and
        // the player lets it go a moment after it stops)
        if (files.indexOf(String(Player.url)) >= 0) {
            Player.stop()
            trashLater.files = files
            trashLater.restart()
            return
        }
        moveFiles(files)
    }
    Timer { id: trashLater; property var files: []; interval: 600; onTriggered: root.moveFiles(files) }
    function moveFiles(files) {
        const r = Library.moveToTrash(files)
        if (r.failed > 0)
            trash.tell(r.failed === 1 && files.length === 1 ? qsTr("It could not be moved")
                                                           : qsTr("%n files could not be moved", "", r.failed),
                       r.error)
    }
}
