// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the calendar — the episodes of the series you follow, day by day: a
// week of notes (what is out, to watch now; what comes, with its bell), or a
// month of lines; under the week, what comes after it and the series
// themselves, their notes on or off
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    property real bottomInset: 0
    signal navigateTo(string page)
    // (kept on the way back)
    readonly property var keep: ["monthView", "shift"]
    property bool monthView: false
    // weeks (or months) away from this one
    property int shift: 0
    // the series left out of the month (their metaIds)
    property var hidden: ({})

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + bottomInset + Theme.dp(72)
    function toTop() { contentY = 0 }

    // ---- the days ----
    // today (the next one from midnight on)
    property string todayIso: iso(new Date())
    Timer { interval: 60000; running: true; repeat: true; onTriggered: root.todayIso = root.iso(new Date()) }
    function iso(d) {
        return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0")
    }
    function dateOf(s) { return new Date(s + "T12:00:00") }
    function addDays(d, n) { const x = new Date(d.getTime()); x.setDate(x.getDate() + n); return x }
    function daysAway(s) { return Math.round((dateOf(s) - dateOf(todayIso)) / 86400000) }
    // "today", "tomorrow", "Saturday", "12 Dec"
    function dayName(s) {
        const n = daysAway(s)
        if (n === 0) return qsTr("today")
        if (n === 1) return qsTr("tomorrow")
        if (n > 1 && n < 7) return Qt.locale().dayName(dateOf(s).getDay(), Locale.LongFormat)
        return Qt.locale().toString(dateOf(s), "d MMM")
    }
    function capital(s) { return s.length > 0 ? s.charAt(0).toUpperCase() + s.slice(1) : s }
    function dayShort(d) { return Qt.locale().dayName(d.getDay(), Locale.ShortFormat).replace(".", "").toUpperCase() }

    // the week shown starts on the locale's first day
    readonly property int firstDay: Qt.locale().firstDayOfWeek % 7
    readonly property var weekStart: {
        const t = dateOf(todayIso)
        return addDays(t, -((t.getDay() - firstDay + 7) % 7) + 7 * (monthView ? 0 : shift))
    }
    readonly property var monthFirst: { const t = dateOf(todayIso); return new Date(t.getFullYear(), t.getMonth() + (monthView ? shift : 0), 1, 12) }
    readonly property var gridStart: addDays(monthFirst, -((monthFirst.getDay() - firstDay + 7) % 7))
    readonly property int gridWeeks: {
        const last = new Date(monthFirst.getFullYear(), monthFirst.getMonth() + 1, 0, 12)
        return Math.ceil((Math.round((last - gridStart) / 86400000) + 1) / 7)
    }

    // ---- the episodes ----
    readonly property var entries: Addons.calendar
    readonly property var byDay: {
        const m = {}
        for (const e of entries)
            (m[e.released] = m[e.released] || []).push(e)
        for (const d in m)
            m[d] = folded(m[d])
        return m
    }
    // several episodes of a series on one day are one note ("E12–E25"): the
    // first not seen stands for them (`from`, `to`, `count`)
    function folded(list) {
        const at = {}, out = []
        for (const e of list) {
            const k = (e.group || e.metaId) + "|" + e.season + "|" + e.released
            const had = at[k]
            if (had === undefined) {
                at[k] = out.length
                out.push(Object.assign({}, e, { from: e.episode, to: e.episode, count: 1 }))
                continue
            }
            const f = out[had]
            const stands = f.watched && !e.watched ? e : f
            out[had] = Object.assign({}, stands, { from: Math.min(f.from, e.episode), to: Math.max(f.to, e.episode), count: f.count + 1,
                                                   watched: f.watched && e.watched, thumbnail: stands.thumbnail || f.thumbnail || e.thumbnail })
        }
        return out
    }
    function episodes(list) { return list.reduce((n, e) => n + (e.count || 1), 0) }
    property var asked: null
    function askSame(series, button) {
        asked = series
        sameMenu.popupAt(button, 0, button.height + Theme.dp(4))
    }
    function seriesOf(e) { return e.group || e.metaId || "" }
    readonly property var week: {
        const out = []
        for (let i = 0; i < 7; ++i) {
            const d = addDays(weekStart, i)
            out.push({ iso: iso(d), date: d, items: byDay[iso(d)] || [] })
        }
        return out
    }
    readonly property string weekEnd: week[6].iso
    readonly property var weekItems: week.reduce((a, d) => a.concat(d.items), [])
    readonly property string monthKey: iso(monthFirst).slice(0, 7)
    readonly property var monthItems: entries.filter(e => e.released.startsWith(monthKey))
    // the series in the month (to show or leave out)
    readonly property var monthSeries: {
        const seen = {}, out = []
        for (const e of monthItems)
            if (!seen[seriesOf(e)]) { seen[seriesOf(e)] = true; out.push(e) }
        return out
    }
    // the next one not seen, from today: the card's note
    readonly property var nextUp: entries.find(e => e.released >= todayIso && !e.watched) || null
    // what comes after the week shown
    readonly property var later: folded(entries.filter(e => e.released > weekEnd)).slice(0, 8)
    readonly property var following: Addons.following
    property bool allFollowing: false

    // a series keeps its note's colors
    function noteOf(metaId) {
        let h = 0
        for (let i = 0; i < metaId.length; ++i)
            h = (h * 31 + metaId.charCodeAt(i)) % 9973
        return Theme.cycleNote(h)
    }
    function initials(name) {
        const w = String(name || "").split(/[\s:·-]+/).filter(x => x.length > 0)
        return (w.length > 1 ? w[0][0] + w[1][0] : (w[0] || "?").slice(0, 2)).toUpperCase()
    }
    function episodeLine(e) {
        return e.count > 1 ? qsTr("S%1 · E%2").arg(e.season).arg(e.from) + "–" + qsTr("E%1").arg(e.to) : qsTr("S%1 · E%2").arg(e.season).arg(e.episode)
    }
    function openSeries(e) { root.navigateTo("addon|series|" + e.metaId + "|" + e.addonUrl) }
    function play(e) {
        Addons.playBest({ type: "series", id: e.metaId, videoId: e.videoId, name: e.name,
                          title: e.name + " · " + qsTr("S%1 · E%2").arg(e.season).arg(e.episode) + (e.title ? " · " + e.title : ""),
                          poster: e.poster, background: e.background, season: e.season,
                          episode: e.episode, episodeTitle: e.title, addonUrl: e.addonUrl })
    }
    function status(e) {
        if (e.watched) return qsTr("Seen")
        const n = daysAway(e.released)
        if (n <= 0) return qsTr("Watch now")
        return n === 1 ? qsTr("Tomorrow") : qsTr("In %n days", "", n)
    }

    // (asked again when the calendar has nothing yet: this version's first look)
    Component.onCompleted: if (entries.length === 0 && following.length > 0) Addons.checkSeries()

    // (a day of the month: from the page's width, never from the row it makes)
    readonly property real cellWidth: Math.max(1, Math.floor((root.width - 2 * Theme.pageMargin - 6 * Theme.dp(8)) / 7))

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: Theme.dp(26)

        LibraryTitle {
            id: header
            Layout.fillWidth: true
            title: root.monthView ? root.capital(Qt.locale().standaloneMonthName(root.monthFirst.getMonth()))
                                    + (root.monthFirst.getFullYear() !== new Date().getFullYear() ? " " + root.monthFirst.getFullYear() : "")
                                  : qsTr("Calendar")
            showScan: false
            showPlus: false
            // (its own note at the right: no window)
            windowKind: "none"
            detail: {
                if (root.following.length === 0)
                    return ""
                const items = root.monthView ? root.monthItems : root.weekItems
                const toWatch = root.episodes(items.filter(e => e.released <= root.todayIso && !e.watched))
                const count = !root.monthView && root.shift === 0 ? qsTr("%n episodes this week", "", root.episodes(items))
                                                                  : qsTr("%n episodes", "", root.episodes(items))
                return count + (toWatch > 0 ? " · " + qsTr("%n to watch", "", toWatch) : "")
                       + " · " + qsTr("%n series you follow", "", root.following.length)
            }
            chips: [qsTr("Week"), qsTr("Month")]
            currentChip: root.monthView ? 1 : 0
            onChipClicked: (i) => { root.monthView = i === 1; root.shift = 0 }

            // back, today, on
            Row {
                spacing: Theme.dp(8)
                ToolButton {
                    anchors.verticalCenter: parent.verticalCenter
                    size: Theme.dp(34)
                    radius: size / 2
                    iconText: Icons.ic_fluent_chevron_left_24
                    iconSize: Theme.dp(16)
                    description: root.monthView ? qsTr("Previous month") : qsTr("Previous week")
                    onClicked: root.shift -= 1
                }
                PillButton {
                    anchors.verticalCenter: parent.verticalCenter
                    implicitHeight: Theme.dp(34)
                    text: qsTr("Today")
                    enabled: root.shift !== 0
                    onClicked: root.shift = 0
                }
                ToolButton {
                    anchors.verticalCenter: parent.verticalCenter
                    size: Theme.dp(34)
                    radius: size / 2
                    iconText: Icons.ic_fluent_chevron_right_24
                    iconSize: Theme.dp(16)
                    description: root.monthView ? qsTr("Next month") : qsTr("Next week")
                    onClicked: root.shift += 1
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: Theme.dp(6)
                    visible: !root.monthView
                    text: Qt.locale().toString(root.weekStart, "d MMM") + " – " + Qt.locale().toString(root.week[6].date, "d MMM yyyy")
                    font.pixelSize: Theme.dp(15)
                    font.weight: Font.Bold
                    color: Theme.ink
                }
            }

            // what comes next, a note taped to the card
            aside: [
            ]
        }

        Item {
            visible: root.following.length === 0
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.dp(260)
            EmptyState {
                glyph: Icons.calendar
                text: qsTr("The series you watch from your add-ons show up here, on the days their episodes come out")
            }
        }

        // ---- a week: a column for each day ----
        Row {
            id: weekRow
            visible: !root.monthView && root.following.length > 0
            Layout.fillWidth: true
            spacing: Theme.dp(12)
            readonly property real columnWidth: Math.floor((root.width - 2 * Theme.pageMargin - 6 * spacing) / 7)
            // (the days as tall as the fullest)
            readonly property real tallest: {
                let h = Theme.dp(260)
                for (let i = 0; i < children.length; ++i)
                    if (children[i].needed !== undefined)
                        h = Math.max(h, children[i].needed)
                return h
            }
            height: tallest
            Repeater {
                model: root.week
                delegate: SoftRect {
                    id: day
                    required property var modelData
                    required property int index
                    readonly property bool today: modelData.iso === root.todayIso
                    readonly property real needed: dayColumn.implicitHeight + Theme.dp(28)
                    width: weekRow.columnWidth
                    height: weekRow.tallest
                    radius: Theme.dp(22)
                    color: today ? Theme.notePaper : Theme.alpha(Theme.ink, Theme.dark ? 0.035 : 0.045)
                    border.width: today ? Theme.dp(2) : 0
                    border.color: Theme.sections.calendar.fill
                    Column {
                        id: dayColumn
                        x: Theme.dp(10)
                        y: Theme.dp(12)
                        width: day.width - Theme.dp(20)
                        spacing: Theme.dp(12)
                        Row {
                            x: Theme.dp(4)
                            width: parent.width - Theme.dp(8)
                            spacing: Theme.dp(6)
                            Label {
                                anchors.baseline: dayNumber.baseline
                                text: root.dayShort(day.modelData.date)
                                font.pixelSize: Theme.dp(12)
                                font.weight: Font.Bold
                                font.letterSpacing: Theme.dp(1.2)
                                color: day.today ? Theme.sections.calendar.fill : Theme.inkSoft
                            }
                            Label {
                                id: dayNumber
                                text: day.modelData.date.getDate()
                                font.pixelSize: Theme.dp(22)
                                font.weight: Font.ExtraBold
                                color: Theme.ink
                            }
                        }
                        // today: said, at the top right
                        Repeater {
                            model: day.modelData.items
                            delegate: EpisodeNote {
                                required property var modelData
                                required property int index
                                e: modelData
                                seed: day.index + index
                                width: dayColumn.width
                            }
                        }
                        Label {
                            visible: day.modelData.items.length === 0
                            x: Theme.dp(4)
                            text: qsTr("Nothing new")
                            font.pixelSize: Theme.dp(12.5)
                            color: Theme.alpha(Theme.inkSoft, 0.8)
                        }
                    }
                    Rectangle {
                        visible: day.today
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Theme.dp(12)
                        height: Theme.dp(22)
                        width: todayLabel.implicitWidth + Theme.dp(16)
                        radius: height / 2
                        color: Theme.sections.calendar.fill
                        Label {
                            id: todayLabel
                            anchors.centerIn: parent
                            text: qsTr("TODAY")
                            font.pixelSize: Theme.dp(10.5)
                            font.weight: Font.ExtraBold
                            font.letterSpacing: Theme.dp(1)
                            color: Theme.sections.calendar.onFill
                        }
                    }
                }
            }
        }

        // ---- under the week: what comes after it, and the series ----
        GridLayout {
            id: below
            visible: !root.monthView && root.following.length > 0
            Layout.fillWidth: true
            // (from the page's width, not its own: one measured from the other
            // could go round for ever)
            readonly property real room: Math.floor(root.width - 2 * Theme.pageMargin)
            readonly property bool narrow: room < Theme.dp(820)
            columns: narrow ? 1 : 2
            columnSpacing: Theme.dp(26)
            rowSpacing: Theme.dp(26)
            readonly property real sideWidth: narrow ? room : Math.floor(Math.max(Theme.dp(300), (room - columnSpacing) * 0.36))

            ColumnLayout {
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: below.narrow ? below.room : below.room - below.columnSpacing - below.sideWidth
                spacing: Theme.dp(2)
                Label {
                    Layout.bottomMargin: Theme.dp(8)
                    text: qsTr("Up Next")
                    font.pixelSize: Theme.dp(19)
                    font.weight: Font.ExtraBold
                }
                Label {
                    visible: root.later.length === 0
                    text: qsTr("Nothing announced after this week")
                    color: Theme.inkSoft
                    font.pixelSize: Theme.fontSmall
                }
                Repeater {
                    model: root.later
                    delegate: T.ItemDelegate {
                        id: laterRow
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: Theme.dp(38)
                        hoverEnabled: true
                        Accessible.name: dateLabel.text + ", " + modelData.name + ", " + root.episodeLine(modelData)
                        background: SoftRect {
                            radius: Theme.dp(10)
                            color: laterRow.hovered ? Theme.hover : "transparent"
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }
                        contentItem: RowLayout {
                            spacing: Theme.dp(14)
                            Rectangle {
                                Layout.leftMargin: Theme.dp(10)
                                implicitWidth: Theme.dp(8)
                                implicitHeight: Theme.dp(8)
                                radius: width / 2
                                color: root.noteOf(root.seriesOf(laterRow.modelData)).fill
                            }
                            Label {
                                id: dateLabel
                                Layout.preferredWidth: Theme.dp(96)
                                text: Qt.locale().toString(root.dateOf(laterRow.modelData.released), "ddd d MMM")
                                color: Theme.inkSoft
                                font.pixelSize: Theme.dp(13)
                                font.weight: Font.Bold
                            }
                            Label {
                                Layout.fillWidth: true
                                text: laterRow.modelData.name + "  ·  " + root.episodeLine(laterRow.modelData)
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Label {
                                Layout.rightMargin: Theme.dp(12)
                                text: root.status(laterRow.modelData)
                                color: Theme.inkSoft
                                font.pixelSize: Theme.fontSmall
                            }
                        }
                        onClicked: root.openSeries(modelData)
                    }
                }
            }

            // the same series under two names: which other it is; one put
            // together, taken apart
            GlassMenu {
                id: sameMenu
                parent: root.contentItem
                themed: true
                width: Theme.dp(300)
                GlassMenu.Entry {
                    visible: !!root.asked && root.asked.count > 1
                    height: visible ? implicitHeight : 0
                    text: qsTr("They are not the same series")
                    onClicked: Addons.splitSeries(root.asked.metaId)
                }
                Repeater {
                    model: root.asked ? root.following.filter(f => f.metaId !== root.asked.metaId) : []
                    delegate: GlassMenu.Entry {
                        required property var modelData
                        text: modelData.name
                        onClicked: Addons.sameSeries(root.asked.metaId, modelData.metaId)
                    }
                }
            }
            // the series followed, their notes on or off
            SoftRect {
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: below.sideWidth
                implicitHeight: followColumn.implicitHeight + Theme.dp(34)
                radius: Theme.dp(24)
                color: Theme.notePaper
                ColumnLayout {
                    id: followColumn
                    x: Theme.dp(20)
                    y: Theme.dp(18)
                    width: parent.width - Theme.dp(40)
                    spacing: Theme.dp(4)
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.bottomMargin: Theme.dp(6)
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Series you follow")
                            font.pixelSize: Theme.dp(19)
                            font.weight: Font.ExtraBold
                        }
                        Label {
                            text: root.following.length
                            color: Theme.inkSoft
                            font.pixelSize: Theme.dp(13)
                        }
                    }
                    Repeater {
                        model: root.allFollowing ? root.following : root.following.slice(0, 6)
                        delegate: T.ItemDelegate {
                            id: followRow
                            required property var modelData
                            readonly property var sec: root.noteOf(modelData.metaId)
                            Layout.fillWidth: true
                            implicitHeight: Theme.dp(52)
                            hoverEnabled: true
                            Accessible.name: modelData.name
                            background: SoftRect {
                                radius: Theme.dp(12)
                                color: followRow.hovered ? Theme.hover : "transparent"
                            }
                            contentItem: RowLayout {
                                spacing: Theme.dp(12)
                                Item {
                                    Layout.leftMargin: Theme.dp(4)
                                    implicitWidth: Theme.dp(38)
                                    implicitHeight: Theme.dp(38)
                                    SoftRect {
                                        anchors.fill: parent
                                        radius: Theme.dp(10)
                                        color: followRow.sec.fill
                                        visible: followImage.status !== Image.Ready
                                        Label {
                                            anchors.centerIn: parent
                                            text: root.initials(followRow.modelData.name)
                                            font.family: Theme.displayFamily
                                            font.pixelSize: Theme.dp(13)
                                            font.weight: Font.ExtraBold
                                            color: followRow.sec.onFill
                                        }
                                    }
                                    RoundedImage {
                                        id: followImage
                                        anchors.fill: parent
                                        radius: Theme.dp(10)
                                        fillMode: Image.PreserveAspectCrop
                                        decodeSize: Qt.size(96, 96)
                                        source: followRow.modelData.poster || followRow.modelData.background || ""
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.dp(1)
                                    Label {
                                        Layout.fillWidth: true
                                        text: followRow.modelData.name
                                        font.pixelSize: Theme.dp(14)
                                        font.weight: Font.Bold
                                        elide: Text.ElideRight
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: followRow.modelData.next ? qsTr("Next: %1").arg(root.dayName(followRow.modelData.next))
                                                                       : qsTr("No dates announced")
                                        color: Theme.inkSoft
                                        font.pixelSize: Theme.dp(12)
                                        elide: Text.ElideRight
                                    }
                                }
                                ToolButton {
                                    visible: followRow.hovered || activeFocus
                                    size: Theme.dp(30)
                                    radius: size / 2
                                    iconText: Icons.close
                                    iconSize: Theme.dp(10)
                                    iconColor: Theme.inkSoft
                                    description: qsTr("Stop following")
                                    onClicked: Addons.unfollow(followRow.modelData.metaId)
                                }
                                // from several add-ons, or under another name:
                                // told by hand
                                ToolButton {
                                    id: sameButton
                                    visible: followRow.hovered || activeFocus || followRow.modelData.count > 1
                                    size: Theme.dp(30)
                                    radius: size / 2
                                    iconText: Icons.ic_fluent_document_copy_24_regular
                                    iconSize: Theme.dp(13)
                                    iconColor: followRow.modelData.count > 1 ? followRow.sec.deep : Theme.inkSoft
                                    description: followRow.modelData.count > 1 ? qsTr("The same series, from %1 add-ons").arg(followRow.modelData.count)
                                                                               : qsTr("It is the same as…")
                                    onClicked: root.askSame(followRow.modelData, sameButton)
                                }
                                // its notes: on (filled) or off
                                ToolButton {
                                    size: Theme.dp(34)
                                    radius: size / 2
                                    checkable: false
                                    iconText: Icons.bell
                                    iconSize: Theme.dp(16)
                                    iconColor: followRow.modelData.quiet ? Theme.inkSoft : Theme.sections.calendar.onFill
                                    baseColor: followRow.modelData.quiet ? "transparent" : Theme.sections.calendar.fill
                                    hoverColor: followRow.modelData.quiet ? Theme.hover : Theme.sections.calendar.candy
                                    description: followRow.modelData.quiet ? qsTr("Notes for its new episodes: off")
                                                                           : qsTr("Notes for its new episodes: on")
                                    onClicked: Addons.setQuiet(followRow.modelData.metaId, !followRow.modelData.quiet)
                                    // (off: crossed out)
                                    Rectangle {
                                        visible: followRow.modelData.quiet
                                        anchors.centerIn: parent
                                        width: Theme.dp(20)
                                        height: Math.max(1, Theme.dp(1.8))
                                        radius: height / 2
                                        rotation: 45
                                        color: Theme.inkSoft
                                    }
                                }
                            }
                            onClicked: root.navigateTo("addon|series|" + modelData.metaId + "|" + modelData.addonUrl)
                        }
                    }
                    T.AbstractButton {
                        id: allButton
                        visible: root.following.length > 6
                        Layout.topMargin: Theme.dp(4)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        implicitHeight: Theme.dp(30)
                        implicitWidth: allLabel.implicitWidth
                        contentItem: Label {
                            id: allLabel
                            text: root.allFollowing ? qsTr("Show fewer") : qsTr("Show all %n", "", root.following.length)
                            font.pixelSize: Theme.dp(13)
                            font.weight: Font.Bold
                            font.underline: allButton.hovered
                            color: Theme.sections.calendar.deep
                        }
                        onClicked: root.allFollowing = !root.allFollowing
                    }
                }
            }
        }

        // ---- a month: a line for each episode, in its day ----
        ColumnLayout {
            visible: root.monthView && root.following.length > 0
            Layout.fillWidth: true
            spacing: Theme.dp(10)

            // the series in it, each to show or leave out
            Flow {
                Layout.fillWidth: true
                Layout.bottomMargin: Theme.dp(8)
                spacing: Theme.dp(8)
                Repeater {
                    model: root.monthSeries
                    delegate: T.AbstractButton {
                        id: legend
                        required property var modelData
                        readonly property var sec: root.noteOf(root.seriesOf(modelData))
                        readonly property bool shown: !root.hidden[root.seriesOf(modelData)]
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        checkable: true
                        checked: shown
                        implicitHeight: Theme.dp(32)
                        implicitWidth: legendRow.implicitWidth + Theme.dp(24)
                        Accessible.name: modelData.name
                        background: SoftRect {
                            radius: Theme.pill(height)
                            color: legend.shown ? legend.sec.soft : "transparent"
                            border.width: legend.visualFocus ? Theme.dp(2) : legend.shown ? 0 : Math.max(1, Theme.dp(1.5))
                            border.color: legend.visualFocus ? Theme.ink : Theme.alpha(Theme.ink, 0.22)
                        }
                        contentItem: Item {
                            Row {
                                id: legendRow
                                anchors.centerIn: parent
                                spacing: Theme.dp(8)
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Theme.dp(8)
                                    height: width
                                    radius: width / 2
                                    color: legend.shown ? legend.sec.fill : Theme.alpha(Theme.inkSoft, 0.6)
                                }
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: legend.modelData.name
                                    font.pixelSize: Theme.dp(13)
                                    font.weight: Font.Bold
                                    color: legend.shown ? legend.sec.deep : Theme.inkSoft
                                }
                            }
                        }
                        onClicked: {
                            const h = Object.assign({}, root.hidden)
                            if (h[root.seriesOf(modelData)]) delete h[root.seriesOf(modelData)]
                            else h[root.seriesOf(modelData)] = true
                            root.hidden = h
                        }
                    }
                }
            }
            Row {
                id: monthHead
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                Repeater {
                    model: 7
                    delegate: Label {
                        required property int index
                        width: root.cellWidth
                        leftPadding: Theme.dp(10)
                        text: root.dayShort(root.addDays(root.gridStart, index))
                        font.pixelSize: Theme.dp(12)
                        font.weight: Font.Bold
                        font.letterSpacing: Theme.dp(1.2)
                        color: Theme.inkSoft
                    }
                }
            }
            Repeater {
                model: root.gridWeeks
                delegate: Row {
                    id: weekLine
                    required property int index
                    Layout.fillWidth: true
                    spacing: Theme.dp(8)
                    readonly property real tallest: {
                        let h = Theme.dp(112)
                        for (let i = 0; i < children.length; ++i)
                            if (children[i].needed !== undefined)
                                h = Math.max(h, children[i].needed)
                        return h
                    }
                    height: tallest
                    Repeater {
                        model: 7
                        delegate: SoftRect {
                            id: cell
                            required property int index
                            readonly property var date: root.addDays(root.gridStart, weekLine.index * 7 + index)
                            readonly property string iso: root.iso(date)
                            readonly property bool inMonth: date.getMonth() === root.monthFirst.getMonth()
                            readonly property bool today: iso === root.todayIso
                            readonly property var items: (root.byDay[iso] || []).filter(e => !root.hidden[root.seriesOf(e)])
                            readonly property real needed: cellColumn.implicitHeight + Theme.dp(20)
                            width: root.cellWidth
                            height: weekLine.tallest
                            radius: Theme.dp(16)
                            color: today ? Theme.notePaper : Theme.alpha(Theme.ink, inMonth ? (Theme.dark ? 0.035 : 0.045) : 0.015)
                            border.width: today ? Theme.dp(2) : 0
                            border.color: Theme.sections.calendar.fill
                            Column {
                                id: cellColumn
                                x: Theme.dp(9)
                                y: Theme.dp(9)
                                width: cell.width - Theme.dp(18)
                                spacing: Theme.dp(5)
                                Item {
                                    width: parent.width
                                    height: Theme.dp(24)
                                    Label {
                                        x: Theme.dp(2)
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: cell.date.getDate()
                                        font.pixelSize: Theme.dp(17)
                                        font.weight: Font.ExtraBold
                                        color: cell.today ? Theme.sections.calendar.fill : cell.inMonth ? Theme.ink : Theme.alpha(Theme.inkSoft, 0.6)
                                    }
                                    Rectangle {
                                        visible: cell.today
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: Theme.dp(20)
                                        width: cellToday.implicitWidth + Theme.dp(14)
                                        radius: height / 2
                                        color: Theme.sections.calendar.fill
                                        Label {
                                            id: cellToday
                                            anchors.centerIn: parent
                                            text: qsTr("TODAY")
                                            font.pixelSize: Theme.dp(10)
                                            font.weight: Font.ExtraBold
                                            font.letterSpacing: Theme.dp(1)
                                            color: Theme.sections.calendar.onFill
                                        }
                                    }
                                }
                                Repeater {
                                    model: cell.items
                                    delegate: T.AbstractButton {
                                        id: line
                                        required property var modelData
                                        readonly property var sec: root.noteOf(root.seriesOf(modelData))
                                        width: cellColumn.width
                                        implicitHeight: Theme.dp(24)
                                        hoverEnabled: true
                                        focusPolicy: Qt.TabFocus
                                        opacity: modelData.watched ? 0.55 : 1
                                        Accessible.name: modelData.name + ", " + root.episodeLine(modelData) + ", " + root.status(modelData)
                                        background: SoftRect {
                                            radius: Theme.dp(9)
                                            color: line.hovered ? Qt.lighter(line.sec.soft, Theme.dark ? 1.18 : 0.97) : line.sec.soft
                                            border.width: line.visualFocus ? Theme.dp(2) : 0
                                            border.color: Theme.ink
                                        }
                                        contentItem: Row {
                                            leftPadding: Theme.dp(7)
                                            rightPadding: Theme.dp(7)
                                            spacing: Theme.dp(6)
                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: Theme.dp(7)
                                                height: width
                                                radius: width / 2
                                                color: line.sec.fill
                                            }
                                            // (the name gives way; the episode stays)
                                            Label {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: Math.min(implicitWidth, line.width - Theme.dp(33) - lineEpisode.implicitWidth)
                                                text: line.modelData.name
                                                font.pixelSize: Theme.dp(11.5)
                                                font.weight: Font.Bold
                                                color: line.sec.deep
                                                elide: Text.ElideRight
                                            }
                                            Label {
                                                id: lineEpisode
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: qsTr("E%1").arg(line.modelData.from) + (line.modelData.count > 1 ? "–" + line.modelData.to : "")
                                                font.pixelSize: Theme.dp(11.5)
                                                font.weight: Font.ExtraBold
                                                color: line.sec.deep
                                                opacity: 0.8
                                            }
                                        }
                                        onClicked: root.openSeries(modelData)
                                        Tip {
                                            text: line.modelData.name + " · " + root.episodeLine(line.modelData)
                                                  + (line.modelData.title ? " · " + line.modelData.title : "") + " · " + root.status(line.modelData)
                                            visible: line.hovered
                                            delay: 500
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // an episode, a note in its series' colors: its picture, which it is, and
    // whether it is seen, to watch now (played from here) or to come
    component EpisodeNote: T.AbstractButton {
        id: note
        property var e: ({})
        property int seed: 0
        readonly property var sec: root.noteOf(root.seriesOf(e))
        readonly property bool out: (e.released || "") <= root.todayIso
        readonly property bool toWatch: out && !e.watched
        implicitHeight: noteColumn.implicitHeight + Theme.dp(20)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        rotation: Theme.tilt([-0.8, 0.7, -0.6, 0.9, -0.5][seed % 5])
        opacity: e.watched ? 0.62 : 1
        scale: pressed ? 0.98 : (hovered ? 1.03 : 1)
        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Accessible.name: (e.name || "") + ", " + root.episodeLine(e) + ", " + root.status(e)
        onClicked: root.openSeries(e)
        background: Item {
            Shade {
                target: noteFace
                cornerRadius: noteFace.cornerRadius
                color: note.sec.deep
                strength: note.hovered ? 0.24 : 0.14
                spread: Theme.dp(12)
                offsetY: Theme.dp(7)
            }
            Face {
                id: noteFace
                anchors.fill: parent
                tilted: note.rotation !== 0
                color: note.sec.soft
                printColor: note.sec.deep
                cornerRadius: Theme.dp(18)
                guilloche: "tile"
                guillocheStrength: 0.5
            }
            SoftRect {
                anchors.fill: parent
                radius: Theme.dp(18)
                color: "transparent"
                border.width: note.visualFocus ? Theme.dp(2) : 0
                border.color: Theme.ink
            }
        }
        contentItem: Item {
            Column {
                id: noteColumn
                x: Theme.dp(10)
                y: Theme.dp(10)
                width: note.width - Theme.dp(20)
                spacing: Theme.dp(6)
                Item {
                    width: parent.width
                    height: Theme.dp(64)
                    SoftRect {
                        anchors.fill: parent
                        radius: Theme.dp(12)
                        color: note.sec.fill
                        visible: picture.status !== Image.Ready
                        Label {
                            x: Theme.dp(10)
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.dp(6)
                            text: root.initials(note.e.name)
                            font.family: Theme.displayFamily
                            font.pixelSize: Theme.dp(22)
                            font.weight: Font.ExtraBold
                            color: note.sec.onFill
                        }
                    }
                    RoundedImage {
                        id: picture
                        anchors.fill: parent
                        radius: Theme.dp(12)
                        inset: note.rotation !== 0 ? 1 : 0
                        fillMode: Image.PreserveAspectCrop
                        decodeSize: Qt.size(320, 180)
                        source: art.source
                        readonly property ArtChain art: ArtChain { pictures: [note.e.thumbnail, note.e.background, note.e.poster]; status: picture.status }
                    }
                    // how far it was watched
                    Rectangle {
                        visible: !note.e.watched && (note.e.progress || 0) > 0.02
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.dp(6) }
                        height: Theme.dp(3)
                        radius: height / 2
                        color: Theme.alpha(Theme.cream, 0.35)
                        SoftRect {
                            width: parent.width * Math.min(1, note.e.progress || 0)
                            height: parent.height
                            radius: parent.radius
                            color: Theme.cream
                        }
                    }
                }
                Label {
                    width: parent.width
                    text: note.e.name || ""
                    font.pixelSize: Theme.dp(13.5)
                    font.weight: Font.ExtraBold
                    color: Theme.ink
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    lineHeight: 0.95
                }
                Label {
                    width: parent.width
                    text: root.episodeLine(note.e)
                    font.pixelSize: Theme.dp(12)
                    font.weight: Font.DemiBold
                    color: note.sec.deep
                    elide: Text.ElideRight
                }
                // seen, to watch now, or to come (its bell: notes on)
                T.AbstractButton {
                    id: action
                    enabled: note.toWatch
                    hoverEnabled: true
                    focusPolicy: note.toWatch ? Qt.TabFocus : Qt.NoFocus
                    implicitHeight: Theme.dp(24)
                    implicitWidth: actionRow.implicitWidth + Theme.dp(16)
                    Accessible.name: root.status(note.e)
                    Accessible.role: note.toWatch ? Accessible.Button : Accessible.StaticText
                    scale: pressed ? 0.95 : 1
                    background: SoftRect {
                        radius: Theme.pill(height)
                        color: note.toWatch ? (action.hovered ? note.sec.candy : note.sec.fill) : Theme.alpha(note.sec.deep, 0.14)
                        border.width: action.visualFocus ? Theme.dp(2) : 0
                        border.color: Theme.ink
                    }
                    contentItem: Item {
                        Row {
                            id: actionRow
                            anchors.centerIn: parent
                            spacing: Theme.dp(5)
                            IconLabel {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: text.length > 0
                                text: note.e.watched ? Icons.check : note.toWatch ? Icons.play_filled : note.e.quiet ? "" : Icons.bell
                                font.pixelSize: Theme.dp(11)
                                color: note.toWatch ? note.sec.onFill : note.sec.deep
                            }
                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.status(note.e)
                                font.pixelSize: Theme.dp(11.5)
                                font.weight: Font.Bold
                                color: note.toWatch ? note.sec.onFill : note.sec.deep
                            }
                        }
                    }
                    onClicked: root.play(note.e)
                }
            }
        }
    }
}
