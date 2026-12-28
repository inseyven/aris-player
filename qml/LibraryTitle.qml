// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a library page's top — the section's header card with the page's
// title, its chips and actions, and a window onto what the section holds
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

HeaderCard {
    id: root

    property var chips: []
    property int currentChip: 0
    property bool showScan: true
    property string detail: ""          // counts ("38 albums")
    default property alias actions: actionRow.data
    // the "+" (a page may take it over)
    property var plus: null
    // the card's windows, when the page has its own pictures (an add-on's tab)
    property var pageArt: null
    signal chipClicked(int index)
    // dropdowns before the chips, each naming its choice (Discover: which
    // add-ons, which genre); "" leaves one out
    property var menus: []
    signal menuClicked(int index, Item chip)

    // the page (its featured image): from the page's host
    property string featureKey: {
        let p = parent
        while (p) {
            if (p.arisPage !== undefined)
                return p.arisPage
            p = p.parent
        }
        return ""
    }
    readonly property string featuredImage: Theme.featured(featureKey)

    // the section: from the page's host (Main sets `arisSection` on it)
    section: {
        let p = parent
        while (p) {
            if (p.arisSection !== undefined)
                return p.arisSection
            p = p.parent
        }
        return "home"
    }

    width: parent ? parent.width : implicitWidth
    readonly property bool hasChips: chips.length > 0 || menus.some(m => m.length > 0)
    cardHeight: Theme.dp(176) + (hasChips ? Theme.dp(44) : 0) + (actionRow.children.length > 0 ? actionRow.implicitHeight + Theme.dp(16) : 0)
    subtitle: showScan && Library.scanning
              ? (Library.scanTotal > 0 ? qsTr("Updating the library… %1 of %2").arg(Library.scanDone).arg(Library.scanTotal)
                                       : qsTr("Updating the library…"))
              : detail
    windowKind: ({ home: "oval", music: "round", video: "lens", read: "lens", explore: "wide", lists: "row" })[section] || "round"

    // (Video is your files alone: the add-ons' catalogs are in Discover)
    tabs: []

    readonly property bool musicPlaying: !Player.idle && !Player.hasVideo && Player.hasCover
    art: {
        Library.revision; Library.playlistRevision
        // chosen with a tile's button: first (the others, if the card has more windows, follow)
        if (featuredImage.length > 0 && section !== "lists")
            return [featuredImage]
        if (pageArt)
            return pageArt
        switch (section) {
        case "music": {
            if (musicPlaying)
                return [Player.cover]
            const a = Library.albums()
            return a.length > 0 ? [Theme.thumbnail(a[0].cover)] : []
        }
        case "video": {
            const m = Library.movies().filter(x => x.url)
            const c = m.length > 0 ? m : Library.clips()
            return c.length > 0 ? [Theme.thumbnail(c[0].url)] : []
        }
        case "lists": {
            const all = Library.playlists().filter(p => p.cover).map(p => p.art || Theme.thumbnail(p.cover))
            if (featuredImage.length > 0)
                return [featuredImage].concat(all.filter(u => u !== featuredImage)).slice(0, 3)
            return all.slice(0, 3)
        }
        case "home": {
            const r = Library.recents().filter(e => String(e.url).startsWith("file:"))
            return r.length > 0 ? [Theme.thumbnail(r[0].url)] : []
        }
        default:
            return []
        }
    }
    ringText: section !== "music" ? ""
              : musicPlaying && featuredImage.length === 0 ? [qsTr("Now playing"), Player.title, Player.artist].filter(s => !!s).join(" · ")
                             : "ARIS · " + qsTr("Music") + " · " + title

    plusDescription: section === "lists" ? qsTr("New playlist") : qsTr("Add a folder")
    onPlusClicked: {
        if (typeof root.plus === "function") {
            root.plus()
            return
        }
        const f = Platform.pickFolder(qsTr("Add a folder to Aris"))
        if (f !== "")
            Settings.addFolder(f)
    }

    extra: [
    Flow {
        visible: root.hasChips
        Layout.fillWidth: true
        spacing: Theme.dp(8)
        Repeater {
            model: root.menus
            delegate: T.AbstractButton {
                id: menuChipButton
                required property string modelData
                required property int index
                visible: modelData.length > 0
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                implicitHeight: Theme.dp(32)
                implicitWidth: menuChipRow.implicitWidth + Theme.dp(24)
                Accessible.role: Accessible.ButtonMenu
                Accessible.name: modelData
                background: SoftRect {
                    radius: Theme.pill(height)
                    color: menuChipButton.down ? Theme.alpha(root.sec.deep, 0.16)
                           : menuChipButton.hovered ? Theme.alpha(root.sec.deep, 0.08) : root.valley && !Theme.sober ? Theme.alpha(root.face, 0.72) : "transparent"
                    border.width: menuChipButton.visualFocus ? Theme.dp(2) : Math.max(1, Theme.dp(1.5))
                    border.color: menuChipButton.visualFocus ? Theme.ink : Theme.alpha(root.sec.deep, 0.5)
                }
                contentItem: Item {
                    Row {
                        id: menuChipRow
                        anchors.centerIn: parent
                        spacing: Theme.dp(6)
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            text: menuChipButton.modelData
                            font.pixelSize: Theme.dp(14)
                            font.weight: Font.DemiBold
                            color: root.sec.deep
                        }
                        IconLabel {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Icons.chevron_down
                            font.pixelSize: Theme.dp(12)
                            color: root.sec.deep
                        }
                    }
                }
                onClicked: root.menuClicked(index, menuChipButton)
            }
        }
        Repeater {
            model: root.chips
            delegate: T.AbstractButton {
                id: chip
                required property string modelData
                required property int index
                readonly property bool selected: index === root.currentChip
                text: modelData
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                implicitHeight: Theme.dp(32)
                implicitWidth: chipLabel.implicitWidth + Theme.dp(28)
                Accessible.name: text
                background: SoftRect {
                    radius: Theme.pill(height)
                    color: chip.selected ? root.sec.deep : root.valley && !Theme.sober ? Theme.alpha(root.face, chip.hovered ? 0.95 : 0.72) : (chip.hovered ? Theme.alpha(root.sec.deep, 0.14) : Theme.alpha(root.sec.deep, 0.08))
                    border.width: chip.visualFocus ? Theme.dp(2) : 0
                    border.color: Theme.ink
                }
                contentItem: Label {
                    id: chipLabel
                    text: chip.text
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: Theme.dp(14)
                    font.weight: Font.DemiBold
                    color: chip.selected ? root.sec.card : root.sec.deep
                }
                onClicked: root.chipClicked(index)
            }
        }
    },

    // (one under another: side by side they ran into the card's windows)
    // (beside one another while they fit)
    Grid {
        id: actionRow
        visible: children.length > 0
        spacing: Theme.dp(10)
        readonly property real across: {
            let w = -spacing
            for (const c of children)
                w += c.visible ? c.implicitWidth + spacing : 0
            return w
        }
        columns: across <= root.wordsEnd - Theme.dp(40) ? 9 : 1
    }
    ]
}
