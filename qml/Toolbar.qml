// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the band above the sheet: the search and the way in (a file, a folder, a
// link) where the pages begin, the way back, and at the right the window's
// own buttons
//  [Search…][+] [‹ Albums]               [▦|☰] [⤓]   [–][□][×]
// macOS, in the order its own apps have:
//  ● ● ●  [‹][▷|◍]                  [▦|☰] [⤓]  [Search…][+] [🔔] [Aris]
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window
import VISIV.Core

// (a plain control, not a ToolBar: a ToolBar is a pane, which takes every
// press on it for itself, and the empty strip's double click never reached
// the window: no maximize)
T.Control {
    id: root
    Accessible.role: Accessible.ToolBar

    property Window window: null
    property bool sidebarVisible: true
    // where the back button goes ("" none: the page is a section's own)
    property string backTitle: ""
    property bool showViewMode: false
    // (macOS: room for the traffic lights and the name beside them)
    property real leadingInset: 0

    signal toggleSidebar()
    signal back()
    signal openMenu(Item button)
    signal toggleQueue()

    // where the sheet's pages begin, from the band's left: the search starts there
    property real contentLeft: Theme.dp(40)
    // the "+" (the player's side; online, a link goes in the search)
    property bool showOpen: true
    // the rail's side, and the switch between the two (left of the search)
    property string mode: "player"
    signal modeClicked(string mode)
    // the notes for you (the bell by the window's buttons)
    property bool notesOpen: false
    signal openNotes(Item note)
    signal openFiles()
    signal openFolderToPlay()
    signal openUrl()
    signal openAddonLink(string link, string addonUrl)
    signal openMagnet()
    signal navigate(string page)
    // Enter: every result, on the sheet
    signal searchAll(string query)
    signal searchCleared()

    // ---- the search ----
    readonly property bool searching: searchField.activeFocus
    property alias searchText: searchField.text
    function focusSearch() { searchField.forceActiveFocus(); searchField.selectAll() }
    // Escape: the query goes, the field lets go
    function endSearch() {
        searchField.text = ""
        searchField.focus = false
    }
    // a press anywhere else lets go of the field (the keys go back to the
    // player: Space, arrows…)
    function dismissSearch(scenePoint) {
        if (!searchField.activeFocus)
            return
        const inside = (item) => {
            const p = item.mapFromItem(null, scenePoint.x, scenePoint.y)
            return p.x >= 0 && p.y >= 0 && p.x <= item.width && p.y <= item.height
        }
        if (!inside(searchBox) && !(peek.opened && inside(peek)))
            searchField.focus = false
    }

    // (macOS: the title bar's height, the traffic lights centered on it)
    implicitHeight: root.window && root.window.lightsMiddle > 0 ? 2 * root.window.lightsMiddle : Theme.toolbarHeight
    leftPadding: Theme.dp(2)
    rightPadding: Theme.dp(16)

    // ARIS: on the window's frame, above the sheet: no bar of its own
    background: Item {
        DragArea {
            anchors.fill: parent
            window: root.window
        }
    }

    contentItem: RowLayout {
        id: band
        spacing: Theme.dp(8)
        // (macOS: the same things in another order, that of its layout)
        Component.onCompleted: {
            if (!Platform.mac)
                return
            for (const item of [room, macBack, sides, gap, updateButton, viewMode, moreButton, downloadsButton, searchBox, plus, notesBell, macMark]) {
                item.parent = null
                item.parent = band
            }
        }

        // (up to where the pages begin; macOS: past the traffic lights)
        Item {
            id: room
            Layout.preferredWidth: Math.max(root.leadingInset, root.contentLeft - root.leftPadding - Theme.dp(8))
        }

        // macOS: the way back, always there and always in its place
        T.AbstractButton {
            id: macBack
            visible: Platform.mac
            enabled: root.backTitle.length > 0
            Layout.preferredWidth: Theme.dp(38)
            Layout.preferredHeight: Theme.dp(38)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: enabled ? qsTr("Back to %1").arg(root.backTitle) : qsTr("Back")
            onClicked: root.back()
            background: SoftRect {
                radius: Theme.dp(13)
                antialiasing: true
                color: macBack.enabled && macBack.hovered ? Theme.mix(Theme.sheetSeen, Theme.notePaper, Theme.dark ? 0.2 : 0.4) : Theme.sheetSeen
                border.width: macBack.visualFocus ? Theme.dp(2) : 1
                border.color: macBack.visualFocus ? Theme.accent : Theme.dark ? Theme.glassEdge : Theme.alpha(Theme.ink, 0.07)
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            contentItem: IconLabel {
                text: Icons.ic_fluent_chevron_left_24
                font.pixelSize: Theme.dp(17)
                color: Theme.ink
                opacity: macBack.enabled ? 1 : 0.32
                Behavior on opacity { NumberAnimation { duration: 160 } }
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            Tip { text: macBack.Accessible.name; visible: macBack.hovered && macBack.enabled; delay: 500; y: macBack.height + Theme.dp(8) }
        }

        // the two sides: the player (your files) and online (Discover, Read,
        // the add-ons) — two buttons as tall as the search, beside it
        SoftRect {
            id: sides
            Layout.preferredWidth: Theme.dp(2 * 32 + 3 * 3)
            Layout.preferredHeight: Theme.dp(38)
            Layout.rightMargin: Theme.dp(2)
            radius: Theme.dp(13)
            antialiasing: true
            color: Theme.sheetSeen
            border.width: 1
            border.color: Theme.dark ? Theme.glassEdge : Theme.alpha(Theme.ink, 0.07)
            Accessible.role: Accessible.Grouping
            Accessible.name: qsTr("Side of the rail")
            Row {
                anchors.centerIn: parent
                spacing: Theme.dp(3)
                Repeater {
                    model: [{ key: "player", title: qsTr("Player"), sec: "video" },
                            { key: "online", title: qsTr("Online"), sec: "discover" }]
                    delegate: T.AbstractButton {
                        id: side
                        required property var modelData
                        readonly property bool on: root.mode === modelData.key
                        readonly property var sec: Theme.section(modelData.sec)
                        width: Theme.dp(32)
                        height: Theme.dp(32)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData.title
                        Accessible.checked: on
                        onClicked: root.modeClicked(modelData.key)
                        Tip { text: side.modelData.title; visible: side.hovered; delay: 400; y: side.height + Theme.dp(10) }
                        background: SoftRect {
                            radius: Theme.dp(10)
                            color: side.on ? side.sec.fill : side.hovered ? Theme.alpha(Theme.ink, 0.08) : "transparent"
                            Behavior on color { ColorAnimation { duration: 180 } }
                            border.width: side.visualFocus ? Theme.dp(2) : 0
                            border.color: side.sec.onFill
                        }
                        contentItem: Item {
                            PathGlyph {
                                anchors.centerIn: parent
                                width: Theme.dp(17)
                                height: width
                                name: side.modelData.key
                                color: side.on ? side.sec.onFill : Theme.inkSoft
                            }
                            // something new on the other side
                            Rectangle {
                                visible: !side.on && side.modelData.key === "online" && Settings.notifyCounts && Notices.discoverNew > 0
                                x: parent.width - width - Theme.dp(4)
                                y: Theme.dp(4)
                                width: Theme.dp(7)
                                height: width
                                radius: width / 2
                                color: Theme.sections.home.candy
                            }
                        }
                    }
                }
            }
        }

        // the search: a couple of results under it as you type, Enter for all
        SoftRect {
            id: searchBox
            readonly property bool hovered: searchHover.hovered
            Layout.preferredWidth: Math.min(Theme.dp(320), Math.max(Theme.dp(170), root.width * 0.24))
            Layout.preferredHeight: Theme.dp(38)
            radius: Theme.dp(13)
            antialiasing: true
            color: searchField.activeFocus ? Theme.mix(Theme.sheetSeen, Theme.notePaper, Theme.dark ? 0.35 : 0.6)
                   : hovered ? Theme.mix(Theme.sheetSeen, Theme.notePaper, Theme.dark ? 0.2 : 0.4) : Theme.sheetSeen
            Behavior on color { ColorAnimation { duration: 140 } }
            border.width: searchField.activeFocus ? Theme.dp(2) : 1
            border.color: searchField.activeFocus ? Theme.alpha(Theme.ink, 0.4) : Theme.dark ? Theme.glassEdge : Theme.alpha(Theme.ink, 0.07)
            HoverHandler { id: searchHover; cursorShape: Qt.IBeamCursor }
            TapHandler { onTapped: searchField.forceActiveFocus() }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.dp(13)
                anchors.rightMargin: Theme.dp(6)
                spacing: Theme.dp(9)
                IconLabel {
                    text: Icons.search
                    font.pixelSize: Theme.dp(16)
                    color: Theme.inkSoft
                }
                TextInput {
                    id: searchField
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.dp(14)
                    color: Theme.ink
                    selectionColor: Theme.alpha(Theme.sections.music.fill, 0.8)
                    selectedTextColor: Theme.ink
                    selectByMouse: true
                    Accessible.role: Accessible.EditableText
                    Accessible.name: qsTr("Search")
                    Label {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: searchField.text.length === 0
                        text: Settings.navMode === "online" ? qsTr("Search, or paste a link") : qsTr("Search")
                        color: Theme.inkSoft
                        font.pixelSize: Theme.dp(14)
                        elide: Text.ElideRight
                    }
                    onTextChanged: {
                        peek.current = -1
                        if (text.trim().length === 0)
                            root.searchCleared()
                    }
                    Keys.onDownPressed: peek.move(1)
                    Keys.onUpPressed: peek.move(-1)
                    Keys.onReturnPressed: root.runSearch()
                    Keys.onEnterPressed: root.runSearch()
                    Keys.onEscapePressed: root.endSearch()
                }
                ToolButton {
                    visible: searchField.text.length > 0
                    size: Theme.dp(24)
                    radius: size / 2
                    iconText: Icons.close
                    iconSize: Theme.dp(11)
                    iconColor: Theme.inkSoft
                    description: qsTr("Clear")
                    onClicked: { searchField.text = ""; searchField.forceActiveFocus() }
                }
            }
        }

        // the ways in: a file, a folder, a link, a magnet
        T.AbstractButton {
            id: plus
            visible: root.showOpen
            Layout.preferredWidth: Theme.dp(38)
            Layout.preferredHeight: Theme.dp(38)
            Layout.leftMargin: Theme.dp(2)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: qsTr("Open a file, a folder or a link")
            onClicked: openMenu.popupAt(plus, 0, plus.height + Theme.dp(6))
            background: SoftRect {
                radius: Theme.dp(13)
                color: plus.hovered ? Theme.mix(Theme.ink, Theme.paper, 0.15) : Theme.ink
                scale: plus.pressed ? 0.94 : 1
                Behavior on scale { NumberAnimation { duration: 120 } }
                border.width: plus.visualFocus ? Theme.dp(2) : 0
                border.color: Theme.accent
            }
            contentItem: IconLabel {
                text: Icons.add
                font.pixelSize: Theme.dp(17)
                color: Theme.paper
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            Tip { text: qsTr("Open a file, a folder or a link"); visible: plus.hovered && !openMenu.opened; delay: 500
                  x: 0; y: plus.height + Theme.dp(8) }
        }

        ToolButton {
            id: sidebarButton
            visible: false
            iconText: Icons.panel_left
            iconColor: Theme.secondary
            description: qsTr("Show sidebar")
            onClicked: root.toggleSidebar()
        }

        // the way back, only when there is one: "‹ Albums"
        T.AbstractButton {
            id: backButton
            readonly property bool shown: root.backTitle.length > 0 && !Platform.mac
            property string title: ""
            onShownChanged: if (shown) title = root.backTitle
            Connections { target: root; function onBackTitleChanged() { if (root.backTitle.length > 0) backButton.title = root.backTitle } }
            Layout.leftMargin: Theme.dp(10)
            enabled: shown
            // (it comes in from the left, inked like the sheet's buttons:
            // a way back that is seen, over whatever the frame wears)
            opacity: shown ? 1 : 0
            visible: opacity > 0.01
            z: 2
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutQuad } }
            transform: Translate { x: backButton.shown ? 0 : Theme.dp(-10); Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } } }
            implicitHeight: Theme.dp(34)
            implicitWidth: backRow.implicitWidth + Theme.dp(22)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: qsTr("Back to %1").arg(title)
            onClicked: root.back()
            scale: pressed ? 0.96 : 1
            Behavior on scale { NumberAnimation { duration: 120 } }
            background: SoftRect {
                radius: Theme.pill(height)
                color: backButton.hovered ? Qt.tint(Theme.ink, Theme.alpha(Theme.paper, 0.14)) : Theme.ink
                border.width: backButton.visualFocus ? Theme.dp(2) : 0
                border.color: Theme.accent
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            contentItem: Item {
                Row {
                    id: backRow
                    anchors.verticalCenter: parent.verticalCenter
                    x: Theme.dp(5)
                    spacing: Theme.dp(8)
                    SoftRect {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.dp(24)
                        height: width
                        radius: Theme.disc(width)
                        color: Theme.paper
                        IconLabel {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: backButton.hovered ? Theme.dp(-2) : Theme.dp(-0.5)
                            Behavior on anchors.horizontalCenterOffset { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            text: Icons.ic_fluent_chevron_left_24
                            font.pixelSize: Theme.dp(14)
                            color: Theme.ink
                        }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, Theme.dp(240))
                        text: backButton.title
                        elide: Text.ElideRight
                        font.pixelSize: Theme.dp(13.5)
                        font.weight: Font.Bold
                        color: Theme.paper
                    }
                }
            }
            Tip { text: qsTr("Back (the mouse's back button too)"); visible: backButton.hovered; delay: 900; x: 0; y: backButton.height + Theme.dp(8) }
        }

        Item { id: gap; Layout.fillWidth: true; Layout.fillHeight: true }

        // a new version: one click updates (ARIS closes and opens again)
        T.AbstractButton {
            id: updateButton
            readonly property string st: Updater.state
            readonly property bool busy: st === "downloading" || st === "installing"
            visible: Updater.supported && (st === "available" || busy || (st === "error" && Updater.latestVersion.length > 0))
            enabled: !busy
            implicitHeight: Theme.dp(32)
            // as wide as it will be while downloading: it does not jump when
            // it starts, nor at every percent
            implicitWidth: Math.max(updateRow.implicitWidth, busyMetrics.width + Theme.dp(21)) + Theme.dp(26)
            TextMetrics {
                id: busyMetrics
                font: updateLabel.font
                text: qsTr("Updating… %1 %").arg(100)
            }
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: updateLabel.text
            onClicked: Updater.install()
            background: SoftRect {
                id: updatePill
                radius: Theme.pill(height)
                color: Theme.alpha(Theme.accent, updateButton.hovered ? 0.22 : 0.14)
                border.width: updateButton.visualFocus ? Theme.dp(2) : 0
                border.color: Theme.accent
                // how far: the pill's own shape, uncovered from the left (a
                // narrow rounded bar of its own stuck out of the pill's curve
                // at the start)
                Item {
                    visible: updateButton.busy
                    width: parent.width * (updateButton.st === "installing" ? 1 : Math.max(0, Math.min(1, Updater.progress)))
                    height: parent.height
                    clip: true
                    Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    SoftRect {
                        width: updatePill.width
                        height: updatePill.height
                        radius: updatePill.radius
                        color: Theme.alpha(Theme.accent, 0.28)
                    }
                }
            }
            contentItem: Item {
                Row {
                    id: updateRow
                    anchors.centerIn: parent
                    spacing: Theme.dp(6)
                    IconLabel {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Icons.ic_fluent_arrow_download_24_regular
                        font.pixelSize: Theme.dp(15)
                        color: Theme.accent
                    }
                    Label {
                        id: updateLabel
                        anchors.verticalCenter: parent.verticalCenter
                        // (while downloading its width stays: the numbers change, not the place)
                        width: updateButton.st === "downloading" ? Math.max(implicitWidth, busyMetrics.width) : implicitWidth
                        text: updateButton.st === "downloading" ? qsTr("Updating… %1 %").arg(Math.round(Updater.progress * 100))
                              : updateButton.st === "installing" ? qsTr("Installing…")
                              : updateButton.st === "error" ? qsTr("Update failed · Retry")
                              : qsTr("Update to %1").arg(Updater.latestVersion)
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.DemiBold
                        color: Theme.accent
                    }
                }
            }
            Tip {
                y: updateButton.height + Theme.dp(8)
                visible: updateButton.hovered
                text: Updater.state === "error" ? Updater.error
                      : Updater.full ? qsTr("The full installer: it brings a new playback engine")
                                     : qsTr("A small update; settings and library stay")
            }
        }

        // grid or list: a pill, the chosen one a circle in it
        SoftRect {
            id: viewMode
            visible: root.showViewMode
            implicitWidth: segRow.implicitWidth + Theme.dp(6)
            implicitHeight: Theme.dp(36)
            radius: Theme.pill(height)
            color: Theme.field

            Row {
                id: segRow
                anchors.centerIn: parent
                ToolButton {
                    size: Theme.dp(30); radius: size / 2
                    iconText: Icons.grid; iconSize: Theme.dp(16)
                    iconColor: checked ? Theme.text : Theme.secondary
                    checked: Settings.gridView
                    description: qsTr("Grid")
                    onClicked: Settings.gridView = true
                }
                ToolButton {
                    size: Theme.dp(30); radius: size / 2
                    iconText: Icons.list; iconSize: Theme.dp(16)
                    iconColor: checked ? Theme.text : Theme.secondary
                    checked: !Settings.gridView
                    description: qsTr("List")
                    onClicked: Settings.gridView = false
                }
            }
        }

        // (the library's ways in are the "+" by the search now; the player
        // keeps its own menu)
        ToolButton {
            id: moreButton
            visible: false
            iconText: Icons.ellipsis
            iconColor: Theme.secondary
            description: qsTr("Menu")
            onClicked: root.openMenu(moreButton)
        }

        // what is downloading (how many), to its page
        T.AbstractButton {
            id: downloadsButton
            visible: Downloads.activeCount > 0
            implicitHeight: Theme.dp(34)
            implicitWidth: dlRow.implicitWidth + Theme.dp(20)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: qsTr("Downloads")
            onClicked: root.navigate("downloads")
            background: SoftRect {
                radius: Theme.pill(height)
                color: Theme.alpha(Theme.sections.video.fill, downloadsButton.hovered ? 0.7 : 0.45)
                border.width: downloadsButton.visualFocus ? Theme.dp(2) : 0
                border.color: Theme.sections.video.deep
            }
            contentItem: Item {
                Row {
                    id: dlRow
                    anchors.centerIn: parent
                    spacing: Theme.dp(5)
                    IconLabel {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Icons.ic_fluent_arrow_download_24_regular
                        font.pixelSize: Theme.dp(14)
                        color: Theme.dark ? Theme.sections.video.deep : Theme.sections.video.onFill
                        SequentialAnimation on opacity {
                            running: downloadsButton.visible
                            loops: Animation.Infinite
                            alwaysRunToEnd: true
                            NumberAnimation { to: 0.45; duration: 900; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                        }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Downloads.activeCount
                        font.family: Theme.cineFamily
                        font.weight: Font.Bold
                        font.pixelSize: Theme.dp(13)
                        color: Theme.dark ? Theme.sections.video.deep : Theme.sections.video.onFill
                    }
                }
            }
            Tip { text: qsTr("Downloads"); visible: downloadsButton.hovered; delay: 500; y: downloadsButton.height + Theme.dp(8) }
        }

        // the notes for you, by the window's buttons
        NotesBell {
            id: notesBell
            Layout.leftMargin: Theme.dp(8)
            Layout.alignment: Qt.AlignVCenter
            open: root.notesOpen
            onOpenNotes: root.openNotes(notesBell)
        }

        // macOS: Aris's mark, at the very end (elsewhere it tops the rail)
        ArisMark {
            id: macMark
            visible: Platform.mac
            Layout.leftMargin: Theme.dp(6)
            Layout.alignment: Qt.AlignVCenter
            size: Theme.dp(36)
        }

        WindowButtons {
            Layout.leftMargin: Theme.dp(10)
            window: root.window
            visible: !Platform.mac && root.window && root.window.visibility !== Window.FullScreen
        }
    }

    function runSearch() {
        const q = searchField.text.trim()
        if (q.length === 0)
            return
        peek.activate()
    }
    SearchPeek {
        id: peek
        query: searchField.text
        // (under the field, over the sheet)
        z: 50
        // (macOS: the field is at the right, and so are its edges)
        x: Platform.mac ? searchBox.x + root.leftPadding + searchBox.width - width : searchBox.x + root.leftPadding
        y: root.height - Theme.dp(8)
        width: Math.max(searchBox.width + Theme.dp(120), Theme.dp(420))
        readonly property bool wanted: searchField.activeFocus && searchField.text.trim().length > 0
        onWantedChanged: wanted ? open() : close()
        onNavigateRequested: (page) => { searchField.focus = false; root.navigate(page) }
        onAllRequested: { searchField.focus = false; root.searchAll(searchField.text.trim()) }
        onListRequested: (link) => { searchField.focus = false; searchField.text = ""; Hosts.openList(link) }
        onAddonLinkRequested: (link, addonUrl) => { searchField.focus = false; searchField.text = ""; root.openAddonLink(link, addonUrl) }
        onLinkRequested: (link) => {
            searchField.focus = false
            if (peek.isAddon) {
                Addons.install(link)
                root.navigate("addons")
            } else {
                Hosts.openPage(link)
            }
            searchField.text = ""
        }
    }
    GlassMenu {
        id: openMenu
        parent: root.window ? root.window.contentItem : root
        themed: true
        width: Theme.dp(280)
        GlassMenu.Entry { text: qsTr("Open File…"); trailingText: "Ctrl+O"; onClicked: root.openFiles() }
        GlassMenu.Entry { text: qsTr("Open Folder…"); trailingText: "Ctrl+Shift+O"; onClicked: root.openFolderToPlay() }
        GlassMenu.Entry { text: qsTr("Open URL…"); trailingText: "Ctrl+U"; onClicked: root.openUrl() }
        GlassMenu.Entry { text: qsTr("Open a magnet link"); onClicked: root.openMagnet() }
        GlassMenu.Separator { visible: !Theme.sober }
        GlassMenu.Entry { visible: !Theme.sober; text: qsTr("Stickers…"); onClicked: Theme.sticking = true }
    }
}
