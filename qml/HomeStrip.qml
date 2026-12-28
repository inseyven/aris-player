// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The sober style: the top of Home as an accordion — what to go on with and
// what these days bring, side by side in one strip. The one looked at opens,
// with its name, how far it was seen and play; the rest stay as slices.
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: strip
    // the page (HomePage) and its rows (they know how to open and play)
    property var page
    property var base
    property var mediaMenu
    signal goingMenu(var entry, Item from, real x, real y)

    readonly property bool online: page.online
    readonly property color accent: Theme.dark ? "#F2CF73" : "#E9B93F"
    readonly property color accentInk: "#2A1D02"

    // ---- what is in it ----
    HomeTicketFacts { id: ticket; page: strip.page }
    readonly property var going: {
        const out = []
        const h = page.hero
        if (h)
            out.push({ group: 0, key: page.goingKey(h), g: h, hero: true, title: ticket.title, line: ticket.line, wide: [ticket.picture].concat(ticket.spares),
                       tall: tallOf(h).concat([ticket.picture], ticket.spares), progress: ticket.progress, plays: true, remove: h.k !== "video" && h.k !== "next" })
        for (const g of page.goingShown) {
            const p = base.photoOf(g)
            out.push({ group: 0, key: page.goingKey(g), g: g, title: p.title, line: p.line, wide: [p.image].concat(p.spares), tall: tallOf(g).concat([p.image], p.spares),
                       progress: p.progress, plays: p.plays, chip: g.fresh ? qsTr("New") : "", hot: !!g.fresh, remove: p.remove.length > 0 })
        }
        return out
    }
    function tallOf(g) { const d = g.d; return [d.poster, d.item && d.item.poster].filter(p => !!p) }
    function dayOf(ms) {
        const a = new Date(); a.setHours(0, 0, 0, 0)
        const b = new Date(ms); b.setHours(0, 0, 0, 0)
        const n = Math.round((b - a) / 86400000)
        const name = n === 0 ? qsTr("Today") : n === -1 ? qsTr("Yesterday") : n === 1 ? qsTr("Tomorrow") : Qt.locale().dayName(b.getDay(), Locale.ShortFormat).replace(".", "")
        return name.charAt(0).toUpperCase() + name.slice(1)
    }
    // the followed series' next episodes, a week ahead at the most, and then
    // what came out this week on the add-ons; of yours: what is new in your folders
    readonly property var coming: {
        const out = [], had = {}
        if (!online) {
            for (const v of page.newVideos) {
                const show = v.kind === "show", d = show ? Details.of("series", v.show, v.year || 0, v.seasonList || []) : Details.of("movie", v.title, v.year || 0)
                out.push({ group: 1, key: "v|" + (show ? v.show : v.url), title: show ? v.show : v.title, line: show ? (v.seasons === 1 ? qsTr("1 season") : qsTr("%1 seasons").arg(v.seasons)) : v.year > 0 ? String(v.year) : "",
                           wide: [d && d.background, Theme.thumbnail(v.url)], tall: [d && d.poster, Theme.thumbnail(v.url)], progress: -1, plays: !show, url: v.url,
                           page: show ? "show|" + v.show : "film|" + v.url })
            }
            return out
        }
        const today = new Date(); today.setHours(0, 0, 0, 0)
        const from = today.getTime(), last = from + 8 * 86400000
        for (const s of Addons.seriesUpdates) {
            const e = s.next && s.next.fresh ? s.next : s.upcoming
            const at = e ? page.dateMs(e.released) : 0
            const k = page.seriesKey(s)
            if (!(at >= from && at < last) || had[k] || Addons.nsfwHidden.indexOf(s.addonUrl) >= 0)
                continue
            had[k] = true
            out.push({ group: 1, key: "e|" + s.metaId, at: at, title: s.name, line: qsTr("S%1 · E%2").arg(e.season).arg(e.episode) + (e.title ? " · " + e.title : ""),
                       wide: [e.thumbnail, s.background, s.poster], tall: [s.poster, e.thumbnail, s.background], progress: -1, chip: dayOf(at),
                       hot: at < from + 86400000, later: at >= from + 86400000, plays: e === s.next && at < from + 86400000, s: s, e: e,
                       page: "addon|series|" + s.metaId + "|" + s.addonUrl })
        }
        out.sort((a, b) => a.at - b.at)
        for (const m of Notices.newThisWeek) {
            const k = page.nameKey(m.name)
            if (out.length >= 14 || had[k] || Settings.discoverHidden.indexOf(m.addonUrl) >= 0 || Addons.nsfwHidden.indexOf(m.addonUrl) >= 0)
                continue
            had[k] = true
            const at = page.dateMs(m.released)
            out.push({ group: 1, key: "m|" + m.type + "|" + m.id, title: m.name, line: [m.type === "series" ? qsTr("Series") : m.type === "movie" ? qsTr("Film") : "", m.year, (m.genres || [])[0]].filter(t => t).join(" · "),
                       wide: [m.background, m.poster], tall: [m.poster, m.background], progress: -1, chip: at ? dayOf(at) : qsTr("New"), hot: at >= from,
                       plays: false, page: "addon|" + m.type + "|" + m.id + "|" + m.addonUrl })
        }
        return out
    }

    // ---- how it is shared out ----
    readonly property real tall: Theme.dp(156)
    readonly property real gap: Theme.dp(8)
    readonly property real between: going.length > 0 && coming.length > 0 ? Theme.dp(22) : 0
    readonly property real least: Math.min(Theme.dp(420), width * 0.52)
    readonly property int fits: Math.max(2, 1 + Math.floor((width - least - between) / (Theme.dp(72) + gap)))
    readonly property int comingCount: Math.min(coming.length, Math.max(fits - going.length, Math.min(Math.ceil(fits / 2), 7)))
    readonly property var items: going.slice(0, fits - comingCount).concat(coming.slice(0, comingCount))
    readonly property int firstComing: Math.min(going.length, fits - comingCount)
    // (few of them: the slices grow, the open one takes the rest, up to a point)
    readonly property real slice: Math.max(Theme.dp(72), Math.min(Theme.dp(112), (width - between - Theme.dp(560) - (items.length - 1) * gap) / Math.max(1, items.length - 1)))
    readonly property real wide: Math.min(Theme.dp(720), width - between - (items.length - 1) * (slice + gap))
    property string openKey: ""
    readonly property int open: Math.max(0, items.findIndex(i => i.key === openKey))
    function xOf(i) { return i * (slice + gap) + (i > open ? wide - slice : 0) + (i >= firstComing ? between : 0) }
    readonly property bool any: items.length > 0
    implicitHeight: any ? Theme.dp(28) + tall + Theme.dp(28) : 0

    // (back to the first a moment after it is left)
    HoverHandler { id: over; onHoveredChanged: if (!hovered) rest.restart(); else rest.stop() }
    Timer { id: rest; interval: 900; onTriggered: strip.openKey = "" }

    function act(it) {
        if (it.hero) page.openHero()
        else if (it.g) base.openPhoto(it.g)
        else page.navigateTo(it.page)
    }
    function play(it) {
        if (it.hero) page.playHero()
        else if (it.g) base.playPhoto(it.g)
        else if (it.e) page.playEpisode(it.s, it.e)
        else Player.openUrl(it.url)
    }

    component Name: Label {
        font.pixelSize: Theme.dp(14.5)
        font.weight: Font.Bold
        color: Theme.ink
        Accessible.role: Accessible.Heading
        Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    }
    Name { visible: strip.firstComing > 0; text: qsTr("Continue watching") }
    Name {
        visible: strip.comingCount > 0
        x: strip.xOf(strip.firstComing)
        text: strip.online ? qsTr("This week") : qsTr("New in Your Folders")
    }

    Repeater {
        model: strip.items
        delegate: T.AbstractButton {
            id: one
            required property var modelData
            required property int index
            readonly property bool opened: index === strip.open
            x: strip.xOf(index)
            y: Theme.dp(28)
            width: opened ? strip.wide : strip.slice
            height: strip.tall
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: [modelData.chip, modelData.title, modelData.line].filter(t => t).join(". ")
            Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
            // (looked at, not crossed)
            onHoveredChanged: hovered ? look.restart() : look.stop()
            onVisualFocusChanged: if (visualFocus) strip.openKey = modelData.key
            Timer { id: look; interval: 90; onTriggered: strip.openKey = one.modelData.key }
            onClicked: opened ? strip.act(modelData) : strip.openKey = modelData.key
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onClicked: (m) => {
                    const g = one.modelData.g
                    if (g && g.k === "series") strip.goingMenu(g.d, one, m.x, m.y)
                    else if (g && g.k === "next") strip.mediaMenu.show(one, m.x, m.y, { urls: [g.d.episode.url], path: g.d.episode.path, video: true })
                }
            }
            contentItem: Item {
                SquircleClip {
                    anchors.fill: parent
                    radius: Theme.corner(Theme.dp(one.opened ? 18 : 14))
                    smoothness: Theme.cornerSmoothness
                    Rectangle {
                        anchors.fill: parent
                        color: Theme.dark ? "#26282C" : "#D9DBDF"
                        IconLabel {
                            anchors.centerIn: parent
                            text: Icons.topbar_video
                            font.pixelSize: Theme.dp(24)
                            color: Theme.alpha(Theme.ink, 0.35)
                        }
                    }
                    // (each drawn at the size it ends with: nothing is stretched
                    // nor decoded again while it opens)
                    Image {
                        id: poster
                        property ArtChain chain: ArtChain { pictures: one.modelData.tall; status: poster.status }
                        anchors.centerIn: parent
                        width: Math.max(strip.slice, parent.width)
                        height: Math.max(parent.height, width / 3)
                        fillMode: Image.PreserveAspectCrop
                        source: chain.source
                        sourceSize: Qt.size(0, Math.ceil(Theme.dp(260) * Screen.devicePixelRatio))
                        asynchronous: true
                        mipmap: true
                    }
                    Image {
                        id: scene
                        property ArtChain chain: ArtChain { pictures: scene.wanted ? one.modelData.wide : []; status: scene.status }
                        property bool wanted: false
                        readonly property bool now: one.opened
                        onNowChanged: if (now) wanted = true
                        Component.onCompleted: if (now) wanted = true
                        anchors.centerIn: parent
                        width: strip.wide
                        height: parent.height
                        fillMode: Image.PreserveAspectCrop
                        source: chain.source
                        sourceSize: Qt.size(Math.ceil(strip.wide * Screen.devicePixelRatio), 0)
                        asynchronous: true
                        mipmap: true
                        opacity: one.opened && status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240 } }
                    }
                    // (not out yet: a little further away)
                    Rectangle {
                        anchors.fill: parent
                        color: Theme.dark ? "#121315" : "#FAFAF9"
                        opacity: one.modelData.later && !one.opened ? 0.42 : 0
                        Behavior on opacity { NumberAnimation { duration: 240 } }
                    }
                    Rectangle {
                        anchors.fill: parent
                        opacity: one.opened ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 240 } }
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.rgba(0.05, 0.05, 0.07, 0.88) }
                            GradientStop { position: 0.45; color: Qt.rgba(0.05, 0.05, 0.07, 0.56) }
                            GradientStop { position: 0.85; color: "transparent" }
                        }
                    }
                    Rectangle {
                        visible: !one.opened && one.modelData.progress >= 0
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: Theme.dp(46)
                        gradient: Gradient {
                            GradientStop { position: 0; color: "transparent" }
                            GradientStop { position: 1; color: Qt.rgba(0.04, 0.04, 0.06, 0.72) }
                        }
                    }
                }
                // when
                SoftRect {
                    id: chip
                    visible: !!one.modelData.chip
                    x: one.opened ? parent.width - width - Theme.dp(14) : Theme.dp(7)
                    y: one.opened ? Theme.dp(14) : Theme.dp(7)
                    width: one.opened ? chipSize.width + Theme.dp(18) : Math.min(chipSize.width + Theme.dp(18), strip.slice - Theme.dp(12))
                    height: Theme.dp(24)
                    radius: Theme.dp(9)
                    color: one.modelData.hot ? strip.accent : Qt.rgba(0.07, 0.075, 0.08, 0.82)
                    Label {
                        id: chipText
                        anchors.centerIn: parent
                        width: parent.width - Theme.dp(10)
                        horizontalAlignment: Text.AlignHCenter
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: Theme.dp(9)
                        text: one.modelData.chip || ""
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.Bold
                        color: one.modelData.hot ? strip.accentInk : "#FFFFFF"
                    }
                }
                TextMetrics { id: chipSize; text: one.modelData.chip || ""; font: chipText.font }
                // open: its name and what to do with it (as wide as it will
                // be, so that nothing moves while it opens)
                Item {
                    id: words
                    width: strip.wide
                    height: parent.height
                    opacity: one.opened && one.width > strip.wide * 0.8 ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    Label {
                        id: name
                        x: Theme.dp(22)
                        y: Theme.dp(20)
                        width: parent.width - 2 * x - (chip.visible ? chip.width : 0)
                        text: one.modelData.title
                        elide: Text.ElideRight
                        font.family: Theme.displayFamily
                        font.weight: Font.Bold
                        font.pixelSize: Theme.dp(27)
                        font.letterSpacing: -0.02 * Theme.dp(27)
                        color: "#FFFFFF"
                    }
                    Label {
                        x: name.x
                        y: name.y + name.height + Theme.dp(2)
                        width: parent.width - 2 * x
                        text: one.modelData.line
                        elide: Text.ElideRight
                        font.pixelSize: Theme.dp(14.5)
                        color: Qt.rgba(1, 1, 1, 0.86)
                    }
                    Row {
                        x: name.x
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Theme.dp(18)
                        spacing: Theme.dp(14)
                        T.AbstractButton {
                            id: key
                            width: one.modelData.plays ? Theme.dp(42) : keyText.implicitWidth + Theme.dp(32)
                            height: Theme.dp(42)
                            hoverEnabled: true
                            focusPolicy: words.visible ? Qt.TabFocus : Qt.NoFocus
                            Accessible.name: (one.modelData.plays ? qsTr("Play") : qsTr("Details")) + ": " + one.modelData.title
                            onClicked: one.modelData.plays ? strip.play(one.modelData) : strip.act(one.modelData)
                            scale: pressed ? 0.95 : hovered ? 1.06 : 1
                            Behavior on scale { NumberAnimation { duration: 130 } }
                            background: SoftRect {
                                radius: Theme.dp(14)
                                color: "#F4F4F5"
                                border.width: key.visualFocus ? Theme.dp(2) : 0
                                border.color: strip.accent
                            }
                            contentItem: Item {
                                IconLabel {
                                    visible: one.modelData.plays
                                    anchors.centerIn: parent
                                    text: Icons.play_filled
                                    font.pixelSize: Theme.dp(15)
                                    color: "#121315"
                                }
                                Label {
                                    id: keyText
                                    visible: !one.modelData.plays
                                    anchors.centerIn: parent
                                    text: qsTr("Details")
                                    font.pixelSize: Theme.dp(14)
                                    font.weight: Font.Bold
                                    color: "#121315"
                                }
                            }
                        }
                        Rectangle {
                            visible: one.modelData.progress >= 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: strip.wide - 2 * name.x - key.width - parent.spacing - (away.visible ? away.width + parent.spacing : 0)
                            height: Theme.dp(4)
                            radius: height / 2
                            color: Qt.rgba(1, 1, 1, 0.26)
                            Rectangle {
                                width: parent.width * Math.max(0, Math.min(1, one.modelData.progress))
                                height: parent.height
                                radius: height / 2
                                color: strip.accent
                            }
                        }
                        T.AbstractButton {
                            id: away
                            visible: !!one.modelData.remove && one.hovered
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.dp(30)
                            height: width
                            hoverEnabled: true
                            focusPolicy: Qt.NoFocus
                            Accessible.name: qsTr("Remove from Continue Watching")
                            onClicked: strip.base.removePhoto(one.modelData.g)
                            background: SoftRect { radius: Theme.dp(10); color: Qt.rgba(0, 0, 0, away.hovered ? 0.7 : 0.45) }
                            contentItem: IconLabel {
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: Icons.close
                                font.pixelSize: Theme.dp(12)
                                color: "#FFFFFF"
                            }
                            Tip { visible: away.hovered; text: away.Accessible.name }
                        }
                    }
                }
                // closed: how far it was seen
                Rectangle {
                    visible: !one.opened && one.modelData.progress >= 0
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.dp(10) }
                    height: Theme.dp(4)
                    radius: height / 2
                    color: Qt.rgba(1, 1, 1, 0.3)
                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(1, one.modelData.progress))
                        height: parent.height
                        radius: height / 2
                        color: strip.accent
                    }
                }
                SoftRect {
                    anchors.fill: parent
                    visible: one.visualFocus
                    radius: Theme.dp(one.opened ? 18 : 14)
                    color: "transparent"
                    border.width: Theme.dp(2)
                    border.color: Theme.ink
                }
                // its name, under it
                Label {
                    y: parent.height + Theme.dp(6)
                    width: strip.slice
                    opacity: one.opened ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    text: one.modelData.title
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(13)
                    font.weight: one.modelData.hot ? Font.DemiBold : Font.Normal
                    color: one.modelData.hot ? Theme.ink : Theme.inkSoft
                }
            }
        }
    }
}
