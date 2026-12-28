// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the top of a page — the section's card (its soft note color, the
// guilloche print, a window cut into it showing what the page is about) with
// the section's tile riding on it and the round "+" beside the tile
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window
import VISIV.Core

Item {
    id: root

    property string section: "home"
    property string eyebrow: ""
    property string title
    property string subtitle: ""
    property real titleSize: Theme.dp(40)
    property real cardHeight: Theme.dp(176)
    // "oval", "round", "lens", "wide", "row" (three rounds) or "none"
    property string windowKind: "round"
    property var art: []                 // image urls for the windows
    property real artPan: -1             // where their crop sits (ArtFill.panY)
    property string ringText: ""         // micro print around a round window
    property bool showPlus: true
    property string plusDescription: ""
    property string plusGlyph: Icons.add
    // more ways in, out of the "+" while resting on it, and buttons beside it
    // ([{ glyph, magnet, description, action }])
    property var plusMore: []
    property var plusSide: []
    property bool subtitleLink: false
    signal plusClicked()
    signal subtitleClicked()
    // under the subtitle (chips, buttons…)
    default property alias extra: body.data
    // at the bottom left of the card
    property alias footer: footerRow.data
    // at the right of the card, in place of a window (Home's ticket, when nothing is new)
    property alias aside: asideRow.data
    // that, under the words instead (the valley has the card's right)
    property bool asideInWords: false
    // smaller print: a lower card (Home)
    property bool compact: false
    // in place of its words, something of its own over the whole card (Home's
    // poster), as tall as cardHeight
    property bool textless: false
    // the valley's ground alone, with nothing drawn on it
    property bool plain: false
    // (with textless: no card nor tile either, only what is put on its stage)
    property bool bare: false
    property alias words: body
    property alias stage: stageItem.data
    // another note than the section's (an add-on's tab of Video)
    property var tint: null
    property string tileLogo: ""
    // the section's tile smaller, cut out of the card (a card with a picture
    // across it: Home's poster)
    property bool tileCutout: false
    readonly property real tileRight: tileCutout ? Theme.dp(22) + Theme.dp(62) : Theme.dp(16) + Theme.dp(88)
    // the hole cut out of the card around it, in the card's coordinates (a
    // card with a picture across it cuts it from its picture too)
    readonly property rect tileHole: tileCutout && tabs.length === 0
                                     ? Qt.rect(sectionTile.x - Theme.dp(6), sectionTile.y - card.y - Theme.dp(6),
                                               sectionTile.width + Theme.dp(12), sectionTile.height + Theme.dp(12))
                                     : Qt.rect(0, 0, 0, 0)
    // tabs instead of the section's tile: [{ key, title, tint, glyph, logo }];
    // the one shown (`currentTab`) rides big on the card
    property var tabs: []
    property string currentTab: ""
    signal tabClicked(string key)
    signal tabMenu(string key, Item tile, real x, real y)

    readonly property var sec: tint || Theme.section(section)
    readonly property real s: Theme.scale
    readonly property var artColors: Theme.sober ? (Theme.dark ? ["#1E1F22", "#B8BEC8", "#3A3E46"] : ["#2B2E34", "#D5D9DF", "#56606E"]) : (({
        home: ["#33295A", "#FFD7A1", "#3A2F5E"], music: ["#2E2350", "#E9B872", "#8C6FD6"],
        video: ["#1C2340", "#F2CF73", "#2D3A5E"], explore: ["#CFE9DF", "#F2CF73", "#2F7E66"],
        lists: ["#1E2A44", "#F2CF73", "#E5745B"], settings: ["#2A3550", "#BCC7D9", "#5C6B8A"]
    })[section] || ["#2E2350", "#E9B872", "#8C6FD6"])

    implicitHeight: bare ? Theme.dp(22) + cardHeight + Theme.dp(24) : Theme.dp(24) + Theme.dp(56) + fullHeight + Theme.dp(30)

    // the windows of the card, from its width and its declared height: the
    // face's shape and the places of the artwork below it (centered on that
    // height; `windows` below fits them to the card as it is)
    // the valley in place of the print and its windows
    readonly property bool valley: !textless
    readonly property string place: Theme.valleyPlace(section, appWindow ? appWindow.page : "")
    readonly property color face: valley && !Theme.sober ? Theme.valleySky(place) : sec.card
    readonly property var natural: {
        const W = card.width, H = root.cardHeight, k = s
        const box = (cx, cy, hw, hh) => ({ x: cx - hw - 2, y: cy - hh - 2, w: 2 * hw + 4, h: 2 * hh + 4 })
        const lensOf = (cx, cy, hw, hh) => {
            if (hh >= hw) {
                const R = (hh * hh + hw * hw) / (2 * hw), d = R - hw
                return { a: Qt.vector4d(cx - d, cy, cx + d, cy), b: Qt.vector4d(R, 0, 0, 0) }
            }
            const R = (hw * hw + hh * hh) / (2 * hh), d = R - hh
            return { a: Qt.vector4d(cx, cy - d, cx, cy + d), b: Qt.vector4d(R, 0, 0, 0) }
        }
        switch (valley || bare ? "none" : windowKind) {
        case "oval": {
            const ry = H / 2 - 28 * k, rx = ry * 1.74, cx = W - rx - 60 * k
            return { shape: "ellipse", a: Qt.vector4d(cx, H / 2, rx, ry), b: Qt.vector4d(0, 0, 0, 0),
                     boxes: [box(cx, H / 2, rx, ry)], left: cx - rx - 24 * k }
        }
        case "round": {
            const r = H / 2 - 24 * k, cx = W - 150 * k
            return { shape: "circles", a: Qt.vector4d(cx, H / 2, 0, 0), b: Qt.vector4d(0, 0, r, 1),
                     boxes: [box(cx, H / 2, r, r)], left: cx - r - 40 * k, r: r, cx: cx }
        }
        case "lens": {
            const hw = 52 * k, hh = H / 2 - 10 * k, cx = W - 130 * k
            const l = lensOf(cx, H / 2, hw, hh)
            return { shape: "lens", a: l.a, b: l.b, boxes: [box(cx, H / 2, hw, hh)], left: cx - hw - 40 * k }
        }
        case "wide": {
            const hw = 150 * k, hh = Math.min(60 * k, H / 2 - 20 * k), cx = W - 160 * k
            const l = lensOf(cx, H / 2, hw, hh)
            return { shape: "lens", a: l.a, b: l.b, boxes: [box(cx, H / 2, hw, hh)], left: cx - hw - 30 * k }
        }
        case "row": {
            const r = Math.min(H / 2 - 40 * k, 74 * k), step = 2 * r + 4 * k
            const c3 = W - r - 56 * k, c2 = c3 - step, c1 = c2 - step
            return { shape: "circles", a: Qt.vector4d(c1, H / 2, c2, H / 2), b: Qt.vector4d(c3, H / 2, r, 3),
                     boxes: [box(c1, H / 2, r, r), box(c2, H / 2, r, r), box(c3, H / 2, r, r)], left: c1 - r - 30 * k }
        }
        default:
            return { shape: "none", a: Qt.vector4d(0, 0, 0, 0), b: Qt.vector4d(0, 0, 0, 0), boxes: [], left: valley ? Math.max(W * 0.46, W - 640 * k) : W - 32 * k }
        }
    }

    // (the valley: where its drawings begin, from the width alone — what decides
    // how the words are laid out cannot ask for the height they give)
    readonly property real wordsEnd: Math.max(root.width * 0.46, root.width - 640 * s)

    // the windows as drawn: when the card is too narrow for its text beside
    // them they get smaller (about the card's right edge), and when even that
    // does not leave room, the card has none
    readonly property real textRoom: Theme.dp(250)
    readonly property var windows: {
        const w = natural, W = card.width, H0 = root.cardHeight, cy = card.height / 2
        const zero = Qt.vector4d(0, 0, 0, 0)
        if (w.shape === "none")
            return w
        const need = W - w.left
        const avail = W - Theme.dp(32) - textRoom
        const f = need <= avail ? 1 : avail / need
        if (f < 0.45)
            return { shape: "none", a: zero, b: zero, boxes: [], left: W - Theme.dp(32) }
        const X = (x) => W - (W - x) * f
        const Y = (y) => cy + (y - H0 / 2) * f
        let a = w.a, b = w.b
        if (w.shape === "ellipse")
            a = Qt.vector4d(X(a.x), Y(a.y), a.z * f, a.w * f)
        else if (w.shape === "lens") {
            a = Qt.vector4d(X(a.x), Y(a.y), X(a.z), Y(a.w))
            b = Qt.vector4d(b.x * f, 0, 0, 0)
        } else {
            a = Qt.vector4d(X(a.x), Y(a.y), X(a.z), Y(a.w))
            b = Qt.vector4d(X(b.x), Y(b.y), b.z * f, b.w)
        }
        return {
            shape: w.shape, a: a, b: b,
            boxes: w.boxes.map(o => ({ x: X(o.x), y: Y(o.y), w: o.w * f, h: o.h * f })),
            left: X(w.left),
            r: w.r !== undefined ? w.r * f : undefined,
            cx: w.cx !== undefined ? X(w.cx) : undefined
        }
    }
    // the card grows when its text needs more (chips wrapping in a narrow card)
    // (the sober one has nothing drawn on it: only as tall as its words)
    readonly property real fullHeight: textless ? cardHeight : Math.max(Theme.sober ? 0 : cardHeight, column.y + column.implicitHeight + (asideInWords ? Theme.dp(10) + asideRow.height : 0)
                                                + (footerRow.children.length > 0 ? Theme.dp(8) + footerRow.height + Theme.dp(22) : Theme.dp(30)))

    Item {
        id: card
        y: root.bare ? Theme.dp(22) : Theme.dp(24) + Theme.dp(56)
        width: root.width
        height: root.fullHeight
        clip: !root.bare      // the artwork stays inside the card

        // what the windows show
        Repeater {
            model: root.windows.boxes
            delegate: ArtFill {
                required property var modelData
                required property int index
                x: modelData.x
                y: modelData.y
                width: modelData.w
                height: modelData.h
                source: root.art.length > index ? root.art[index] : (root.art.length > 0 && root.windowKind !== "row" ? root.art[0] : "")
                panY: root.artPan
                base: root.artColors[0]
                light: root.artColors[1]
                low: root.artColors[2]
            }
        }

        Loader {
            anchors.fill: parent
            active: root.valley
            sourceComponent: Valley {
                place: root.place
                plain: root.plain
                words: column.x + Math.max(Math.min(column.width, Math.max(titleLabel.implicitWidth, subtitleLabel.visible ? subtitleLabel.implicitWidth : 0)),
                                           body.children.length > 0 ? body.implicitWidth : 0, root.asideInWords ? asideRow.width : 0)
            }
        }
        Face {
            visible: !root.valley && !root.bare
            anchors.fill: parent
            color: root.sec.card
            printColor: root.sec.deep
            Behavior on color { ColorAnimation { duration: 320; easing.type: Easing.OutQuad } }
            Behavior on printColor { ColorAnimation { duration: 320; easing.type: Easing.OutQuad } }
            cornerRadius: Theme.dp(28)
            guilloche: "card"
            windowShape: root.windows.shape
            windowA: root.windows.a
            windowB: root.windows.b
            frames: root.ringText.length > 0 ? 1 : 2
            // (the tile cut out of it: a hole around it)
            layer.enabled: root.tileHole.width > 0
            layer.effect: CutoutEffect {
                radius: Theme.dp(28)
                hole: root.tileHole
                holeRadius: root.tileHole.width * 0.3
            }
        }

        MicroRing {
            visible: root.windowKind === "round" && root.windows.shape !== "none" && root.ringText.length > 0
            text: root.ringText.toUpperCase()
            // (set once for the window's own size and scaled with it: laid
            // out again at every size, its letters jumped while resizing)
            radius: (root.natural.r || 0) + Theme.dp(16)
            scale: (root.windows.r || 0) / Math.max(1, root.natural.r || 1)
            x: (root.windows.cx || 0) - radius
            y: card.height / 2 - radius
            color: Theme.alpha(root.sec.deep, 0.6)
        }

        Item {
            id: stageItem
            visible: root.textless
            anchors.fill: parent
        }
        ColumnLayout {
            id: column
            visible: !root.textless
            x: Theme.dp(32)
            y: Theme.dp(46)
            width: Math.max(Theme.dp(200), Math.min(root.windows.left,
                            asideRow.children.length > 0 && !root.asideInWords ? card.width - asideRow.width - Theme.dp(52) : card.width) - x)
            spacing: root.compact ? Theme.dp(3) : Theme.dp(6)

            Label {
                visible: root.eyebrow.length > 0
                Layout.fillWidth: true
                text: root.eyebrow
                color: root.sec.deep
                font.pixelSize: root.compact ? Theme.dp(13.5) : Theme.dp(15)
                font.weight: root.compact ? Font.Bold : Font.Normal
                elide: Text.ElideRight
            }
            Label {
                id: titleLabel
                Layout.fillWidth: true
                text: root.title
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: root.titleSize
                font.letterSpacing: -0.025 * root.titleSize
                color: Theme.ink
                // a long name gets smaller before it is cut
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Math.round(root.titleSize * 0.5)
                elide: Text.ElideRight
                Accessible.role: Accessible.Heading
                Accessible.name: text
                // another tab: its name comes in
                onTextChanged: titleIn.restart()
                transform: Translate { id: titleShift }
                ParallelAnimation {
                    id: titleIn
                    NumberAnimation { target: titleShift; property: "x"; from: Theme.dp(-14); to: 0; duration: 360; easing.type: Easing.OutCubic }
                    NumberAnimation { target: titleLabel; property: "opacity"; from: 0; to: 1; duration: 260 }
                }
            }
            Label {
                id: subtitleLabel
                visible: root.subtitle.length > 0
                Layout.fillWidth: true
                text: root.subtitle
                // (at Halloween the hills are as dark as the letters: with an edge of the sky)
                color: onDusk ? "#2E1B36" : root.sec.deep
                readonly property bool onDusk: root.valley && Theme.festive === "halloween" && !Theme.dark
                style: onDusk ? Text.Outline : Text.Normal
                styleColor: "#F3B064"
                font.pixelSize: root.compact ? Theme.dp(13.5) : Theme.dp(15)
                // (beside the valley's things, never over them)
                wrapMode: root.valley ? Text.Wrap : Text.NoWrap
                maximumLineCount: root.valley ? 2 : 1
                elide: Text.ElideRight
                font.weight: root.subtitleLink ? Font.DemiBold : Font.Normal
                MouseArea {
                    anchors.fill: parent
                    enabled: root.subtitleLink
                    cursorShape: root.subtitleLink ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.subtitleClicked()
                }
            }
            ColumnLayout {
                id: body
                Layout.fillWidth: true
                Layout.topMargin: children.length > 0 ? Theme.dp(6) : 0
                spacing: Theme.dp(10)
            }
        }

        Row {
            id: asideRow
            x: root.asideInWords ? column.x : parent.width - width - Theme.dp(20)
            y: root.asideInWords ? column.y + column.height + Theme.dp(10) : (parent.height - height) / 2
            spacing: Theme.dp(26)
        }

        Row {
            id: footerRow
            x: Theme.dp(32)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.dp(22)
            spacing: Theme.dp(10)
        }
    }

    // the holiday's sticker on the card's corner (the spider, the bauble,
    // the egg hang from its edge)
    FestiveSticker {
        readonly property bool hanging: name === Theme.festiveSet.hang
        name: Theme.festiveSet.cards[root.section] || Theme.festiveSet.hero
        size: hanging ? Theme.dp(100) : Theme.dp(84)
        tilt: ({ home: -10, music: 8, video: -6, lists: 12, settings: -8 })[root.section] || 0
        // (with something at the card's right, on its left corner instead)
        readonly property real corner: asideRow.children.length > 0 && asideRow.visibleChildren.length > 0 ? asideRow.x - size * 0.55
                                       : card.width - size * (hanging ? 2.6 : 0.78)
        // (the bookmarks on the card's edge reaching it: past the last of them, never
        // over one's name; no room left there, not shown)
        readonly property real marksEnd: subFlick.visible ? subFlick.x + subFlick.width + Theme.dp(6) : 0
        x: Math.max(corner, marksEnd)
        // (the holiday is in the valley itself)
        visible: Theme.festiveOn && !root.valley && !root.bare && x <= card.width - size * 0.6
        y: card.y - size * (hanging ? 0.8 : 0.38)
        z: 2
    }

    SectionTile {
        id: sectionTile
        visible: root.tabs.length === 0 && !root.bare
        cutout: root.tileCutout
        size: root.tileCutout ? Theme.dp(62) : Theme.dp(88)
        // (cut out: over the card's corner, as far in as the ticket's edge)
        x: root.tileCutout ? Theme.dp(22) : Theme.dp(16)
        y: root.tileCutout ? card.y - size + Theme.dp(20) : Theme.dp(24)
        section: root.section
        tint: root.tint
        logo: root.tileLogo
    }
    // or the tabs: the shown one big, the others small beside it
    Row {
        id: tabRow
        visible: root.tabs.length > 0
        x: Theme.dp(16)
        y: Theme.dp(24)
        height: Theme.dp(88)
        spacing: Theme.dp(14)
        Repeater {
            model: root.tabs
            delegate: Item {
                required property var modelData
                width: tile.width
                height: tabRow.height
                TabTile {
                    id: tile
                    anchors.verticalCenter: parent.verticalCenter
                    tint: parent.modelData.tint
                    glyph: parent.modelData.glyph || parent.modelData.tint.glyph || Icons.topbar_discover
                    logo: parent.modelData.logo || ""
                    text: parent.modelData.title
                    active: parent.modelData.key === root.currentTab
                    onClicked: if (!active) root.tabClicked(parent.modelData.key)
                    onMenuRequested: (x, y) => root.tabMenu(parent.modelData.key, tile, x, y)
                }
            }
        }
    }
    // the rail folded: the section's pages as bookmarks on the card's top
    // edge, beside the tile (the one shown the tallest)
    readonly property var appWindow: Window.window
    // (with tabs on the card, those of this page: the others as bookmarks)
    readonly property var subPages: {
        if (!appWindow || appWindow.railCompact !== true)
            return []
        const all = (appWindow.sectionSubPages || {})[root.section] || []
        if (root.tabs.length === 0)
            return all.length > 1 ? all : []
        const kind = String(appWindow.page || "").split("|")[0]
        return all.filter(e => String(e.page).split("|")[0] !== kind)
    }
    // (a few more bookmarks than fit at their ease: closer together first)
    FontMetrics {
        id: markMetrics
        font.pixelSize: Theme.dp(13.5)
        font.weight: Font.ExtraBold
    }
    readonly property real markPad: {
        let names = 0
        for (const e of subPages)
            names += markMetrics.advanceWidth(e.title)
        const at = root.tabs.length > 0 ? tabRow.x + tabRow.width + Theme.dp(16) : root.tileRight + Theme.dp(16)
        const room = root.width - at - Theme.dp(8)
        return names + subPages.length * Theme.dp(28) + Math.max(0, subPages.length - 1) * Theme.dp(6) > room ? Theme.dp(16) : Theme.dp(28)
    }
    // (more bookmarks than fit, the settings' in a narrow window: the row
    // slides under the card's edge, the one shown kept in view)
    Flickable {
        id: subFlick
        visible: root.subPages.length > 0 && !root.bare
        x: root.tabs.length > 0 ? tabRow.x + tabRow.width + Theme.dp(16) : root.tileRight + Theme.dp(16)
        y: card.y - height
        height: Theme.dp(40)
        width: Math.min(subRow.width, Math.max(Theme.dp(80), root.width - x - Theme.dp(8)))
        contentWidth: subRow.width
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentWidth > width
        clip: interactive
        function reveal(item) {
            if (!interactive)
                return
            const left = item.x - Theme.dp(24), right = item.x + item.width + Theme.dp(24)
            if (left < contentX)
                contentX = Math.max(0, left)
            else if (right > contentX + width)
                contentX = Math.min(contentWidth - width, right - width)
        }
        onInteractiveChanged: if (!interactive) contentX = 0
        Behavior on contentX { enabled: !subFlick.moving; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    Row {
        id: subRow
        height: parent.height
        spacing: Theme.dp(6)
        Repeater {
            model: root.subPages
            delegate: T.AbstractButton {
                id: mark
                required property var modelData
                readonly property bool current: root.appWindow.isSubCurrent(modelData)
                onCurrentChanged: if (current) subFlick.reveal(mark)
                Component.onCompleted: if (current) Qt.callLater(subFlick.reveal, mark)
                anchors.bottom: parent.bottom
                implicitWidth: markLabel.implicitWidth + root.markPad
                implicitHeight: current ? Theme.dp(38) : hovered ? Theme.dp(34) : Theme.dp(30)
                Behavior on implicitHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.title
                Accessible.selected: current
                onClicked: if (!current) root.appWindow.navigateRoot(modelData.page)
                // (its foot goes on under the card)
                background: Item {
                    clip: true
                    SoftRect {
                        width: parent.width
                        height: parent.height + Theme.dp(14)
                        radius: Theme.dp(12)
                        antialiasing: true
                        // (the one shown of the card's own color, going on into
                        // it; the others a shade darker, behind)
                        color: mark.current ? root.face
                               : Theme.mix(root.valley ? root.sec.fill : root.sec.card, Theme.dark ? "#000000" : Theme.ink, root.valley ? (mark.hovered ? 0 : 0.04) : mark.hovered ? 0.1 : 0.18)
                        Behavior on color { ColorAnimation { duration: 160 } }
                        border.width: mark.visualFocus ? Theme.dp(2) : 0
                        border.color: root.sec.deep
                    }
                }
                contentItem: Item {
                    Label {
                        id: markLabel
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: Theme.dp(1)
                        text: mark.modelData.title
                        font.pixelSize: Theme.dp(13.5)
                        font.weight: mark.current ? Font.ExtraBold : Font.Bold
                        color: root.valley && !mark.current && !Theme.sober ? root.sec.onFill : root.sec.deep
                        opacity: mark.current || mark.hovered ? 1 : 0.75
                    }
                }
            }
        }
    }
    }

    PlusGroup {
        visible: root.showPlus
        x: subFlick.visible ? subFlick.x + subFlick.width + Theme.dp(14)
           : root.tabs.length > 0 ? tabRow.x + tabRow.width + Theme.dp(16) : root.tileRight + Theme.dp(16)
        y: Theme.dp(24) + Theme.dp(21)
        description: root.plusDescription
        glyph: root.plusGlyph
        more: root.plusMore
        side: root.plusSide
        onClicked: root.plusClicked()
    }
}
