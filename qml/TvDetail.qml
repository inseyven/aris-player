// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: a film's or a series' page: its picture across the screen,
// big buttons to play it, and the episodes a row per season (LB / RB)
import QtQuick
import VISIV.Core

Item {
    id: root
    // { type, id, addonUrl, name, poster, background } (an add-on's) or { show } (yours)
    property var spec: ({})
    signal toRail()
    signal options(string title, string subtitle, var list, string picture)
    // its links, to choose one (add-ons' films and episodes)
    signal sourcesFor(var item)
    readonly property bool local: !!spec.show

    // ---- an add-on's ----
    property var meta: ({})
    property bool loading: false
    property int request: -1
    property int progressRevision: 0
    Connections {
        target: Addons
        function onMetaReady(r, m, err) {
            if (r !== root.request)
                return
            root.loading = false
            root.meta = m
            root.pickSeason()
        }
        function onProgressChanged() { root.progressRevision++ }
    }
    Connections {
        target: Library
        function onHistoryChanged() { root.progressRevision++ }
    }
    Component.onCompleted: load()
    onSpecChanged: load()
    function load() {
        row = 0
        button = 0
        meta = ({})
        if (!local) {
            loading = true
            meta = { name: spec.name || "", poster: spec.poster || "", background: spec.background || "" }
            request = Addons.meta(spec.type, spec.id, spec.addonUrl)
        } else {
            pickSeason()
        }
    }

    // ---- yours ----
    readonly property var show: local ? Library.show(spec.show) : ({})
    readonly property var details: local ? Details.of("series", spec.show, 0, []) : ({})

    // ---- both: seasons, episodes, the next one ----
    readonly property var videos: {
        progressRevision
        if (local) {
            const out = []
            for (const s of (show.seasons || []))
                for (const e of s.episodes)
                    out.push({ local: true, url: e.url, season: e.season || s.season, episode: e.episode, title: e.title,
                               watched: Library.isWatched(e.url), p: Library.progress(e.url) })
            return out
        }
        return (meta.videos || []).map(v => {
            const p = Addons.progressOf(v.id)
            // (still to come: its day has not arrived)
            const day = v.released ? String(v.released).slice(0, 10) : ""
            return Object.assign({}, v, { watched: !!p.watched, p: p, upcoming: day.length === 10 && day > root.today })
        })
    }
    readonly property bool isSeries: local || (spec.type === "series") || videos.length > 1
    readonly property string today: Qt.formatDate(new Date(), "yyyy-MM-dd")
    function dayName(d) { const t = new Date(String(d).slice(0, 10) + "T12:00:00"); return isNaN(t.getTime()) ? String(d).slice(0, 10) : t.toLocaleDateString(Qt.locale(), "d MMM yyyy") }
    readonly property var seasons: {
        const s = []
        for (const v of videos)
            if (s.indexOf(v.season) < 0)
                s.push(v.season)
        // (the specials last)
        return s.sort((a, b) => (a === 0) - (b === 0) || a - b)
    }
    property int season: 1
    function pickSeason() {
        const n = nextVideo()
        season = n ? n.season : (seasons.length > 0 ? seasons[0] : 1)
    }
    readonly property var seasonVideos: videos.filter(v => v.season === season)
    function nextVideo() {
        const all = videos
        if (!local) {
            const left = Addons.continueWatching.find(c => c.metaId === spec.id)
            if (left) {
                const v = all.find(x => x.id === left.videoId)
                if (v) return v
            }
            return all.find(v => !v.watched && !v.upcoming) || all.find(v => !v.upcoming) || all[0] || null
        }
        let last = -1
        for (let i = 0; i < all.length; ++i)
            if (all[i].watched) last = i
        return all[last + 1] || all[0] || null
    }
    readonly property var nextUp: { progressRevision; return isSeries ? nextVideo() : null }

    readonly property string title: local ? spec.show : (meta.name || spec.name || "")
    readonly property string picture: local ? ((details && details.background) || (details && details.poster) || "")
                                            : (meta.background || meta.poster || spec.background || spec.poster || "")
    readonly property string facts: local ? qsTr("%n seasons", "", (show.seasons || []).length)
                                          : [meta.year || meta.releaseInfo, (meta.genres || []).slice(0, 3).join(" · "), meta.runtime].filter(x => x).join(" · ")
    readonly property string about: local ? ((details && details.overview) || "") : (meta.description || "")

    function itemFor(v) {
        const base = { type: spec.type, id: spec.id, name: meta.name || spec.name || "", poster: meta.poster || "",
                       background: meta.background || "", addonUrl: spec.addonUrl }
        if (!v)
            return Object.assign(base, { videoId: videos.length === 1 ? videos[0].id : spec.id, title: base.name })
        const line = qsTr("S%1 · E%2").arg(v.season).arg(v.episode)
        return Object.assign(base, { videoId: v.id, season: v.season, episode: v.episode, episodeTitle: v.title || "",
                                     title: base.name + " · " + line + (v.title ? " · " + v.title : "") })
    }
    function play(v) {
        if (local) {
            const all = videos
            const i = v ? all.indexOf(v) : 0
            Player.openAt(all.map(x => x.url), Math.max(0, i))
        } else {
            Addons.playBest(itemFor(isSeries ? v : null))
        }
    }
    function setWatched(v, on) {
        if (local) Library.setWatched(v.url, on)
        else Addons.setWatched(itemFor(v), on)
        progressRevision++
    }

    // ---- the focus: 0 the buttons, 1 the episodes ----
    property int row: 0
    property int button: 0
    readonly property var buttons: {
        const n = nextUp
        const playText = !isSeries ? ((videos[0] && videos[0].p && videos[0].p.progress > 0.02) ? qsTr("Continue") : qsTr("Play"))
                       : n ? qsTr("Play S%1 · E%2").arg(n.season).arg(n.episode) : qsTr("Play")
        // (its options are on Y, as the legend says: not a second button)
        // (its links and its options beside it, each with its button)
        return [{ t: playText, a: "play", g: "accept" }].concat(local ? [] : [{ t: qsTr("Links"), a: "sources", g: "" }], [{ t: qsTr("Options"), a: "options", g: "options" }])
    }
    function showOptions() {
        root.options(root.title, root.facts, [
            { label: qsTr("Play"), run: () => root.play(root.nextUp) }
        ].concat(local ? [] : [{ label: qsTr("Sources…"), run: () => root.sourcesFor(root.itemFor(isSeries ? root.nextUp : null)) }]).concat(isSeries ? [] : [{ label: (videos[0] && videos[0].watched) ? qsTr("Mark as unwatched") : qsTr("Mark as watched"),
                                    run: () => root.setWatched(videos[0] || null, !(videos[0] && videos[0].watched)) }]), root.picture)
    }
    function episodeOptions(v) {
        const label = qsTr("S%1 · E%2").arg(v.season).arg(v.episode) + (v.title ? " · " + v.title : "")
        root.options(root.title, label, [
            { label: qsTr("Play"), run: () => root.play(v) }
        ].concat(local || v.upcoming ? [] : [{ label: qsTr("Sources…"), run: () => root.sourcesFor(root.itemFor(v)) }]).concat([
            { label: v.watched ? qsTr("Mark as unwatched") : qsTr("Mark as watched"), run: () => root.setWatched(v, !v.watched) }
        ]), v.thumbnail || root.picture)
    }
    // B: back to the top first (false: there already)
    function toTop() {
        if (row === 0 && button === 0)
            return false
        row = 0
        button = 0
        return true
    }
    readonly property bool atTop: row === 0
    function handle(action) {
        if (action === "prev" || action === "next") {
            const i = seasons.indexOf(season) + (action === "prev" ? -1 : 1)
            if (i >= 0 && i < seasons.length) season = seasons[i]
            return true
        }
        if (action === "up") { row = 0; return true }
        if (action === "down") { if (isSeries && seasonVideos.length > 0) row = 1; return true }
        if (row === 0) {
            if (action === "left") { if (button > 0) button--; else root.toRail(); return true }
            if (action === "right") { button = Math.min(buttons.length - 1, button + 1); return true }
            if (action === "accept" && buttons[button] && buttons[button].a === "sources") { root.sourcesFor(root.itemFor(isSeries ? root.nextUp : null)); return true }
            if (action === "accept" && buttons[button] && buttons[button].a === "options") { showOptions(); return true }
            if (action === "accept" || action === "play") { play(nextUp); return true }
            if (action === "options") { showOptions(); return true }
            return false
        }
        if (action === "left") { if (!episodes.move(-1)) root.toRail(); return true }
        if (action === "right") { episodes.move(1); return true }
        const v = episodes.current ? episodes.current.v : null
        if (!v)
            return false
        if (action === "accept" || action === "play") { if (!v.upcoming) play(v); return true }
        if (action === "options") { episodeOptions(v); return true }
        return false
    }
    onSeasonChanged: episodes.keep = Math.max(0, seasonVideos.indexOf(nextUp))

    // ---- what it shows ----
    Rectangle { anchors.fill: parent; color: "#141020" }
    TvBackdrop {
        id: backdrop
        anchors.fill: parent
        readonly property string wide: local ? (details && details.background) || "" : root.meta.background || root.spec.background || ""
        readonly property string tall: local ? (details && details.poster) || "" : root.meta.poster || root.spec.poster || ""
        soft: wide === ""
        source: wide || tall
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(0.08, 0.06, 0.125, 0.96) }
            GradientStop { position: 0.4; color: Qt.rgba(0.08, 0.06, 0.125, 0.8) }
            GradientStop { position: 0.72; color: Qt.rgba(0.08, 0.06, 0.125, 0) }
        }
    }

    // (its foot in hills of cut paper, where the episodes stand)
    Item {
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: TvStyle.px(root.isSeries ? 420 : 150)
        Image {
            visible: !Theme.sober
            width: parent.width
            height: TvStyle.px(150)
            source: !Theme.sober && width > 0 ? "image://valley/ridge-" + String(Theme.mix(TvStyle.sheet, "#5A4C8C", 0.28)).slice(-6) + "-" + String(TvStyle.sheet).slice(-6) + "-53" : ""
            sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
        }
        Rectangle {
            visible: Theme.sober
            y: -TvStyle.px(200)
            width: parent.width
            height: TvStyle.px(350)
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.alpha(TvStyle.sheet, 0) }
                GradientStop { position: 1; color: TvStyle.sheet }
            }
        }
        Rectangle { y: TvStyle.px(149); width: parent.width; height: parent.height - y; color: TvStyle.sheet }
    }
    // (only a poster: it, as a photograph)
    Item {
        visible: backdrop.soft && tallArt.status === Image.Ready
        x: root.width * 0.64
        y: TvStyle.px(150)
        width: TvStyle.px(340)
        height: TvStyle.px(498)
        rotation: Theme.tilt(1.8)
        Shade { target: tallPaper; cornerRadius: tallPaper.radius; strength: 0.5; spread: TvStyle.px(30); offsetY: TvStyle.px(16) }
        SoftRect { id: tallPaper; anchors.fill: parent; radius: TvStyle.px(22); color: TvStyle.photo; antialiasing: true }
        RoundedImage { id: tallArt; anchors.fill: parent; anchors.margins: TvStyle.px(12); radius: TvStyle.px(14); source: backdrop.soft ? backdrop.tall : ""; inset: 1; fillMode: Image.PreserveAspectCrop }
        TvTape { place: 1; x: (parent.width - width) / 2 }
    }

    // the words and the episodes scroll together: the focused part in view
    Flickable {
        id: flick
        anchors.fill: parent
        interactive: false
        clip: false
        contentHeight: Math.max(height, (episodesBlock.visible ? episodesBlock.y + episodesBlock.height : info.y + info.height) + TvStyle.px(80))
        NumberAnimation on contentY { id: glide; running: false; duration: 300; easing.type: Easing.OutCubic }
        // (down at the episodes the words draw in: the title smaller, on
        // one line, the rest folded away, so nothing is cut at the top)
        Column {
            id: info
            x: TvStyle.px(80)
            y: Math.max(TvStyle.px(130), root.height - TvStyle.px(root.isSeries && root.seasonVideos.length > 0 ? 438 : 180) - height)
            width: Math.min(root.width * 0.55, TvStyle.px(920))
            spacing: TvStyle.px(14)
            Image {
                id: lettering
                visible: status === Image.Ready
                width: TvStyle.px(620)
                height: TvStyle.px(200)
                source: root.meta.logo || ""
                sourceSize: Qt.size(1240, 0)
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: Image.AlignLeft
                verticalAlignment: Image.AlignBottom
                asynchronous: true
                mipmap: true
            }
            Text {
                visible: !lettering.visible
                width: parent.width
                text: root.title
                color: "#F3EDFA"
                font.family: Theme.displayFamily
                font.letterSpacing: -TvStyle.px(2)
                font.pixelSize: TvStyle.px(root.title.length < 16 ? 100 : root.isSeries ? 74 : root.title.length < 24 ? 96 : 72)
                Behavior on font.pixelSize { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                font.weight: Font.ExtraBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                lineHeight: 0.95
            }
            Row {
                spacing: TvStyle.px(14)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, info.width - TvStyle.px(110))
                    elide: Text.ElideRight
                    text: root.loading && !root.facts ? qsTr("Loading…") : root.facts
                    color: "#F7F2FD"
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(25)
                    font.weight: Font.DemiBold
                }
                TvTag { anchors.verticalCenter: parent.verticalCenter; star: true; text: String(root.meta.rating || "") }
            }
            Text {
                visible: text.length > 0
                width: parent.width
                text: root.about
                color: "#D6CCE6"
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(26)
                lineHeight: 1.35
                wrapMode: Text.Wrap
                maximumLineCount: root.isSeries ? 2 : 3
                elide: Text.ElideRight
                Behavior on opacity { NumberAnimation { duration: 200 } }
                Behavior on height { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            }
            Text {
                visible: text.length > 0
                width: parent.width
                elide: Text.ElideRight
                text: (root.meta.cast || []).length > 0 ? qsTr("With %1").arg(root.meta.cast.slice(0, 4).join(", ")) : ""
                color: "#C9BFDD"
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(22)
                font.weight: Font.DemiBold
            }
            Row {
                Behavior on opacity { NumberAnimation { duration: 200 } }
                Behavior on height { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                topPadding: TvStyle.px(16)
                spacing: TvStyle.px(22)
                Repeater {
                    model: root.buttons
                    delegate: TvButton {
                        required property var modelData
                        required property int index
                        text: modelData.t
                        primary: index === 0
                        glyph: modelData.g
                        onPicture: true
                        focused: root.row === 0 && root.button === index
                        onClicked: { root.row = 0; root.button = index; root.handle("accept") }
                        onPointed: { root.row = 0; root.button = index }
                    }
                }
            }
        }

        // the episodes
        Item {
            id: episodesBlock
            visible: root.isSeries && root.seasonVideos.length > 0
            x: TvStyle.px(80)
            // (under the words, however long they are; at least near the bottom)
            y: root.height - TvStyle.px(372)
            width: root.width - x
            height: TvStyle.px(290)
            Row {
                id: seasonLine
                spacing: TvStyle.px(18)
                TvGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.seasons.length > 1
                    action: "prev"; filled: false; ink: "#D6CCE6"
                }
                Repeater {
                    model: root.seasons
                    delegate: Text {
                        required property var modelData
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: TvStyle.px(18)
                        rightPadding: leftPadding
                        SoftRect { z: -1; visible: true; anchors.centerIn: parent; width: parent.width; height: TvStyle.px(46); radius: TvStyle.px(18); color: parent.modelData === root.season ? "#F3EDFA" : Qt.rgba(1, 1, 1, 0.1) }
                        text: modelData === 0 ? qsTr("Specials") : qsTr("Season %1").arg(modelData)
                        color: modelData === root.season ? ("#241D36") : "#D6CCE6"
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(23)
                        font.weight: modelData === root.season ? Font.ExtraBold : Font.DemiBold
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.season = modelData }
                    }
                }
                TvGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.seasons.length > 1
                    action: "next"; filled: false; ink: "#D6CCE6"
                }
            }
            TvRow {
                id: episodes
                x: -TvStyle.px(26)
                y: seasonLine.height - TvStyle.px(42)
                width: parent.width - x
                focused: root.row === 1
                shape: "wide"
                items: root.seasonVideos.map(v => ({
                    v: v,
                    title: v.episode + " · " + (v.title || qsTr("Episode %1").arg(v.episode)),
                    sub: v.upcoming ? qsTr("Out on %1").arg(root.dayName(v.released))
                         : v.watched ? qsTr("Seen") : (v.p && v.p.progress > 0.02 ? qsTr("Halfway") : (v.released ? root.dayName(v.released) : "")),
                    upcoming: !!v.upcoming,
                    soon: v.upcoming ? qsTr("Not out yet") : "",
                    progress: v.watched ? 1 : ((v.p && v.p.progress) || 0),
                    picture: v.local ? Theme.thumbnail(v.url) : (v.thumbnail || "")
                }))
                onActivated: (item) => { if (!item.upcoming) root.play(item.v) }
                onPointed: root.row = 1
            }
        }
    }
    function follow() {
        const y = root.row === 0 || 0
        glide.to = y
        glide.restart()
    }
    onRowChanged: { follow(); followLater.restart() }
    // (again once the words have drawn in)
    Timer { id: followLater; interval: 290; onTriggered: root.follow() }
}
