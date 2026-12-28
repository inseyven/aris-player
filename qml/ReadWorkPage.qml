// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — a work's page: its cover as a volume on its card, what it is
// and who made it, where you are in it, and its chapters (read, new, where
// you left off, downloaded), each opened in the reader
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    property real bottomInset: 0
    signal navigateTo(string page)
    signal settingsRequested(int page)
    readonly property var keep: ["filter", "newestFirst", "shown", "volume"]

    // "<type>|<id>|<add-on>", or "local|<path>|"
    property string key: ""
    readonly property var parts: key.split("|")
    readonly property bool local: parts[0] === "local"
    readonly property string type: parts[0] || ""
    readonly property string itemId: parts[1] || ""
    readonly property string addonUrl: parts.slice(2).join("|")
    readonly property string workKey: Reader.keyOf(type, itemId, addonUrl)

    property var meta: ({})
    property string error: ""
    property bool loading: false
    property int request: -1
    // all, unread, downloaded
    property string filter: "all"
    property bool newestFirst: false
    property int shown: 120
    // one volume's chapters ("": all; "-": those of none)
    property string volume: ""
    readonly property var volumes: {
        const seen = [], out = []
        for (const c of chapters) {
            const v = c.volume || "-"
            if (seen.indexOf(v) < 0) {
                seen.push(v)
                out.push(v)
            }
        }
        return out.length > 1 ? out : []
    }
    // the new ones, and the offline ones
    readonly property int newCount: chapters.filter(c => fresh[c.id] === true).length
    readonly property int offlineCount: Object.keys(downloads).filter(k => downloads[k] === "done").length
    // the day its chapters come out, when they keep to one (the last few a
    // week apart on the same day), and the next one
    readonly property var rhythm: {
        const dated = chapters.filter(c => /^\d{4}-\d{2}-\d{2}/.test(c.released || "")).map(c => new Date(c.released.slice(0, 10) + "T12:00:00"))
                              .sort((a, b) => a - b).slice(-4)
        if (dated.length < 3)
            return null
        for (let i = 1; i < dated.length; ++i) {
            const days = Math.round((dated[i] - dated[i - 1]) / 86400000)
            if (days !== 7 || dated[i].getDay() !== dated[0].getDay())
                return null
        }
        const next = new Date(dated[dated.length - 1].getTime() + 7 * 86400000)
        if (next < new Date(Date.now() - 7 * 86400000))
            return null   // (it stopped)
        return { day: Qt.locale().dayName(next.getDay(), Locale.LongFormat), next: next }
    }

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + bottomInset + Theme.dp(72)
    function toTop() { contentY = 0 }

    readonly property var sec: Theme.section("read")
    readonly property var work: Object.assign({ key: workKey, type: type, id: itemId, addonUrl: addonUrl, local: local }, meta)
    readonly property var chapters: meta.chapters || []
    property int revision: 0
    Connections {
        target: Reader
        function onShelfChanged() { root.revision++ }
        function onDownloadsChanged() { root.revision++ }
        function onUpdatesChanged() { root.revision++ }
    }
    readonly property var readMap: { revision; return Reader.readMap(workKey) }
    readonly property var downloads: { revision; return local ? ({}) : Reader.downloadStates(workKey) }
    readonly property bool isKept: { revision; return Reader.kept(workKey) }
    readonly property var record: { revision; return Reader.work(workKey) }
    readonly property var last: (record && record.last) || null
    readonly property var fresh: {
        revision
        const m = {}
        for (const u of Reader.updates)
            if (u.key === workKey)
                m[u.chapter.id] = true
        return m
    }
    readonly property int readCount: chapters.filter(c => readMap[c.id]).length
    readonly property string sourceName: local ? qsTr("Your files") : ((Addons.readingSources.find(s => s.url === addonUrl) || {}).name || "")

    readonly property var listed: {
        let l = chapters
        if (filter === "unread")
            l = l.filter(c => !readMap[c.id])
        else if (filter === "downloaded")
            l = l.filter(c => downloads[c.id] === "done")
        if (volume !== "")
            l = l.filter(c => (c.volume || "-") === volume)
        if (newestFirst)
            l = l.slice().reverse()
        return l
    }
    // "Go to chapter": the list scrolled to it
    function goToChapter(n) {
        const want = String(n).trim()
        if (want === "")
            return
        let at = root.listed.findIndex(c => String(c.number) === want)
        if (at < 0) {
            // (in another volume, or filtered out: shown with all)
            filter = "all"
            volume = ""
            at = root.listed.findIndex(c => String(c.number) === want)
        }
        if (at < 0)
            return
        shown = Math.max(shown, at + 20)
        Qt.callLater(() => {
            const item = lines.itemAt(at)
            if (item)
                root.contentY = Math.max(0, Math.min(item.mapToItem(column, 0, 0).y - Theme.dp(120), root.contentHeight - root.height))
        })
    }

    function load() {
        error = ""
        if (key === "")
            return
        if (local) {
            const d = Reader.localDetails(workKey)
            meta = d
            if (!d.chapters)
                error = qsTr("This file or folder can no longer be read.")
            return
        }
        // what was kept of it shows at once; the add-on is asked again
        const kept = Reader.work(workKey)
        if (kept && kept.name)
            meta = kept
        loading = true
        request = Addons.meta(type, itemId, addonUrl)
    }
    onKeyChanged: { meta = ({}); shown = 120; volume = ""; Qt.callLater(load) }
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
                root.error = error
            }
        }
    }

    function chapterLine(c) {
        const n = c.number > 0 ? qsTr("Ch. %1").arg(c.number) : ""
        return n && c.title ? n + " · " + c.title : (n || c.title || qsTr("Chapter"))
    }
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
    function read(c) {
        Reader.read(root.work, c, root.chapters)
    }
    function readable(ms) { return Qt.locale().toString(new Date(ms), "d MMM yyyy") }
    function size(bytes) {
        return bytes > 1e9 ? (bytes / 1e9).toFixed(1) + " GB" : Math.max(1, Math.round(bytes / 1e6)) + " MB"
    }

    // a work's menu (NSFW, off the shelf), and the question before it goes
    ReadWorkMenu {
        id: workMenu
        parent: root
        onRemoveAsked: (w) => removeNote.ask(w)
    }
    ReadRemoveNote { id: removeNote }

    // what to download
    GlassMenu {
        id: downloadMenu
        parent: root
        themed: true
        width: Theme.dp(260)
        GlassMenu.Entry {
            text: qsTr("The Next 5 Chapters")
            onClicked: {
                const i = Math.max(0, root.chapters.indexOf(root.nextChapter))
                Reader.download(root.work, root.chapters.slice(i, i + 5))
            }
        }
        GlassMenu.Entry {
            text: qsTr("All Unread (%1)").arg(root.chapters.length - root.readCount)
            onClicked: Reader.download(root.work, root.chapters.filter(c => !root.readMap[c.id]))
        }
        GlassMenu.Entry {
            text: qsTr("All Chapters (%1)").arg(root.chapters.length)
            onClicked: Reader.download(root.work, root.chapters)
        }
    }

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        y: Theme.dp(24)
        width: root.width - 2 * Theme.pageMargin
        spacing: Theme.dp(26)

        // ---- the work ----
        SoftRect {
            Layout.fillWidth: true
            implicitHeight: Math.max(cover.height + Theme.dp(60), info.implicitHeight + Theme.dp(60))
            radius: Theme.dp(28)
            color: root.sec.card

            ReadTomo {
                id: cover
                x: Theme.dp(34)
                y: Theme.dp(30)
                width: Theme.dp(root.width > Theme.dp(900) ? 200 : 150)
                height: Math.round(width * 1.5)
                lean: -1.4
                work: Object.assign({}, root.work, { key: root.workKey })
                progress: root.chapters.length > 0 ? root.readCount / root.chapters.length : -1
                fresh: Object.keys(root.fresh).length
                enabled: root.nextChapter !== null
                onClicked: if (root.nextChapter) root.read(root.nextChapter)
            }

            ColumnLayout {
                id: info
                x: cover.x + cover.width + Theme.dp(34)
                y: Theme.dp(30)
                width: parent.width - x - Theme.dp(34) - (sheet.there ? sheet.width + Theme.dp(28) : 0)
                spacing: Theme.dp(10)
                Label {
                    Layout.fillWidth: true
                    text: [root.local ? qsTr("Your file") : root.type === "manga" ? qsTr("Manga") : qsTr("Comic"),
                           root.meta.status || "",
                           root.chapters.length > 0 ? ((root.chapters.length) === 1 ? qsTr("1 chapter") : qsTr("%n chapters", "", root.chapters.length)) : ""]
                          .filter(x => x).join(" · ").toUpperCase()
                    font.pixelSize: Theme.dp(11.5)
                    font.weight: Font.ExtraBold
                    font.letterSpacing: Theme.dp(1.3)
                    color: root.sec.deep
                    elide: Text.ElideRight
                }
                Label {
                    Layout.fillWidth: true
                    text: root.meta.name || (root.loading ? "" : root.itemId)
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    font.family: Theme.displayFamily
                    font.pixelSize: Theme.dp(40)
                    font.weight: Font.ExtraBold
                    color: Theme.ink
                }
                Label {
                    visible: text.length > 0
                    Layout.fillWidth: true
                    text: [root.meta.author || "", root.meta.year || ""].filter(x => x).join(" · ")
                    font.pixelSize: Theme.dp(15)
                    font.weight: Font.DemiBold
                    color: root.sec.deep
                    elide: Text.ElideRight
                }
                Label {
                    visible: text.length > 0
                    Layout.fillWidth: true
                    Layout.maximumWidth: Theme.dp(640)
                    text: root.meta.description || ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 5
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(15)
                    lineHeight: 1.12
                    color: Theme.ink
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.dp(8)
                    Repeater {
                        model: (root.meta.genres || []).slice(0, 5).concat(root.sourceName ? [root.sourceName] : [])
                        delegate: Rectangle {
                            required property string modelData
                            height: Theme.dp(28)
                            width: chipText.implicitWidth + Theme.dp(24)
                            radius: height / 2
                            color: Theme.alpha(Theme.paper, 0.75)
                            Label {
                                id: chipText
                                anchors.centerIn: parent
                                text: parent.modelData
                                font.pixelSize: Theme.dp(12.5)
                                font.weight: Font.Bold
                                color: root.sec.deep
                            }
                        }
                    }
                }
                Label {
                    visible: (root.meta.tagline || "").length > 0
                    Layout.fillWidth: true
                    text: root.meta.tagline || ""
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(12.5)
                    color: Theme.inkSoft
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(6)
                    spacing: Theme.dp(10)
                    PillButton {
                        visible: root.nextChapter !== null
                        accent: true
                        iconText: Icons.bookmark
                        text: !root.nextChapter ? ""
                              : (root.last && root.last.chapterId ? qsTr("Continue · %1").arg(root.chapterLine(root.nextChapter))
                                                                   : qsTr("Start Reading"))
                        onClicked: root.read(root.nextChapter)
                    }
                    PillButton {
                        visible: !root.local && root.meta.name !== undefined
                        iconText: root.isKept ? Icons.check : Icons.add
                        text: root.isKept ? qsTr("On Your Shelf") : qsTr("Keep on Your Shelf")
                        onClicked: Reader.keep(root.work, !root.isKept)
                    }
                    PillButton {
                        id: downloadButton
                        visible: !root.local && root.chapters.length > 0
                        iconText: Icons.ic_fluent_arrow_download_24_regular
                        text: qsTr("Download…")
                        onClicked: downloadMenu.popupAt(downloadButton, 0, downloadButton.height + Theme.dp(6))
                    }
                    // NSFW, off the shelf
                    ToolButton {
                        id: workMore
                        visible: root.meta.name !== undefined || root.local
                        size: Theme.dp(38)
                        radius: size / 2
                        baseColor: Theme.alpha(root.sec.deep, 0.08)
                        hoverColor: Theme.alpha(root.sec.deep, 0.16)
                        iconText: Icons.ellipsis
                        iconSize: Theme.dp(15)
                        iconColor: root.sec.deep
                        description: qsTr("More")
                        onClicked: workMenu.openFor(Object.assign({}, root.work, { key: root.workKey }), workMore, 0, workMore.height + Theme.dp(6))
                    }
                }
                LoadingDots {
                    visible: root.loading && !root.meta.name
                    color: Theme.inkSoft
                }
                Label {
                    visible: root.error.length > 0
                    Layout.fillWidth: true
                    text: root.error
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(14)
                    color: Theme.sections.video.deep
                }
            }

            // where you are in it: a library card
            Item {
                id: sheet
                readonly property bool there: root.width > Theme.dp(1100) && root.chapters.length > 0
                visible: there
                anchors.right: parent.right
                anchors.rightMargin: Theme.dp(30)
                y: Theme.dp(34)
                width: Theme.dp(280)
                height: sheetColumn.implicitHeight + Theme.dp(34)
                rotation: Theme.tilt(1.4)
                Shade {
                    target: sheetFace
                    cornerRadius: Theme.dp(18)
                    strength: 0.18
                    spread: Theme.dp(14)
                    offsetY: Theme.dp(8)
                }
                SoftRect {
                    id: sheetFace
                    anchors.fill: parent
                    radius: Theme.dp(18)
                    color: Theme.paper
                    antialiasing: true
                }
                Rectangle {
                    visible: !Theme.sober
                    x: (parent.width - width) / 2
                    y: -Theme.dp(10)
                    width: Theme.dp(62)
                    height: Theme.dp(20)
                    radius: Theme.dp(3)
                    rotation: -3
                    antialiasing: true
                    color: Theme.alpha(root.sec.fill, 0.95)
                }
                ColumnLayout {
                    id: sheetColumn
                    x: Theme.dp(18)
                    y: Theme.dp(18)
                    width: parent.width - Theme.dp(36)
                    spacing: Theme.dp(8)
                    Label {
                        text: qsTr("Your Reading Card").toUpperCase()
                        font.pixelSize: Theme.dp(11)
                        font.weight: Font.ExtraBold
                        font.letterSpacing: Theme.dp(1.3)
                        color: root.sec.deep
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("%1 of %2 chapters read").arg(root.readCount).arg(root.chapters.length)
                        font.pixelSize: Theme.dp(15)
                        font.weight: Font.ExtraBold
                        color: Theme.ink
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: Theme.dp(6)
                        radius: height / 2
                        color: Theme.alpha(root.sec.deep, 0.14)
                        Rectangle {
                            width: parent.width * (root.chapters.length ? root.readCount / root.chapters.length : 0)
                            height: parent.height
                            radius: height / 2
                            color: root.sec.deep
                        }
                    }
                    Label {
                        visible: root.last !== null && root.record.lastAt > 0
                        Layout.fillWidth: true
                        text: root.last ? qsTr("Last read on %1: %2, page %3").arg(root.readable(root.record.lastAt))
                                                                          .arg(root.chapterLine({ number: root.last.number, title: root.last.title }))
                                                                          .arg(root.last.page + 1)
                                        : ""
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(13)
                        color: Theme.inkSoft
                    }
                    // read, new, offline
                    RowLayout {
                        visible: root.chapters.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.dp(2)
                        spacing: Theme.dp(14)
                        Repeater {
                            model: [{ n: root.readCount, t: qsTr("read", "chapters") }, { n: root.newCount, t: qsTr("new", "chapters") }]
                                   .concat(root.local ? [] : [{ n: root.offlineCount, t: qsTr("offline", "chapters") }])
                            delegate: ColumnLayout {
                                required property var modelData
                                spacing: 0
                                Label {
                                    text: modelData.n
                                    font.family: Theme.cineFamily
                                    font.pixelSize: Theme.dp(24)
                                    font.weight: Font.Bold
                                    color: Theme.ink
                                }
                                Label {
                                    text: modelData.t
                                    font.pixelSize: Theme.dp(11.5)
                                    color: Theme.inkSoft
                                }
                            }
                        }
                    }
                    Label {
                        visible: root.rhythm !== null
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(12.5)
                        color: Theme.inkSoft
                        text: root.rhythm ? qsTr("New chapters on %1s · the next one, %2").arg(root.rhythm.day).arg(Qt.locale().toString(root.rhythm.next, "d MMM")) : ""
                    }
                    // where it is read from
                    Rectangle {
                        visible: !root.local && root.sourceName !== ""
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.dp(4)
                        implicitHeight: Theme.dp(1)
                        color: Theme.alpha(Theme.ink, 0.1)
                    }
                    ColumnLayout {
                        visible: !root.local && root.sourceName !== ""
                        Layout.fillWidth: true
                        spacing: Theme.dp(8)
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Read from %1").arg(root.sourceName)
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.dp(12.5)
                            font.weight: Font.Bold
                            color: Theme.ink
                        }
                        NoteChip {
                            visible: Addons.readingSources.length > 1
                            text: qsTr("Look in the Others")
                            onClicked: root.navigateTo("search|" + (root.meta.name || ""))
                        }
                    }
                }
            }
        }

        // ---- the chapters ----
        RowLayout {
            visible: root.chapters.length > 0
            Layout.fillWidth: true
            spacing: Theme.dp(10)
            Label {
                text: qsTr("Chapters")
                font.pixelSize: Theme.dp(21)
                font.weight: Font.ExtraBold
                color: Theme.ink
            }
            Item { Layout.fillWidth: true }
            Row {
                spacing: Theme.dp(4)
                Repeater {
                    model: [{ key: "all", title: qsTr("All") },
                            { key: "unread", title: qsTr("Unread · %1").arg(root.chapters.length - root.readCount) }]
                           .concat(root.local ? [] : [{ key: "downloaded", title: qsTr("Downloaded · %1").arg(Object.keys(root.downloads).filter(k => root.downloads[k] === "done").length) }])
                    delegate: T.AbstractButton {
                        required property var modelData
                        readonly property bool on: root.filter === modelData.key
                        implicitHeight: Theme.dp(36)
                        implicitWidth: chipLabel.implicitWidth + Theme.dp(28)
                        hoverEnabled: true
                        Accessible.name: modelData.title
                        onClicked: { root.filter = modelData.key; root.shown = 120 }
                        background: SoftRect {
                            radius: Theme.pill(height)
                            color: parent.on ? root.sec.fill : parent.hovered ? Theme.hover : "transparent"
                        }
                        contentItem: Label {
                            id: chipLabel
                            text: parent.modelData.title
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            font.pixelSize: Theme.dp(13)
                            font.weight: parent.on ? Font.ExtraBold : Font.DemiBold
                            color: parent.on ? root.sec.onFill : Theme.inkSoft
                        }
                    }
                }
            }
            PillButton {
                implicitHeight: Theme.dp(36)
                text: root.newestFirst ? qsTr("Newest First") : qsTr("Oldest First")
                onClicked: root.newestFirst = !root.newestFirst
            }
            // straight to one
            Rectangle {
                visible: root.chapters.length > 20
                Layout.preferredWidth: Theme.dp(118)
                Layout.preferredHeight: Theme.dp(36)
                radius: height / 2
                color: Theme.alpha(Theme.ink, 0.06)
                border.width: goTo.activeFocus ? Theme.dp(2) : Math.max(1, Theme.dp(1.5))
                border.color: goTo.activeFocus ? root.sec.deep : Theme.alpha(Theme.ink, 0.14)
                TextInput {
                    id: goTo
                    anchors.fill: parent
                    anchors.leftMargin: Theme.dp(14)
                    anchors.rightMargin: Theme.dp(14)
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.dp(13)
                    color: Theme.ink
                    selectByMouse: true
                    inputMethodHints: Qt.ImhFormattedNumbersOnly
                    Accessible.role: Accessible.EditableText
                    Accessible.name: qsTr("Go to chapter")
                    onAccepted: { root.goToChapter(text); text = "" }
                    Label {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: goTo.text.length === 0 && !goTo.activeFocus
                        text: qsTr("Go to ch.")
                        font.pixelSize: Theme.dp(13)
                        color: Theme.inkSoft
                    }
                }
            }
        }
        // its volumes, one at a time
        Flow {
            visible: root.volumes.length > 0
            Layout.fillWidth: true
            Layout.topMargin: -Theme.dp(8)
            spacing: Theme.dp(6)
            Repeater {
                model: [""].concat(root.volumes)
                delegate: NoteChip {
                    required property string modelData
                    text: modelData === "" ? qsTr("All Volumes") : modelData === "-" ? qsTr("Loose Chapters") : qsTr("Volume %1").arg(modelData)
                    selected: root.volume === modelData
                    Accessible.role: Accessible.RadioButton
                    onClicked: { root.volume = modelData; root.shown = 120 }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(2)
            Repeater {
                id: lines
                model: root.listed.slice(0, root.shown)
                delegate: T.AbstractButton {
                    id: line
                    required property var modelData
                    required property int index
                    readonly property bool isRead: root.readMap[modelData.id] === true
                    readonly property bool isNew: root.fresh[modelData.id] === true
                    readonly property bool here: root.last !== null && root.last.chapterId === modelData.id && !isRead
                    readonly property string dl: root.downloads[modelData.id] || ""
                    readonly property bool volumeStart: (modelData.volume || "") !== "" && (index === 0 || (root.listed[index - 1].volume || "") !== modelData.volume)
                    Layout.fillWidth: true
                    implicitHeight: Theme.dp(48) + (volumeStart ? Theme.dp(44) : 0)
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.name: root.chapterLine(modelData) + (isRead ? ", " + qsTr("read") : "")
                    onClicked: root.read(modelData)

                    background: Item {
                        SoftRect {
                            y: line.volumeStart ? Theme.dp(44) : 0
                            width: parent.width
                            height: Theme.dp(48)
                            radius: Theme.dp(12)
                            color: line.here ? root.sec.card : line.hovered ? Theme.hover
                                   : line.index % 2 === 1 ? Theme.alpha(root.sec.fill, 0.18) : "transparent"
                            border.width: line.here ? Theme.dp(2) : 0
                            border.color: root.sec.deep
                        }
                    }
                    contentItem: Item {
                        Label {
                            visible: line.volumeStart
                            y: Theme.dp(10)
                            x: Theme.dp(12)
                            text: qsTr("Volume %1").arg(line.modelData.volume)
                            font.pixelSize: Theme.dp(14)
                            font.weight: Font.ExtraBold
                            color: Theme.ink
                        }
                        RowLayout {
                            y: line.volumeStart ? Theme.dp(44) : 0
                            width: parent.width
                            height: Theme.dp(48)
                            spacing: Theme.dp(14)
                            Label {
                                Layout.leftMargin: Theme.dp(14)
                                Layout.preferredWidth: Theme.dp(52)
                                text: line.modelData.number > 0 ? String(line.modelData.number) : String(line.index + 1)
                                font.family: Theme.displayFamily
                                font.pixelSize: Theme.dp(17)
                                font.weight: Font.ExtraBold
                                color: line.isRead ? Theme.inkSoft : root.sec.deep
                            }
                            Label {
                                Layout.fillWidth: true
                                text: line.modelData.title || root.chapterLine(line.modelData)
                                elide: Text.ElideRight
                                font.pixelSize: Theme.dp(14.5)
                                font.weight: line.isRead ? Font.DemiBold : Font.Bold
                                color: line.isRead ? Theme.inkSoft : Theme.ink
                            }
                            Label {
                                visible: root.width > Theme.dp(760)
                                Layout.preferredWidth: Theme.dp(90)
                                text: line.modelData.released ? Qt.locale().toString(new Date(line.modelData.released + "T12:00:00"), "d MMM yyyy") : ""
                                font.pixelSize: Theme.dp(12.5)
                                color: Theme.inkSoft
                            }
                            // where it stands
                            Item {
                                Layout.preferredWidth: Theme.dp(150)
                                Layout.preferredHeight: Theme.dp(30)
                                readonly property var p: line.here ? Reader.progressOf(root.workKey, line.modelData.id) : ({})
                                Rectangle {
                                    visible: line.isNew || line.isRead
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: stateText.implicitWidth + Theme.dp(20)
                                    height: Theme.dp(26)
                                    radius: height / 2
                                    color: line.isNew ? Theme.sections.home.candy : root.sec.soft
                                    Label {
                                        id: stateText
                                        anchors.centerIn: parent
                                        text: line.isNew ? qsTr("New") : "✓ " + qsTr("Read", "a chapter already read")
                                        font.pixelSize: Theme.dp(12)
                                        font.weight: Font.ExtraBold
                                        color: line.isNew ? Theme.sections.home.onFill : root.sec.deep
                                    }
                                }
                                Column {
                                    visible: line.here
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width
                                    spacing: Theme.dp(4)
                                    Label {
                                        text: parent.parent.p.pages ? qsTr("Page %1 of %2").arg(parent.parent.p.page + 1).arg(parent.parent.p.pages) : ""
                                        font.pixelSize: Theme.dp(12)
                                        font.weight: Font.ExtraBold
                                        color: root.sec.deep
                                    }
                                    Rectangle {
                                        width: parent.width
                                        height: Theme.dp(5)
                                        radius: height / 2
                                        color: Theme.alpha(root.sec.deep, 0.15)
                                        Rectangle {
                                            width: parent.width * (parent.parent.parent.p.pages ? (parent.parent.parent.p.page + 1) / parent.parent.parent.p.pages : 0)
                                            height: parent.height
                                            radius: height / 2
                                            color: root.sec.deep
                                        }
                                    }
                                }
                            }
                            // read or not, by hand
                            ToolButton {
                                size: Theme.dp(36)
                                radius: size / 2
                                iconText: Icons.check
                                iconSize: Theme.dp(15)
                                iconColor: line.isRead ? root.sec.deep : Theme.alpha(Theme.ink, 0.35)
                                description: line.isRead ? qsTr("Mark as Unread") : qsTr("Mark as Read")
                                onClicked: Reader.setRead(root.workKey, [line.modelData.id], !line.isRead)
                            }
                            // offline
                            ToolButton {
                                visible: !root.local
                                Layout.rightMargin: Theme.dp(6)
                                size: Theme.dp(36)
                                radius: size / 2
                                iconText: line.dl === "done" ? Icons.ok : Icons.ic_fluent_arrow_download_24_regular
                                iconSize: Theme.dp(16)
                                iconColor: line.dl === "done" ? root.sec.deep : line.dl === "failed" ? Theme.sections.video.deep : Theme.inkSoft
                                opacity: line.dl === "queued" || line.dl === "loading" ? 0.5 : 1
                                description: line.dl === "done" ? qsTr("Remove the Download")
                                             : line.dl === "queued" || line.dl === "loading" ? qsTr("Cancel the Download")
                                             : qsTr("Download")
                                onClicked: {
                                    if (line.dl === "done")
                                        Reader.removeDownload(root.workKey, line.modelData.id)
                                    else if (line.dl === "queued" || line.dl === "loading")
                                        Reader.cancelDownload(root.workKey, line.modelData.id)
                                    else
                                        Reader.download(root.work, [line.modelData])
                                }
                            }
                        }
                    }
                }
            }
            PillButton {
                visible: root.listed.length > root.shown
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: Theme.dp(10)
                text: qsTr("Show %n More", "", Math.min(200, root.listed.length - root.shown))
                onClicked: root.shown += 200
            }
            Label {
                visible: root.chapters.length > 0 && root.listed.length === 0
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(20)
                horizontalAlignment: Text.AlignHCenter
                text: root.filter === "unread" ? qsTr("You have read every chapter.") : qsTr("No chapters downloaded yet.")
                font.pixelSize: Theme.dp(14)
                color: Theme.inkSoft
            }
        }
    }
}
