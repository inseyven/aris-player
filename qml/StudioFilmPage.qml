// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Studio: one film — how it is watched (who stays to the end, what it
// earned, where it sells) and how it is sold (its premiere, rental,
// purchase, tips, where, its press screeners). Asked from, and saved to,
// the creator's own add-on.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    signal navigateTo(string page)
    property real bottomInset: 0
    readonly property var pal: Theme.sections.studio
    // "<film id>|stats" or "<film id>|sales"
    property string key
    readonly property string filmId: key.split("|")[0] || ""
    property string tab: key.split("|")[1] || "stats"
    onKeyChanged: { tab = key.split("|")[1] || "stats"; Qt.callLater(load) }

    property var stats: null
    property var sales: null
    property string error: ""
    property int statsRequest: -1
    property int salesRequest: -1
    property int saveRequest: -1
    property int screenerRequest: -1
    property bool dirty: false
    property bool saving: false
    property string newLink: ""
    function load() {
        // (read from the key itself: what is made from it may not have caught up)
        const id = key.split("|")[0] || ""
        if (id.length === 0)
            return
        error = ""
        statsRequest = Studio.get("/studio/films/" + encodeURIComponent(id) + "/stats?days=30")
        salesRequest = Studio.get("/studio/films/" + encodeURIComponent(id) + "/sales")
    }
    onVisibleChanged: if (visible && filmId.length > 0 && !dirty) load()
    Connections {
        target: Studio
        function onAnswered(r, d, e) {
            if (r === root.statsRequest) {
                if (e) root.error = e
                else root.stats = d
            } else if (r === root.salesRequest) {
                if (e) root.error = e
                else { root.sales = d; root.fill(); root.dirty = false }
            } else if (r === root.saveRequest) {
                root.saving = false
                if (e) root.error = e
                else { root.dirty = false; root.load() }
            } else if (r === root.screenerRequest) {
                if (!e && d && d.link) { root.newLink = d.link; Studio.copy(d.link) }
                root.load()
            }
        }
    }
    function toTop() { contentY = 0 }

    readonly property string currency: sales ? sales.currency : stats ? stats.currency : "EUR"
    function money(c, brief) { return Estrenos.money(c || 0, currency, !!brief) }
    function priceText(c) { return c > 0 ? Number(c / 100).toLocaleString(Qt.locale(Language.current), "f", 2) : "" }
    function cents(t) { const v = parseFloat(String(t).replace(/\s/g, "").replace(",", ".")); return isNaN(v) ? 0 : Math.round(v * 100) }
    function pad(n) { return String(n).padStart(2, "0") }
    function timeField(ms) {
        if (!ms) return ""
        const d = new Date(ms)
        return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) + " " + pad(d.getHours()) + ":" + pad(d.getMinutes())
    }
    function parseTime(t) {
        const m = String(t).trim().match(/^(\d{4})-(\d{1,2})-(\d{1,2})(?:[ T](\d{1,2}):(\d{2}))?$/)
        return m ? new Date(+m[1], +m[2] - 1, +m[3], +(m[4] || 0), +(m[5] || 0)).getTime() : null
    }
    function runtimeText(min) {
        if (!min) return ""
        const h = Math.floor(min / 60), m = min % 60
        return h ? qsTr("%1 h %2 min").arg(h).arg(m) : qsTr("%1 min").arg(m)
    }
    function clock(min) { return Math.floor(min / 60) + ":" + pad(min % 60) }

    // the fields from what the add-on said
    function fill() {
        const s = sales.sales || {}
        const p = s.premiere || {}, r = s.rental || {}, b = s.purchase || {}, t = s.tips || {}
        premiereRow.on = !!p.enabled
        premierePrice.text = priceText(p.amount)
        premiereShow.text = timeField(p.showtime)
        premiereUntil.text = timeField(p.until)
        premiereTogether.checked = p.together !== false
        rentalRow.on = !!r.enabled
        rentalPrice.text = priceText(r.amount)
        rentalHours.text = String(r.hours || 48)
        rentalFrom.text = timeField(r.from)
        purchaseRow.on = !!b.enabled
        purchasePrice.text = priceText(b.amount)
        purchaseFrom.text = timeField(b.from)
        tipsRow.on = !!t.enabled
        tipsMinimum.text = priceText(t.minimum || 200)
        tipsSuggested.text = (t.suggested || [200, 500, 1000]).map(c => Number(c / 100).toLocaleString(Qt.locale(Language.current), "f", 0)).join(" · ")
        freeRow.on = !!s.free
        excluded.text = (s.exclude || []).join(", ")
    }
    function save(extra) {
        const sales = {
            premiere: { enabled: premiereRow.on, amount: cents(premierePrice.text), showtime: parseTime(premiereShow.text),
                        until: parseTime(premiereUntil.text), together: premiereTogether.checked },
            rental: { enabled: rentalRow.on, amount: cents(rentalPrice.text), hours: parseInt(rentalHours.text) || 48, from: parseTime(rentalFrom.text) },
            purchase: { enabled: purchaseRow.on, amount: cents(purchasePrice.text), from: parseTime(purchaseFrom.text) },
            tips: { enabled: tipsRow.on, minimum: cents(tipsMinimum.text),
                    suggested: tipsSuggested.text.split(/[·,;\s]+/).map(x => cents(x)).filter(x => x > 0) },
            free: freeRow.on,
            exclude: excluded.text.split(/[,;\s]+/).map(x => x.trim().toUpperCase()).filter(x => /^[A-Z]{2}$/.test(x)),
            stopped: (root.sales.sales || {}).stopped || false
        }
        Object.assign(sales, extra || {})
        saving = true
        saveRequest = Studio.send("PUT", "/studio/films/" + encodeURIComponent(filmId) + "/sales", { sales: sales })
    }

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + Theme.dp(80) + bottomInset
    flickDeceleration: Theme.dp(2400)
    maximumFlickVelocity: Theme.dp(5200)
    readonly property bool wide: width >= Theme.dp(1100)
    readonly property var info: sales || stats || ({})

    // ---- a row of the box office: its stub, its words, its fields, its switch ----
    component OfferRow: SoftRect {
        id: offer
        property string stub
        property color stubColor: root.pal.candy
        property string name
        property string line
        property alias on: sw.checked
        default property alias fields: fieldRow.data
        Layout.fillWidth: true
        implicitHeight: Math.max(Theme.dp(88), content.implicitHeight + Theme.dp(28))
        radius: Theme.dp(16)
        color: Theme.dark ? "#2A292F" : "#FFFFFF"
        SoftRect {
            id: stubBox
            width: Theme.dp(86)
            height: parent.height
            radius: Theme.dp(16)
            color: offer.stubColor
            Rectangle { x: parent.width - Theme.dp(16); width: Theme.dp(16); height: parent.height; color: parent.color }
            Label {
                anchors.centerIn: parent
                width: parent.width - Theme.dp(10)
                horizontalAlignment: Text.AlignHCenter
                text: offer.stub
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Theme.dp(10)
                font.family: Theme.cineFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(22)
                font.letterSpacing: Theme.dp(1.5)
                color: "#1B1A1F"
            }
        }
        ColumnLayout {
            id: content
            x: stubBox.width + Theme.dp(20)
            width: parent.width - x - Theme.dp(20)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.dp(10)
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(14)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Label { text: offer.name; font.pixelSize: Theme.dp(17); font.weight: Font.ExtraBold; color: Theme.ink }
                    Label { Layout.fillWidth: true; text: offer.line; wrapMode: Text.Wrap; font.pixelSize: Theme.dp(13); color: Theme.inkSoft }
                }
                StudioSwitch { id: sw; Accessible.name: offer.name; onToggled: root.dirty = true }
            }
            RowLayout {
                id: fieldRow
                visible: children.length > 0
                Layout.fillWidth: true
                spacing: Theme.dp(12)
            }
        }
    }

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        y: Theme.dp(30)
        width: root.width - 2 * Theme.pageMargin
        spacing: Theme.dp(22)

        // ---- its heading and its tabs ----
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(20)
            CinePoster {
                Layout.preferredWidth: Theme.dp(58)
                caption: false
                title: root.info.title || ""
                image: root.info.poster ? Addons.imageUrl(root.info.poster) : ""
                hoverEnabled: false
                focusPolicy: Qt.NoFocus
                Accessible.ignored: true
                rotation: -2
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(2)
                Label {
                    Layout.fillWidth: true
                    text: [root.info.genre, root.runtimeText(root.info.runtime)].filter(s => s).join(" · ").toUpperCase()
                    elide: Text.ElideRight
                    font.family: Theme.cineFamily
                    font.weight: Font.DemiBold
                    font.pixelSize: Theme.dp(12)
                    font.letterSpacing: Theme.dp(2)
                    color: root.pal.deep
                }
                Label {
                    Layout.fillWidth: true
                    text: root.info.title || ""
                    elide: Text.ElideRight
                    font.family: Theme.displayFamily
                    font.weight: Font.ExtraBold
                    font.pixelSize: Theme.dp(38)
                    font.letterSpacing: -0.03 * Theme.dp(38)
                    color: Theme.ink
                    Accessible.role: Accessible.Heading
                }
            }
            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: tabs.implicitWidth + Theme.dp(8)
                implicitHeight: Theme.dp(44)
                radius: height / 2
                color: Theme.alpha(root.pal.soft, Theme.dark ? 1 : 0.9)
                Row {
                    id: tabs
                    anchors.centerIn: parent
                    spacing: Theme.dp(4)
                    Repeater {
                        model: [{ k: "stats", t: qsTr("Stats") }, { k: "sales", t: qsTr("Sales & premiere") }]
                        delegate: PillButton {
                            required property var modelData
                            implicitHeight: Theme.dp(36)
                            text: modelData.t
                            accent: root.tab === modelData.k
                            onClicked: root.tab = modelData.k
                        }
                    }
                }
            }
            PillButton {
                Layout.alignment: Qt.AlignVCenter
                text: qsTr("Its page")
                iconText: Icons.forward
                iconRight: true
                visible: !!root.info.external
                onClicked: root.navigateTo("addon|movie|" + root.info.external + "|" + Studio.current.addonUrl)
            }
        }

        LoadingDots { visible: !root.stats && !root.sales && !root.error; running: visible; color: root.pal.deep }
        Label {
            visible: root.error.length > 0
            Layout.fillWidth: true
            text: root.error
            wrapMode: Text.Wrap
            color: root.pal.deep
        }

        // ================= Stats =================
        ColumnLayout {
            id: statsColumn
            visible: root.tab === "stats" && !!root.stats
            Layout.fillWidth: true
            spacing: Theme.dp(20)
            readonly property var k: root.stats ? root.stats.kpis : ({})
            GridLayout {
                Layout.fillWidth: true
                columns: root.wide ? 4 : 2
                columnSpacing: Theme.dp(16)
                rowSpacing: Theme.dp(16)
                StudioTicket { Layout.fillWidth: true; stub: qsTr("SEEN"); stubColor: Theme.sections.studio.candy; label: qsTr("Viewers")
                               value: Number(statsColumn.k.viewers || 0).toLocaleString(Qt.locale(Language.current), "f", 0); trend: qsTr("Last 30 days") }
                StudioTicket { Layout.fillWidth: true; stub: qsTr("TIME"); stubColor: Theme.sections.music.candy; label: qsTr("Hours watched")
                               value: qsTr("%1 h").arg(statsColumn.k.hours || 0) }
                StudioTicket { Layout.fillWidth: true; stub: qsTr("END"); stubColor: Theme.sections.lists.candy; label: qsTr("Watched to the end")
                               value: statsColumn.k.finished === null || statsColumn.k.finished === undefined ? "—" : statsColumn.k.finished + " %" }
                StudioTicket { Layout.fillWidth: true; stub: "EUR"; stubColor: Theme.sections.home.candy; label: qsTr("Earnings")
                               value: root.money(statsColumn.k.earnings)
                               trend: (statsColumn.k.sales || 0) === 1 ? qsTr("1 sale") : qsTr("%1 sales").arg(statsColumn.k.sales || 0) }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: root.wide ? 2 : 1
                columnSpacing: Theme.dp(20)
                rowSpacing: Theme.dp(20)
                StudioCard {
                    id: retentionCard
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    title: qsTr("Who is still watching, minute by minute")
                    aside: root.stats && root.stats.drop ? qsTr("Biggest drop at %1 · −%2 points").arg(root.clock(root.stats.drop.minute)).arg(Math.round(root.stats.drop.points * 100)) : ""
                    readonly property var points: {
                        const r = root.stats ? root.stats.retention : []
                        const per = Math.max(1, Math.ceil(r.length / 90))
                        const out = []
                        for (let i = 0; i < r.length; i += per)
                            out.push(r[i])
                        return out
                    }
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.dp(180)
                        Accessible.role: Accessible.Graphic
                        Accessible.name: qsTr("Share of viewers still watching at each minute")
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.alpha(Theme.ink, 0.15) }
                        Item {
                            id: curve
                            anchors.fill: parent
                            anchors.bottomMargin: 2
                            readonly property int n: retentionCard.points.length
                            readonly property real gap: n > 60 ? Theme.dp(1) : Theme.dp(2)
                            readonly property real bar: Math.max(1, (width - (n - 1) * gap) / Math.max(1, n))
                            Repeater {
                                model: retentionCard.points
                                delegate: Rectangle {
                                    required property var modelData
                                    required property int index
                                    readonly property bool dropped: !!root.stats.drop && modelData.minute >= root.stats.drop.minute && modelData.minute <= root.stats.drop.minute + 5
                                    x: index * (curve.bar + curve.gap)
                                    anchors.bottom: parent.bottom
                                    width: curve.bar
                                    height: Math.max(1, modelData.share * (curve.height - Theme.dp(6)))
                                    radius: Math.min(Theme.dp(1.5), width / 2)
                                    color: dropped ? Theme.sections.home.candy : root.pal.candy
                                }
                            }
                        }
                        Label {
                            visible: !root.stats || root.stats.retention.length === 0
                            anchors.centerIn: parent
                            width: parent.width - Theme.dp(40)
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            text: qsTr("It shows here the day after the first people watch it.")
                            color: Theme.inkSoft
                        }
                    }
                }
                StudioCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: root.wide ? Theme.dp(420) : -1
                    Layout.maximumWidth: root.wide ? Theme.dp(420) : Number.POSITIVE_INFINITY
                    title: qsTr("Where the money comes from")
                    Repeater {
                        model: root.stats ? root.stats.money : []
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.dp(10)
                            Label {
                                Layout.fillWidth: true
                                text: ({ premiere: qsTr("Premiere tickets"), rental: qsTr("Rentals"), purchase: qsTr("Purchases"), tip: qsTr("Tips") })[modelData.kind]
                                      + "  ·  " + modelData.count
                                font.pixelSize: Theme.dp(14)
                                color: Theme.inkSoft
                            }
                            Label { text: root.money(modelData.earnings); font.pixelSize: Theme.dp(14); font.weight: Font.Bold; color: Theme.ink }
                        }
                    }
                    Label {
                        visible: !!root.stats && root.stats.money.length === 0
                        text: qsTr("No sales yet.")
                        color: Theme.inkSoft
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.dp(6)
                        Label { Layout.fillWidth: true; text: qsTr("Yours, after VAT and fees"); font.pixelSize: Theme.dp(14); color: Theme.inkSoft }
                        Label { text: root.money(root.stats ? root.stats.kpis.earnings : 0); font.family: Theme.displayFamily; font.weight: Font.ExtraBold; font.pixelSize: Theme.dp(20); color: Theme.ink }
                    }
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: root.wide ? 2 : 1
                columnSpacing: Theme.dp(20)
                rowSpacing: Theme.dp(20)
                StudioCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    id: funnelCard
                    title: qsTr("How far they got")
                    readonly property var f: root.stats ? root.stats.funnel : ({ started: 0, half: 0, finished: 0 })
                    Repeater {
                        model: [{ t: qsTr("Started it"), v: funnelCard.f.started }, { t: qsTr("Watched half"), v: funnelCard.f.half }, { t: qsTr("Finished it"), v: funnelCard.f.finished }]
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.dp(12)
                            Label { Layout.preferredWidth: Theme.dp(140); text: modelData.t; font.pixelSize: Theme.dp(14); color: Theme.inkSoft }
                            SoftRect {
                                Layout.fillWidth: true
                                implicitHeight: Theme.dp(16)
                                radius: Theme.dp(8)
                                color: Theme.alpha(Theme.ink, 0.08)
                                SoftRect {
                                    height: parent.height
                                    radius: parent.radius
                                    width: parent.width * (modelData.v / Math.max(1, root.stats ? root.stats.funnel.started : 1))
                                    color: root.pal.candy
                                }
                            }
                            Label { Layout.preferredWidth: Theme.dp(56); horizontalAlignment: Text.AlignRight; text: String(modelData.v || 0); font.pixelSize: Theme.dp(14); font.weight: Font.Bold; color: Theme.ink }
                        }
                    }
                }
                StudioCard {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: root.wide ? Theme.dp(420) : -1
                    Layout.maximumWidth: root.wide ? Theme.dp(420) : Number.POSITIVE_INFINITY
                    title: qsTr("Where they buy it")
                    Repeater {
                        model: root.stats ? root.stats.countries : []
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.dp(10)
                            Label { Layout.preferredWidth: Theme.dp(120); text: modelData.country; font.pixelSize: Theme.dp(14); color: Theme.ink }
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: Theme.dp(8)
                                radius: Theme.dp(4)
                                color: Theme.alpha(Theme.ink, 0.08)
                                SoftRect { height: parent.height; radius: parent.radius; width: parent.width * modelData.share; color: root.pal.candy }
                            }
                            Label { Layout.preferredWidth: Theme.dp(46); horizontalAlignment: Text.AlignRight; text: Math.round(modelData.share * 100) + " %"; font.pixelSize: Theme.dp(13); color: Theme.inkSoft }
                        }
                    }
                    Label {
                        visible: !!root.stats && root.stats.countries.length === 0
                        text: qsTr("No sales yet.")
                        color: Theme.inkSoft
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(10)
                IconLabel { text: Icons.info; font.pixelSize: Theme.dp(15); color: Theme.inkSoft }
                Label {
                    Layout.fillWidth: true
                    text: qsTr("Counted by your add-on, without IP addresses: countries come from the bills, figures are daily totals, and Aris never receives them.")
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(13)
                    color: Theme.inkSoft
                }
            }
        }

        // ================= Sales & premiere =================
        GridLayout {
            visible: root.tab === "sales" && !!root.sales
            Layout.fillWidth: true
            columns: root.wide ? 2 : 1
            columnSpacing: Theme.dp(22)
            rowSpacing: Theme.dp(22)
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Theme.dp(14)
                Label {
                    text: qsTr("How it is sold")
                    font.family: Theme.displayFamily
                    font.weight: Font.ExtraBold
                    font.pixelSize: Theme.dp(20)
                    color: Theme.ink
                    Accessible.role: Accessible.Heading
                }
                OfferRow {
                    id: premiereRow
                    stub: {
                        const t = root.parseTime(premiereShow.text)
                        if (!t) return "★"
                        const d = new Date(t), l = Qt.locale(Language.current)
                        return l.dayName(d.getDay(), Locale.ShortFormat).replace(".", "").toUpperCase() + "\n" + d.getDate()
                    }
                    stubColor: Theme.sections.home.candy
                    name: qsTr("Premiere ticket")
                    line: qsTr("Like a showing at the cinema: on sale now, watched only in its window")
                    onOnChanged: premiereRow.on = on
                    StudioField { id: premierePrice; Layout.preferredWidth: Theme.dp(110); Layout.fillWidth: false; label: qsTr("Price"); onEdited: root.dirty = true }
                    StudioField { id: premiereShow; Layout.fillWidth: true; Layout.preferredWidth: Theme.dp(180); label: qsTr("Showtime"); placeholder: "2026-12-19 21:00"; onEdited: root.dirty = true }
                    StudioField { id: premiereUntil; Layout.fillWidth: true; Layout.preferredWidth: Theme.dp(180); label: qsTr("Can be watched until"); placeholder: "2026-12-21 23:59"; onEdited: root.dirty = true }
                }
                RowLayout {
                    Layout.leftMargin: Theme.dp(106)
                    spacing: Theme.dp(10)
                    StudioSwitch { id: premiereTogether; onToggled: root.dirty = true }
                    Label { text: qsTr("Everyone starts together at showtime (late arrivals join where it is)"); wrapMode: Text.Wrap; font.pixelSize: Theme.dp(14); color: Theme.ink }
                }
                OfferRow {
                    id: rentalRow
                    stub: qsTr("%1 H").arg(parseInt(rentalHours.text) || 48)
                    name: qsTr("Rental")
                    line: qsTr("%1 hours from the first play").arg(parseInt(rentalHours.text) || 48)
                    onOnChanged: rentalRow.on = on
                    StudioField { id: rentalPrice; Layout.preferredWidth: Theme.dp(110); Layout.fillWidth: false; label: qsTr("Price"); onEdited: root.dirty = true }
                    StudioField { id: rentalHours; Layout.preferredWidth: Theme.dp(90); Layout.fillWidth: false; label: qsTr("Hours"); onEdited: root.dirty = true }
                    StudioField { id: rentalFrom; Layout.fillWidth: true; label: qsTr("On sale from"); placeholder: qsTr("now"); onEdited: root.dirty = true }
                }
                OfferRow {
                    id: purchaseRow
                    stub: "∞"
                    stubColor: Theme.dark ? "#5E86B8" : "#7FA4D4"
                    name: qsTr("Purchase")
                    line: qsTr("Theirs to watch whenever they like")
                    onOnChanged: purchaseRow.on = on
                    StudioField { id: purchasePrice; Layout.preferredWidth: Theme.dp(110); Layout.fillWidth: false; label: qsTr("Price"); onEdited: root.dirty = true }
                    StudioField { id: purchaseFrom; Layout.fillWidth: true; label: qsTr("On sale from"); placeholder: qsTr("now"); onEdited: root.dirty = true }
                }
                OfferRow {
                    id: tipsRow
                    stub: qsTr("TIP")
                    stubColor: Theme.sections.music.candy
                    name: qsTr("Tips")
                    line: qsTr("Added to any ticket, or on their own when the film is free")
                    onOnChanged: tipsRow.on = on
                    StudioField { id: tipsMinimum; Layout.preferredWidth: Theme.dp(110); Layout.fillWidth: false; label: qsTr("Smallest"); onEdited: root.dirty = true }
                    StudioField { id: tipsSuggested; Layout.fillWidth: true; label: qsTr("Suggested"); placeholder: "2 · 5 · 10"; onEdited: root.dirty = true }
                }
                OfferRow {
                    id: freeRow
                    stub: "▶"
                    stubColor: Theme.sections.explore.candy
                    name: qsTr("Free to watch")
                    line: qsTr("Anyone plays it; tips, if they are on, still come")
                    onOnChanged: freeRow.on = on
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: root.wide ? Theme.dp(420) : -1
                Layout.maximumWidth: root.wide ? Theme.dp(420) : Number.POSITIVE_INFINITY
                Layout.alignment: Qt.AlignTop
                spacing: Theme.dp(14)
                StudioCard {
                    Layout.fillWidth: true
                    id: leaveCard
                    ink: true
                    title: qsTr("What a ticket leaves you")
                    readonly property var sold: root.stats ? root.stats.money.filter(m => m.kind !== "tip" && m.count > 0) : []
                    Repeater {
                        model: leaveCard.sold
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                text: ({ premiere: qsTr("A premiere ticket, on average"), rental: qsTr("A rental, on average"), purchase: qsTr("A purchase, on average") })[modelData.kind]
                                font.pixelSize: Theme.dp(14)
                                color: "#CFCCD6"
                            }
                            Label { text: root.money(Math.round(modelData.earnings / modelData.count)); font.weight: Font.Bold; font.pixelSize: Theme.dp(15); color: "#F2B65A" }
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        text: leaveCard.sold.length > 0 ? qsTr("What your payment platform paid you, after the buyer’s VAT and its fees. Aris takes nothing.")
                                                     : qsTr("Once it sells: what reaches you of each ticket, after the buyer’s VAT and your payment platform’s fees. Aris takes nothing.")
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(13)
                        color: "#B9B5C2"
                    }
                }
                StudioCard {
                    Layout.fillWidth: true
                    title: qsTr("Where it is not sold")
                    Label { Layout.fillWidth: true; text: qsTr("Countries where you hold no rights (two letters each). A purchase from there is refunded."); wrapMode: Text.Wrap; font.pixelSize: Theme.dp(13); color: Theme.inkSoft }
                    StudioField { id: excluded; Layout.fillWidth: true; label: qsTr("Countries"); placeholder: "FR, DE"; onEdited: root.dirty = true }
                }
                StudioCard {
                    Layout.fillWidth: true
                    title: qsTr("Press screeners")
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("A link that plays the film for two weeks, without paying. It is copied when it is made.")
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(13)
                        color: Theme.inkSoft
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(10)
                        StudioField { id: screenerLabel; Layout.fillWidth: true; label: qsTr("For"); placeholder: qsTr("Who it is for") }
                        PillButton {
                            Layout.alignment: Qt.AlignBottom
                            enabled: !Studio.demo
                            opacity: enabled ? 1 : 0.5
                            text: qsTr("New link")
                            onClicked: {
                                root.newLink = ""
                                root.screenerRequest = Studio.send("POST", "/studio/films/" + encodeURIComponent(root.filmId) + "/screeners",
                                                                   { label: screenerLabel.text.trim(), days: 14 })
                                screenerLabel.text = ""
                            }
                        }
                    }
                    Label {
                        visible: Studio.demo
                        Layout.fillWidth: true
                        text: qsTr("The example makes no links.")
                        font.pixelSize: Theme.dp(13)
                        color: Theme.inkSoft
                    }
                    Label {
                        visible: root.newLink.length > 0
                        Layout.fillWidth: true
                        text: qsTr("Copied. Send it to them: it opens in Aris.")
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.DemiBold
                        color: root.pal.deep
                    }
                    Repeater {
                        model: root.sales ? root.sales.screeners : []
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.dp(8)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Label { text: modelData.label || modelData.code; font.pixelSize: Theme.dp(14); font.weight: Font.Bold; color: Theme.ink }
                                Label { text: qsTr("Until %1").arg(new Date(modelData.until).toLocaleDateString(Qt.locale(Language.current), "d MMM")); font.pixelSize: Theme.dp(12); color: Theme.inkSoft }
                            }
                            Item { Layout.fillWidth: true }
                            PillButton {
                                implicitHeight: Theme.dp(30)
                                text: qsTr("Take away")
                                onClicked: root.screenerRequest = Studio.send("DELETE", "/studio/films/" + encodeURIComponent(root.filmId) + "/screeners/" + modelData.code)
                            }
                        }
                    }
                }
                StudioCard {
                    id: stopCard
                    Layout.fillWidth: true
                    readonly property bool stopped: root.sales ? !!(root.sales.sales || {}).stopped : false
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(12)
                        Label {
                            Layout.fillWidth: true
                            text: stopCard.stopped ? qsTr("It is not on sale. Buyers keep what they paid for.") : qsTr("Buyers keep what they paid for.")
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.dp(13)
                            color: Theme.inkSoft
                        }
                        PillButton {
                            text: stopCard.stopped ? qsTr("Sell it again") : qsTr("Stop selling")
                            onClicked: root.save({ stopped: !stopCard.stopped })
                        }
                    }
                }
            }
        }
        // ---- what changed, saved ----
        SoftRect {
            visible: root.tab === "sales" && !!root.sales
            Layout.fillWidth: true
            implicitHeight: Theme.dp(62)
            radius: Theme.dp(16)
            color: Theme.alpha(root.pal.soft, Theme.dark ? 1 : 0.9)
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.dp(18)
                anchors.rightMargin: Theme.dp(12)
                spacing: Theme.dp(12)
                IconLabel { text: Icons.info; font.pixelSize: Theme.dp(16); color: root.pal.deep }
                Label {
                    Layout.fillWidth: true
                    text: root.dirty ? qsTr("Saving changes your add-on and your prices at once.") : qsTr("Everything as your add-on has it.")
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(14)
                    color: Theme.inkSoft
                }
                LoadingDots { visible: root.saving; running: visible; color: root.pal.deep }
                PillButton { enabled: root.dirty; opacity: enabled ? 1 : 0.5; text: qsTr("Discard"); onClicked: { root.fill(); root.dirty = false } }
                PillButton { enabled: root.dirty && !root.saving; opacity: enabled ? 1 : 0.5; accent: true; text: qsTr("Save"); onClicked: root.save() }
            }
        }
    }
}
