// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: the calendar — a week of the series you follow, a column a
// day; the episode lit below, big, with what ✕ does to it (watch it, or its
// notes on and off); LB / RB another week
import QtQuick
import VISIV.Core

Item {
    id: root
    signal toRail()
    // the series' page (the shell's detail)
    signal openSeries(var spec)
    // a list to choose from (the shell's sheet)
    signal options(string title, string subtitle, var list, string picture)

    // weeks away from this one
    property int shift: 0
    property string todayIso: iso(new Date())
    Timer { interval: 60000; running: true; repeat: true; onTriggered: root.todayIso = root.iso(new Date()) }
    function iso(d) {
        return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0")
    }
    function dateOf(s) { return new Date(s + "T12:00:00") }
    function addDays(d, n) { const x = new Date(d.getTime()); x.setDate(x.getDate() + n); return x }
    function daysAway(s) { return Math.round((dateOf(s) - dateOf(todayIso)) / 86400000) }
    function dayShort(d) { return Qt.locale().dayName(d.getDay(), Locale.ShortFormat).replace(".", "").toUpperCase() }
    function episodeLine(e) { return qsTr("S%1 · E%2").arg(e.season).arg(e.episode) }
    function status(e) {
        if (e.watched) return qsTr("Seen")
        const n = daysAway(e.released)
        if (n <= 0) return qsTr("Watch now")
        return n === 1 ? qsTr("Tomorrow") : qsTr("In %n days", "", n)
    }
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

    readonly property int firstDay: Qt.locale().firstDayOfWeek % 7
    readonly property var weekStart: {
        const t = dateOf(todayIso)
        return addDays(t, -((t.getDay() - firstDay + 7) % 7) + 7 * shift)
    }
    readonly property var byDay: {
        const m = {}
        for (const e of Addons.calendar)
            (m[e.released] = m[e.released] || []).push(e)
        return m
    }
    readonly property var week: {
        const out = []
        for (let i = 0; i < 7; ++i) {
            const d = addDays(weekStart, i)
            out.push({ iso: iso(d), date: d, items: byDay[iso(d)] || [] })
        }
        return out
    }

    // the one lit: a day and an episode in it (-1: none in the week)
    property int day: -1
    property int row: 0
    readonly property var current: day >= 0 && week[day].items.length > 0 ? week[day].items[Math.min(row, week[day].items.length - 1)] : null
    // on a new week: today, or its first day with something
    function settle() {
        const t = week.findIndex(d => d.iso === todayIso && d.items.length > 0)
        day = t >= 0 ? t : week.findIndex(d => d.items.length > 0)
        row = 0
    }
    onWeekChanged: settle()
    Component.onCompleted: { settle(); if (Addons.calendar.length === 0) Addons.checkSeries() }

    function play(e) {
        Addons.playBest({ type: "series", id: e.metaId, videoId: e.videoId, name: e.name,
                          title: e.name + " · " + episodeLine(e) + (e.title ? " · " + e.title : ""),
                          poster: e.poster, background: e.background, season: e.season,
                          episode: e.episode, episodeTitle: e.title, addonUrl: e.addonUrl })
    }
    function seriesOf(e) {
        return { type: "series", id: e.metaId, addonUrl: e.addonUrl, name: e.name, poster: e.poster, background: e.background }
    }
    // ✕: out and not seen, watched; to come without notes, its notes on;
    // otherwise its page
    function accept(e) {
        if (!e.watched && daysAway(e.released) <= 0) play(e)
        else if (!e.watched && e.quiet) Addons.setQuiet(e.metaId, false)
        else root.openSeries(seriesOf(e))
    }
    readonly property string acceptText: !current ? "" : !current.watched && daysAway(current.released) <= 0 ? qsTr("Watch now")
                                       : !current.watched && current.quiet ? qsTr("Notify Me") : qsTr("Details")
    function optionsFor(e) {
        const list = []
        if (daysAway(e.released) <= 0)
            list.push({ label: qsTr("Play"), run: () => root.play(e) })
        list.push({ label: qsTr("Details"), run: () => root.openSeries(root.seriesOf(e)) })
        list.push({ label: e.quiet ? qsTr("Notes for its new episodes: on") : qsTr("Notes for its new episodes: off"),
                    run: () => Addons.setQuiet(e.metaId, !e.quiet) })
        list.push({ label: qsTr("Stop following"), run: () => Addons.unfollow(e.metaId) })
        root.options(e.name, episodeLine(e), list, e.background || e.poster || "")
    }

    // B: back to this week, today, first (false: there already)
    function toTop() {
        if (shift === 0) {
            const before = day, r = row
            settle()
            return day !== before || r !== row
        }
        shift = 0
        return true
    }
    readonly property bool atTop: row <= 0
    function handle(action) {
        if (action === "prev") { shift -= 1; return true }
        if (action === "next") { shift += 1; return true }
        if (action === "left" || action === "right") {
            const step = action === "left" ? -1 : 1
            let d = day
            do { d += step } while (d >= 0 && d < 7 && week[d].items.length === 0)
            if (d >= 0 && d < 7) { day = d; row = Math.min(row, week[d].items.length - 1) }
            else if (action === "left") root.toRail()
            else { shift += 1 }
            return true
        }
        if (action === "up") { if (row > 0) row -= 1; return true }
        if (action === "down") { if (current && row + 1 < Math.min(3, week[day].items.length)) row += 1; return true }
        if (!current)
            return false
        if (action === "accept") { accept(current); return true }
        if (action === "play") { if (daysAway(current.released) <= 0) play(current); return true }
        if (action === "options") { optionsFor(current); return true }
        return false
    }

    // ---- the top: which week ----
    Item {
        id: head
        x: TvStyle.px(56)
        y: TvStyle.px(44)
        width: root.width - 2 * x
        height: headColumn.height
        Column {
            id: headColumn
            spacing: TvStyle.px(8)
            Text {
                text: (qsTr("Home") + " · " + qsTr("Calendar")).toUpperCase()
                color: TvStyle.soft
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(20)
                font.weight: Font.ExtraBold
                font.letterSpacing: TvStyle.px(2.4)
            }
            Text {
                text: root.shift === 0 ? qsTr("This Week") : root.shift === 1 ? qsTr("Next week") : root.shift === -1 ? qsTr("Last week")
                                       : Qt.locale().toString(root.weekStart, "d MMMM")
                color: TvStyle.ink
                font.family: Theme.displayFamily
                font.pixelSize: TvStyle.px(60)
                font.weight: Font.ExtraBold
            }
        }
        Row {
            anchors.right: parent.right
            anchors.bottom: headColumn.bottom
            anchors.bottomMargin: TvStyle.px(8)
            spacing: TvStyle.px(16)
            TvGlyph { anchors.verticalCenter: parent.verticalCenter; action: "prev"; size: TvStyle.px(36) }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Qt.locale().toString(root.weekStart, "d MMM") + " – " + Qt.locale().toString(root.week[6].date, "d MMM")
                color: TvStyle.ink
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(26)
                font.weight: Font.Bold
            }
            TvGlyph { anchors.verticalCenter: parent.verticalCenter; action: "next"; size: TvStyle.px(36) }
        }
    }

    // ---- the days ----
    Row {
        id: days
        x: head.x
        y: head.y + head.height + TvStyle.px(30)
        width: head.width
        spacing: TvStyle.px(20)
        readonly property real columnWidth: (width - 6 * spacing) / 7
        Repeater {
            model: root.week
            delegate: Column {
                id: dayColumn
                required property var modelData
                required property int index
                readonly property bool today: modelData.iso === root.todayIso
                width: days.columnWidth
                spacing: TvStyle.px(16)
                Item {
                    height: TvStyle.px(44)
                    width: parent.width
                    Row {
                        height: parent.height
                        spacing: TvStyle.px(10)
                        Text {
                            anchors.baseline: dayNumber.baseline
                            text: root.dayShort(dayColumn.modelData.date)
                            color: dayColumn.today ? Theme.sections.home.fill : TvStyle.soft
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(20)
                            font.weight: Font.ExtraBold
                            font.letterSpacing: TvStyle.px(2)
                        }
                        Text {
                            id: dayNumber
                            text: dayColumn.modelData.date.getDate()
                            color: TvStyle.ink
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(36)
                            font.weight: Font.ExtraBold
                        }
                    }
                    Rectangle {
                        visible: dayColumn.today
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: TvStyle.px(32)
                        width: todayText.implicitWidth + TvStyle.px(26)
                        radius: height / 2
                        color: Theme.sections.home.fill
                        Text {
                            id: todayText
                            anchors.centerIn: parent
                            text: qsTr("TODAY")
                            color: Theme.sections.home.onFill
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(16)
                            font.weight: Font.ExtraBold
                            font.letterSpacing: TvStyle.px(1.5)
                        }
                    }
                }
                Text {
                    visible: dayColumn.modelData.items.length === 0
                    text: qsTr("Nothing new")
                    color: TvStyle.quiet
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(20)
                }
                Repeater {
                    model: dayColumn.modelData.items.slice(0, 3)
                    delegate: Item {
                        id: card
                        required property var modelData
                        required property int index
                        readonly property var sec: root.noteOf(modelData.metaId)
                        readonly property bool lit: root.day === dayColumn.index && root.row === index
                        width: dayColumn.width
                        height: cardBody.height
                        z: lit ? 2 : 0
                        scale: lit ? 1.06 : 1
                        transformOrigin: Item.Top
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        SoftRect {
                            id: cardBody
                            width: parent.width
                            height: cardColumn.height + TvStyle.px(30)
                            radius: TvStyle.px(26)
                            color: card.sec.soft
                            opacity: card.modelData.watched ? 0.6 : 1
                            Column {
                                id: cardColumn
                                x: TvStyle.px(14)
                                y: TvStyle.px(14)
                                width: parent.width - TvStyle.px(28)
                                spacing: TvStyle.px(8)
                                Item {
                                    width: parent.width
                                    height: TvStyle.px(100)
                                    SoftRect {
                                        anchors.fill: parent
                                        radius: TvStyle.px(18)
                                        color: card.sec.fill
                                        visible: cardImage.status !== Image.Ready
                                        Text {
                                            x: TvStyle.px(14)
                                            anchors.bottom: parent.bottom
                                            anchors.bottomMargin: TvStyle.px(8)
                                            text: root.initials(card.modelData.name)
                                            color: card.sec.onFill
                                            font.family: Theme.displayFamily
                                            font.pixelSize: TvStyle.px(32)
                                            font.weight: Font.ExtraBold
                                        }
                                    }
                                    RoundedImage {
                                        id: cardImage
                                        anchors.fill: parent
                                        radius: TvStyle.px(18)
                                        fillMode: Image.PreserveAspectCrop
                                        source: card.modelData.thumbnail || card.modelData.background || card.modelData.poster || ""
                                    }
                                }
                                Text {
                                    width: parent.width
                                    text: card.modelData.name
                                    color: TvStyle.ink
                                    font.family: TvStyle.font
                                    font.pixelSize: TvStyle.px(23)
                                    font.weight: Font.ExtraBold
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    lineHeight: 0.95
                                }
                                Text {
                                    width: parent.width
                                    text: root.episodeLine(card.modelData) + " · " + root.status(card.modelData).toLowerCase()
                                    color: card.sec.deep
                                    font.family: TvStyle.font
                                    font.pixelSize: TvStyle.px(18)
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        SoftRect {
                            anchors.fill: cardBody
                            anchors.margins: -TvStyle.px(11)
                            radius: cardBody.radius + TvStyle.px(11)
                            color: "transparent"
                            border.width: TvStyle.px(5)
                            border.color: TvStyle.ink
                            visible: card.lit
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: if (Gamepad.pointer) { root.day = dayColumn.index; root.row = card.index }
                            onClicked: { root.day = dayColumn.index; root.row = card.index; root.accept(card.modelData) }
                        }
                    }
                }
                Text {
                    visible: dayColumn.modelData.items.length > 3
                    text: qsTr("%n more", "", dayColumn.modelData.items.length - 3)
                    color: TvStyle.soft
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(18)
                    font.weight: Font.Bold
                }
            }
        }
    }

    Text {
        visible: Addons.following.length === 0
        x: head.x
        y: days.y + TvStyle.px(120)
        width: head.width
        text: qsTr("The series you watch from your add-ons show up here, on the days their episodes come out")
        color: TvStyle.soft
        font.family: TvStyle.font
        font.pixelSize: TvStyle.px(28)
        wrapMode: Text.Wrap
    }

    // ---- the one lit, big ----
    SoftRect {
        id: panel
        visible: root.current !== null
        x: head.x
        width: head.width
        anchors.bottom: parent.bottom
        anchors.bottomMargin: TvStyle.px(128)
        height: TvStyle.px(176)
        radius: TvStyle.px(40)
        color: TvStyle.note
        readonly property var e: root.current || ({})
        readonly property var sec: root.noteOf(e.metaId || "")
        Column {
            x: TvStyle.px(44)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - panelButton.width - TvStyle.px(88)
            spacing: TvStyle.px(8)
            Text {
                width: parent.width
                text: (root.current ? (root.daysAway(panel.e.released) === 0 ? qsTr("Today") : Qt.locale().toString(root.dateOf(panel.e.released), "dddd d MMMM"))
                                      + " · " + root.status(panel.e) : "").toUpperCase()
                color: panel.sec.deep
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(18)
                font.weight: Font.ExtraBold
                font.letterSpacing: TvStyle.px(2)
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: root.current ? panel.e.name + " · " + root.episodeLine(panel.e) : ""
                color: TvStyle.ink
                font.family: Theme.displayFamily
                font.pixelSize: TvStyle.px(44)
                font.weight: Font.ExtraBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: panel.e.title || (root.current && !panel.e.watched && root.daysAway(panel.e.released) > 0 && !panel.e.quiet
                                        ? qsTr("A note tells you when it is out") : "")
                color: TvStyle.soft
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(22)
                elide: Text.ElideRight
            }
        }
        // ✕: what it does to this one
        SoftRect {
            id: panelButton
            anchors.right: parent.right
            anchors.rightMargin: TvStyle.px(44)
            anchors.verticalCenter: parent.verticalCenter
            height: TvStyle.px(92)
            width: buttonRow.implicitWidth + TvStyle.px(64)
            radius: TvStyle.px(28)
            color: panel.sec.fill
            Row {
                id: buttonRow
                anchors.centerIn: parent
                spacing: TvStyle.px(16)
                TvGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    action: "accept"
                    size: TvStyle.px(42)
                    ink: panel.sec.onFill
                    inkOn: panel.sec.fill
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.acceptText
                    color: panel.sec.onFill
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(30)
                    font.weight: Font.ExtraBold
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Gamepad.trigger("accept")
            }
        }
    }
}
