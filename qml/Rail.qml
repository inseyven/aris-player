// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the rail on the left — the name, search, the sections as tabs (one
// note color each; the open one slides out, its pages listed under it), what
// is playing, Settings
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window
import VISIV.Core

Item {
    id: root

    property string current: "home"      // section
    // the side shown: "player" or "online" (its sections in the rail)
    property string mode: "player"
    // (the side's sections; at the foot, the add-ons and the settings: of neither side)
    readonly property var sectionKeys: Theme.railSections(mode).concat(Theme.footSections)
    property string page: "home"         // the full page (playlist|Name)
    property Window window: null
    // a narrow window: the tabs become their icons (the names in tips, a
    // section's pages in a note from its open tab), search opens over the page
    property bool compact: false
    // folded (the default): the sections as bookmarks peeking out from
    // under the sheet's left edge, the rest as icons above and below them
    property bool folded: false
    // (folded, or narrow for the window: what the rail can fold to)
    signal foldToggled()
    readonly property real column: folded ? Theme.dp(50) : compact ? Theme.dp(60) : Theme.dp(216)

    signal sectionClicked(string section)
    signal navigate(string page)
    signal settingsRequested()
    signal tvRequested()
    signal openPlayer(int tab)
    // the notes for you (beside the rail's note)
    signal openNotes(Item note)
    property bool notesOpen: false

    // how tall the rail must be for all its tabs without scrolling (either
    // side's, whichever has more), the foot's too, and the open tab's shade
    // whole (Main keeps the window at least this tall)
    readonly property real neededHeight: {
        const keys = Math.max(Theme.railSections("player").length, Theme.railSections("online").length) + Theme.footSections.length
        return (height - flick.height) + keys * Theme.dp(40) + (keys - 1) * Theme.dp(6)
               + Theme.dp(18) + Theme.dp(12) + Theme.dp(16)
    }

    implicitWidth: folded ? Theme.dp(76) : compact ? Theme.dp(92) : Theme.sidebarWidth
    Accessible.name: qsTr("Sections")

    // the pages of each section, under its tab
    readonly property var subPages: ({
        // (Discover, below Home, and the calendar have their tabs on the online side)
        home: [{ title: qsTr("Overview"), page: "home" }, { title: qsTr("Recents"), page: "recents" }],
        music: [{ title: qsTr("Albums"), page: "albums" }, { title: qsTr("Artists"), page: "artists" },
                { title: qsTr("Songs"), page: "songs" }, { title: qsTr("Genres"), page: "genres" }],
        // (your files alone: an add-on's catalogs are in Discover, online)
        video: [{ title: qsTr("Movies & Shows"), page: "movies" }, { title: qsTr("Clips"), page: "clips" },
                { title: qsTr("Downloads"), page: "downloads", downloads: true }],
        read: [{ title: qsTr("Shelf"), page: "read" }].concat(
                  Addons.readingSources.map(s => ({ title: s.name, page: "rsource|" + s.url })),
                  [{ title: qsTr("Files & Downloads"), page: "rfiles" }]),
        explore: [{ title: qsTr("Overview"), page: "explore" },
                  { title: qsTr("Local Network"), page: "network" },
                  { title: qsTr("Folders"), page: "folders" }, { title: qsTr("Streams"), page: "streams" }],
        lists: root.playlistPages,
        studio: [{ title: qsTr("Overview"), page: "studio" }, { title: qsTr("Your add-on"), page: "ssetup" }],
        // the settings' categories (SettingsPage: "settings|<n>", in its order)
        settings: [qsTr("General"), qsTr("Appearance"), qsTr("Playback"), qsTr("Audio"), qsTr("Video"), qsTr("Subtitles"),
                   qsTr("Library"), qsTr("Network & Streaming"), qsTr("Read"), qsTr("Shortcuts"), qsTr("Advanced")]
                  .map((t, i) => ({ title: t, page: "settings|" + i }))
    })
    readonly property var playlistPages: {
        Library.playlistRevision
        return [{ title: qsTr("All Playlists"), page: "playlists" }].concat(
                    Library.playlists().map(p => ({ title: p.name, page: "playlist|" + p.name })))
    }
    // the sub page shown as current ("album|…" is under Albums)
    // Home scrolled down to Discover (or back up from it): which of the two
    property bool homeAtDiscover: false
    function subCurrent(entry) {
        const kind = root.page.split("|")[0]
        if ((root.page === "home" || root.page === "discover") && entry.page === "home")
            return !root.homeAtDiscover
        const parents = { album: "albums", artist: "artists", genre: "genres", show: "movies", film: "movies", addon: "discover", sfilm: "studio", rwork: "read", aset: "addons" }
        if (entry.page === root.page)
            return true
        if (kind === "vaddon")
            return entry.page === "movies|" + root.page.split("|").slice(3).join("|")
        // (a page inside an add-on's own tab)
        if (kind === "apage")
            return entry.page === "movies|" + root.page.split("|")[1]
        // (one of Discover's rows in full)
        if (kind === "discover")
            return entry.page === "discover"
        return parents[kind] !== undefined && parents[kind] === entry.page
    }

    // macOS in a window: the traffic lights sit at the top left, the mark
    // beside them on their line
    readonly property bool macLights: Platform.mac && root.window && root.window.lightsMiddle > 0
    Row {
        id: macBrand
        visible: root.macLights
        // (the mark alone, a little apart from the lights)
        x: (root.window ? root.window.lightsEnd : 70) + 26
        y: (root.window && root.window.lightsMiddle > 0 ? root.window.lightsMiddle : 26) - height / 2
        z: 2
        ArisMark {
            anchors.verticalCenter: parent.verticalCenter
            size: 24
        }
    }
    // (where it ends: the toolbar's back button starts after it)
    readonly property real macBrandRight: macLights ? macBrand.x + macBrand.width : 0

    DragArea {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: Theme.dp(70)
        window: root.window
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: root.folded ? Theme.dp(14) : root.compact ? Theme.dp(16) : Theme.dp(24)
        // (macOS: below the traffic lights; elsewhere the mark on the band's
        // middle line, beside the search)
        anchors.topMargin: root.macLights ? root.window.lightsMiddle * 2 + 4 : (Theme.toolbarHeight - Theme.dp(34)) / 2
        anchors.bottomMargin: root.compact ? Theme.dp(16) : Theme.dp(18)
        // (short windows: closer together)
        spacing: root.height < Theme.dp(680) ? Theme.dp(10) : Theme.dp(18)

        // the name (macOS, in a window: beside the traffic lights instead)
        Row {
            visible: !root.macLights
            // (folded: over the open tab's glyph)
            Layout.leftMargin: root.folded ? (root.column - Theme.dp(40)) / 2 + Theme.dp(4) : root.compact ? (root.column - Theme.dp(26)) / 2 : Theme.dp(4)
            Layout.preferredHeight: Theme.dp(34)
            spacing: Theme.dp(10)
            ArisMark {
                anchors.verticalCenter: parent.verticalCenter
                // (as tall as the switch and the search beside it)
                size: root.folded ? Theme.dp(40) : Theme.dp(32)
                tile: !root.folded
            }
            Label {
                visible: !root.compact
                anchors.verticalCenter: parent.verticalCenter
                text: "aris"
                font.family: Theme.displayFamily
                font.weight: Font.ExtraBold
                font.pixelSize: Theme.dp(27)
                font.letterSpacing: -0.04 * Theme.dp(27)
                Accessible.ignored: true
            }
            // the holiday: a little bat (a star, a flower) by the name
            FestiveSticker {
                visible: Theme.festiveOn && !root.compact
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -Theme.dp(8)
                name: Theme.festiveSet.name
                size: Theme.dp(44)
                tilt: 10
            }
        }

        // (the two sides' switch is in the band, beside the search)

        // the sections: the first one's top where Home's own tile begins on
        // the sheet (below the sheet's round corner: a bookmark going under
        // it there would show cut)
        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            // (the first tab level with the page's own tile, as elsewhere)
            Layout.topMargin: root.macLights ? Math.max(0, Theme.toolbarHeight + Theme.dp(38) - (root.window.lightsMiddle * 2 + 4))
                                             : Math.max(0, Theme.toolbarHeight + Theme.dp(38) - (Theme.toolbarHeight + Theme.dp(34)) / 2 - parent.spacing)
            contentHeight: tabs.implicitHeight + Theme.dp(12)
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height
            clip: interactive

            // the tabs get a little lower when they would not all fit
            readonly property real subsHeight: root.compact ? 0 : (root.subPages[root.current] || []).length * Theme.dp(30) + Theme.dp(10)
            readonly property real tabGap: (height - subsHeight - 4 * Theme.dp(8)) / root.sectionKeys.length < Theme.dp(48)
                                           ? Theme.dp(6) : Theme.dp(8)
            readonly property real tabHeight: Math.max(Theme.dp(40), Math.min(Theme.dp(52),
                                                       (height - subsHeight - Theme.dp(30)
                                                        - (root.sectionKeys.length - 1) * tabGap) / root.sectionKeys.length))

            // the room between the side's tabs and the foot's
            readonly property real footGap: Math.max(Theme.dp(18), height - Theme.dp(12) - subsHeight
                                                     - root.sectionKeys.length * tabHeight - (root.sectionKeys.length - 1) * tabGap)

            // the holiday: a ghost (a snowman, a bunny) in the rail's free room
            FestiveSticker {
                visible: Theme.festiveOn && !root.compact && flick.height - tabs.implicitHeight > size + Theme.dp(40)
                name: Theme.festiveSet.float
                size: Theme.dp(70)
                tilt: 8
                x: flick.width - size - Theme.dp(6)
                y: flick.height - size - Theme.dp(10)
            }
            Column {
                id: tabs
                width: flick.width
                spacing: flick.tabGap
                Repeater {
                    model: root.sectionKeys
                    delegate: Column {
                        id: entry
                        required property string modelData
                        // (Home and Discover are one page: whichever part of it is in view)
                        readonly property bool open: modelData === "discover" ? root.current === "home" && root.homeAtDiscover
                                                     : modelData === "home" ? root.current === "home" && !(root.homeAtDiscover && root.mode === "online")
                                                     : root.current === modelData
                        readonly property var sec: Theme.section(modelData)
                        width: tabs.width
                        spacing: 0
                        // (the foot's tabs: as far down as the rail goes)
                        topPadding: modelData === Theme.footSections[0] ? flick.footGap : 0

                        T.AbstractButton {
                            id: tab
                            // (a bookmark: out from under the sheet, the open one
                            // the furthest, its right edge hidden under it)
                            width: root.folded ? flick.width - x + Theme.dp(24) : root.column
                            height: flick.tabHeight
                            hoverEnabled: true
                            focusPolicy: Qt.TabFocus
                            x: root.folded ? (entry.open ? 0 : hovered ? Theme.dp(6) : Theme.dp(12))
                               : entry.open ? (root.compact ? Theme.dp(8) : Theme.dp(12)) : (hovered ? Theme.dp(4) : 0)
                            Behavior on x { NumberAnimation { duration: 500; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
                            Accessible.role: Accessible.PageTab
                            Accessible.name: entry.sec.title
                            Accessible.selected: entry.open
                            // (its pages are the bookmarks over the sheet: a click opens
                            // the section where it was, a double click its first page —
                            // the open tab again goes there too)
                            onClicked: root.sectionClicked(entry.modelData)
                            onDoubleClicked: root.navigate((root.subPages[entry.modelData] || [{ page: entry.modelData }])[0].page)
                            Tip { text: entry.sec.title; visible: root.compact && tab.hovered; delay: 400
                                  x: tab.width + Theme.dp(8); y: (tab.height - implicitHeight) / 2 }

                            // every tab its pastel; the open one lifted, printed and
                            // (a little askew) set down at an angle
                            rotation: entry.open && !root.folded ? Theme.tilt(-1.2) : 0
                            Behavior on rotation { NumberAnimation { duration: 500; easing.type: Easing.OutBack } }
                            // (folded: cut where the sheet begins, the bookmark
                            // going on under it; its shadow whole on the left)
                            Item {
                                id: bookClip
                                readonly property real room: Theme.dp(30)
                                x: -room
                                y: -room
                                width: (root.folded ? flick.width - tab.x : tab.width) + (root.folded ? 1 : 2) * room
                                height: tab.height + 2 * room
                                clip: root.folded
                                Shade {
                                    target: tabFace
                                    cornerRadius: tabFace.cornerRadius
                                    color: entry.sec.deep
                                    strength: entry.open ? 0.3 : 0
                                    Behavior on strength { NumberAnimation { duration: 350 } }
                                    spread: Theme.dp(14)
                                    offsetY: Theme.dp(9)
                                }
                                Face {
                                    id: tabFace
                                    x: bookClip.room
                                    y: bookClip.room
                                    width: tab.width
                                    height: tab.height
                                    tilted: tab.rotation !== 0
                                    color: entry.open || tab.hovered ? entry.sec.fill : Theme.mix(entry.sec.fill, Theme.dark ? Theme.ground : "#FFFFFF", 0.1)
                                    Behavior on color { ColorAnimation { duration: 350 } }
                                    printColor: entry.sec.onFill
                                    cornerRadius: Theme.dp(18)
                                    guilloche: "tab"
                                    guillocheStrength: entry.open ? 1 : 0
                                    grainAmount: entry.open ? Theme.paperGrain : 0
                                    Behavior on guillocheStrength { NumberAnimation { duration: 350 } }
                                }
                                // (sewn along its edge)
                                Image {
                                    visible: !Theme.sober && root.folded
                                    x: tabFace.x + Theme.dp(5)
                                    y: tabFace.y + Theme.dp(5)
                                    width: Math.max(1, flick.width - tab.x - Theme.dp(5))
                                    height: tabFace.height - Theme.dp(10)
                                    source: !Theme.sober && root.folded ? "image://valley/stitch-" + String(Theme.mix(entry.sec.onFill, entry.sec.fill, 0.38)).slice(-6)
                                                      + "-" + Math.round(Theme.dp(20) * Screen.devicePixelRatio) + "-" + Math.round(Theme.dp(17) * Screen.devicePixelRatio) : ""
                                    sourceSize: Qt.size(Math.round(width * Screen.devicePixelRatio), Math.round(height * Screen.devicePixelRatio))
                                    Accessible.ignored: true
                                }
                                SoftRect {
                                    anchors.fill: tabFace
                                    radius: Theme.dp(18)
                                    color: "transparent"
                                    border.width: tab.visualFocus ? Theme.dp(2) : 0
                                    border.color: entry.sec.onFill
                                }
                            }
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                x: root.folded ? (flick.width - tab.x - Theme.dp(20)) / 2 - Theme.dp(2)
                                   : root.compact ? (tab.width - Theme.dp(20)) / 2 : Theme.dp(16)
                                spacing: Theme.dp(12)
                                SectionGlyph {
                                    anchors.verticalCenter: parent.verticalCenter
                                    section: entry.modelData
                                    size: Theme.dp(20)
                                    color: entry.sec.onFill
                                    // what is new in Discover (not while it is open)
                                    Rectangle {
                                        visible: entry.modelData === "discover" && !entry.open && Settings.notifyCounts && Notices.discoverNew > 0
                                        x: parent.width - width / 2
                                        y: -height / 3
                                        width: Theme.dp(9)
                                        height: width
                                        radius: width / 2
                                        color: Theme.sections.home.candy
                                        border.width: Theme.dp(1.5)
                                        border.color: entry.sec.fill
                                    }
                                }
                                Label {
                                    visible: !root.compact
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: entry.sec.title
                                    font.pixelSize: Theme.dp(15)
                                    font.weight: entry.open ? Font.ExtraBold : Font.Bold
                                    color: entry.sec.onFill
                                }
                            }
                        }

                        // its pages, when open
                        Column {
                            id: subs
                            width: parent.width
                            clip: true
                            height: entry.open && !root.compact ? implicitHeight : 0
                            Behavior on height { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                            opacity: entry.open && !root.compact ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 260 } }
                            topPadding: Theme.dp(4)
                            bottomPadding: Theme.dp(6)
                            Repeater {
                                model: entry.open && !root.compact ? (root.subPages[entry.modelData] || []) : []
                                delegate: T.AbstractButton {
                                    id: sub
                                    required property var modelData
                                    readonly property bool on: root.subCurrent(modelData)
                                    x: Theme.dp(48)
                                    width: Theme.dp(216) - Theme.dp(36)
                                    height: Theme.dp(30)
                                    hoverEnabled: true
                                    focusPolicy: Qt.TabFocus
                                    Accessible.role: Accessible.Link
                                    Accessible.name: modelData.title
                                    onClicked: root.navigate(modelData.page)
                                    contentItem: Row {
                                        spacing: Theme.dp(8)
                                        // the page shown (an add-on's tab: in its color)
                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Theme.dp(5)
                                            height: width
                                            radius: width / 2
                                            color: sub.modelData.tint ? sub.modelData.tint.deep : Theme.ink
                                            opacity: sub.on ? 1 : 0
                                        }
                                        Label {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Math.min(implicitWidth, sub.width - Theme.dp(13) - (newSticker.visible ? newSticker.width + Theme.dp(8) : 0)
                                                                            - (newDot.visible ? Theme.dp(16) : 0)
                                                                            - (comingTag.visible ? comingTag.width + Theme.dp(8) : 0))
                                            text: sub.modelData.title
                                            font.pixelSize: Theme.dp(14)
                                            font.weight: sub.on ? Font.DemiBold : Font.Normal
                                            font.underline: sub.visualFocus
                                            color: sub.on || sub.hovered ? Theme.ink : Theme.inkSoft
                                        }
                                        // what is new there (not on the page that shows it)
                                        Rectangle {
                                            id: newSticker
                                            readonly property int count: !Settings.notifyCounts || sub.modelData.news !== "all" || sub.on ? 0 : Notices.discoverNew
                                            visible: count > 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: stickerLabel.implicitWidth + Theme.dp(14)
                                            height: Theme.dp(18)
                                            radius: height / 2
                                            color: Theme.sections.video.candy
                                            rotation: Theme.tilt(-3)
                                            Label {
                                                id: stickerLabel
                                                anchors.centerIn: parent
                                                text: qsTr("%1 NEW").arg(newSticker.count)
                                                font.pixelSize: Theme.dp(10.5)
                                                font.weight: Font.ExtraBold
                                                color: Theme.sections.video.onFill
                                            }
                                        }
                                        // Downloads: how many are coming (a slow breath while they come)
                                        Rectangle {
                                            id: comingTag
                                            visible: !!sub.modelData.downloads && Downloads.activeCount > 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: comingRow.implicitWidth + Theme.dp(12)
                                            height: Theme.dp(18)
                                            radius: height / 2
                                            color: Theme.alpha(Theme.sections.video.fill, 0.55)
                                            Row {
                                                id: comingRow
                                                anchors.centerIn: parent
                                                spacing: Theme.dp(3)
                                                IconLabel {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: Icons.ic_fluent_arrow_download_24_regular
                                                    font.pixelSize: Theme.dp(10)
                                                    color: Theme.sections.video.deep
                                                    SequentialAnimation on opacity {
                                                        running: comingTag.visible
                                                        loops: Animation.Infinite
                                                        alwaysRunToEnd: true
                                                        NumberAnimation { to: 0.4; duration: 900; easing.type: Easing.InOutSine }
                                                        NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                                                    }
                                                }
                                                Label {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: Downloads.activeCount
                                                    font.family: Theme.cineFamily
                                                    font.weight: Font.Bold
                                                    font.pixelSize: Theme.dp(11)
                                                    color: Theme.sections.video.deep
                                                }
                                            }
                                        }
                                        Rectangle {
                                            id: newDot
                                            visible: Settings.notifyCounts && !!sub.modelData.news && sub.modelData.news !== "all" && !sub.on
                                                     && (Notices.addonNew[sub.modelData.news] || 0) > 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Theme.dp(8)
                                            height: width
                                            radius: Theme.dp(3)
                                            color: sub.modelData.tint ? sub.modelData.tint.fill : Theme.sections.video.candy
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // (when the tabs scroll: a soft edge where more of them wait)
        Item {
            Layout.preferredHeight: 0
            Layout.fillWidth: true
            Rectangle {
                visible: flick.interactive && flick.contentY < flick.contentHeight - flick.height - 1
                y: -height - parent.parent.spacing
                width: parent.width
                height: Theme.dp(26)
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.alpha(Theme.glassBase, 0) }
                    GradientStop { position: 1; color: Theme.alpha(Theme.glassBase, Theme.glass ? Theme.groundAlpha : 1) }
                }
            }
        }

        // nothing playing: the notes for you, taped to the rail
        TonightNote {
            Layout.preferredWidth: root.column
            Layout.leftMargin: Theme.dp(2)
            visible: !root.compact && count > 0 && root.height > Theme.dp(640)
            open: root.notesOpen
            onOpenNotes: (note) => root.openNotes(note)
        }

        // narrow: TV mode above settings
        // (in the corner, under the tabs: its foot on the sheet's)
        TvEntry {
            visible: root.compact
            boxed: true
            Layout.leftMargin: (root.column - width) / 2
            Layout.topMargin: Theme.dp(2) - parent.spacing
        }
        // open: settings, TV mode, and beside them the way to fold the rail
        RowLayout {
            // (folded: nothing of it; TV mode is the box above, the settings a tab)
            visible: !root.compact
            // (as wide as the rest of the rail: the arrow clear of the sheet)
            Layout.preferredWidth: root.column
            Layout.maximumWidth: Layout.preferredWidth
            spacing: Theme.dp(10)
        T.AbstractButton {
            id: settingsButton
            // (the settings are a tab at the rail's foot now)
            visible: !root.compact
            // (narrow: a square like search's and the +'s, in the middle)
            Layout.fillWidth: !root.compact
            Layout.preferredWidth: root.compact ? Theme.dp(40) : -1
            Layout.leftMargin: root.compact ? (root.column - Theme.dp(40)) / 2 : 0
            Layout.preferredHeight: Theme.dp(40)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: qsTr("Settings")
            onClicked: root.settingsRequested()
            background: SoftRect {
                radius: root.compact ? Theme.dp(12) : Theme.dp(14)
                color: settingsButton.hovered ? Theme.alpha(Theme.sections.settings.fill, 0.45) : "transparent"
                border.width: settingsButton.visualFocus ? Theme.dp(2) : 0
                border.color: Theme.sections.settings.deep
            }
            Tip { text: qsTr("Settings"); visible: root.compact && settingsButton.hovered; delay: 400
                  x: settingsButton.width + Theme.dp(8); y: (settingsButton.height - implicitHeight) / 2 }
            contentItem: Row {
                leftPadding: root.compact ? (settingsButton.width - Theme.dp(20)) / 2 : Theme.dp(16)
                spacing: Theme.dp(12)
                IconLabel {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Icons.settings
                    font.pixelSize: Theme.dp(20)
                    color: Theme.sections.settings.deep
                }
                Label {
                    visible: !root.compact
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Settings")
                    font.pixelSize: Theme.dp(15)
                    font.weight: Font.DemiBold
                    color: Theme.sections.settings.deep
                }
            }
        }

            TvEntry {
                visible: !root.compact
                Layout.alignment: Qt.AlignVCenter
            }
            FoldButton {
                visible: !root.compact
                Layout.alignment: Qt.AlignVCenter
                unfold: false
            }
        }

        // (the rail is always folded now: no way to open it)
        FoldButton {
            visible: false
            Layout.alignment: Qt.AlignLeft
            Layout.leftMargin: (root.column - width) / 2
            unfold: true
        }
    }

    // TV mode, in one click (or ≡ on a controller)
    component TvEntry: T.AbstractButton {
        id: tvEntry
        // (a box like the switch's and the search's)
        property bool boxed: false
        implicitWidth: boxed ? Theme.dp(38) : Theme.dp(40)
        implicitHeight: boxed ? Theme.dp(38) : Theme.dp(40)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: qsTr("TV mode")
        onClicked: root.tvRequested()
        background: SoftRect {
            radius: tvEntry.boxed ? Theme.dp(13) : Theme.dp(12)
            color: tvEntry.hovered ? Theme.alpha(Theme.sections.music.fill, 0.5) : tvEntry.boxed ? Theme.sheetSeen : "transparent"
            border.width: tvEntry.visualFocus ? Theme.dp(2) : tvEntry.boxed ? 1 : 0
            border.color: tvEntry.visualFocus ? Theme.sections.music.deep
                          : Theme.dark ? Theme.glassEdge : Theme.alpha(Theme.ink, 0.07)
        }
        contentItem: IconLabel {
            text: Icons.tv
            font.pixelSize: tvEntry.boxed ? Theme.dp(18) : Theme.dp(20)
            color: tvEntry.boxed && !tvEntry.hovered ? Theme.inkSoft : Theme.sections.music.deep
        }
        Tip {
            text: Gamepad.connected ? qsTr("TV mode (%1 on the controller)").arg(TvStyle.glyph("menu")) : qsTr("TV mode")
            visible: tvEntry.hovered
            delay: 400
            x: tvEntry.width + Theme.dp(8)
            y: (tvEntry.height - implicitHeight) / 2
        }
    }

    component FoldButton: T.AbstractButton {
        id: fold
        property bool unfold: false
        implicitWidth: Theme.dp(28)
        implicitHeight: Theme.dp(28)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: unfold ? qsTr("Open the rail") : qsTr("Fold the rail")
        onClicked: root.foldToggled()
        // (a small sheet of paper on the ground, the arrow in ink: seen on
        // any ground, glass or grid)
        background: Rectangle {
            radius: width / 2
            color: fold.hovered ? Theme.mix(Theme.sheetSeen, Theme.notePaper, Theme.dark ? 0.3 : 0.6) : Theme.sheetSeen
            border.width: fold.visualFocus ? Theme.dp(2) : 1
            border.color: fold.visualFocus ? Theme.ink : Theme.alpha(Theme.ink, 0.14)
        }
        contentItem: IconLabel {
            text: fold.unfold ? Icons.ic_fluent_chevron_right_24 : Icons.ic_fluent_chevron_left_24
            font.pixelSize: Theme.dp(12)
            color: Theme.ink
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        Tip { text: fold.Accessible.name; visible: fold.hovered; delay: 500
              x: fold.unfold ? fold.width + Theme.dp(8) : (fold.width - implicitWidth) / 2
              y: fold.unfold ? (fold.height - implicitHeight) / 2 : -implicitHeight - Theme.dp(8) }
    }
}
