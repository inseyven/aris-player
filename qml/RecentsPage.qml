// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// recently played, newest first, grouped by day
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

ListView {
    id: root
    property real bottomInset: 0
    signal navigateTo(string page)
    signal openFiles()

    readonly property var entries: { Library.historyRevision; Library.revision; return Library.recents() }
    // the newest with their pictures; the rest as a record in words, a
    // series on one line (where it was left and what comes next)
    readonly property int pictured: 12
    readonly property var rows: {
        const out = []
        const now = new Date()
        const today = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
        const day = 24 * 3600 * 1000
        let group = ""
        const first = entries.slice(0, pictured)
        for (const e of first) {
            const t = new Date(e.time).getTime()
            const g = t >= today ? qsTr("Today") : t >= today - day ? qsTr("Yesterday")
                    : t >= today - 6 * day ? qsTr("This Week") : t >= today - 30 * day ? qsTr("This Month") : qsTr("Earlier")
            if (g !== group) { out.push({ header: true, title: g }); group = g }
            out.push(e)
        }
        const rest = entries.slice(pictured)
        if (rest.length === 0)
            return out
        out.push({ header: true, title: qsTr("Record") })
        const series = {}
        for (const e of rest) {
            if (e.show && e.media === "video") {
                const s = series[e.show]
                if (s) {
                    s.urls.push(e.url)
                    s.count++
                    continue
                }
                const next = root.nextEpisode(e)
                const row = { log: true, title: e.show, time: e.time, url: next ? next.url : e.url, urls: [e.url], count: 1,
                              where: root.episodeName(e.season, e.episode), next: next ? root.episodeName(next.season, next.episode) : "" }
                series[e.show] = row
                out.push(row)
            } else {
                const f = e.duration > 0 ? (e.position || 0) / e.duration : 0
                out.push({ log: true, title: e.title || e.url || "", time: e.time, url: e.url, urls: [e.url], count: 1,
                           where: e.kind === "audio" ? qsTr("listened")
                                  : f > 0.01 && f < 0.95 ? qsTr("%1 left").arg(Theme.formatDuration(e.duration - (e.position || 0)))
                                  : qsTr("watched"),
                           next: "" })
            }
        }
        return out
    }
    // out of Recents (Home's notes too)
    function forget(urls) {
        for (const u of urls) {
            Library.removeFromHistory(u)
            Settings.removeRecent(u)
            // (an add-on's: out of Continue Watching too)
            Addons.forgetPlayed(u)
        }
    }
    function episodeName(season, episode) {
        return season > 0 || episode > 0 ? qsTr("S%1·E%2").arg(season).arg(episode) : ""
    }
    // the episode after `e` in your library (null: none, or not there)
    function nextEpisode(e) {
        if (!e.show)
            return null
        const s = Library.show(e.show)
        if (!s || !s.seasons)
            return null
        const eps = []
        for (const season of s.seasons) for (const x of season.episodes) eps.push(x)
        const i = eps.findIndex(x => x.url === e.url)
        return i >= 0 && i + 1 < eps.length ? eps[i + 1] : null
    }

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    model: rows
    header: Item {
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        height: Theme.sober ? sober.height : title.implicitHeight
        // (sober: Home's own top, its two pages where they are there: going
        // from one to the other moves nothing)
        RowLayout {
            id: sober
            visible: Theme.sober
            width: parent.width
            height: Theme.dp(26) + Theme.dp(38) + Theme.dp(6)
            spacing: Theme.dp(6)
            NoteChip {
                Layout.topMargin: Theme.dp(20)
                text: qsTr("Overview")
                Accessible.role: Accessible.PageTab
                onClicked: root.navigateTo("home")
            }
            NoteChip {
                Layout.topMargin: Theme.dp(20)
                text: qsTr("Recents")
                selected: true
                Accessible.role: Accessible.PageTab
            }
            Label {
                Layout.topMargin: Theme.dp(20)
                Layout.leftMargin: Theme.dp(8)
                visible: root.entries.length > 0
                text: title.detail
                font.pixelSize: Theme.dp(13)
                color: Theme.inkSoft
            }
            Item { Layout.fillWidth: true }
            PillButton {
                Layout.topMargin: Theme.dp(20)
                iconText: Icons.add
                text: qsTr("Open File…")
                onClicked: root.openFiles()
            }
            PillButton {
                Layout.topMargin: Theme.dp(20)
                Layout.leftMargin: Theme.dp(2)
                visible: root.entries.length > 0
                text: qsTr("Clear History")
                onClicked: title.clearAll()
            }
        }
        LibraryTitle {
            id: title
            visible: !Theme.sober
            width: parent.width
            function clearAll() {
                for (const e of Library.recents())
                    Addons.forgetPlayed(e.url)
                Library.clearHistory()
                Settings.clearRecent()
            }
            title: qsTr("Recents")
            // Home's ways in: a file
            plusDescription: qsTr("Open a file")
            plus: () => root.openFiles()
            detail: root.entries.length === 0 ? "" : root.entries.length === 1 ? qsTr("1 item played") : qsTr("%1 items played").arg(root.entries.length)
            showScan: false
            PillButton {
                visible: root.entries.length > 0
                text: qsTr("Clear History")
                onClicked: title.clearAll()
            }
        }
    }
    // (room for the arrow back up below the last line)
    footer: Item { width: 1; height: root.bottomInset + Theme.dp(72) }

    // rows sit inside a full-width slot (ListView places its delegates at x = 0,
    // and a Loader sizes what it loads to itself)
    delegate: Item {
        id: slot
        required property var modelData
        width: root.width
        height: modelData.header ? groupLabel.height : modelData.log ? Theme.dp(38) : Theme.dp(64)

        Label {
            id: groupLabel
            visible: slot.modelData.header === true
            x: Theme.pageMargin
            topPadding: Theme.dp(16)
            bottomPadding: Theme.dp(6)
            text: slot.modelData.title || ""
            font.pixelSize: Theme.dp(17)
            font.weight: Font.Bold
        }

        // ---- a line of the record ----
        T.ItemDelegate {
            id: logRow
            visible: slot.modelData.log === true
            readonly property var e: slot.modelData
            x: Theme.pageMargin - Theme.dp(10)
            width: root.width - 2 * Theme.pageMargin + Theme.dp(20)
            height: Theme.dp(36)
            hoverEnabled: true
            Accessible.name: e.title + (e.where ? ", " + e.where : "") + (e.next ? ", " + qsTr("next: %1").arg(e.next) : "")
            background: SoftRect {
                radius: Theme.dp(8)
                color: logRow.hovered ? Theme.hover : "transparent"
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            contentItem: RowLayout {
                spacing: Theme.dp(10)
                Label {
                    Layout.leftMargin: Theme.dp(10)
                    Layout.maximumWidth: logRow.width * 0.45
                    text: logRow.e.title || ""
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                Label {
                    Layout.fillWidth: true
                    text: (logRow.e.where || "")
                          + (logRow.e.next ? "  →  " + qsTr("next: %1").arg(logRow.e.next) : "")
                          + (logRow.e.count > 1 ? "  ·  " + qsTr("%n episodes", "", logRow.e.count) : "")
                    color: Theme.secondary
                    font.pixelSize: Theme.fontSmall
                    elide: Text.ElideRight
                }
                Label {
                    readonly property real t: logRow.e.time ? new Date(logRow.e.time).getTime() : 0
                    visible: t > 0
                    text: Qt.formatDate(new Date(t), Locale.ShortFormat)
                    color: Theme.secondary
                    font.pixelSize: Theme.fontSmall
                }
                // out of Recents, at hand while the pointer is on the line
                // (its room kept: the line does not shift)
                Item {
                    Layout.rightMargin: Theme.dp(6)
                    implicitWidth: Theme.dp(24)
                    implicitHeight: Theme.dp(24)
                    ToolButton {
                        anchors.fill: parent
                        visible: logRow.hovered || activeFocus
                        size: Theme.dp(24)
                        radius: size / 2
                        iconText: Icons.close
                        iconSize: Theme.dp(10)
                        iconColor: Theme.secondary
                        description: qsTr("Remove from Recents")
                        onClicked: root.forget(logRow.e.urls)
                    }
                }
            }
            // (a series: its next episode, when the library has it)
            onClicked: Player.openUrl(logRow.e.url)
            MouseArea {
                anchors.fill: parent
                z: 10
                acceptedButtons: Qt.RightButton
                onClicked: (mouse) => menu.show(logRow, mouse.x, mouse.y, {
                    urls: [logRow.e.url], path: "",
                    removeText: qsTr("Remove from Recents"),
                    onRemove: () => root.forget(logRow.e.urls) })
            }
        }

        T.ItemDelegate {
            id: row
            visible: !slot.modelData.header && !slot.modelData.log
            readonly property var e: slot.modelData
            readonly property real fraction: e.duration > 0 ? Math.min(1, (e.position || 0) / e.duration) : 0
            x: Theme.pageMargin - Theme.dp(10)
            width: root.width - 2 * Theme.pageMargin + Theme.dp(20)
            height: Theme.dp(62)
            hoverEnabled: true
            background: SoftRect {
                radius: Theme.dp(10)
                color: row.hovered ? Theme.hover : "transparent"
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            contentItem: RowLayout {
                spacing: Theme.dp(14)
                SquircleRect {
                    Layout.leftMargin: Theme.dp(10)
                    Layout.preferredWidth: row.e.kind === "audio" ? Theme.dp(46) : Theme.dp(82)
                    Layout.preferredHeight: Theme.dp(46)
                    radius: Theme.dp(7)
                    color: Theme.tile
                    IconLabel {
                        anchors.centerIn: parent
                        visible: img.status !== Image.Ready
                        text: row.e.kind === "audio" ? Icons.topbar_music : (row.e.kind === "stream" ? Icons.stream : Icons.topbar_video)
                        color: Theme.secondary
                    }
                    RoundedImage {
                        id: img
                        anchors.fill: parent
                        radius: Theme.dp(7)
                        source: Theme.recentArt(row.e)
                        visible: status === Image.Ready
                    }
                    // how much of it was watched
                    Rectangle {
                        visible: row.fraction > 0.01 && row.e.kind !== "audio"
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Theme.dp(5)
                        height: Theme.dp(3)
                        radius: height / 2
                        color: Qt.rgba(1, 1, 1, 0.35)
                        Rectangle {
                            width: parent.width * row.fraction
                            height: parent.height
                            radius: height / 2
                            color: Theme.accentOnDark
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(2)
                    Label { Layout.fillWidth: true; text: row.e.title || row.e.url || ""; font.weight: Font.Medium }
                    Label {
                        Layout.fillWidth: true
                        text: row.e.subtitle || row.e.path || row.e.url || ""
                        color: Theme.secondary
                        font.pixelSize: Theme.fontSmall
                        elide: Text.ElideMiddle
                    }
                }
                // how long it is (or how much is left), and when it was played
                ColumnLayout {
                    Layout.preferredWidth: Theme.dp(150)
                    spacing: Theme.dp(2)
                    Label {
                        Layout.alignment: Qt.AlignRight
                        visible: text.length > 0
                        text: {
                            const d = row.e.duration || 0
                            if (d <= 0)
                                return ""
                            if (row.e.kind === "audio" || row.fraction <= 0.01 || row.fraction >= 0.99)
                                return d >= 3600 ? Theme.formatDuration(d) : Theme.formatTime(d)
                            return qsTr("%1 left").arg(Theme.formatDuration(d - (row.e.position || 0)))
                        }
                        color: Theme.text
                        font.pixelSize: Theme.fontSmall
                    }
                    Label {
                        Layout.alignment: Qt.AlignRight
                        readonly property real t: row.e.time ? new Date(row.e.time).getTime() : 0
                        visible: t > 0
                        // hours and minutes today; the day before that
                        text: t > Date.now() - 24 * 3600 * 1000 ? Qt.formatTime(new Date(t), "HH:mm")
                                                               : Qt.formatDate(new Date(t), Locale.ShortFormat)
                        color: Theme.secondary
                        font.pixelSize: Theme.fontSmall
                    }
                }
                Item {
                    Layout.rightMargin: Theme.dp(6)
                    implicitWidth: Theme.dp(28)
                    implicitHeight: Theme.dp(28)
                    ToolButton {
                        anchors.fill: parent
                        visible: row.hovered || activeFocus
                        size: Theme.dp(28)
                        radius: size / 2
                        iconText: Icons.close
                        iconSize: Theme.dp(11)
                        iconColor: Theme.secondary
                        description: qsTr("Remove from Recents")
                        onClicked: root.forget([row.e.url])
                    }
                }
            }
            onClicked: Player.openUrl(row.e.url)
            MouseArea {
                anchors.fill: parent
                z: 10
                acceptedButtons: Qt.RightButton
                onClicked: (mouse) => menu.show(row, mouse.x, mouse.y, {
                    urls: [row.e.url], path: row.e.path || "",
                    removeText: qsTr("Remove from Recents"),
                    onRemove: () => root.forget([row.e.url]) })
            }
        }
    }

    EmptyState {
        visible: root.entries.length === 0
        glyph: Icons.time
        text: qsTr("What you play appears here")
    }

    MediaMenu { id: menu }

    // back to the top, once well down
    BackToTop {
        view: root
        bottomMargin: Theme.dp(20)
    }
}
