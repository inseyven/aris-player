// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Studio: a creator's films at a glance — what they earned, who
// watched, the next premiere, each film, and their add-on. All of it asked
// from the creator's own add-on; nothing of it passes through ARIS.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    signal navigateTo(string page)
    property real bottomInset: 0
    readonly property var keep: ["days"]
    readonly property var pal: Theme.sections.studio

    property int days: 30
    property var data: null
    property string error: ""
    property int request: -1
    // an add-on to ask: one linked, or the example studio
    readonly property bool active: Studio.linked || Studio.demo
    function load() {
        error = ""
        request = active ? Studio.get("/studio/overview?days=" + days) : -1
    }
    Component.onCompleted: load()
    onDaysChanged: load()
    onVisibleChanged: if (visible) load()
    Connections {
        target: Studio
        function onAnswered(r, d, e) {
            if (r !== root.request)
                return
            root.error = e
            if (!e)
                root.data = d
        }
        function onLinkedChanged() { root.data = null; root.load() }
    }
    function toTop() { contentY = 0 }

    readonly property string currency: data ? data.currency : "EUR"
    function money(c, brief) { return Estrenos.money(c || 0, currency, !!brief) }
    function trend(now, before, unit) {
        if (before === null || before === undefined || before <= 0)
            return now > 0 ? qsTr("New in this period") : ""
        const p = Math.round(100 * (now - before) / before)
        return unit === "points" ? "" : (p >= 0 ? "+" : "−") + Math.abs(p) + " %"
    }
    readonly property var kinds: [
        { key: "premiere", name: qsTr("Premiere tickets"), color: Theme.sections.home.candy },
        { key: "rental", name: qsTr("Rentals"), color: Theme.sections.studio.candy },
        { key: "purchase", name: qsTr("Purchases"), color: Theme.dark ? "#5E86B8" : "#4C78B0" },
        { key: "tip", name: qsTr("Tips"), color: Theme.sections.music.candy }
    ]
    // the days in at most 40 bars (weeks, months on a long period)
    readonly property var bars: {
        const d = data ? data.daily : []
        const per = Math.max(1, Math.ceil(d.length / 40))
        const out = []
        for (let i = 0; i < d.length; i += per) {
            const b = { premiere: 0, rental: 0, purchase: 0, tip: 0, day: d[i].day }
            for (let j = i; j < Math.min(d.length, i + per); j++)
                for (const k of ["premiere", "rental", "purchase", "tip"])
                    b[k] += d[j][k] || 0
            b.total = b.premiere + b.rental + b.purchase + b.tip
            out.push(b)
        }
        return out
    }
    readonly property real barMax: Math.max(1, ...bars.map(b => b.total))
    function statusText(f) {
        switch (f.status) {
        case "premiere": {
            const n = Math.max(0, Math.ceil((f.statusAt - Date.now()) / 86400000))
            return n === 1 ? qsTr("Premiere tomorrow") : qsTr("Premiere in %1 days").arg(n)
        }
        case "on_sale": return qsTr("On sale")
        case "free": return qsTr("Free")
        case "draft": return qsTr("Draft")
        case "processing": return qsTr("Processing")
        case "stopped": return qsTr("Not on sale")
        }
        return f.status
    }
    function offerChip(o) {
        if (o.kind === "premiere") return qsTr("Ticket %1").arg(money(o.amount, true))
        if (o.kind === "rental") return qsTr("Rent %1").arg(money(o.amount, true))
        if (o.kind === "purchase") return qsTr("Buy %1").arg(money(o.amount, true))
        if (o.kind === "free") return qsTr("Free")
        return qsTr("Tips")
    }
    function runtimeText(min) {
        if (!min) return ""
        const h = Math.floor(min / 60), m = min % 60
        return h ? qsTr("%1 h %2 min").arg(h).arg(m) : qsTr("%1 min").arg(m)
    }

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + Theme.dp(80) + bottomInset
    flickDeceleration: Theme.dp(2400)
    maximumFlickVelocity: Theme.dp(5200)

    readonly property bool wide: width >= Theme.dp(1100)

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        y: 0
        width: root.width - 2 * Theme.pageMargin
        spacing: Theme.dp(26)

        // ---- its heading: its place in the valley , or a line ----
        HeaderCard {
            Layout.fillWidth: true
            Layout.bottomMargin: -Theme.dp(26)
            section: "studio"
            cardHeight: Theme.dp(Theme.sober ? 150 : 176)
            showPlus: false
            eyebrow: root.active ? (Studio.current.name || "") : ""
            title: root.active ? qsTr("Your studio") : qsTr("Studio")
            subtitle: root.active ? "" : qsTr("Sell your films from your own add-on")
            Flow {
                visible: root.active
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(4)
                spacing: Theme.dp(6)
                Repeater {
                    model: [{ d: 7, t: qsTr("7 days") }, { d: 30, t: qsTr("30 days") }, { d: 365, t: qsTr("12 months") }, { d: 3650, t: qsTr("All time") }]
                    delegate: NoteChip {
                        required property var modelData
                        text: modelData.t
                        selected: root.days === modelData.d
                        onClicked: root.days = modelData.d
                    }
                }
                NoteChip { visible: Studio.linked && !Studio.demo; text: "+ " + qsTr("New film"); onClicked: Studio.openAdmin() }
            }
        }

        // ---- the example studio, said plainly ----
        SoftRect {
            visible: Studio.demo
            Layout.fillWidth: true
            implicitHeight: demoRow.implicitHeight + Theme.dp(24)
            radius: Theme.dp(14)
            color: Theme.alpha(Theme.sections.home.candy, Theme.dark ? 0.22 : 0.35)
            border.width: 1
            border.color: Theme.alpha(Theme.sections.home.deep, 0.35)
            RowLayout {
                id: demoRow
                x: Theme.dp(18)
                width: parent.width - Theme.dp(30)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(14)
                Label {
                    text: qsTr("Example").toUpperCase()
                    font.family: Theme.cineFamily
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(12)
                    font.letterSpacing: Theme.dp(2)
                    color: Theme.sections.home.deep
                }
                Label {
                    Layout.fillWidth: true
                    text: qsTr("Made-up figures of a made-up studio: nothing here is real, and nothing you change is kept.")
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(14)
                    color: Theme.ink
                }
                PillButton { implicitHeight: Theme.dp(34); text: qsTr("Leave the example"); onClicked: Studio.stopDemo() }
            }
        }

        // ---- no add-on yet: how to get one ----
        StudioWelcome {
            visible: !root.active
            Layout.fillWidth: true
            wide: root.wide
        }

        // ---- not there (yet) ----
        LoadingDots { visible: root.active && !root.data && !root.error; running: visible; color: root.pal.deep }
        StudioCard {
            visible: !!root.error && !root.data
            Layout.fillWidth: true
            title: qsTr("Your add-on did not answer")
            Label { Layout.fillWidth: true; text: root.error; wrapMode: Text.Wrap; color: Theme.inkSoft }
            PillButton { text: qsTr("Try again"); onClicked: root.load() }
        }

        // ---- its figures ----
        GridLayout {
            visible: !!root.data
            Layout.fillWidth: true
            columns: root.wide ? 4 : 2
            columnSpacing: Theme.dp(16)
            rowSpacing: Theme.dp(16)
            readonly property var k: root.data ? root.data.kpis : ({})
            StudioTicket {
                Layout.fillWidth: true
                stub: "EUR"
                stubColor: Theme.sections.home.candy
                label: qsTr("Earnings")
                value: root.money(parent.k.earnings)
                trend: root.trend(parent.k.earnings, parent.k.earningsBefore)
                mood: (parent.k.earnings || 0) >= (parent.k.earningsBefore || 0) ? 1 : -1
            }
            StudioTicket {
                Layout.fillWidth: true
                stub: qsTr("SEEN")
                stubColor: Theme.sections.studio.candy
                label: qsTr("Viewers")
                value: Number(parent.k.viewers || 0).toLocaleString(Qt.locale(Language.current), "f", 0)
                trend: root.trend(parent.k.viewers, parent.k.viewersBefore)
                mood: (parent.k.viewers || 0) >= (parent.k.viewersBefore || 0) ? 1 : -1
            }
            StudioTicket {
                Layout.fillWidth: true
                stub: qsTr("TIME")
                stubColor: Theme.sections.music.candy
                label: qsTr("Hours watched")
                value: qsTr("%1 h").arg(Number(parent.k.hours || 0).toLocaleString(Qt.locale(Language.current), "f", 0))
                trend: root.trend(parent.k.hours, parent.k.hoursBefore)
                mood: (parent.k.hours || 0) >= (parent.k.hoursBefore || 0) ? 1 : -1
            }
            StudioTicket {
                Layout.fillWidth: true
                stub: qsTr("END")
                stubColor: Theme.sections.lists.candy
                label: qsTr("Watched to the end")
                value: parent.k.finished === null || parent.k.finished === undefined ? "—" : parent.k.finished + " %"
                trend: parent.k.finishedBefore === null || parent.k.finishedBefore === undefined || parent.k.finished === null ? ""
                       : (parent.k.finished >= parent.k.finishedBefore ? "+" : "−") + Math.abs(parent.k.finished - parent.k.finishedBefore) + " " + qsTr("points")
                mood: (parent.k.finished || 0) >= (parent.k.finishedBefore || 0) ? 1 : -1
            }
        }

        // ---- earnings, and the next premiere ----
        GridLayout {
            visible: !!root.data
            Layout.fillWidth: true
            columns: root.wide && root.data && root.data.next ? 2 : 1
            columnSpacing: Theme.dp(20)
            rowSpacing: Theme.dp(20)
            StudioCard {
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: root.days >= 3650 ? qsTr("Earnings, all time") : root.days >= 365 ? qsTr("Earnings, last 12 months")
                                                                                         : qsTr("Earnings, last %1 days").arg(root.days)
                aside: qsTr("After VAT and fees · %1").arg(root.money(root.data ? root.data.kpis.earnings : 0))
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.dp(170)
                    Accessible.role: Accessible.Graphic
                    Accessible.name: qsTr("Earnings day by day, by kind of sale")
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.alpha(Theme.ink, 0.15) }
                    Item {
                        id: plot
                        anchors.fill: parent
                        anchors.bottomMargin: 2
                        readonly property real gap: root.bars.length > 20 ? Theme.dp(4) : Theme.dp(6)
                        readonly property real bar: Math.max(2, (width - (root.bars.length - 1) * gap) / Math.max(1, root.bars.length))
                        Repeater {
                            model: root.bars
                            delegate: Column {
                                required property var modelData
                                required property int index
                                x: index * (plot.bar + plot.gap)
                                width: plot.bar
                                anchors.bottom: parent.bottom
                                spacing: 1
                                Repeater {
                                    model: [3, 2, 1, 0]
                                    delegate: Rectangle {
                                        required property int modelData
                                        readonly property var kind: root.kinds[modelData]
                                        readonly property real v: parent.modelData[kind.key] || 0
                                        visible: v > 0
                                        width: parent.width
                                        height: v > 0 ? Math.max(2, (v / root.barMax) * (plot.height - Theme.dp(6))) : 0
                                        radius: Theme.dp(2)
                                        color: kind.color
                                    }
                                }
                            }
                        }
                    }
                    Label {
                        visible: root.barMax <= 1
                        anchors.centerIn: parent
                        text: qsTr("No sales in this period yet")
                        color: Theme.inkSoft
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.dp(20)
                    Repeater {
                        model: root.kinds
                        delegate: Row {
                            required property var modelData
                            spacing: Theme.dp(7)
                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: Theme.dp(10); height: width; radius: Theme.dp(3); color: modelData.color }
                            Label {
                                text: modelData.name + " " + root.money(root.data ? root.data.byKind[modelData.key] : 0)
                                font.pixelSize: Theme.dp(13)
                                color: Theme.inkSoft
                            }
                        }
                    }
                }
            }
            StudioCard {
                id: nextCard
                visible: !!(root.data && root.data.next)
                Layout.fillWidth: true
                Layout.preferredWidth: root.wide ? Theme.dp(440) : -1
                Layout.maximumWidth: root.wide ? Theme.dp(440) : Number.POSITIVE_INFINITY
                Layout.fillHeight: true
                ink: true
                readonly property var n: root.data && root.data.next ? root.data.next : ({})
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(18)
                    CinePoster {
                        Layout.preferredWidth: Theme.dp(118)
                        Layout.alignment: Qt.AlignTop
                        caption: false
                        title: nextCard.n.title || ""
                        image: nextCard.n.poster ? Addons.imageUrl(nextCard.n.poster) : ""
                        hoverEnabled: false
                        focusPolicy: Qt.NoFocus
                        Accessible.ignored: true
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: Theme.dp(6)
                        readonly property var n: nextCard.n
                        Label {
                            text: qsTr("Next premiere").toUpperCase()
                            font.family: Theme.cineFamily
                            font.weight: Font.DemiBold
                            font.pixelSize: Theme.dp(11)
                            font.letterSpacing: Theme.dp(2)
                            color: "#F2B65A"
                        }
                        Label {
                            Layout.fillWidth: true
                            text: parent.n.title || ""
                            wrapMode: Text.Wrap
                            font.family: Theme.displayFamily
                            font.weight: Font.ExtraBold
                            font.pixelSize: Theme.dp(24)
                            color: "#F2F0F5"
                        }
                        Label {
                            text: parent.n.showtime ? new Date(parent.n.showtime).toLocaleString(Qt.locale(Language.current), "ddd d MMM · HH:mm").toUpperCase() : ""
                            font.family: Theme.cineFamily
                            font.weight: Font.DemiBold
                            font.pixelSize: Theme.dp(14)
                            font.letterSpacing: Theme.dp(1.5)
                            color: "#E9E6EE"
                        }
                        Label {
                            readonly property int d: Math.max(0, Math.ceil(((parent.n.showtime || 0) - Date.now()) / 86400000))
                            text: d === 1 ? qsTr("Tomorrow") : qsTr("%1 days").arg(d)
                            font.family: Theme.displayFamily
                            font.weight: Font.ExtraBold
                            font.pixelSize: Theme.dp(34)
                            color: "#F2B65A"
                        }
                        Label {
                            Layout.fillWidth: true
                            text: (parent.n.sold || 0) === 1 ? qsTr("1 ticket sold") : qsTr("%1 tickets sold").arg(parent.n.sold || 0)
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.dp(13)
                            color: "#CFCCD6"
                        }
                        PillButton {
                            Layout.topMargin: Theme.dp(6)
                            implicitHeight: Theme.dp(34)
                            text: qsTr("Manage premiere")
                            onClicked: root.navigateTo("sfilm|" + parent.n.id + "|sales")
                            contentItem: Label {
                                text: qsTr("Manage premiere")
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                font.pixelSize: Theme.dp(14)
                                font.weight: Font.Bold
                                color: "#3D2606"
                            }
                            background: SoftRect { radius: Theme.pill(height); color: "#F2B65A" }
                        }
                    }
                }
            }
        }

        // ---- its films, and its add-on ----
        GridLayout {
            visible: !!root.data
            Layout.fillWidth: true
            columns: root.wide ? 2 : 1
            columnSpacing: Theme.dp(20)
            rowSpacing: Theme.dp(20)
            ColumnLayout {
                id: filmsColumn
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Theme.dp(10)
                readonly property bool roomy: width >= Theme.dp(760)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.dp(14)
                    Layout.rightMargin: Theme.dp(14)
                    spacing: Theme.dp(16)
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Your films")
                        font.family: Theme.displayFamily
                        font.weight: Font.ExtraBold
                        font.pixelSize: Theme.dp(22)
                        color: Theme.ink
                        Accessible.role: Accessible.Heading
                    }
                    Repeater {
                        model: [qsTr("Viewers"), qsTr("Earnings"), qsTr("Finished")]
                        delegate: Label {
                            required property string modelData
                            Layout.preferredWidth: Theme.dp(92)
                            horizontalAlignment: Text.AlignRight
                            text: modelData.toUpperCase()
                            font.family: Theme.cineFamily
                            font.weight: Font.DemiBold
                            font.pixelSize: Theme.dp(11)
                            font.letterSpacing: Theme.dp(1.5)
                            color: Theme.inkSoft
                        }
                    }
                }
                Label {
                    visible: !!root.data && root.data.films.length === 0
                    Layout.leftMargin: Theme.dp(14)
                    text: qsTr("No films yet: add the first one on your add-on’s admin page (New film).")
                    wrapMode: Text.Wrap
                    color: Theme.inkSoft
                }
                Repeater {
                    model: root.data ? root.data.films : []
                    delegate: T.AbstractButton {
                        id: row
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: Theme.dp(80)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        Accessible.name: modelData.title
                        onClicked: root.navigateTo("sfilm|" + modelData.id + "|stats")
                        background: SoftRect {
                            radius: Theme.dp(14)
                            color: row.hovered ? Theme.alpha(root.pal.soft, 1) : Theme.alpha(root.pal.soft, Theme.dark ? 0.7 : 0.75)
                            border.width: row.visualFocus ? Theme.dp(2) : 0
                            border.color: root.pal.deep
                        }
                        contentItem: RowLayout {
                            spacing: Theme.dp(16)
                            Item { Layout.preferredWidth: 0 }
                            Rectangle {
                                Layout.preferredWidth: Theme.dp(42)
                                Layout.preferredHeight: Theme.dp(60)
                                radius: Theme.dp(3)
                                color: root.pal.fill
                                clip: true
                                Image {
                                    anchors.fill: parent
                                    source: row.modelData.poster ? Addons.imageUrl(row.modelData.poster) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: Theme.dp(3)
                                Label {
                                    Layout.fillWidth: true
                                    text: row.modelData.title
                                    elide: Text.ElideRight
                                    font.pixelSize: Theme.dp(16)
                                    font.weight: Font.Bold
                                    color: Theme.ink
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.dp(8)
                                    Label {
                                        text: [row.modelData.genre, root.runtimeText(row.modelData.runtime)].filter(s => s).join(" · ")
                                        font.pixelSize: Theme.dp(12.5)
                                        color: Theme.inkSoft
                                    }
                                    SoftRect {
                                        implicitWidth: statusLabel.implicitWidth + Theme.dp(16)
                                        implicitHeight: Theme.dp(22)
                                        radius: Theme.dp(11)
                                        color: row.modelData.status === "premiere" ? Theme.alpha(Theme.sections.home.candy, 0.35)
                                               : row.modelData.status === "on_sale" || row.modelData.status === "free" ? Theme.alpha(Theme.sections.explore.candy, 0.35)
                                               : Theme.alpha(Theme.ink, 0.08)
                                        Label {
                                            id: statusLabel
                                            anchors.centerIn: parent
                                            text: root.statusText(row.modelData)
                                            font.pixelSize: Theme.dp(11.5)
                                            font.weight: Font.Bold
                                            color: Theme.ink
                                        }
                                    }
                                    Repeater {
                                        model: filmsColumn.roomy ? row.modelData.offers : []
                                        delegate: SoftRect {
                                            required property var modelData
                                            implicitWidth: chip.implicitWidth + Theme.dp(14)
                                            implicitHeight: Theme.dp(20)
                                            radius: Theme.dp(10)
                                            color: "transparent"
                                            border.width: Math.max(1, Theme.dp(1.2))
                                            border.color: Theme.alpha(Theme.ink, 0.3)
                                            Label {
                                                id: chip
                                                anchors.centerIn: parent
                                                text: root.offerChip(parent.modelData)
                                                font.pixelSize: Theme.dp(11)
                                                font.weight: Font.Bold
                                                color: Theme.inkSoft
                                            }
                                        }
                                    }
                                }
                            }
                            Label {
                                Layout.preferredWidth: Theme.dp(92)
                                horizontalAlignment: Text.AlignRight
                                text: row.modelData.viewers > 0 ? Number(row.modelData.viewers).toLocaleString(Qt.locale(Language.current), "f", 0) : "—"
                                font.pixelSize: Theme.dp(15)
                                font.weight: Font.DemiBold
                                color: Theme.ink
                            }
                            Label {
                                Layout.preferredWidth: Theme.dp(92)
                                horizontalAlignment: Text.AlignRight
                                text: row.modelData.earnings > 0 ? root.money(row.modelData.earnings) : "—"
                                font.pixelSize: Theme.dp(15)
                                font.weight: Font.Bold
                                color: Theme.ink
                            }
                            Label {
                                Layout.preferredWidth: Theme.dp(92)
                                horizontalAlignment: Text.AlignRight
                                text: row.modelData.finished === null || row.modelData.finished === undefined ? "—" : row.modelData.finished + " %"
                                font.pixelSize: Theme.dp(15)
                                font.weight: Font.DemiBold
                                color: Theme.inkSoft
                            }
                            Item { Layout.preferredWidth: Theme.dp(2) }
                        }
                    }
                }
            }
            StudioCard {
                id: addonCard
                Layout.fillWidth: true
                Layout.preferredWidth: root.wide ? Theme.dp(420) : -1
                Layout.maximumWidth: root.wide ? Theme.dp(420) : Number.POSITIVE_INFINITY
                Layout.alignment: Qt.AlignTop
                title: qsTr("Your add-on")
                readonly property var parts: root.data ? root.data.parts : ({})
                Repeater {
                    model: {
                        const p = addonCard.parts
                        if (!p.addon)
                            return []
                        const pay = p.payments.state
                        return [
                            { name: qsTr("Add-on"), line: p.addon.host, state: qsTr("Online"), ok: true },
                            { name: qsTr("Payments"), line: pay === "missing" ? qsTr("Not connected: a test checkout") : qsTr("Paddle · sells for you and handles VAT"),
                              state: pay === "connected" ? qsTr("Live") : pay === "sandbox" ? qsTr("Sandbox") : qsTr("Test"), ok: pay === "connected" },
                            { name: qsTr("Video"), line: p.video.state === "connected" ? qsTr("Mux · %1 films, signed links").arg(p.video.films) : qsTr("Not connected: plain links"),
                              state: p.video.state === "connected" ? qsTr("Connected") : qsTr("Not yet"), ok: p.video.state === "connected" },
                            Studio.demo ? { name: qsTr("This device"), line: qsTr("Not linked to any add-on"), state: qsTr("Example"), ok: false }
                                        : { name: qsTr("This device"), line: Studio.current.host || "", state: qsTr("Linked"), ok: true }
                        ]
                    }
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.dp(12)
                        Rectangle {
                            Layout.preferredWidth: Theme.dp(8)
                            Layout.preferredHeight: Theme.dp(8)
                            radius: Theme.dp(4)
                            color: modelData.ok ? (Theme.dark ? "#B8DFCF" : "#2F8A66") : (Theme.dark ? "#F2B65A" : "#A86A12")
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Label { text: modelData.name; font.pixelSize: Theme.dp(14); font.weight: Font.Bold; color: Theme.ink }
                            Label { Layout.fillWidth: true; text: modelData.line; elide: Text.ElideRight; font.pixelSize: Theme.dp(12.5); color: Theme.inkSoft }
                        }
                        Label {
                            text: modelData.state
                            font.pixelSize: Theme.dp(12.5)
                            font.weight: Font.DemiBold
                            color: modelData.ok ? (Theme.dark ? "#B8DFCF" : "#2F8A66") : (Theme.dark ? "#F2B65A" : "#A86A12")
                        }
                    }
                }
                SoftRect {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(4)
                    implicitHeight: bannerText.implicitHeight + Theme.dp(22)
                    radius: Theme.dp(12)
                    color: Theme.dark ? "#1E2A22" : "#E2F1EA"
                    Label {
                        id: bannerText
                        x: Theme.dp(14)
                        width: parent.width - Theme.dp(28)
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Your payment platform pays you. Aris takes nothing.")
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.DemiBold
                        color: Theme.dark ? "#B8DFCF" : "#1E6B4F"
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(8)
                    PillButton { implicitHeight: Theme.dp(34); text: qsTr("Settings"); onClicked: root.navigateTo("ssetup") }
                    PillButton { visible: !Studio.demo; implicitHeight: Theme.dp(34); text: qsTr("Admin page"); iconText: Icons.forward; iconRight: true; onClicked: Studio.openAdmin() }
                }
            }
        }
    }
}
