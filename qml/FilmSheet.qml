// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a film's page — its poster taped to the page with a ticket under it
// to watch it; what it is, its name, its line and what happens in it; its
// facts on a clapperboard; its versions as tickets; its trailers on a strip of
// film; its cast and crew as end titles. The film's own pages (the library's,
// an add-on's) give it what they know.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

ColumnLayout {
    id: root

    property var pal: Theme.sections.video
    property string title: ""
    property url poster
    // its genre, year, where from: over its name
    property string kicker: ""
    property string tagline: ""
    property string description: ""
    // the clapperboard: [{label, value}]
    property var slate: []
    // the ticket to watch it: its words, a line under them, its stub (a
    // quality: "4K\nHDR", "" none) and how far it was seen (< 0 none)
    property string playText: qsTr("Play")
    property string playDetail: ""
    property string playStub: ""
    property real progress: -1
    property bool canPlay: true
    signal play()
    // small buttons under the ticket: [{text, glyph}]
    property var actions: []
    signal action(int index)
    // downloaded to watch offline, or coming (Downloads.stateOf): a slip
    // under its ticket; pressed, its menu
    property var offline: null
    signal offlineMenu(Item from, real x, real y)
    // its versions: [{stub, pal, kicker, meta, title, chips}] and all of them
    // (a box office: its offers as tickets, under its own heading and a line,
    // with what goes under them)
    property string versionsTitle: qsTr("Versions")
    property string versionsNote: ""
    property Component versionsFoot: null
    property var versions: []
    property bool versionsLoading: false
    property string moreVersions: ""
    signal version(int index)
    // a version's download button ({offline} in each version), pressed
    signal versionOffline(int index, Item from)
    signal allVersions()
    // its trailers: [{title, subtitle, image}]
    property var trailers: []
    signal trailer(int index)
    // its cast and crew: [{role, name}]
    property var credits: []
    // the cast as faces: [{name, role, picture}]; one picked opens the person
    property var people: []
    signal person(string name)
    // a page of another film or series (the ones with its first name)
    signal openPage(string page)
    // what is known of the people of `d` (a film's details): the faces from
    // the web, else the credits' parts, else the names
    function peopleOf(d) {
        if (!d)
            return []
        if ((d.people || []).length > 0)
            return d.people
        const fromCredits = (d.credits || []).filter(c => c.job === "cast" && c.name).map(c => ({ name: c.name, role: c.role || "" }))
        if (fromCredits.length > 0)
            return fromCredits
        return (d.cast || []).filter(n => !!n).map(n => ({ name: n, role: "" }))
    }
    // while it is asked, or why it is not there
    property bool loading: false
    property string error: ""
    // a last line (where the file is)
    property string footnote: ""
    // its year (the end titles' last line) and how many links there are in
    // all (a big window's column of versions: how many it leaves to Sources)
    property string year: ""
    property int versionsTotal: 0
    // (the end titles in full, asked for)
    property bool creditsExpanded: false
    // a series on a big window: its next episode beside it all — its still,
    // its name, a line, what happens in it ({image, title, detail, overview,
    // progress}; null none) — and the ones after it [{image, title, detail,
    // soon}] (soon: not out yet)
    property var upNext: null
    property var after: []
    signal upNextPlay()
    signal afterPlay(int index)
    // which of it: its top (the poster, the ticket, what it is, its versions)
    // and its foot (trailers, credits) — a series puts its episodes between
    property bool showTop: true
    property bool showBottom: true

    // ---- what the pages give it, in its terms ----
    // a length: minutes, or words ("112 min", "1h 52min")
    function runtimeText(r) {
        if (r === undefined || r === null || r === "")
            return ""
        let minutes = 0
        if (typeof r === "number") {
            minutes = r
        } else {
            const s = String(r)
            const h = s.match(/(\d+)\s*h/i), m = s.match(/(\d+)\s*m/i)
            minutes = h ? parseInt(h[1]) * 60 + (m ? parseInt(m[1]) : 0) : parseInt(s)
        }
        return minutes > 0 ? Theme.formatDuration(minutes * 60) : ""
    }
    // the clapperboard's facts (six at the most)
    function slateOf(o) {
        const out = []
        const add = (label, value) => { if (value) out.push({ label: label, value: String(value) }) }
        const directors = o.director || []
        add(directors.length > 1 ? qsTr("Directors") : qsTr("Director"), directors.slice(0, 2).join(", "))
        add(qsTr("Created by"), (o.creator || []).slice(0, 2).join(", "))
        add(qsTr("Year"), o.year)
        add(qsTr("Seasons"), o.seasons > 0 ? o.seasons : "")
        add(qsTr("Episodes"), o.episodes > 0 ? o.episodes : "")
        add(qsTr("Length"), runtimeText(o.runtime))
        add(qsTr("Language"), o.language)
        add(qsTr("Age"), o.ageRating)
        const score = parseFloat(String(o.rating || "").replace(",", "."))
        add(qsTr("Rating"), score > 0 ? "★ " + score.toLocaleString(Qt.locale(), "f", 1) : "")
        add(qsTr("Country"), o.country)
        return out.slice(0, 6)
    }
    // a job in words
    function jobWord(job) {
        return ({ cast: qsTr("Cast"), director: qsTr("Director"), writer: qsTr("Screenplay"),
                  photography: qsTr("Cinematography"), music: qsTr("Music") })[job] || ""
    }
    // the end titles: the credits given (their parts, or their jobs), else
    // the cast, the direction and the writing
    function creditsOf(credits, cast, director, writer) {
        let lines = (credits || []).map(c => ({ role: c.role || "", job: c.job || "", name: c.name }))
        if (lines.length === 0)
            lines = (cast || []).slice(0, 8).map(n => ({ role: "", job: "cast", name: n }))
                .concat((director || []).slice(0, 2).map(n => ({ role: "", job: "director", name: n })))
                .concat((writer || []).slice(0, 2).map(n => ({ role: "", job: "writer", name: n })))
        // (a job said once, at the first of its names; a little room where
        // the crew begins after the cast)
        let last = ""
        let wasCast = null
        return lines.map(l => {
            const role = l.role || (l.job !== last ? jobWord(l.job) : "")
            last = l.role ? "" : l.job
            const isCast = l.job === "cast"
            const gap = l.job !== "" && wasCast !== null && isCast !== wasCast
            if (l.job !== "")
                wasCast = isCast
            return { role: role, name: l.name, gap: gap }
        })
    }
    // a year as the end titles give it (2026: MMXXVI)
    function roman(year) {
        let n = parseInt((String(year).match(/\d{4}/) || [""])[0])
        if (!(n > 0))
            return ""
        let out = ""
        for (const [v, r] of [[1000, "M"], [900, "CM"], [500, "D"], [400, "CD"], [100, "C"], [90, "XC"],
                              [50, "L"], [40, "XL"], [10, "X"], [9, "IX"], [5, "V"], [4, "IV"], [1, "I"]])
            for (; n >= v; n -= v)
                out += r
        return out
    }
    // a link as a version: its quality on the stub (in a color of its own),
    // then as Sources shows it: where from and what it weighs, its line, its
    // chips (its quality aside: the stub says it)
    function qualityPal(q) {
        return q === "4K" ? Theme.sections.music : q === "1080" ? Theme.sections.explore
             : q === "720" ? Theme.sections.home : Theme.sections.lists
    }
    function qualityOf(stream) {
        const q = String(stream.quality || "").toUpperCase()
        return q.indexOf("2160") >= 0 || q.indexOf("4K") >= 0 ? "4K" : q.replace(/P$/, "")
    }
    function versionOf(stream) {
        const q = qualityOf(stream)
        return { stub: q || "▶", pal: qualityPal(q), kicker: stream.provider || "",
                 meta: (stream.facts || []).join(" · "), title: stream.line || "",
                 chips: (stream.chips || []).filter(c => c !== stream.quality) }
    }
    function stubOf(stream) {
        if (!stream)
            return ""
        const q = qualityOf(stream)
        const hdr = (stream.chips || []).find(c => /HDR|Dolby Vision|HLG/i.test(c)) || ""
        return [q, /Dolby Vision/i.test(hdr) ? "DV" : hdr ? "HDR" : ""].filter(s => s).join("\n")
    }

    readonly property bool wide: width >= Theme.dp(600)
    readonly property bool hasVersions: versions.length > 0 || versionsLoading
    readonly property bool hasEpisode: !!upNext
    // (a film's or an episode's sources on a note beside it all,
    // where there is room; a box office keeps its tickets)
    property string whereNote: ""
    readonly property bool notePaper: versionsFoot === null && !ultra && hasVersions
    readonly property bool noteBeside: notePaper && width >= Theme.dp(960)
    // ---- a big window: what fits side by side ----
    // Its columns' widths, from the sheet's: the poster (and its ticket),
    // what it is (its words, clapperboard and trailers), its versions or a
    // series' next episode (the rest, at least `thirdMin`), the end titles.
    // All of it side by side only when it fits: else the end titles under
    // it; else, a smaller window's page (the poster, what it is, its
    // versions under it). Only the sheet's width decides, never what is in
    // its columns (else a column that grows could take it in turns).
    readonly property real gapX: Theme.dp(64)
    readonly property real thirdMin: Theme.dp(560)
    function plan(w, third, creditsCount) {
        // (whole pixels: the layout rounds a fraction one way or the other)
        const poster = Math.round(Math.max(Theme.dp(340), Math.min(Theme.dp(620), w * 0.18)))
        const info = Math.round(Math.max(Theme.dp(620), Math.min(Theme.dp(900), w * 0.28)))
        const ends = Math.round(Math.max(Theme.dp(420), Math.min(Theme.dp(560), w * 0.17)))
        const room = w - poster - info - (third ? thirdMin + 2 * gapX : gapX)
        const ultra = w >= Theme.dp(1500) && room >= 0
        return { ultra: ultra, poster: poster, info: info, ends: ends,
                 creditsBeside: ultra && creditsCount > 0 && room - ends - gapX >= 0 }
    }
    readonly property var layoutPlan: plan(width, hasVersions || hasEpisode, credits.length)
    // a big window: all of it at once, from the poster's top to its foot —
    // the poster and the ticket, what it is with its clapperboard and
    // trailers, as many versions as fit (a series: its next episode), the
    // end titles on the right when there is room for them too
    readonly property bool ultra: layoutPlan.ultra
    readonly property bool cinema: ultra && showTop
    readonly property bool creditsBeside: cinema && layoutPlan.creditsBeside
    readonly property real creditsWidth: layoutPlan.ends
    // (a big window: the poster as tall as what is beside it — its ticket and
    // buttons under it make 182 more — but never into the versions' room;
    // what is beside it does not change with it, its width being set)
    readonly property real posterRoom: width - infoWidth - (hasVersions || hasEpisode ? thirdMin + gapX : 0) - gapX
                                       - (creditsBeside ? creditsWidth + gapX : 0)
    readonly property real posterWidth: Math.round(cinema && !infoSpread
                                        ? Math.max(layoutPlan.poster, Math.min(Theme.dp(640), posterRoom, (infoColumn.implicitHeight - Theme.dp(182)) / 1.5))
                                        : cinema ? layoutPlan.poster
                                       : ultra ? Math.max(Theme.dp(330), Math.min(Theme.dp(470), width * 0.2))
                                       : wide ? (Math.max(Theme.dp(236), Math.min(Theme.dp(310), width * 0.25))) : Math.min(Theme.dp(300), width * 0.7))
    readonly property real infoWidth: cinema ? layoutPlan.info : Theme.dp(ultra ? 820 : 680)
    // (a film without versions on a big window: its clapperboard beside its
    // words, its trailers under both)
    readonly property bool infoSpread: cinema && !hasVersions && !hasEpisode
    // the trailers' strip, as long as its frames (beside the credits)
    readonly property real frameWidth: ultra ? Theme.dp(320) : Theme.dp(250)
    readonly property bool sideBySide: ultra && !cinema && trailers.length > 0 && credits.length > 0
    readonly property real stripWidth: Math.min(width * 0.62, trailers.length * (frameWidth + Theme.dp(12)) + Theme.dp(12))

    spacing: Theme.dp(44)

    component Heading: Label {
        font.family: Theme.displayFamily
        font.weight: Font.ExtraBold
        font.pixelSize: Theme.dp(24)
        font.letterSpacing: -0.02 * Theme.dp(24)
        color: Theme.ink
        Accessible.role: Accessible.Heading
    }

    // the ticket to watch it
    component PlayTicket: T.AbstractButton {
        id: ticket
        enabled: root.canPlay
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        implicitHeight: Theme.dp(80)
        Accessible.name: [root.playText, root.playDetail, root.playStub.replace("\n", " ")].filter(s => s).join(", ")
        onClicked: root.play()
        property real lift: hovered ? (pressed ? 0.4 : 1) : 0
        Behavior on lift { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        readonly property color paper: Theme.dark ? "#F3EDFA" : "#FFFFFF"
        readonly property real stubWidth: root.playStub.length > 0 ? Math.min(Theme.dp(92), Math.round(width * 0.26)) : 0
        opacity: enabled ? 1 : 0.5
        background: Item {
            Shade {
                target: whole
                cornerRadius: Theme.dp(16)
                strength: 0.24 + 0.1 * ticket.lift
                spread: Theme.dp(16)
                offsetY: Theme.dp(12) + Theme.dp(4) * ticket.lift
            }
            Item {
                id: whole
                width: parent.width
                height: parent.height
                y: -Theme.dp(2) * ticket.lift
                Rectangle {
                    width: parent.width - ticket.stubWidth
                    height: parent.height
                    topLeftRadius: Theme.dp(16)
                    bottomLeftRadius: Theme.dp(16)
                    topRightRadius: ticket.stubWidth > 0 ? 0 : Theme.dp(16)
                    bottomRightRadius: ticket.stubWidth > 0 ? 0 : Theme.dp(16)
                    color: ticket.paper
                    border.width: ticket.visualFocus ? Theme.dp(2) : 0
                    border.color: root.pal.deep
                    // how far it was seen: along its foot
                    Rectangle {
                        visible: root.progress > 0
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Theme.dp(8)
                        x: Theme.dp(22)
                        width: parent.width - Theme.dp(44)
                        height: Theme.dp(3)
                        radius: height / 2
                        color: Qt.rgba(27 / 255, 22 / 255, 34 / 255, 0.12)
                        Rectangle {
                            width: parent.width * Math.min(1, Math.max(0, root.progress))
                            height: parent.height
                            radius: height / 2
                            color: "#1B1622"
                        }
                    }
                }
                Rectangle {
                    visible: ticket.stubWidth > 0
                    x: parent.width - width
                    width: ticket.stubWidth
                    height: parent.height
                    topRightRadius: Theme.dp(16)
                    bottomRightRadius: Theme.dp(16)
                    color: root.pal.fill
                    CinePerforation {
                        x: -width / 2
                        height: parent.height
                        color: Theme.alpha(root.pal.onFill, 0.35)
                    }
                    Label {
                        anchors.centerIn: parent
                        width: parent.width - Theme.dp(12)
                        text: root.playStub
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideNone
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: Theme.dp(10)
                        lineHeight: 1.05
                        font.family: Theme.cineFamily
                        font.weight: Font.Bold
                        font.pixelSize: Theme.dp(15)
                        font.letterSpacing: Theme.dp(1.5)
                        color: root.pal.onFill
                    }
                }
            }
        }
        contentItem: Item {
            y: -Theme.dp(2) * ticket.lift
            RowLayout {
                x: Theme.dp(16)
                width: parent.width - ticket.stubWidth - Theme.dp(24)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(14)
                SoftRect {
                    Layout.preferredWidth: Theme.dp(42)
                    Layout.preferredHeight: Theme.dp(42)
                    radius: Theme.dp(14)
                    color: "#1B1622"
                    scale: ticket.pressed ? 0.94 : 1
                    IconLabel {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: Theme.dp(1)
                        text: Icons.play_filled
                        font.pixelSize: Theme.dp(16)
                        color: ticket.paper
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Label {
                        Layout.fillWidth: true
                        text: root.playText
                        font.pixelSize: Theme.dp(17)
                        font.weight: Font.ExtraBold
                        color: "#1B1622"
                    }
                    Label {
                        visible: text.length > 0
                        Layout.fillWidth: true
                        text: root.playDetail
                        // (a narrow poster's: on two lines before it is cut)
                        wrapMode: !(root.progress > 0) ? Text.Wrap : Text.NoWrap
                        maximumLineCount: !(root.progress > 0) ? 2 : 1
                        elide: Text.ElideRight
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.DemiBold
                        color: "#5A4E62"
                    }
                }
            }
        }
    }

    // ---- the poster and the ticket; what it is ----
    // (its grids always as wide as the sheet: were their widest that of what
    // is in them, a sheet without versions would be given only that — no
    // longer a big window's, its columns those of a smaller one, which can be
    // wide again, and so on without end)
    GridLayout {
        visible: root.showTop
        Layout.fillWidth: true
        Layout.maximumWidth: Number.POSITIVE_INFINITY
        columns: root.cinema ? 4 : root.ultra || root.noteBeside ? 3 : root.wide ? 2 : 1
        columnSpacing: root.cinema ? root.gapX : Theme.dp(root.noteBeside ? 40 : 56)
        rowSpacing: Theme.dp(34)

        ColumnLayout {
            Layout.alignment: Qt.AlignTop | (root.wide ? Qt.AlignLeft : Qt.AlignHCenter)
            Layout.preferredWidth: root.posterWidth
            Layout.maximumWidth: root.posterWidth
            Layout.topMargin: Theme.dp(10)
            spacing: Theme.dp(34)
            CinePoster {
                Layout.fillWidth: true
                large: true
                caption: false
                title: root.title
                image: root.poster
                tagline: root.tagline
                hoverEnabled: false
                focusPolicy: Qt.NoFocus
                Accessible.ignored: true
            }
            PlayTicket {
                Layout.fillWidth: true
            }
            OfflineSlip {
                id: offlineSlip
                visible: !!root.offline && !!root.offline.state
                Layout.fillWidth: true
                Layout.topMargin: -Theme.dp(20)
                Layout.leftMargin: Theme.dp(12)
                Layout.rightMargin: Theme.dp(12)
                pal: root.pal
                download: root.offline || ({})
                onMenu: (x, y) => root.offlineMenu(offlineSlip, x, y)
            }
        }

        ColumnLayout {
            id: infoColumn
            Layout.fillWidth: !root.ultra || root.infoSpread
            Layout.preferredWidth: root.ultra && !root.infoSpread ? root.infoWidth : -1
            Layout.maximumWidth: root.ultra && !root.infoSpread ? root.infoWidth : Number.POSITIVE_INFINITY
            Layout.fillHeight: root.cinema
            Layout.alignment: Qt.AlignTop
            spacing: Theme.dp(20)
            GridLayout {
                Layout.fillWidth: true
                columns: root.infoSpread ? 2 : 1
                columnSpacing: Theme.dp(56)
                rowSpacing: Theme.dp(20)
                ColumnLayout {
                    Layout.fillWidth: !root.infoSpread
                    Layout.preferredWidth: root.infoSpread ? root.infoWidth : -1
                    Layout.maximumWidth: root.infoSpread ? root.infoWidth : Number.POSITIVE_INFINITY
                    Layout.alignment: Qt.AlignTop
                    spacing: Theme.dp(20)
                    Label {
                        Layout.fillWidth: true
                        Layout.topMargin: -Theme.dp(6)
                        text: root.title || (root.loading ? "" : root.error)
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        lineHeight: 0.95
                        readonly property real size: Theme.dp(root.cinema ? 60 : root.wide ? 46 : 38)
                        font.family: Theme.displayFamily
                        font.weight: Font.ExtraBold
                        font.pixelSize: size
                        font.letterSpacing: -0.03 * size
                        color: Theme.ink
                        Accessible.role: Accessible.Heading
                    }
                    Label {
                        visible: text.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: -Theme.dp(14)
                        text: root.kicker
                        font.pixelSize: Theme.dp(15)
                        color: Theme.inkSoft
                        elide: Text.ElideRight
                    }
                    LoadingDots {
                        visible: root.loading
                        running: visible
                        color: root.pal.deep
                    }
                    Label {
                        visible: text.length > 0
                        Layout.fillWidth: true
                        Layout.maximumWidth: root.infoWidth
                        text: root.tagline ? "«" + root.tagline.replace(/^[«"“]+|[»"”]+$/g, "") + "»" : ""
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(21)
                        font.weight: Font.Medium
                        font.italic: true
                        lineHeight: 1.15
                        color: Theme.ink
                    }
                    Label {
                        visible: text.length > 0
                        Layout.fillWidth: true
                        Layout.maximumWidth: root.infoWidth
                        text: root.description
                        wrapMode: Text.Wrap
                        elide: Text.ElideNone
                        font.pixelSize: Theme.dp(16)
                        lineHeight: 1.3
                        color: Theme.ink
                    }
                    Flow {
                        visible: root.actions.length > 0
                        Layout.fillWidth: true
                        spacing: Theme.dp(8)
                        Repeater {
                            model: root.actions
                            delegate: PillButton {
                                required property var modelData
                                required property int index
                                iconText: modelData.glyph || ""
                                text: modelData.text
                                onClicked: root.action(index)
                            }
                        }
                    }
                }
                CineSlate {
                    visible: root.slate.length > 0
                    Layout.fillWidth: true
                    Layout.maximumWidth: root.infoWidth
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: root.infoSpread ? Theme.dp(4) : Theme.dp(12)
                    production: root.title
                    fields: root.slate
                }
            }
            // (a big window's film: its trailers at the foot, level with the
            // ticket's buttons)
            Item {
                visible: root.cinema
                Layout.fillHeight: true
            }
            Loader {
                active: root.cinema && root.trailers.length > 0
                visible: active
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(16)
                sourceComponent: cinemaTrailers
            }
            // its versions, as tickets (beside it all, on a big window)
            Loader {
                active: !root.ultra && !root.noteBeside
                visible: active && (root.versions.length > 0 || root.versionsLoading)
                Layout.fillWidth: true
                Layout.maximumWidth: root.infoWidth
                Layout.topMargin: Theme.dp(14)
                sourceComponent: root.notePaper ? sourcesPaper : versionsBlock
                onLoaded: if (item.pairs !== undefined) item.pairs = Qt.binding(() => root.width >= Theme.dp(1000) || !root.wide)
            }
        }

        Loader {
            active: root.noteBeside
            visible: active
            Layout.preferredWidth: Theme.dp(328)
            Layout.maximumWidth: Theme.dp(328)
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: Theme.dp(18)
            sourceComponent: sourcesPaper
        }
        Loader {
            active: root.ultra
            visible: active && (root.hasVersions || root.cinema && root.hasEpisode)
            Layout.fillWidth: true
            // (the room that is left, whatever is in it: what it asked for came
            // back to it as its height, which changed what it asked for — a
            // pixel more, a pixel less, without end, and the window hung)
            Layout.minimumWidth: 0
            Layout.preferredWidth: root.cinema ? 1 : -1
            // (a big window's film: as tall as the rest, whatever is in it —
            // it shows as many as fit)
            Layout.fillHeight: root.cinema
            Layout.preferredHeight: root.cinema ? Theme.dp(160) : -1
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: Theme.dp(4)
            sourceComponent: !root.cinema ? versionsBlock : root.hasVersions ? versionsColumn : episodeColumn
            onLoaded: {
                if (item.pairs !== undefined)
                    item.pairs = Qt.binding(() => width >= Theme.dp(860))
            }
        }
        // (no versions, a series: the room they would take)
        Item {
            visible: root.ultra && !root.cinema && !root.hasVersions
            Layout.fillWidth: true
        }
        // a big window's film: its end titles on the right
        Loader {
            active: root.creditsBeside
            visible: active
            Layout.preferredWidth: root.creditsWidth
            Layout.maximumWidth: root.creditsWidth
            Layout.fillHeight: true
            // (as tall as the rest, but all of them once asked: then as tall as they are)
            Layout.preferredHeight: root.creditsExpanded ? -1 : Theme.dp(240)
            Layout.alignment: Qt.AlignTop
            sourceComponent: endTitles
        }
    }

    Component {
        id: sourcesPaper
        SourcesCard {
            title: qsTr("Where Do We Watch It?")
            note: root.whereNote
            versions: root.versions
            loading: root.versionsLoading
            more: root.versionsTotal > 4 ? qsTr("All Sources (%1)").arg(root.versionsTotal) : ""
            pal: root.pal
            onPicked: (i) => root.version(i)
            onOfflinePicked: (i, from) => root.versionOffline(i, from)
            onAllPicked: root.allVersions()
        }
    }
    Component {
        id: versionsBlock
        ColumnLayout {
            id: versionsBox
            // (its tickets two by two when there is room)
            property bool pairs: true
            spacing: Theme.dp(12)
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(12)
                Heading {
                    text: root.versionsTitle
                    font.pixelSize: Theme.dp(22)
                }
                LoadingDots {
                    visible: root.versionsLoading
                    running: visible
                    color: root.pal.deep
                }
                Item { Layout.fillWidth: true }
                T.AbstractButton {
                    id: all
                    visible: root.moreVersions.length > 0
                    implicitWidth: implicitContentWidth
                    implicitHeight: implicitContentHeight
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    onClicked: root.allVersions()
                    contentItem: Label {
                        text: root.moreVersions
                        font.pixelSize: Theme.dp(14)
                        font.weight: Font.Bold
                        font.underline: all.hovered || all.visualFocus
                        color: root.pal.deep
                    }
                }
            }
            Label {
                visible: root.versionsNote.length > 0
                Layout.fillWidth: true
                Layout.topMargin: -Theme.dp(8)
                text: root.versionsNote
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(13)
                color: Theme.inkSoft
            }
            GridLayout {
                Layout.fillWidth: true
                columns: versionsBox.pairs ? 2 : 1
                columnSpacing: Theme.dp(14)
                rowSpacing: Theme.dp(14)
                Repeater {
                    model: root.versions
                    delegate: CineTicket {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        compact: true
                        paper: !!modelData.paper
                        cardPal: root.pal
                        Layout.fillHeight: true
                        date: modelData.date || 0
                        stub: modelData.stub || "▶"
                        stubPal: modelData.pal || root.pal
                        kicker: modelData.kicker || ""
                        meta: modelData.meta || ""
                        title: modelData.title || ""
                        chips: modelData.chips || []
                        offline: modelData.offline || ""
                        onClicked: root.version(index)
                        onOfflineClicked: (from) => root.versionOffline(index, from)
                    }
                }
            }
            Loader {
                active: root.versionsFoot !== null
                visible: active
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(4)
                sourceComponent: root.versionsFoot
            }
        }
    }

    // a big window's film: its versions down a column as tall as the poster's,
    // as many as fit; the rest in Sources, a ticket of its own last
    Component {
        id: versionsColumn
        ColumnLayout {
            id: column
            spacing: Theme.dp(16)
            // (taller when a row's chips go under its line)
            readonly property real row: Theme.dp(width >= Theme.dp(620) ? 84 : 98)
            readonly property real gap: Theme.dp(12)
            // (how many fit under the heading; whether Sources has more)
            readonly property int rows: Math.max(1, Math.floor((height - head.implicitHeight - spacing + gap
                                                                - (note.visible ? note.implicitHeight + spacing : 0)
                                                                - (foot.visible ? foot.implicitHeight + spacing : 0)) / (row + gap)))
            readonly property bool all: root.moreVersions.length > 0
                                        && (root.versions.length > rows || root.versionsTotal > root.versions.length)
            readonly property int shown: Math.min(root.versions.length, all ? rows - 1 : rows)
            RowLayout {
                id: head
                Layout.fillWidth: true
                spacing: Theme.dp(12)
                Heading {
                    text: root.versionsTitle
                    font.pixelSize: Theme.dp(22)
                }
                LoadingDots {
                    visible: root.versionsLoading
                    running: visible
                    color: root.pal.deep
                }
                Item { Layout.fillWidth: true }
            }
            Label {
                id: note
                visible: root.versionsNote.length > 0
                Layout.fillWidth: true
                Layout.topMargin: -Theme.dp(10)
                text: root.versionsNote
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(13)
                color: Theme.inkSoft
            }
            Repeater {
                model: root.versions.slice(0, column.shown)
                delegate: CineTicket {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: column.row
                    Layout.maximumHeight: column.row * 1.2
                    compact: true
                    paper: !!modelData.paper
                    cardPal: root.pal
                    date: modelData.date || 0
                    stub: modelData.stub || "▶"
                    stubPal: modelData.pal || root.pal
                    kicker: modelData.kicker || ""
                    meta: modelData.meta || ""
                    title: modelData.title || ""
                    chips: modelData.chips || []
                    offline: modelData.offline || ""
                    onClicked: root.version(index)
                    onOfflineClicked: (from) => root.versionOffline(index, from)
                }
            }
            CineTicket {
                visible: column.all
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: column.row
                Layout.maximumHeight: column.row * 1.2
                compact: true
                paper: false
                cardPal: root.pal
                stubPal: root.pal
                stub: root.versionsTotal > column.shown ? "+" + (root.versionsTotal - column.shown) : "…"
                title: root.moreVersions
                glyph: Icons.ic_fluent_chevron_right_24
                onClicked: root.allVersions()
            }
            Loader {
                id: foot
                active: root.versionsFoot !== null
                visible: active
                Layout.fillWidth: true
                sourceComponent: root.versionsFoot
            }
            Item { Layout.fillHeight: true }
        }
    }

    // a big window's series: its next episode, large — its still, its name,
    // what happens in it (beside the still when there is room) — and the ones
    // after it, as many as fit
    Component {
        id: episodeColumn
        ColumnLayout {
            id: ep
            spacing: Theme.dp(16)
            readonly property var next: root.upNext || ({})
            readonly property real row: Theme.dp(76)
            readonly property real gap: Theme.dp(8)
            // (the still: as wide as the column, no taller than half of it —
            // a little more with its words under it; beside it when there is
            // room for them)
            readonly property real narrowStill: Math.floor(Math.max(0, Math.min(width, height * 0.5 * 16 / 9)))
            readonly property bool beside: width - narrowStill >= Theme.dp(400)
            readonly property real stillWidth: beside ? narrowStill : Math.floor(Math.max(0, Math.min(width, height * 0.58 * 16 / 9)))
            readonly property int fits: Math.max(0, Math.floor((height - afterHead.y - afterHead.height - spacing + gap) / (row + gap)))
            Heading {
                text: qsTr("Up next")
                font.pixelSize: Theme.dp(22)
            }
            GridLayout {
                Layout.fillWidth: true
                columns: ep.beside ? 2 : 1
                columnSpacing: Theme.dp(32)
                rowSpacing: Theme.dp(14)
                T.AbstractButton {
                    id: spot
                    Layout.preferredWidth: ep.stillWidth
                    Layout.preferredHeight: Math.round(ep.stillWidth * 9 / 16)
                    Layout.alignment: Qt.AlignTop
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.name: [ep.next.title, ep.next.detail].filter(s => s).join(", ")
                    onClicked: root.upNextPlay()
                    property real lift: hovered ? (pressed ? 0.4 : 1) : 0
                    Behavior on lift { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    background: Item {
                        Shade {
                            target: frameBox
                            cornerRadius: Theme.dp(16)
                            strength: 0.2 + 0.1 * spot.lift
                            spread: Theme.dp(16)
                            offsetY: Theme.dp(10) + Theme.dp(4) * spot.lift
                        }
                        SoftRect {
                            id: frameBox
                            width: parent.width
                            height: parent.height
                            y: -Theme.dp(2) * spot.lift
                            radius: Theme.dp(16)
                            color: root.pal.card
                            IconLabel {
                                anchors.centerIn: parent
                                visible: still.status !== Image.Ready
                                text: Icons.topbar_video
                                font.pixelSize: Theme.dp(30)
                                color: Theme.alpha(root.pal.deep, 0.6)
                            }
                            RoundedImage {
                                id: still
                                anchors.fill: parent
                                radius: Theme.dp(16)
                                source: ep.next.image || ""
                                fillMode: Image.PreserveAspectCrop
                                decodeSize: Qt.size(1280, 720)
                                visible: status === Image.Ready
                            }
                            SoftRect {
                                anchors.fill: parent
                                radius: Theme.dp(16)
                                color: "black"
                                opacity: spot.hovered ? 0.16 : 0
                                Behavior on opacity { NumberAnimation { duration: 150 } }
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: Theme.dp(64)
                                height: width
                                radius: width / 2
                                color: Qt.rgba(243 / 255, 237 / 255, 250 / 255, spot.hovered ? 0.98 : 0.86)
                                scale: spot.pressed ? 0.92 : 1
                                IconLabel {
                                    anchors.centerIn: parent
                                    anchors.horizontalCenterOffset: Theme.dp(2)
                                    text: Icons.play_filled
                                    font.pixelSize: Theme.dp(24)
                                    color: "#1B1622"
                                }
                            }
                            // how far it was seen
                            Rectangle {
                                visible: (ep.next.progress || 0) > 0.02
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.dp(14) }
                                height: Theme.dp(5)
                                radius: height / 2
                                color: Qt.rgba(1, 1, 1, 0.38)
                                Rectangle {
                                    width: parent.width * Math.min(1, ep.next.progress || 0)
                                    height: parent.height
                                    radius: height / 2
                                    color: "#FBF8F3"
                                }
                            }
                            SoftRect {
                                anchors.fill: parent
                                radius: Theme.dp(16)
                                color: "transparent"
                                visible: spot.visualFocus
                                border.width: Theme.dp(2)
                                border.color: Theme.ink
                            }
                        }
                    }
                    contentItem: Item {}
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: Theme.dp(6)
                    Label {
                        Layout.fillWidth: true
                        text: ep.next.title || ""
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        font.family: Theme.displayFamily
                        font.weight: Font.ExtraBold
                        font.pixelSize: Theme.dp(24)
                        font.letterSpacing: -0.02 * Theme.dp(24)
                        color: Theme.ink
                    }
                    Label {
                        visible: text.length > 0
                        Layout.fillWidth: true
                        text: ep.next.detail || ""
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.DemiBold
                        color: Theme.inkSoft
                    }
                    Label {
                        visible: text.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.dp(6)
                        text: ep.next.overview || ""
                        wrapMode: Text.Wrap
                        maximumLineCount: ep.beside ? 10 : 3
                        elide: Text.ElideRight
                        font.pixelSize: Theme.dp(15)
                        lineHeight: 1.3
                        color: Theme.inkSoft
                    }
                }
            }
            // the ones after it
            Label {
                id: afterHead
                // (nothing under it when none of them fits; its room kept: they are counted from it)
                opacity: ep.fits > 0 ? 1 : 0
                visible: root.after.length > 0
                Layout.topMargin: Theme.dp(10)
                text: qsTr("After it").toUpperCase()
                font.family: Theme.cineFamily
                font.weight: Font.DemiBold
                font.pixelSize: Theme.dp(12)
                font.letterSpacing: Theme.dp(2)
                color: root.pal.deep
            }
            Repeater {
                model: root.after.slice(0, ep.fits)
                delegate: T.AbstractButton {
                    id: nextRow
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredHeight: ep.row
                    Layout.topMargin: index === 0 ? 0 : ep.gap - ep.spacing
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.name: [modelData.title, modelData.detail].filter(s => s).join(", ")
                    onClicked: root.afterPlay(index)
                    background: SoftRect {
                        radius: Theme.dp(12)
                        color: nextRow.hovered ? Theme.hover : "transparent"
                        border.width: nextRow.visualFocus ? Theme.dp(2) : 0
                        border.color: Theme.ink
                    }
                    contentItem: RowLayout {
                        spacing: Theme.dp(14)
                        SoftRect {
                            Layout.leftMargin: Theme.dp(6)
                            Layout.preferredWidth: Theme.dp(112)
                            Layout.preferredHeight: Theme.dp(63)
                            radius: Theme.dp(8)
                            color: root.pal.card
                            IconLabel {
                                anchors.centerIn: parent
                                visible: thumb.status !== Image.Ready
                                text: Icons.topbar_video
                                font.pixelSize: Theme.dp(16)
                                color: Theme.alpha(root.pal.deep, 0.6)
                            }
                            RoundedImage {
                                id: thumb
                                anchors.fill: parent
                                radius: Theme.dp(8)
                                source: nextRow.modelData.image || ""
                                fillMode: Image.PreserveAspectCrop
                                decodeSize: Qt.size(320, 180)
                                visible: status === Image.Ready
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(3)
                            Label {
                                Layout.fillWidth: true
                                text: nextRow.modelData.title || ""
                                elide: Text.ElideRight
                                font.pixelSize: Theme.dp(15)
                                font.weight: Font.Bold
                                color: Theme.ink
                            }
                            Label {
                                visible: text.length > 0
                                Layout.fillWidth: true
                                text: nextRow.modelData.detail || ""
                                elide: Text.ElideRight
                                font.pixelSize: Theme.dp(12.5)
                                font.weight: nextRow.modelData.soon ? Font.Bold : Font.Normal
                                // (not out yet: in the page's color)
                                color: nextRow.modelData.soon ? root.pal.deep : Theme.inkSoft
                            }
                        }
                    }
                }
            }
            Item { Layout.fillHeight: true }
        }
    }

    // a big window's film: its trailers, three frames to a strip
    Component {
        id: cinemaTrailers
        ColumnLayout {
            spacing: Theme.dp(16)
            Heading { text: root.trailers.length === 1 ? qsTr("Trailer") : qsTr("Trailers") }
            CineFilmstrip {
                Layout.fillWidth: true
                frameWidth: Math.max(Theme.dp(120), Math.floor((width - 4 * Theme.dp(12)) / 3) - 1)
                items: root.trailers
                onActivated: (i) => root.trailer(i)
            }
        }
    }

    // a big window's film: its cast and crew as a film ends — on black, from
    // the top to the poster's foot, its name and its year last
    Component {
        id: endTitles
        SoftRect {
            id: panel
            radius: Theme.dp(22)
            color: "#0F0E12"
            readonly property real line: Theme.dp(26)
            readonly property real lineGap: Theme.dp(16)
            readonly property real groupGap: Theme.dp(40)
            readonly property real head: Theme.dp(100)
            readonly property real foot: (closing.visible ? closing.implicitHeight + Theme.dp(40) : 0) + Theme.dp(40)
            readonly property real moreRoom: Theme.dp(64)
            // (as many lines as fit; the rest on asking)
            readonly property int fits: Math.max(1, Math.floor((height - head - foot - moreRoom + lineGap) / (line + lineGap)))
            readonly property var lines: root.creditsExpanded || root.credits.length <= fits ? root.credits : root.credits.slice(0, fits)
            implicitHeight: head + foot + names.implicitHeight + Theme.dp(24)
            Label {
                y: Theme.dp(40)
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Cast and Crew").toUpperCase()
                font.family: Theme.cineFamily
                font.weight: Font.DemiBold
                font.pixelSize: Theme.dp(14)
                font.letterSpacing: Theme.dp(5)
                color: "#8A8794"
                Accessible.role: Accessible.Heading
            }
            ColumnLayout {
                id: names
                anchors.horizontalCenter: parent.horizontalCenter
                // (in the middle, between the heading and the foot)
                y: panel.head + Math.max(0, (panel.height - panel.head - panel.foot - implicitHeight) / 2)
                width: parent.width - Theme.dp(72)
                spacing: Theme.dp(26)
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Theme.dp(26)
                    rowSpacing: panel.lineGap
                    // (each line two cells: its part, its name)
                    Repeater {
                        model: {
                            const out = []
                            for (const l of panel.lines)
                                out.push({ text: String(l.role || "").toUpperCase(), role: true, gap: !!l.gap },
                                         { text: l.name || "", role: false, gap: !!l.gap })
                            return out
                        }
                        delegate: Label {
                            id: endName
                            required property var modelData
                            // (a name opens the person)
                            font.underline: endHover.hovered
                            HoverHandler {
                                id: endHover
                                enabled: !endName.modelData.role && endName.modelData.text.length > 0
                                cursorShape: Qt.PointingHandCursor
                            }
                            TapHandler {
                                enabled: !endName.modelData.role && endName.modelData.text.length > 0
                                onTapped: root.person(endName.modelData.text)
                            }
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.preferredHeight: panel.line
                            Layout.topMargin: modelData.gap ? panel.groupGap - panel.lineGap : 0
                            text: modelData.text
                            verticalAlignment: Text.AlignVCenter
                            horizontalAlignment: modelData.role ? Text.AlignRight : Text.AlignLeft
                            elide: modelData.role ? Text.ElideLeft : Text.ElideRight
                            font.family: modelData.role ? Theme.cineFamily : Theme.fontFamily
                            font.weight: modelData.role ? Font.Medium : Font.Bold
                            font.pixelSize: modelData.role ? Theme.dp(15) : Theme.dp(19)
                            font.letterSpacing: modelData.role ? Theme.dp(2.5) : 0
                            color: modelData.role ? "#9C93AE" : "#F3EDFA"
                        }
                    }
                }
                PillButton {
                    visible: !root.creditsExpanded && root.credits.length > panel.lines.length
                    Layout.alignment: Qt.AlignHCenter
                    text: qsTr("Show %n more", "", root.credits.length - panel.lines.length)
                    onClicked: root.creditsExpanded = true
                }
            }
            // its name and its year, as the last of the titles
            Column {
                id: closing
                visible: root.title.length > 0
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.dp(40)
                spacing: Theme.dp(6)
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, panel.width - Theme.dp(72))
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: root.title.toUpperCase()
                    font.family: Theme.cineFamily
                    font.weight: Font.Medium
                    font.pixelSize: Theme.dp(13)
                    font.letterSpacing: Theme.dp(3)
                    color: "#6F6C78"
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: text.length > 0
                    text: root.roman(root.year)
                    font.family: Theme.cineFamily
                    font.weight: Font.DemiBold
                    font.pixelSize: Theme.dp(15)
                    font.letterSpacing: Theme.dp(3)
                    color: "#8A8794"
                }
            }
        }
    }

    // ---- its cast, as faces ----
    ColumnLayout {
        visible: root.showBottom && root.people.length > 0
        // (a face's note lies over what follows)
        z: 5
        Layout.fillWidth: true
        Layout.maximumWidth: Number.POSITIVE_INFINITY
        spacing: Theme.dp(16)
        RowLayout {
            spacing: Theme.dp(12)
            Heading { text: qsTr("Cast") }
            Label {
                Layout.alignment: Qt.AlignBaseline
                text: qsTr("Pick someone to see all of theirs")
                font.pixelSize: Theme.dp(13.5)
                color: Theme.inkSoft
            }
        }
        CastFaces {
            Layout.fillWidth: true
            people: root.people
            onPerson: (name) => root.person(name)
        }
    }

    // ---- what else its first name is in: in the library, in the add-ons ----
    ColumnLayout {
        id: also
        readonly property string who: root.people.length > 0 ? (root.people[0].name || "") : ""
        readonly property var works: {
            if (!root.showBottom || who === "")
                return []
            Details.revision
            Library.revision
            const p = Details.person(who)
            const here = String(root.title || "").toLowerCase()
            const seen = {}
            return (p.local || []).map(w => Object.assign({ where: qsTr("Yours") }, w)).concat(p.online || []).filter(w => {
                const k = String(w.title || "").toLowerCase() + "|" + (w.year || "")
                if (String(w.title || "").toLowerCase() === here || seen[k])
                    return false
                seen[k] = true
                return true
            }).slice(0, 12)
        }
        onWhoChanged: if (who !== "" && root.showBottom) Details.lookUpPerson(who)
        visible: works.length > 0
        Layout.fillWidth: true
        Layout.maximumWidth: Number.POSITIVE_INFINITY
        spacing: Theme.dp(16)
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(12)
            Heading { text: qsTr("Also with %1").arg(also.who) }
            Item { Layout.fillWidth: true }
            PillButton {
                text: qsTr("Their Page")
                onClicked: root.person(also.who)
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.dp(20)
            Repeater {
                model: also.works
                delegate: MediaTile {
                    required property var modelData
                    width: Theme.dp(140)
                    aspect: 2 / 3
                    showPlay: false
                    title: modelData.title
                    subtitle: [modelData.year > 0 ? String(modelData.year) : "", modelData.where || ""].filter(x => x.length > 0).join(" · ")
                    image: modelData.poster || ""
                    glyph: modelData.kind === "series" ? Icons.tv : Icons.topbar_video
                    onClicked: root.openPage(modelData.page)
                }
            }
        }
    }

    // ---- its trailers, and its cast and crew ----
    GridLayout {
        visible: root.showBottom && (root.cinema ? root.credits.length > 0 && !root.creditsBeside
                                                  : root.trailers.length > 0 || root.credits.length > 0)
        Layout.fillWidth: true
        Layout.maximumWidth: Number.POSITIVE_INFINITY
        columns: root.sideBySide ? 2 : 1
        columnSpacing: Theme.dp(40)
        rowSpacing: Theme.dp(44)
        ColumnLayout {
            visible: root.trailers.length > 0 && !root.cinema
            Layout.fillWidth: !root.sideBySide
            Layout.preferredWidth: root.sideBySide ? root.stripWidth : -1
            Layout.alignment: Qt.AlignTop
            spacing: Theme.dp(16)
            Heading { text: root.trailers.length === 1 ? qsTr("Trailer") : qsTr("Trailers") }
            CineFilmstrip {
                Layout.fillWidth: true
                frameWidth: root.frameWidth
                items: root.trailers
                onActivated: (i) => root.trailer(i)
            }
        }
        CineCredits {
            visible: root.credits.length > 0
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            title: qsTr("Cast and Crew")
            lines: root.credits
            linked: true
            onPerson: (name) => root.person(name)
        }
    }

    Label {
        visible: root.showBottom && text.length > 0
        Layout.fillWidth: true
        Layout.topMargin: -Theme.dp(20)
        text: root.footnote
        color: Theme.secondary
        font.pixelSize: Theme.fontSmall
        elide: Text.ElideMiddle
    }
}
