// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: Leer — a work's page: its cover, what it is, where you are
// in it, and its chapters (read, new, half read, downloaded) on a note to
// the right. The buttons read on; right and left go between them and the
// chapters; LB and RB go ten chapters at a time; Y a chapter's options
import QtQuick
import VISIV.Core

Item {
    id: root
    signal toRail()
    signal options(string title, string subtitle, var list, string picture)

    // { key: "<type>|<id>|<add-on>" or "local|<path>|" }
    property var spec: ({})
    readonly property string key: spec.key || ""
    readonly property var parts: key.split("|")
    readonly property bool local: parts[0] === "local"
    readonly property string type: parts[0] || ""
    readonly property string itemId: parts[1] || ""
    readonly property string addonUrl: parts.slice(2).join("|")

    property var meta: ({})
    property bool loading: false
    property string error: ""
    property int request: -1
    readonly property var work: Object.assign({ key: key, type: type, id: itemId, addonUrl: addonUrl, local: local }, meta)
    readonly property var chapters: meta.chapters || []

    function load() {
        error = ""
        if (!key)
            return
        if (local) {
            const d = Reader.localDetails(key)
            meta = d
            if (!d.chapters)
                error = qsTr("This file or folder can no longer be read.")
            return
        }
        // what was kept of it shows at once; the add-on is asked again
        const kept = Reader.work(key)
        if (kept && kept.name)
            meta = kept
        loading = true
        request = Addons.meta(type, itemId, addonUrl)
    }
    onKeyChanged: { meta = ({}); Qt.callLater(load) }
    Component.onCompleted: load()
    Connections {
        target: Addons
        function onMetaReady(request, meta, error) {
            if (request !== root.request)
                return
            root.loading = false
            if (meta && meta.id) {
                root.meta = meta
                Reader.noteDetails(meta)
            } else if (!root.meta.name) {
                root.error = error || qsTr("This work could not be loaded.")
            }
        }
    }

    // ---- where you are ----
    property int revision: 0
    Connections {
        target: Reader
        function onShelfChanged() { root.revision++ }
        function onDownloadsChanged() { root.revision++ }
        function onUpdatesChanged() { root.revision++ }
    }
    readonly property var readMap: { revision; return Reader.readMap(key) }
    readonly property var downloads: { revision; return local ? ({}) : Reader.downloadStates(key) }
    readonly property bool onShelf: { revision; return Reader.onShelf(key) }
    readonly property var record: { revision; return Reader.work(key) }
    readonly property var last: (record && record.last) || null
    readonly property var fresh: {
        revision
        const m = {}
        for (const u of Reader.updates)
            if (u.key === key)
                m[u.chapter.id] = true
        return m
    }
    readonly property int readCount: chapters.filter(c => readMap[c.id]).length
    readonly property string sourceName: local ? qsTr("Your files") : ((Addons.readingSources.find(s => s.url === addonUrl) || {}).name || "")
    // where to go on: the chapter left half read, else the first not read
    readonly property var nextChapter: {
        revision
        if (last && last.chapterId) {
            const c = chapters.find(x => x.id === last.chapterId)
            if (c && last.page < last.pages - 1)
                return c
            if (c) {
                const i = chapters.indexOf(c)
                if (i + 1 < chapters.length)
                    return chapters[i + 1]
            }
        }
        return chapters.find(c => !readMap[c.id]) || chapters[0] || null
    }
    function chapterLine(c) {
        const n = c.number > 0 ? qsTr("Ch. %1").arg(c.number) : ""
        return n && c.title ? n + " · " + c.title : (n || c.title || qsTr("Chapter"))
    }
    function read(c) {
        if (c)
            Reader.read(root.work, c, root.chapters)
    }

    // ---- the focus: 0 the buttons, 1 the chapters ----
    property int row: 0
    property int button: 0
    property int cursor: 0
    readonly property var buttons: {
        const out = []
        if (nextChapter)
            out.push({ t: last && last.chapterId ? qsTr("Continue · %1").arg(chapterLine(nextChapter)) : qsTr("Start Reading"),
                       run: () => root.read(root.nextChapter) })
        if (chapters.length > 1 && last && last.chapterId)
            out.push({ t: qsTr("From the Start"), run: () => root.read(root.chapters[0]) })
        if (!local)
            out.push(onShelf ? { t: qsTr("On the Shelf"), run: () => root.shelfOptions() }
                             : { t: qsTr("Keep on the Shelf"), run: () => Reader.keep(root.work, true) })
        return out
    }
    onButtonsChanged: button = Math.min(button, Math.max(0, buttons.length - 1))
    // (the chapters' note opens at the one to go on with)
    onNextChapterChanged: if (row === 0 && nextChapter) cursor = Math.max(0, chapters.indexOf(nextChapter))
    onCursorChanged: list.positionViewAtIndex(cursor, ListView.Contain)
    function shelfOptions() {
        root.options(work.name || "", sourceName, [
            { label: Reader.nsfwKeys.indexOf(key) >= 0 ? qsTr("Not NSFW") : qsTr("Mark as NSFW"),
              run: () => Reader.setNsfw(root.work, Reader.nsfwKeys.indexOf(root.key) < 0) },
            { label: qsTr("Remove From the Shelf"), run: () => Reader.removeFromShelf(root.key) }
        ], work.poster || "")
    }
    function chapterOptions(c) {
        const list = [{ label: qsTr("Read"), run: () => root.read(c) }]
        list.push(readMap[c.id] ? { label: qsTr("Mark as Unread"), run: () => Reader.setRead(root.key, [c.id], false) }
                                : { label: qsTr("Mark as Read"), run: () => Reader.setRead(root.key, [c.id], true) })
        const i = chapters.indexOf(c)
        if (i > 0)
            list.push({ label: qsTr("Mark Up to Here as Read"),
                        run: () => Reader.setRead(root.key, root.chapters.slice(0, i + 1).map(x => x.id), true) })
        if (!local) {
            const d = downloads[c.id]
            if (d === "done")
                list.push({ label: qsTr("Remove the Download"), run: () => Reader.removeDownload(root.key, c.id) })
            else if (d === "queued" || d === "downloading")
                list.push({ label: qsTr("Stop Downloading"), run: () => Reader.cancelDownload(root.key, c.id) })
            else
                list.push({ label: qsTr("Download to Read Offline"), run: () => Reader.download(root.work, [c]) })
        }
        root.options(chapterLine(c), work.name || "", list, work.poster || "")
    }

    // B: back to the top first (false: there already)
    function toTop() {
        if (row === 0 && button === 0)
            return false
        row = 0
        button = 0
        cursor = nextChapter ? Math.max(0, chapters.indexOf(nextChapter)) : 0
        return true
    }
    readonly property bool atTop: row === 0 || cursor === 0
    function handle(action) {
        const n = chapters.length
        if (row === 0) {
            if (action === "left") { if (button > 0) button--; else root.toRail(); return true }
            if (action === "right") { if (button + 1 < buttons.length) button++; else if (n > 0) row = 1; return true }
            if (action === "down") { if (n > 0) row = 1; return true }
            if (action === "up") return true
            if (action === "accept") { if (buttons[button]) buttons[button].run(); return true }
            if (action === "play") { read(nextChapter); return true }
            if (action === "options") { if (onShelf) shelfOptions(); return true }
            if (action === "prev" || action === "next") { if (n > 0) { row = 1; cursor = action === "prev" ? 0 : n - 1 } return true }
            return false
        }
        switch (action) {
        case "up": cursor = Math.max(0, cursor - 1); return true
        case "down": cursor = Math.min(n - 1, cursor + 1); return true
        case "prev": case "pageUp": cursor = Math.max(0, cursor - 10); return true
        case "next": case "pageDown": cursor = Math.min(n - 1, cursor + 10); return true
        case "left": row = 0; return true
        case "right": return true
        case "accept": case "play": read(chapters[cursor]); return true
        case "options": if (chapters[cursor]) chapterOptions(chapters[cursor]); return true
        }
        return false
    }

    // ---- what it shows ----
    Rectangle { anchors.fill: parent; color: "#141020" }
    ArtFill {
        anchors.fill: parent
        source: root.meta.background || root.meta.poster || ""
        base: "#1C2340"; light: "#F2CF73"; low: "#2D3A5E"
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(0.08, 0.06, 0.125, 0.97) }
            GradientStop { position: 0.55; color: Qt.rgba(0.08, 0.06, 0.125, 0.86) }
            GradientStop { position: 1.0; color: Qt.rgba(0.08, 0.06, 0.125, 0.6) }
        }
    }

    // what it is, and the buttons
    Item {
        id: info
        x: TvStyle.px(64)
        y: TvStyle.px(150)
        width: chaptersNote.x - x - TvStyle.px(56)
        height: parent.height - y - TvStyle.px(150)
        ReadTomo {
            id: cover
            width: TvStyle.px(220)
            height: Math.round(width * 1.5)
            tv: true
            work: root.work
            progress: -1
            fresh: Object.keys(root.fresh).length
            enabled: false
        }
        Column {
            id: words
            x: cover.width + TvStyle.px(44)
            width: parent.width - x
            spacing: TvStyle.px(14)
            Text {
                text: [root.sourceName, root.meta.status || ""].filter(t => t).join(" · ").toUpperCase()
                color: Theme.section("read").fill
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(19)
                font.weight: Font.ExtraBold
                font.letterSpacing: TvStyle.px(2.4)
            }
            Text {
                width: parent.width
                text: root.meta.name || (root.loading ? qsTr("Loading…") : "")
                color: "#F3EDFA"
                font.family: Theme.displayFamily
                font.pixelSize: TvStyle.px(60)
                font.weight: Font.ExtraBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                lineHeight: 0.95
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: {
                    const who = [].concat(root.meta.author || []).join(", ")
                    const read = root.chapters.length > 0 ? qsTr("%1 of %2 read").arg(root.readCount).arg(root.chapters.length) : ""
                    return [who, read].filter(t => t).join(" · ")
                }
                color: "#D6CCE6"
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(26)
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: root.error || root.meta.description || ""
                color: "#D6CCE6"
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(23)
                lineHeight: 1.3
                wrapMode: Text.Wrap
                maximumLineCount: 4
                elide: Text.ElideRight
            }
        }
        Flow {
            width: chaptersNote.x - info.x - TvStyle.px(50)
            y: Math.max(cover.height, words.height) + TvStyle.px(44)
            spacing: TvStyle.px(22)
            Repeater {
                model: root.buttons
                delegate: TvButton {
                    required property var modelData
                    required property int index
                    text: modelData.t
                    primary: index === 0
                    glyph: index === 0 ? "accept" : ""
                    focused: root.row === 0 && root.button === index
                    onClicked: { root.row = 0; root.button = index; modelData.run() }
                    onPointed: { root.row = 0; root.button = index }
                }
            }
        }
    }

    // the chapters, on a note
    Item {
        id: chaptersNote
        width: Math.min(TvStyle.px(720), root.width * 0.42)
        x: root.width - width - TvStyle.px(48)
        y: TvStyle.px(136)
        height: root.height - y - TvStyle.px(60)
        rotation: Theme.tilt(-0.6)
        SoftRect {
            anchors.fill: parent
            radius: TvStyle.px(36)
            color: (TvStyle.photo)
            border.width: root.row === 1 ? TvStyle.px(5) : 0
            border.color: Theme.section("read").fill
            antialiasing: true
        }
        Text {
            id: noteTitle
            x: TvStyle.px(32)
            y: TvStyle.px(26)
            text: root.chapters.length > 0 ? qsTr("Chapters") + " · " + root.chapters.length
                  : root.loading ? qsTr("Loading…") : qsTr("No chapters yet")
            color: TvStyle.ink
            font.family: Theme.displayFamily
            font.pixelSize: TvStyle.px(30)
            font.weight: Font.ExtraBold
        }
        ListView {
            id: list
            x: TvStyle.px(14)
            y: noteTitle.y + noteTitle.height + TvStyle.px(16)
            width: parent.width - TvStyle.px(28)
            height: parent.height - y - TvStyle.px(16)
            clip: true
            interactive: false
            model: root.chapters
            currentIndex: root.cursor
            highlightMoveDuration: 180
            preferredHighlightBegin: height * 0.3
            preferredHighlightEnd: height * 0.7
            highlightRangeMode: ListView.ApplyRange
            delegate: SoftRect {
                id: chapterRow
                required property var modelData
                required property int index
                readonly property bool here: root.row === 1 && root.cursor === index
                readonly property bool done: root.readMap[modelData.id] === true
                readonly property bool isNext: root.nextChapter && root.nextChapter.id === modelData.id
                readonly property var progress: { root.revision; return root.last && root.last.chapterId === modelData.id ? root.last : null }
                width: list.width
                height: TvStyle.px(74)
                radius: TvStyle.px(16)
                color: here ? (Qt.rgba(1, 1, 1, 0.16)) : isNext ? (Qt.rgba(1, 1, 1, 0.07)) : "transparent"
                border.width: here ? TvStyle.px(4) : 0
                border.color: TvStyle.ink
                Text {
                    id: num
                    x: TvStyle.px(18)
                    anchors.verticalCenter: parent.verticalCenter
                    width: TvStyle.px(70)
                    text: modelData.number > 0 ? String(modelData.number) : String(index + 1)
                    color: Theme.section("read").fill
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(26)
                    font.weight: Font.ExtraBold
                }
                Column {
                    x: num.x + num.width
                    anchors.verticalCenter: parent.verticalCenter
                    width: marks.x - x - TvStyle.px(14)
                    Text {
                        width: parent.width
                        text: modelData.title || qsTr("Chapter %1").arg(modelData.number || chapterRow.index + 1)
                        color: chapterRow.done ? (TvStyle.quiet) : (TvStyle.ink)
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(24)
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        visible: text.length > 0
                        text: chapterRow.progress && chapterRow.progress.pages
                              ? qsTr("page %1 of %2").arg(chapterRow.progress.page + 1).arg(chapterRow.progress.pages)
                              : [modelData.released ? Qt.locale().toString(new Date(modelData.released), "d MMM yyyy") : "", modelData.group || ""]
                                .filter(t => t).join(" · ")
                        color: TvStyle.soft
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(18)
                        elide: Text.ElideRight
                    }
                }
                Row {
                    id: marks
                    anchors.right: parent.right
                    anchors.rightMargin: TvStyle.px(18)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: TvStyle.px(10)
                    Rectangle {
                        visible: root.fresh[modelData.id] === true
                        anchors.verticalCenter: parent.verticalCenter
                        width: newText.implicitWidth + TvStyle.px(22)
                        height: TvStyle.px(32)
                        radius: height / 2
                        color: Theme.section("read").fill
                        Text {
                            id: newText
                            anchors.centerIn: parent
                            text: qsTr("New")
                            color: Theme.section("read").onFill
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(16)
                            font.weight: Font.ExtraBold
                        }
                    }
                    IconLabel {
                        visible: root.downloads[modelData.id] === "done"
                        anchors.verticalCenter: parent.verticalCenter
                        text: Icons.ic_fluent_arrow_download_24_regular
                        color: Theme.section("read").fill
                        font.pixelSize: TvStyle.px(22)
                    }
                    Text {
                        visible: chapterRow.done
                        anchors.verticalCenter: parent.verticalCenter
                        text: "✓"
                        color: Theme.section("read").fill
                        font.pixelSize: TvStyle.px(24)
                        font.weight: Font.Bold
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { root.row = 1; root.cursor = index; root.read(modelData) }
                }
            }
        }
    }
}
