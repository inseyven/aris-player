// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Home's right side in a very wide window — the episodes that come
// out these days of the series you follow, and what you are reading
import QtQuick
import QtQuick.Layouts
import VISIV.Core

GridLayout {
    id: side
    property var page
    // how tall the rows beside it are: as many of each as fill that, and the
    // two notes side by side when one under the other would leave a hole
    property real tall: 0
    readonly property real line: Theme.dp(68)
    readonly property real frame: Theme.dp(62)
    function fits(room) { return Math.floor((room - frame) / line) }
    readonly property bool pair: soon.length > 0 && reading.length > 0
                                 && 2 * frame + rowSpacing + (soon.length + Math.min(2, reading.length)) * line > tall + Theme.dp(8)
    readonly property int soonCount: Math.max(1, Math.min(soon.length, fits(tall)))
    readonly property int readingCount: Math.max(1, Math.min(reading.length, fits(pair || soon.length === 0 ? tall : tall - frame - soon.length * line - rowSpacing)))
    columns: pair ? 2 : 1
    columnSpacing: Theme.dp(24)
    rowSpacing: Theme.dp(24)
    readonly property bool any: soon.length + reading.length > 0
    // (the nearest first; a week ahead at the most)
    readonly property var soon: {
        const today = new Date(); today.setHours(0, 0, 0, 0)
        const last = today.getTime() + 8 * 86400000
        const out = [], had = {}
        for (const s of Addons.seriesUpdates) {
            const e = s.next && s.next.fresh ? s.next : s.upcoming
            const at = e ? page.dateMs(e.released) : 0
            if (!(at >= today.getTime() && at < last))
                continue
            // (the same series from two add-ons: once, the one with a picture)
            const k = page.seriesKey(s), twin = had[k]
            const pictured = !!(e.thumbnail || s.background || s.poster)
            if (twin === undefined) { had[k] = out.length; out.push({ s: s, e: e, at: at, pictured: pictured }) }
            else if (pictured && !out[twin].pictured) out[twin] = { s: s, e: e, at: at, pictured: true }
        }
        return out.sort((a, b) => a.at - b.at).slice(0, 5)
    }
    readonly property var hidden: Reader.showNsfw ? [] : Reader.nsfwKeys
    readonly property var reading: Reader.shelf.filter(w => hidden.indexOf(w.key) < 0 && w.last && w.last.chapterId
                                                            && !(w.chapterCount > 0 && w.readCount >= w.chapterCount)).slice(0, 10)
    function dayOf(ms) {
        const a = new Date(); a.setHours(0, 0, 0, 0)
        const b = new Date(ms); b.setHours(0, 0, 0, 0)
        const n = Math.round((b - a) / 86400000)
        return n <= 0 ? qsTr("Today") : n === 1 ? qsTr("Tomorrow") : Qt.locale().dayName(b.getDay(), Locale.LongFormat)
    }

    component Paper: Item {
        id: paper
        property string title
        property var pal: Theme.sections.home
        default property alias content: inner.data
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.alignment: Qt.AlignTop
        implicitHeight: inner.implicitHeight + Theme.dp(62)
        Shade { target: face; cornerRadius: Theme.dp(20); strength: 0.15; spread: Theme.dp(14); offsetY: Theme.dp(6) }
        SoftRect {
            id: face
            anchors.fill: parent
            radius: Theme.dp(20)
            color: Theme.dark ? (Theme.sober ? "#2A2C30" : "#352F4B") : "#FFFEFA"
        }
        Rectangle {
            visible: !Theme.sober
            x: (parent.width - width) / 2
            y: -Theme.dp(10)
            width: Theme.dp(64)
            height: Theme.dp(20)
            radius: Theme.dp(3)
            rotation: -2
            antialiasing: true
            color: Theme.alpha(paper.pal.fill, 0.92)
        }
        Label {
            x: Theme.dp(18)
            y: Theme.dp(16)
            text: paper.title
            font.family: Theme.displayFamily
            font.weight: Font.Bold
            font.pixelSize: Theme.dp(20)
            font.letterSpacing: -0.02 * Theme.dp(20)
            color: Theme.ink
            Accessible.role: Accessible.Heading
        }
        ColumnLayout {
            id: inner
            x: Theme.dp(18)
            y: Theme.dp(48)
            width: parent.width - Theme.dp(30)
            spacing: Theme.dp(2)
        }
    }
    Paper {
        visible: side.soon.length > 0
        title: qsTr("These Days")
        pal: Theme.sections.calendar
        Repeater {
            model: side.soon.slice(0, side.soonCount)
            delegate: SmallTile {
                required property var modelData
                Layout.fillWidth: true
                title: modelData.s.name
                subtitle: side.dayOf(modelData.at) + " · " + qsTr("S%1 · E%2").arg(modelData.e.season).arg(modelData.e.episode)
                image: modelData.e.thumbnail || modelData.s.background || modelData.s.poster || ""
                spares: [modelData.s.background, modelData.s.poster]
                glyph: Icons.tv
                onClicked: side.page.navigateTo("addon|series|" + modelData.s.metaId + "|" + modelData.s.addonUrl)
            }
        }
    }
    Paper {
        visible: side.reading.length > 0
        title: qsTr("Keep Reading")
        pal: Theme.sections.read
        Repeater {
            model: side.reading.slice(0, side.readingCount)
            delegate: SmallTile {
                required property var modelData
                Layout.fillWidth: true
                pal: Theme.sections.read
                title: modelData.name || ""
                subtitle: modelData.last.number > 0 ? qsTr("Ch. %1").arg(modelData.last.number)
                          : modelData.last.pages ? qsTr("Page %1 of %2").arg(modelData.last.page + 1).arg(modelData.last.pages) : ""
                image: modelData.poster || ""
                glyph: Icons.bookmark
                onClicked: side.page.navigateTo("rwork|" + (modelData.local ? "local|" + modelData.id + "|" : modelData.type + "|" + modelData.id + "|" + (modelData.addonUrl || "")))
            }
        }
    }
}
