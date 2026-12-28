// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the films and episodes downloaded to watch offline — first the ones
// coming (how far, how fast; paused, waiting their turn, or that failed),
// then the ones here, a series' episodes together. Each a slip: its poster,
// what it is, its state, and on its stub the share of it here (done, a check)
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    property real bottomInset: 0
    signal navigateTo(string page)

    readonly property var pal: Theme.sections.video
    // the rows: built again only when what is listed (or where) changes,
    // not as the bytes come (a row reads its own state, as it changes)
    property var rows: []
    property string _shape: ""
    function rebuild() {
        const all = Downloads.items
        const order = { downloading: 0, looking: 1, queued: 2, paused: 3 }
        // (the one that comes first, first: as they wait their turn, the
        // oldest; the list is newest first)
        const coming = all.map((d, i) => Object.assign({ at: i }, d)).filter(d => order[d.state] !== undefined)
                          .sort((a, b) => (order[a.state] - order[b.state]) || (a.added - b.added) || (b.at - a.at))
        const failed = all.filter(d => d.state === "failed")
        const ready = all.filter(d => d.state === "done")
        const out = []
        if (coming.length > 0) {
            out.push({ header: true, key: "coming", title: qsTr("Downloading") })
            for (const d of coming)
                out.push({ id: d.id, lone: true })
        }
        if (failed.length > 0) {
            out.push({ header: true, key: "failed", title: qsTr("Not downloaded") })
            for (const d of failed)
                out.push({ id: d.id, lone: true })
        }
        if (ready.length > 0) {
            out.push({ header: true, key: "ready", title: qsTr("Ready offline") })
            // a series' episodes together (the one finished last, first)
            const groups = []
            const bySeries = {}
            const films = []
            for (const d of ready) {
                if (!d.series) {
                    films.push(d)
                    continue
                }
                let g = bySeries[d.metaId]
                if (!g) {
                    g = bySeries[d.metaId] = { metaId: d.metaId, title: d.title, item: d.item, last: 0, episodes: [] }
                    groups.push(g)
                }
                g.last = Math.max(g.last, d.finished || 0)
                g.episodes.push(d)
            }
            groups.sort((a, b) => b.last - a.last)
            for (const g of groups) {
                g.episodes.sort((a, b) => (a.season - b.season) || (a.episode - b.episode))
                out.push({ group: true, key: g.metaId, title: g.title, item: g.item, ids: g.episodes.map(e => e.id) })
                for (const e of g.episodes)
                    out.push({ id: e.id, lone: false })
            }
            if (films.length > 0) {
                films.sort((a, b) => (b.finished || 0) - (a.finished || 0))
                if (groups.length > 0)
                    out.push({ group: true, key: "films", title: qsTr("Films"), item: null, ids: films.map(f => f.id) })
                for (const f of films)
                    out.push({ id: f.id, lone: true })
            }
        }
        const shape = out.map(r => r.header ? "h" + r.key : r.group ? "g" + r.key : r.id).join("\n")
        if (shape !== _shape) {
            _shape = shape
            rows = out
        }
    }
    Component.onCompleted: rebuild()
    Connections {
        target: Downloads
        function onChanged() { root.rebuild() }
    }

    // a film's or a series' page (the add-on's)
    function pageOf(item) {
        return item ? "vaddon|" + item.type + "|" + item.id + "|" + (item.addonUrl || "") : ""
    }

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: body.height

    // (a column, not a list: few of them, and a list whose rows change
    // height as they are built drifts from its top)
    Column {
        id: body
        width: root.width
        spacing: Theme.dp(12)
        Item {
            id: topSlot
            x: Theme.pageMargin
            width: root.width - 2 * Theme.pageMargin
            height: top.implicitHeight + Theme.dp(8)
            ColumnLayout {
                id: top
                width: parent.width
                spacing: Theme.dp(14)
                LibraryTitle {
                    id: title
                    Layout.fillWidth: true
                    title: qsTr("Downloads")
                    showScan: false
                    showPlus: false
                    detail: {
                        Downloads.revision
                        const parts = []
                        if (Downloads.readyCount > 0)
                            parts.push(Downloads.readyCount === 1 ? qsTr("1 ready offline") : qsTr("%1 ready offline").arg(Downloads.readyCount))
                        if (Downloads.activeCount > 0)
                            parts.push(Downloads.activeCount === 1 ? qsTr("1 coming") : qsTr("%1 coming").arg(Downloads.activeCount))
                        if (Downloads.readyBytes > 0)
                            parts.push(Theme.formatSize(Downloads.readyBytes))
                        return parts.join(" · ")
                    }
                    // (Video's tabs: an add-on's opens in Movies & Shows)
                    onTabClicked: (key) => root.navigateTo(key ? "movies|" + key : "movies")
                    // (side by side: few, and short)
                    Row {
                        spacing: Theme.dp(10)
                        PillButton {
                            visible: Downloads.activeCount > 0
                            iconText: Icons.pause_filled
                            text: qsTr("Pause All")
                            onClicked: Downloads.pauseAll()
                        }
                        PillButton {
                            readonly property bool anyPaused: { Downloads.revision; return Downloads.items.some(d => d.state === "paused") }
                            visible: anyPaused
                            iconText: Icons.play_filled
                            text: qsTr("Resume All")
                            onClicked: Downloads.resumeAll()
                        }
                        PillButton {
                            iconText: Icons.folder
                            text: qsTr("Open Folder")
                            onClicked: Downloads.openFolder()
                        }
                    }
                }
                // where they go (and another place for them)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.dp(4)
                    spacing: Theme.dp(10)
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Saved in %1").arg(Downloads.folder)
                        elide: Text.ElideMiddle
                        font.pixelSize: Theme.dp(13)
                        color: Theme.inkSoft
                    }
                    TextLink {
                        text: qsTr("Change…")
                        onClicked: Downloads.chooseFolder()
                    }
                    TextLink {
                        visible: Downloads.folder !== Downloads.defaultFolder
                        text: qsTr("Use the Usual Place")
                        onClicked: Downloads.resetFolder()
                    }
                }
                // none yet: how one comes here
                Item {
                    visible: root.rows.length === 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: emptyColumn.implicitHeight + Theme.dp(80)
                    ColumnLayout {
                        id: emptyColumn
                        anchors.centerIn: parent
                        width: Math.min(parent.width - Theme.dp(40), Theme.dp(440))
                        spacing: Theme.dp(10)
                        // an empty slip, its stub waiting
                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: Theme.dp(200)
                            Layout.preferredHeight: Theme.dp(64)
                            Layout.bottomMargin: Theme.dp(8)
                            rotation: -3
                            Rectangle {
                                width: parent.width - Theme.dp(56)
                                height: parent.height
                                topLeftRadius: Theme.dp(12)
                                bottomLeftRadius: Theme.dp(12)
                                color: "transparent"
                                border.width: Theme.dp(2)
                                border.color: Theme.alpha(root.pal.deep, 0.35)
                                Rectangle {
                                    x: Theme.dp(18); y: Theme.dp(18)
                                    width: Theme.dp(78); height: Theme.dp(8); radius: height / 2
                                    color: Theme.alpha(root.pal.deep, 0.22)
                                }
                                Rectangle {
                                    x: Theme.dp(18); y: Theme.dp(34)
                                    width: Theme.dp(52); height: Theme.dp(6); radius: height / 2
                                    color: Theme.alpha(root.pal.deep, 0.14)
                                }
                            }
                            Rectangle {
                                x: parent.width - width
                                width: Theme.dp(56)
                                height: parent.height
                                topRightRadius: Theme.dp(12)
                                bottomRightRadius: Theme.dp(12)
                                color: Theme.alpha(root.pal.fill, 0.55)
                                CinePerforation {
                                    x: -width / 2
                                    height: parent.height
                                    color: Theme.alpha(root.pal.deep, 0.35)
                                }
                                IconLabel {
                                    anchors.centerIn: parent
                                    text: Icons.ic_fluent_arrow_download_24_regular
                                    font.pixelSize: Theme.dp(20)
                                    color: root.pal.deep
                                }
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: qsTr("Nothing downloaded yet")
                            font.pixelSize: Theme.dp(18)
                            font.weight: Font.Bold
                            color: Theme.ink
                        }
                        Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            text: qsTr("On a film's or a series' page, Download keeps it on this computer to watch without a connection.")
                            font.pixelSize: Theme.dp(14)
                            lineHeight: 1.15
                            color: Theme.inkSoft
                        }
                    }
                }
            }
        }
        Repeater {
            model: root.rows
            delegate: Item {
                id: slot
                required property var modelData
                width: root.width
                height: modelData.header ? sectionLabel.height : modelData.group ? groupRow.height : slip.height

                // ---- "Downloading", "Ready offline" ----
                RowLayout {
                    id: sectionLabel
                    visible: slot.modelData.header === true
                    x: Theme.pageMargin
                    width: root.width - 2 * Theme.pageMargin
                    height: visible ? Theme.dp(58) : 0
                    spacing: Theme.dp(10)
                    Label {
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: Theme.dp(4)
                        text: (slot.modelData.title || "").toUpperCase()
                        font.family: Theme.cineFamily
                        font.weight: Font.Bold
                        font.pixelSize: Theme.dp(17)
                        font.letterSpacing: Theme.dp(1.5)
                        color: root.pal.deep
                    }
                    Label {
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: Theme.dp(6)
                        Layout.fillWidth: true
                        visible: slot.modelData.key === "coming" && Downloads.rate > 0
                        text: qsTr("%1/s").arg(Theme.formatSize(Downloads.rate))
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.DemiBold
                        color: Theme.inkSoft
                    }
                }

                // ---- a series (its episodes under it), or the films ----
                T.AbstractButton {
                    id: groupRow
                    visible: slot.modelData.group === true
                    readonly property bool linked: !!slot.modelData.item
                    x: Theme.pageMargin
                    width: Math.min(root.width - 2 * Theme.pageMargin, Theme.dp(1100))
                    height: visible ? Theme.dp(40) : 0
                    hoverEnabled: linked
                    enabled: linked
                    focusPolicy: linked ? Qt.TabFocus : Qt.NoFocus
                    Accessible.role: Accessible.Link
                    onClicked: root.navigateTo(root.pageOf(slot.modelData.item))
                    readonly property var count: {
                        Downloads.revision
                        const ids = slot.modelData.ids || []
                        let bytes = 0
                        for (const id of ids)
                            bytes += Downloads.stateOf(id).size || 0
                        return { n: ids.length, bytes: bytes }
                    }
                    contentItem: RowLayout {
                        spacing: Theme.dp(10)
                        Label {
                            Layout.maximumWidth: groupRow.width * 0.7
                            text: slot.modelData.title || ""
                            elide: Text.ElideRight
                            font.pixelSize: Theme.dp(17)
                            font.weight: Font.ExtraBold
                            font.underline: groupRow.hovered || groupRow.visualFocus
                            color: Theme.ink
                        }
                        Label {
                            Layout.fillWidth: true
                            text: [!slot.modelData.item ? (groupRow.count.n === 1 ? qsTr("1 film") : qsTr("%1 films").arg(groupRow.count.n))
                                                        : (groupRow.count.n === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(groupRow.count.n)),
                                   groupRow.count.bytes > 0 ? Theme.formatSize(groupRow.count.bytes) : ""].filter(s => s).join(" · ")
                            elide: Text.ElideRight
                            font.pixelSize: Theme.dp(13)
                            color: Theme.inkSoft
                        }
                    }
                }

                // ---- one: a slip ----
                DownloadSlip {
                    id: slip
                    visible: !slot.modelData.header && !slot.modelData.group
                    x: Theme.pageMargin
                    width: Math.min(root.width - 2 * Theme.pageMargin, Theme.dp(1100))
                    height: visible ? implicitHeight : 0
                    pal: root.pal
                    downloadId: slot.modelData.id || ""
                    // (under its series: the episode is what it is)
                    lone: slot.modelData.lone !== false
                    onMenu: (from, x, y) => downloadMenu.openFor(slip.download.item, from, x, y)
                }
            }
        }
        // (room for the arrow back up below the last one)
        Item { width: 1; height: root.bottomInset + Theme.dp(60) }
    }

    DownloadMenu {
        id: downloadMenu
        // (the page, not what scrolls in it: room is looked for in what is seen)
        parent: root
        offersPage: false
        offersItemPage: true
        onOpenItemPage: (item) => root.navigateTo(root.pageOf(item))
    }

    // back to the top, once well down
    BackToTop {
        view: root
        bottomMargin: Theme.dp(20)
    }

    // ---- a link in words (the folder's: change it) ----
    component TextLink: T.AbstractButton {
        id: link
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        implicitWidth: implicitContentWidth
        implicitHeight: implicitContentHeight
        contentItem: Label {
            text: link.text
            font.pixelSize: Theme.dp(13)
            font.weight: Font.Bold
            font.underline: link.hovered || link.visualFocus
            color: root.pal.deep
        }
    }
}
