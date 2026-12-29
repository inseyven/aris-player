// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the settings, a page of the main window (they were a window of their
// own). Its card carries the categories as bookmarks, as Home carries
// Overview and Recents; under it the category's notes, in two columns when
// there is room.
import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root

    signal navigateTo(string page)
    // the introduction, shown again
    signal introRequested()
    signal tvRequested()
    property real bottomInset: 0

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + bottomInset + Theme.dp(56)
    function toTop() { contentY = originY }
    // (kept for the rows that closed the window they were in)
    function close() {}
    // the defaults may have changed in the system settings meanwhile
    onVisibleChanged: if (visible) Associations.refresh()

    // which one is shown ("settings|<n>": see Main's openSettings)
    property int category: 1

    readonly property var categories: [
        { name: qsTr("General"), section: "settings", glyph: Icons.settings, blurb: qsTr("Languages, TV mode and the notes for you.") },
        { name: qsTr("Appearance"), section: "video", glyph: Icons.sparkle, blurb: qsTr("Everything here changes this window: try it.") },
        { name: qsTr("Playback"), section: "home", glyph: Icons.play, blurb: qsTr("How films and music play, and what comes next.") },
        { name: qsTr("Audio"), section: "music", glyph: Icons.volume_high, blurb: qsTr("Where the sound goes, how it sounds and the equalizer.") },
        { name: qsTr("Video"), section: "video", glyph: Icons.topbar_video, blurb: qsTr("A sharper, smoother picture, and HDR.") },
        { name: qsTr("Subtitles"), section: "lists", glyph: Icons.audiosub, blurb: qsTr("How they look, their languages and where to find them.") },
        { name: qsTr("Library"), section: "music", glyph: Icons.folder, blurb: qsTr("Details from the web, your music and what you link.") },
        { name: qsTr("Network & Streaming"), section: "explore", glyph: Icons.topbar_network, blurb: qsTr("Add-ons, torrents and what goes over the network.") },
        { name: qsTr("Read"), section: "read", glyph: Icons.bookmark, blurb: qsTr("Translating comics, and what it downloaded.") },
        { name: qsTr("Shortcuts"), section: "settings", glyph: Icons.grid, blurb: qsTr("The keys, as you like them.") },
        { name: qsTr("Advanced"), section: "home", glyph: Icons.info, blurb: qsTr("This copy, its updates and what is still being tried.") },
    ]
    readonly property var current: categories[Math.max(0, Math.min(categories.length - 1, category))]

    readonly property var pages: [generalPage, appearancePage, playbackPage, audioPage, videoPage,
                                  subtitlesPage, comingPage, networkPage, readingPage, shortcutsPage, aboutPage]
    // the notes: two columns when there is room for two; how wide one is
    // (under 820, what goes side by side in a note goes one under the other)
    readonly property real columnGap: Theme.dp(22)
    readonly property bool twoColumns: column.width >= Theme.dp(900)
    readonly property real paneWidth: twoColumns ? (column.width - columnGap) / 2 : Math.max(Theme.dp(320), column.width)
    readonly property bool narrow: paneWidth < Theme.dp(820)
    // the card and its tile: the category's color, its glyph
    readonly property var cardTint: Object.assign({}, Theme.section(current.section), { glyph: current.glyph })

    // ---- the notes and their controls ----
    // on a note: the field of a control, a little lighter (darker on Blueberry)
    readonly property color noteField: Theme.dark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(1, 1, 1, 0.55)
    readonly property color noteRule: Theme.dark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.07)

    component Caption: Label {
        font.pixelSize: Theme.dp(12.5)
        color: Theme.secondary
        wrapMode: Text.Wrap
        elide: Text.ElideNone
    }


    // a group of settings: a pastel note, printed, a little askew, with its
    // title and a line about it; `note` is the section whose color it takes
    component Group: Item {
        id: group
        readonly property bool isGroup: true
        default property alias rows: groupColumn.data
        property string note: root.current.section
        property string title: ""
        property string caption: ""
        // beside the title (a switch…)
        property alias extra: titleExtra.data
        // how askew (Settings › Appearance › Notes a little askew)
        // (inside another note: its rows alone)
        property bool bare: false
        property real lean: (Math.round(y / 41) % 2 === 0 ? -0.5 : 0.6)
        readonly property var sec: Theme.section(note)
        Layout.fillWidth: true
        implicitHeight: groupColumn.y + groupColumn.implicitHeight + Theme.dp(8)
        rotation: bare ? 0 : Theme.tilt(lean)

        Shade {
            visible: !group.bare
            target: groupFace
            cornerRadius: groupFace.cornerRadius
            color: group.sec.deep
            strength: 0.16
            spread: Theme.dp(22)
            offsetY: Theme.dp(12)
        }
        Face {
            id: groupFace
            visible: !group.bare
            anchors.fill: parent
            tilted: group.rotation !== 0
            color: group.sec.card
            printColor: group.sec.deep
            cornerRadius: Theme.dp(26)
            guilloche: "tile"
            guillocheStrength: 0.65
        }
        RowLayout {
            id: groupHead
            visible: !group.bare && group.title.length > 0
            x: Theme.dp(24)
            y: Theme.dp(18)
            width: group.width - Theme.dp(46)
            spacing: Theme.dp(14)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(2)
                Label {
                    Layout.fillWidth: true
                    text: group.title
                    font.family: Theme.displayFamily
                    font.pixelSize: Theme.dp(20)
                    font.weight: Font.ExtraBold
                    color: Theme.dark ? Theme.ink : Theme.mix(group.sec.deep, "#000000", 0.35)
                }
                Label {
                    Layout.fillWidth: true
                    visible: group.caption.length > 0
                    text: group.caption
                    font.pixelSize: Theme.dp(13)
                    color: group.sec.deep
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                }
            }
            Row {
                id: titleExtra
                Layout.alignment: Qt.AlignVCenter
                spacing: Theme.dp(10)
            }
        }
        ColumnLayout {
            id: groupColumn
            x: 0
            y: !group.bare && group.title.length > 0 ? groupHead.y + groupHead.height + Theme.dp(4) : Theme.dp(4)
            width: group.width
            spacing: 0
        }
    }

    component RowBase: Item {
        id: rowBase
        property bool separator: true
        property alias content: rowContent.data
        Layout.fillWidth: true
        implicitHeight: rowContent.implicitHeight + Theme.dp(28)
        Rectangle {
            visible: rowBase.separator
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: Theme.dp(24); rightMargin: Theme.dp(24) }
            height: 1
            antialiasing: true
            color: root.noteRule
        }
        ColumnLayout {
            id: rowContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Theme.dp(24)
            anchors.rightMargin: Theme.dp(22)
            spacing: Theme.dp(10)
        }
    }

    // the mockup's switch: ink when on
    component Switch: T.Switch {
        id: sw
        implicitWidth: Theme.dp(44)
        implicitHeight: Theme.dp(26)
        focusPolicy: Qt.StrongFocus
        indicator: SoftRect {
            anchors.fill: parent
            radius: Theme.pill(height)
            color: sw.checked ? (Theme.dark ? Theme.sections.music.fill : Theme.ink) : Theme.alpha(Theme.ink, Theme.dark ? 0.2 : 0.22)
            border.width: sw.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.alpha(Theme.ink, 0.5)
            Behavior on color { ColorAnimation { duration: Theme.durationShort } }
            SoftRect {
                width: Theme.dp(20)
                height: width
                radius: Theme.disc(width)
                y: Theme.dp(3)
                x: sw.checked ? parent.width - width - Theme.dp(3) : Theme.dp(3)
                color: "#FFFFFF"
                Behavior on x { NumberAnimation { duration: Theme.durationShort; easing.type: Easing.OutCubic } }
            }
        }
    }

    component SwitchRow: RowBase {
        id: switchRow
        property string title
        property string description
        property bool checked
        signal toggled(bool checked)
        content: RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(16)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(3)
                Label { Layout.fillWidth: true; text: switchRow.title; font.weight: Font.DemiBold; wrapMode: Text.Wrap; elide: Text.ElideNone }
                Caption { Layout.fillWidth: true; text: switchRow.description; visible: text.length > 0 }
            }
            Switch {
                checked: switchRow.checked
                Accessible.name: switchRow.title
                onToggled: switchRow.toggled(checked)
            }
        }
    }

    // the mockup's choice: the chosen one inked, on a lighter field
    component Segmented: SoftRect {
        id: segmented
        property var model: []
        property var value
        signal picked(var value)
        implicitWidth: segRow.implicitWidth + Theme.dp(8)
        implicitHeight: Theme.dp(38)
        radius: Theme.dp(15)
        color: root.noteField
        Row {
            id: segRow
            anchors.centerIn: parent
            spacing: Theme.dp(4)
            Repeater {
                model: segmented.model
                delegate: T.AbstractButton {
                    id: seg
                    required property var modelData
                    readonly property bool selected: segmented.value === modelData.value
                    text: modelData.text
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    implicitHeight: Theme.dp(30)
                    implicitWidth: segLabel.implicitWidth + Theme.dp(26)
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: selected
                    background: SoftRect {
                        radius: Theme.dp(11)
                        color: seg.selected ? Theme.ink : (seg.hovered ? Theme.alpha(Theme.ink, 0.07) : "transparent")
                        Behavior on color { ColorAnimation { duration: 140 } }
                        border.width: seg.visualFocus ? Theme.dp(2) : 0
                        border.color: Theme.alpha(Theme.ink, 0.5)
                    }
                    contentItem: Label {
                        id: segLabel
                        text: seg.text
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: Theme.dp(13.5)
                        font.weight: Font.ExtraBold
                        color: seg.selected ? Theme.paper : Theme.ink
                    }
                    onClicked: segmented.picked(modelData.value)
                }
            }
        }
    }

    component InfoRow: RowBase {
        id: infoRow
        property string title
        property string value
        property color valueColor: Theme.secondary
        content: RowLayout {
            Layout.fillWidth: true
            Label { Layout.fillWidth: true; text: infoRow.title; font.weight: Font.DemiBold }
            Label { text: infoRow.value; color: infoRow.valueColor }
        }
    }

    component TextRow: RowBase {
        id: textRow
        property string title
        property string description
        property string text
        property string placeholder
        property bool secret: false     // shown as dots (an access key)
        signal edited(string text)
        signal changing(string text)    // as it is typed
        // what was given last (Enter, a click elsewhere, the window closing):
        // given once, then a moment of "Saved"
        property string applied: text
        onTextChanged: applied = text
        function apply() {
            if (input.text === applied)
                return
            applied = input.text
            textRow.edited(input.text)
            savedTimer.restart()
        }
        content: RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(12)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(3)
                Label { Layout.fillWidth: true; text: textRow.title; font.weight: Font.DemiBold }
                Caption { Layout.fillWidth: true; text: textRow.description; visible: text.length > 0 }
            }
            // (its room kept: the row does not move as it comes and goes)
            Row {
                spacing: Theme.dp(4)
                opacity: savedTimer.running ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 180 } }
                IconLabel { anchors.verticalCenter: parent.verticalCenter; text: Icons.check; font.pixelSize: Theme.dp(12); color: Theme.inkSoft }
                Label { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Saved"); font.pixelSize: Theme.dp(12.5); font.weight: Font.DemiBold; color: Theme.inkSoft }
                Timer { id: savedTimer; interval: 1800 }
            }
            SoftRect {
                implicitWidth: Theme.dp(220)
                implicitHeight: Theme.dp(32)
                radius: Theme.dp(11)
                color: root.noteField
                border.width: input.activeFocus ? Theme.dp(2) : 0
                border.color: Theme.alpha(Theme.ink, 0.45)
                TextInput {
                    id: input
                    anchors.fill: parent
                    anchors.leftMargin: Theme.dp(11)
                    anchors.rightMargin: Theme.dp(11)
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.dp(13)
                    color: Theme.text
                    selectByMouse: true
                    text: textRow.text
                    echoMode: textRow.secret ? TextInput.Password : TextInput.Normal
                    Accessible.name: textRow.title
                    Label {
                        anchors.fill: parent
                        visible: input.text.length === 0 && !input.activeFocus
                        text: textRow.placeholder
                        color: Theme.secondary
                    }
                    // Enter gives it and leaves the field
                    Keys.onReturnPressed: { textRow.apply(); input.focus = false }
                    Keys.onEnterPressed: { textRow.apply(); input.focus = false }
                    onEditingFinished: textRow.apply()
                    onTextEdited: textRow.changing(text)
                }
            }
        }
    }

    // ---- layout ----
    // (on the window's own sheet, as every page: the denser glass of its
    // own was for when the settings were a window over the main one)
    ColumnLayout {
        id: column
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: 0

        // the categories in a line, and nothing over them
        RowLayout {
            id: chipsRow
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(20)
            Layout.bottomMargin: Theme.dp(14)
            spacing: Theme.dp(10)
            Flow {
                id: chips
                Layout.fillWidth: true
                spacing: Theme.dp(2)
                Repeater {
                    model: root.categories
                    delegate: T.AbstractButton {
                        id: chip
                        required property var modelData
                        required property int index
                        readonly property bool on: root.category === index
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        implicitHeight: Theme.dp(36)
                        implicitWidth: chipText.implicitWidth + Theme.dp(20)
                        Accessible.role: Accessible.PageTab
                        Accessible.name: modelData.name
                        Accessible.selected: on
                        onClicked: root.navigateTo("settings|" + index)
                        background: SoftRect {
                            radius: Theme.dp(12)
                            color: chip.on ? Theme.ink : Theme.alpha(Theme.ink, chip.hovered ? 0.07 : 0)
                            border.width: chip.visualFocus ? Theme.dp(2) : 0
                            border.color: Theme.alpha(Theme.ink, 0.5)
                        }
                        contentItem: Item {
                            Label {
                                id: chipText
                                anchors.centerIn: parent
                                text: chip.modelData.name
                                font.pixelSize: Theme.dp(14)
                                font.weight: Font.DemiBold
                                color: chip.on ? Theme.paper : chip.hovered ? Theme.ink : Theme.inkSoft
                            }
                        }
                    }
                }
            }
            // the version and its update: from any category (with no room for
            // its words, the version beside its icon)
            PillButton {
                id: chipUpdate
                Layout.alignment: Qt.AlignTop
                readonly property string st: Updater.state
                readonly property bool busy: st === "checking" || st === "downloading" || st === "installing"
                readonly property bool ready: st === "available"
                readonly property bool roomy: chipsRow.width > Theme.dp(1250)
                accent: ready
                enabled: !busy
                opacity: enabled ? 1 : 0.6
                iconText: st === "current" ? Icons.check : ready ? Icons.ic_fluent_arrow_download_24_regular : Icons.ic_fluent_arrow_sync_24_regular
                text: st === "downloading" ? qsTr("Updating… %1 %").arg(Math.round(Updater.progress * 100))
                      : ready ? qsTr("Update to %1").arg(Updater.latestVersion)
                      : st === "current" && roomy ? Theme.appName + " " + Updater.currentVersion
                      : roomy ? qsTr("Check for Updates") : Updater.currentVersion
                Accessible.name: ready ? text : qsTr("Check for Updates")
                onClicked: !Updater.supported ? Platform.openReleases() : ready ? Updater.install() : Updater.check(true)
                Tip {
                    visible: chipUpdate.hovered
                    y: chipUpdate.height + Theme.dp(6)
                    x: chipUpdate.width - implicitWidth
                    text: chipUpdate.st === "checking" ? qsTr("Looking for a new version…")
                          : chipUpdate.st === "current" ? qsTr("%1 %2 is the latest version.").arg(Theme.appName).arg(Updater.currentVersion)
                          : chipUpdate.st === "installing" ? qsTr("Installing: %1 closes and opens again in a moment.").arg(Theme.appName)
                          : chipUpdate.st === "error" && Updater.error.length > 0 ? Updater.error
                          : chipUpdate.roomy ? Theme.appName + " " + Updater.currentVersion : qsTr("Check for Updates")
                }
            }
        }


        Loader {
            id: pane
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(4)
            sourceComponent: root.category === 1 ? moodBoard : root.pages[Math.max(0, Math.min(root.pages.length - 1, root.category))]
            onSourceComponentChanged: root.contentY = root.originY
            onLoaded: paneEnter.restart()
            transform: Translate { id: paneShift }
            ParallelAnimation {
                id: paneEnter
                NumberAnimation { target: pane; property: "opacity"; from: 0; to: 1; duration: 200; easing.type: Easing.OutQuad }
                NumberAnimation { target: paneShift; property: "y"; from: Theme.dp(10); to: 0; duration: 320; easing.type: Easing.OutCubic }
            }
        }
    }

    // a category's notes: each into the shorter of two columns when there is
    // room for two; what is not a note (a line of text, notes side by side)
    // across both
    component Page: Item {
        id: sheet
        readonly property bool two: root.twoColumns
        property real laidOut: 0
        property var hooked: []
        implicitHeight: laidOut
        function later() { Qt.callLater(sheet.arrange) }
        function arrange() {
            const gap = root.columnGap, row = Theme.dp(22)
            const w = two ? (width - gap) / 2 : width
            let left = 0, right = 0
            for (let i = 0; i < children.length; ++i) {
                const c = children[i]
                if (hooked.indexOf(c) < 0) {
                    hooked.push(c)
                    c.implicitHeightChanged.connect(sheet.later)
                    c.visibleChanged.connect(sheet.later)
                }
                if (!c.visible)
                    continue
                if (two && c.isGroup === true) {
                    const toRight = right < left
                    c.x = toRight ? w + gap : 0
                    c.y = toRight ? right : left
                    c.width = w
                    c.height = c.implicitHeight
                    if (toRight) right += c.implicitHeight + row
                    else left += c.implicitHeight + row
                } else {
                    const y = Math.max(left, right)
                    c.x = 0
                    c.y = y
                    c.width = width
                    c.height = c.implicitHeight
                    left = right = y + c.implicitHeight + row
                }
            }
            laidOut = Math.max(0, Math.max(left, right) - row)
        }
        onWidthChanged: arrange()
        onTwoChanged: arrange()
        onChildrenChanged: later()
        Component.onCompleted: arrange()
    }

    // ---- Appearance, in the paint cards ----
    // the note that is open: "notes", "glass", "touches", "window" or none
    property string retouch: ""
    Component {
        id: moodBoard
        MoodBoard {
            viewHeight: root.height - chipsRow.height - Theme.dp(50) - root.bottomInset
            scrolled: root.contentY
            onNoteAsked: (key) => { root.retouch = key; retouchNote.open() }
        }
    }
    T.Popup {
        id: retouchNote
        parent: T.Overlay.overlay
        x: Math.round((parent.width - width) * 0.72)
        y: Math.round((parent.height - height) / 2)
        width: Math.min(Theme.dp(480), parent.width - Theme.dp(40))
        height: Math.min(noteBody.implicitHeight + Theme.dp(root.retouch === "mood" ? 36 : 92), parent.height - Theme.dp(60))
        padding: 0
        modal: true
        focus: true
        closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
        onAboutToHide: Theme.popupClosedAt = Date.now()
        onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))
        Component.onDestruction: if (opened) Theme.openDialogs = Math.max(0, Theme.openDialogs - 1)
        // (barely a veil: the window behind shows what each thing does)
        T.Overlay.modal: SoftRect { radius: 0; color: Qt.rgba(0.1, 0.06, 0.04, 0.05) }
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } }
        exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120 } }
        background: Item {
            Shade { target: retouchFace; cornerRadius: Theme.corner(Theme.dp(24)); strength: 0.34; spread: Theme.dp(26); offsetY: Theme.dp(14) }
            SoftRect { id: retouchFace; anchors.fill: parent; radius: Theme.dp(24); color: Theme.notePaper }
            Rectangle {
                visible: !Theme.sober
                anchors.horizontalCenter: parent.horizontalCenter
                y: -Theme.dp(11)
                width: Theme.dp(80); height: Theme.dp(22)
                rotation: -3
                antialiasing: true
                color: Theme.alpha(Theme.sections.explore.fill, 0.94)
            }
        }
        contentItem: Item {
            Row {
                id: noteTabs
                visible: root.retouch !== "mood"
                x: Theme.dp(20)
                y: Theme.dp(20)
                width: parent.width - Theme.dp(40)
                Repeater {
                    id: noteTabsOf
                    model: Theme.sober ? [{ k: "glass", t: qsTr("Glass") }, { k: "window", t: qsTr("Window") }]
                                       : [{ k: "notes", t: qsTr("Notes") }, { k: "glass", t: qsTr("Glass") }, { k: "touches", t: qsTr("Touches") }, { k: "window", t: qsTr("Window") }]
                    delegate: T.AbstractButton {
                        id: noteTab
                        required property var modelData
                        readonly property bool on: root.retouch === modelData.k
                        width: noteTabs.width / noteTabsOf.count
                        implicitHeight: Theme.dp(38)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        Accessible.role: Accessible.PageTab
                        Accessible.name: modelData.t
                        onClicked: { root.retouch = modelData.k; noteFlick.contentY = 0 }
                        background: SoftRect {
                            radius: Theme.dp(13)
                            color: noteTab.on ? Theme.ink : Theme.alpha(Theme.ink, noteTab.hovered ? 0.07 : 0)
                            border.width: noteTab.visualFocus ? Theme.dp(2) : 0
                            border.color: Theme.alpha(Theme.ink, 0.5)
                        }
                        contentItem: Label {
                            text: noteTab.modelData.t
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            font.pixelSize: Theme.dp(14)
                            font.weight: Font.Bold
                            color: noteTab.on ? Theme.paper : Theme.ink
                        }
                    }
                }
            }
            Flickable {
                id: noteFlick
                x: 0
                y: Theme.dp(noteTabs.visible ? 68 : 24)
                width: parent.width
                height: parent.height - y - Theme.dp(12)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width
                contentHeight: noteBody.implicitHeight
                Loader {
                    id: noteBody
                    width: noteFlick.width
                    active: retouchNote.visible
                    sourceComponent: root.retouch === "mood" ? aMood : root.retouch === "notes" ? aNotes : root.retouch === "touches" ? aTouches : root.retouch === "window" ? aWindow : aGlass
                }
            }
        }
    }
    Component { id: aMood; MoodMaker { Component.onCompleted: moodKey = Theme.moodKey; onDone: retouchNote.close() } }
    Component { id: aNotes; NoteNotes { bare: true } }
    Component { id: aTouches; TouchNotes { bare: true } }
    Component { id: aWindow; InterfaceNotes { bare: true } }
    Component { id: aGlass; WindowNotes { bare: true } }

    Component {
        id: comingPage
        Page {
            Group {
                title: qsTr("Details from the web")
                caption: qsTr("For your own films and series: a poster, a synopsis, the cast and the episodes' names.")
                SwitchRow {
                    separator: false
                    title: qsTr("Details for your films and series")
                    description: qsTr("From TMDB with a key of yours, or from your add-ons' catalogs without one.")
                    checked: Settings.webDetails
                    onToggled: (value) => Settings.webDetails = value
                }
                TmdbKey {
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.dp(24)
                    Layout.rightMargin: Theme.dp(22)
                    Layout.topMargin: Theme.dp(6)
                    Layout.bottomMargin: Theme.dp(12)
                }
                InfoRow {
                    visible: Details.pending > 0
                    title: qsTr("Looking up")
                    value: Details.pending === 1 ? qsTr("1 title") : qsTr("%1 titles").arg(Details.pending)
                }
            }
            Group {
                note: "music"
                title: qsTr("Music")
                SwitchRow {
                    separator: false
                    title: qsTr("Covers for albums without one")
                    description: qsTr("Looked up by artist and album on MusicBrainz and the Cover Art Archive; the cover is kept beside your songs' tags.")
                    checked: Settings.webCovers
                    onToggled: (value) => Settings.webCovers = value
                }
                SwitchRow {
                    title: qsTr("Details for albums and artists")
                    description: qsTr("When an album came out, its label and genres, and a few words about it and its artist, from MusicBrainz and Wikipedia.")
                    checked: Settings.webMusicDetails
                    onToggled: (value) => Settings.webMusicDetails = value
                }
                InfoRow {
                    visible: Details.coversFound > 0
                    title: qsTr("Covers found")
                    value: String(Details.coversFound)
                }
            }
            Group {
                note: "video"
                title: qsTr("Trakt")
                caption: qsTr("What you watch here is told to Trakt as it plays, and what you watched elsewhere marks your films and episodes.")
                TextRow {
                    separator: false
                    visible: !Trakt.connected
                    title: qsTr("Client ID")
                    description: qsTr("From an app of your own on trakt.tv (Settings › Your API Apps › New Application, with the redirect URI urn:ietf:wg:oauth:2.0:oob).")
                    placeholder: qsTr("Client ID")
                    text: Settings.traktClientId
                    onChanging: (t) => Settings.traktClientId = t.trim()
                }
                TextRow {
                    visible: !Trakt.connected
                    title: qsTr("Client Secret")
                    placeholder: qsTr("Client Secret")
                    secret: true
                    text: Settings.traktClientSecret
                    onChanging: (t) => Settings.traktClientSecret = t.trim()
                }
                ControlRow {
                    visible: !Trakt.connected && Trakt.code.length === 0
                    title: Trakt.status.length > 0 ? Trakt.status : qsTr("Connect your Trakt account")
                    PillButton {
                        accent: true
                        enabled: Trakt.configured
                        opacity: enabled ? 1 : 0.5
                        text: qsTr("Connect")
                        onClicked: Trakt.connectAccount()
                    }
                }
                // signing in: the code, to type on trakt.tv
                RowBase {
                    visible: Trakt.code.length > 0
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(4)
                            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("On %1, enter this code:").arg(Trakt.verifyUrl.replace(/^https?:\/\//, "")) }
                            Label {
                                text: Trakt.code
                                font.family: Theme.displayFamily
                                font.pixelSize: Theme.dp(28)
                                font.weight: Font.Bold
                                font.letterSpacing: Theme.dp(3)
                            }
                            Caption { text: qsTr("Aris waits for it and connects on its own.") }
                        }
                        PillButton { accent: true; text: qsTr("Open Trakt"); onClicked: Qt.openUrlExternally(Trakt.verifyUrl) }
                        PillButton { text: qsTr("Cancel"); onClicked: Trakt.cancelConnect() }
                    }
                }
                InfoRow {
                    separator: false
                    visible: Trakt.connected
                    title: qsTr("Connected")
                    value: Trakt.user || qsTr("Trakt")
                }
                SwitchRow {
                    visible: Trakt.connected
                    title: qsTr("Tell Trakt what plays")
                    description: qsTr("Films and episodes, as they play (scrobbling). Watched to 80 % or more, they count as seen.")
                    checked: Settings.traktScrobble
                    onToggled: (value) => Settings.traktScrobble = value
                }
                ControlRow {
                    visible: Trakt.connected
                    title: qsTr("Watched on Trakt")
                    description: Trakt.status.length > 0 ? Trakt.status
                                 : Trakt.syncing ? qsTr("Bringing what you watched…")
                                 : Trakt.synced > 0 ? qsTr("Brought %1%2.").arg(Qt.locale().toString(new Date(Trakt.synced), "d MMM, HH:mm"))
                                                                           .arg(Trakt.marked > 0 ? " · " + qsTr("%n marked", "", Trakt.marked) : "")
                                 : qsTr("Not brought yet.")
                    Row {
                        spacing: Theme.dp(8)
                        PillButton { text: qsTr("Sync Now"); enabled: !Trakt.syncing; opacity: enabled ? 1 : 0.5; onClicked: Trakt.syncNow() }
                        PillButton { text: qsTr("Disconnect"); onClicked: Trakt.disconnectAccount() }
                    }
                }
            }
            // ARIS Estrenos: what goes to the add-ons that sell their films
            Group {
                note: "settings"
                title: qsTr("Films you buy")
                SwitchRow {
                    separator: false
                    title: qsTr("Tell the seller how far I watch")
                    description: qsTr("The add-on that sold a film learns how far it was watched, under an id made for that add-on alone: no name, no address. It helps small studios; nothing goes to Aris.")
                    checked: Estrenos.sharesViewing
                    onToggled: (value) => Estrenos.sharesViewing = value
                }
            }
        }
    }

    Component {
        id: generalPage
        Page {
            // every language in one place: the interface's, what is heard and
            // read, and the details found on the web
            Group {
                note: "home"
                title: qsTr("Languages")
                // the interface's (English, and each translation there is)
                ControlRow {
                    separator: false
                    title: qsTr("Interface")
                    description: qsTr("The language of the menus and texts. System follows your computer's.")
                    PillButton {
                        id: languageButton
                        readonly property var choices: Language.available
                        readonly property string currentName: { const l = choices.find(x => x.code === Language.current); return l ? l.name : "English" }
                        text: Settings.language.length === 0 ? qsTr("System (%1)").arg(currentName) : currentName
                        iconText: Icons.chevron_down
                        iconRight: true
                        onClicked: languageMenu.popupAt(languageButton, 0, languageButton.height + Theme.dp(6))
                        GlassMenu {
                            id: languageMenu
                            parent: root.contentItem
                            themed: true
                            width: Theme.dp(240)
                            Repeater {
                                model: languageButton.choices
                                delegate: GlassMenu.Entry {
                                    required property var modelData
                                    text: modelData.code.length === 0 ? qsTr("System") : modelData.name
                                    checked: Settings.language === modelData.code
                                    onClicked: Settings.language = modelData.code
                                }
                            }
                        }
                    }
                }
                TextRow {
                    title: qsTr("Audio")
                    readonly property string understood: Player.describeLanguages(text)
                    description: understood.length > 0
                                 ? qsTr("In this order: %1. The first one a video has is chosen; one you pick by hand is remembered.").arg(understood)
                                 : qsTr("Languages in order, separated by commas: Spanish, English (or codes: spa, eng). Empty: the video’s own. Spanish takes Castilian first and Latin American after it; write Latino to have it first.")
                    placeholder: "Spanish, English"
                    text: Settings.audioLanguage
                    onEdited: (t) => Settings.audioLanguage = t
                }
                TextRow {
                    title: qsTr("Subtitles")
                    readonly property string understood: Player.describeLanguages(text)
                    description: understood.length > 0
                                 ? qsTr("In this order: %1. The first one a video has is turned on, and subtitles found online come in these first.").arg(understood)
                                 : qsTr("Languages in order, separated by commas: Spanish, English (or codes: spa, eng). Subtitles found online come in these first.")
                    placeholder: "Spanish, English"
                    text: Settings.subtitleLanguage
                    onEdited: (t) => Settings.subtitleLanguage = t
                }
                SwitchRow {
                    title: qsTr("Same audio and subtitles for the whole series")
                    description: qsTr("The audio and subtitles you choose for an episode are chosen for the next ones.")
                    checked: Settings.seriesTracks
                    onToggled: (value) => Settings.seriesTracks = value
                }
                TextRow {
                    title: qsTr("Films and series details")
                    description: qsTr("For the details found on the web (Library › Details from the web): a code like en-US, es-ES or de-DE. Empty: English.")
                    placeholder: "en-US"
                    text: Settings.detailsLanguage
                    onEdited: (t) => Settings.detailsLanguage = t.trim()
                }
            }
            // TV mode: full screen, from the sofa, with a controller
            Group {
                title: qsTr("TV mode")
                caption: qsTr("Full screen, big, and everything with a controller (Xbox, PlayStation, Switch…), the keyboard or a remote.")
                RowBase {
                    separator: false
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(3)
                            Label { Layout.fillWidth: true; text: Gamepad.connected ? Gamepad.name : qsTr("No controller connected") }
                            Caption {
                                Layout.fillWidth: true
                                text: Gamepad.connected ? qsTr("Connected. TV mode is left from its rail or its menu.")
                                                        : qsTr("Connect one by USB or Bluetooth; the keyboard works too.")
                            }
                        }
                        PillButton {
                            accent: true
                            text: qsTr("Enter TV mode")
                            onClicked: root.tvRequested()
                        }
                    }
                }
                SwitchRow {
                    title: qsTr("Ask when a controller is connected")
                    description: Settings.tvNeverAsk.length > 0
                                 ? qsTr("Not for %n controller model(s) you said no to for good.", "", Settings.tvNeverAsk.length)
                                 : qsTr("A controller plugged in or paired asks whether to switch to TV mode.")
                    checked: Settings.tvAsk
                    onToggled: (value) => { Settings.tvAsk = value; if (value) Settings.tvNeverAsk = [] }
                }
            }
            // ARIS Studio, for filmmakers: in the rail before any add-on is linked
            Group {
                note: "studio"
                title: qsTr("Studio")
                caption: qsTr("For filmmakers who sell their films from their own add-on: their sales, their viewers, their premieres.")
                SwitchRow {
                    separator: false
                    enabled: !Studio.linked
                    title: qsTr("Show Studio in the sidebar")
                    description: Studio.linked ? qsTr("This computer is linked to your add-on: Studio stays in the sidebar until you unlink it.")
                                               : qsTr("How to set up your add-on, the link that brings Studio to this computer, and an example studio to look around first.")
                    checked: Studio.visible
                    onToggled: (value) => Studio.shown = value
                }
            }
            Group {
                RowBase {
                    id: defaultRow
                    separator: false
                    property string message: ""
                    // every type ARIS plays: how many open with it
                    readonly property var coverage: { Associations.isDefault; Associations.registered; return Associations.coverage() }
                    readonly property int total: coverage.total || 0
                    readonly property int done: coverage.done || 0
                    readonly property var missing: coverage.missing || []
                    readonly property bool complete: total > 0 && done >= total
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(3)
                            Label { Layout.fillWidth: true; text: qsTr("Default player") }
                            Caption {
                                Layout.fillWidth: true
                                text: defaultRow.message.length > 0 ? defaultRow.message
                                      : defaultRow.complete ? qsTr("Aris opens all %1 types of videos, music and playlists.").arg(defaultRow.total)
                                      : defaultRow.done > 0 ? qsTr("Aris opens %1 of %2 types.").arg(defaultRow.done).arg(defaultRow.total)
                                      : qsTr("Open every video, song and playlist with Aris, in one click.")
                            }
                            Caption {
                                Layout.fillWidth: true
                                visible: defaultRow.done > 0 && defaultRow.missing.length > 0
                                text: qsTr("Still with other apps: %1").arg(defaultRow.missing.slice(0, 14).join("  ")
                                                                           + (defaultRow.missing.length > 14 ? "  …" : ""))
                                font.family: Theme.fontFamily
                                opacity: 0.85
                            }
                        }
                        Label {
                            visible: defaultRow.complete
                            text: qsTr("Default")
                            color: Theme.secondary
                        }
                        PillButton {
                            visible: !defaultRow.complete && defaultRow.message.length > 0 && Platform.windows
                            text: qsTr("Open Windows Settings")
                            onClicked: Associations.openSystemSettings()
                        }
                        PillButton {
                            visible: !defaultRow.complete
                            accent: true
                            text: defaultRow.done > 0 ? qsTr("Make Default for All") : qsTr("Make Default")
                            onClicked: defaultRow.message = Associations.makeDefault()
                        }
                    }
                }
                RowBase {
                    visible: Associations.registered
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(3)
                            Label { Layout.fillWidth: true; text: qsTr("Remove from file types") }
                            Caption { Layout.fillWidth: true; text: qsTr("Undo the registration, for example before deleting Aris.") }
                        }
                        PillButton {
                            text: qsTr("Remove")
                            onClicked: Associations.unregister()
                        }
                    }
                }
            }
            Group {
                note: "home"
                ControlRow {
                    separator: false
                    title: qsTr("Introduction")
                    description: qsTr("What %1 does and how to set it up, in a few notes.").arg(Theme.appName)
                    PillButton {
                        text: qsTr("Show again")
                        onClicked: root.introRequested()
                    }
                }
                SwitchRow {
                    title: qsTr("Recently played on Home")
                    description: qsTr("What you played lately, at the bottom of Home. Always in Recents.")
                    checked: Settings.homeRecents
                    onToggled: (value) => Settings.homeRecents = value
                }
            }
            Group {
                note: "video"
                title: qsTr("Notes for you")
                caption: qsTr("Left on the rail while nothing plays: what there is to see. Never over a video.")
                SwitchRow {
                    separator: false
                    title: qsTr("New episodes of your series")
                    description: qsTr("The ones in Your series, the day they come out.")
                    checked: Settings.notifyEpisodes
                    onToggled: (value) => Settings.notifyEpisodes = value
                }
                SwitchRow {
                    title: qsTr("The day before one comes out")
                    description: qsTr("“Tomorrow: S2 · E3”.")
                    checked: Settings.notifySoon
                    onToggled: (value) => Settings.notifySoon = value
                }
                SwitchRow {
                    title: qsTr("New in your folders")
                    description: qsTr("Films and episodes found in your library.")
                    checked: Settings.notifyLibrary
                    onToggled: (value) => Settings.notifyLibrary = value
                }
                SwitchRow {
                    title: qsTr("New in your add-ons")
                    description: qsTr("Once a week, one note per add-on.")
                    checked: Settings.notifyAddons
                    onToggled: (value) => Settings.notifyAddons = value
                }
                SwitchRow {
                    title: qsTr("New versions of %1").arg(Theme.appName)
                    description: qsTr("Nothing is installed until you say so.")
                    checked: Settings.notifyVersions
                    onToggled: (value) => Settings.notifyVersions = value
                }
            }
            Group {
                note: "video"
                SwitchRow {
                    separator: false
                    title: qsTr("A note when one comes")
                    description: qsTr("For a few seconds, at the top of the window, while %1 is open. It waits while a video plays.").arg(Theme.appName)
                    checked: Settings.notifyBanners
                    onToggled: (value) => Settings.notifyBanners = value
                }
                SwitchRow {
                    title: qsTr("How many are new")
                    description: qsTr("On the rail: a sticker on the notes, “6 new” beside Discover, a dot beside an add-on.")
                    checked: Settings.notifyCounts
                    onToggled: (value) => Settings.notifyCounts = value
                }
            }
        }
    }

    // ---- Appearance: the mood, the notes, the window, the cozy touches ----

    // the colors a mood's postcard shows (its notes)
    readonly property var moodNotes: ({
        oat: ["#FCE2A6", "#DCCBFA", "#C9EBDD", "#F9C9B6"],
        peach: ["#FCE2A6", "#DCCBFA", "#CFE0F7", "#F9C9B6"],
        lavender: ["#F6CFE2", "#DCCBFA", "#C9EBDD", "#FCE2A6"],
        mint: ["#FCE2A6", "#CFE0F7", "#C9EBDD", "#F6CFE2"],
        butter: ["#F9C9B6", "#DCCBFA", "#C9EBDD", "#FCE2A6"],
        blueberry: ["#FCE2A6", "#DCCBFA", "#C9EBDD", "#F9C9B6"],
        fig: ["#EBBDD5", "#F2DCA4", "#CDBDF1", "#EDB9A6"],
        moss: ["#B8DFCF", "#F2DCA4", "#B9CCEA", "#EBBDD5"],
        ink: ["#B9CCEA", "#CDBDF1", "#B8DFCF", "#F2DCA4"],
        cocoa: ["#F2DCA4", "#EDB9A6", "#B8DFCF", "#CDBDF1"],
        pumpkin: ["#F7923A", "#CDBDF1", "#F2DCA4", "#B8DFCF"],
        evergreen: ["#E2564A", "#F2CF73", "#B8DFCF", "#F4F1E6"],
        blossom: ["#F6CFE2", "#B9E3C6", "#FCE2A6", "#DCCBFA"]
    })

    // a style as a little window: Cozy (a pastel ground, notes askew, a
    // sticker) or Sober (a stone ground, plain cards in line)
    component StyleCard: T.AbstractButton {
        id: styleCard
        required property var modelData
        readonly property bool cozy: modelData.value === 0
        readonly property bool selected: Settings.style === modelData.value
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: Theme.dp(158)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.role: Accessible.RadioButton
        Accessible.checked: selected
        Accessible.name: modelData.text
        onClicked: Settings.style = modelData.value
        background: SoftRect {
            radius: Theme.dp(18)
            color: styleCard.hovered && !styleCard.selected ? Theme.alpha(root.noteField, Math.min(1, root.noteField.a + 0.2)) : root.noteField
            border.width: styleCard.selected || styleCard.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.ink
        }
        contentItem: Item {
            SoftRect {
                id: scene
                x: Theme.dp(10)
                y: Theme.dp(10)
                width: styleCard.width - Theme.dp(20)
                height: Theme.dp(84)
                radius: Theme.dp(styleCard.cozy ? 12 : 8)
                color: styleCard.cozy ? "#F7E6DA" : "#EBEBE9"
                clip: true
                antialiasing: true
                // three cards: askew pastels, or plain greys in line
                Repeater {
                    model: 3
                    SoftRect {
                        required property int index
                        readonly property real w: (scene.width - Theme.dp(16) * 4) / 3
                        x: Theme.dp(16) + index * (w + Theme.dp(16))
                        y: Theme.dp(styleCard.cozy ? [20, 26, 18][index] : 22)
                        width: w
                        height: Theme.dp(44)
                        radius: Theme.dp(styleCard.cozy ? 10 : 6)
                        rotation: styleCard.cozy ? [-4, 3, -2][index] : 0
                        antialiasing: true
                        color: styleCard.cozy ? ["#FCE2A6", "#DCCBFA", "#C9EBDD"][index] : ["#DEDFE0", "#E4E4E3", "#DCDDDF"][index]
                        Rectangle {
                            x: Theme.dp(8); y: Theme.dp(10)
                            width: parent.width * 0.55; height: Theme.dp(4); radius: height / 2
                            color: styleCard.cozy ? "#2A2130" : "#18181B"
                            opacity: 0.55
                        }
                        Rectangle {
                            x: Theme.dp(8); y: Theme.dp(20)
                            width: parent.width * 0.35; height: Theme.dp(4); radius: height / 2
                            color: styleCard.cozy ? "#2A2130" : "#18181B"
                            opacity: 0.3
                        }
                    }
                }
                // Cozy's sticker; Sober's one line of slate, what acts
                Rectangle {
                    visible: styleCard.cozy
                    x: scene.width - Theme.dp(34); y: Theme.dp(8)
                    width: Theme.dp(20); height: width; radius: width / 2
                    color: "#F7AA8E"
                    border.width: Theme.dp(2); border.color: "#FFFFFF"
                    antialiasing: true
                }
                Rectangle {
                    visible: !styleCard.cozy
                    x: Theme.dp(16); y: scene.height - Theme.dp(12)
                    width: Theme.dp(26); height: Theme.dp(3); radius: height / 2
                    color: "#46607E"
                }
            }
            Label {
                id: styleName
                x: Theme.dp(14)
                y: scene.y + scene.height + Theme.dp(9)
                text: styleCard.modelData.text
                font.pixelSize: Theme.dp(14)
                font.weight: Font.ExtraBold
            }
            Label {
                x: Theme.dp(14)
                y: styleName.y + styleName.height + Theme.dp(1)
                width: styleCard.width - Theme.dp(28)
                text: styleCard.modelData.about
                font.pixelSize: Theme.dp(12)
                color: Theme.inkSoft
                elide: Text.ElideRight
            }
        }
    }

    // a ground of the sober style, Stone or Graphite: plain cards on it
    component SoberCard: T.AbstractButton {
        id: soberCard
        required property string modelData
        readonly property var m: Theme.moods[modelData]
        readonly property bool selected: m.dark ? (Settings.soberMood === modelData || Settings.theme === 2)
                                                : (Settings.soberMood === modelData && Settings.theme !== 2)
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: Theme.dp(120)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.role: Accessible.RadioButton
        Accessible.checked: selected
        Accessible.name: m.name
        onClicked: {
            Settings.soberMood = modelData
            if (m.dark)
                Settings.soberNight = modelData
            if (!m.dark && Settings.theme === 2)
                Settings.theme = 1
        }
        background: SoftRect {
            radius: Theme.dp(12)
            color: soberCard.m.ground
            antialiasing: true
            border.width: soberCard.selected || soberCard.visualFocus ? Theme.dp(2) : Theme.dp(1)
            border.color: soberCard.selected || soberCard.visualFocus ? Theme.ink : Theme.alpha(Theme.ink, 0.12)
        }
        contentItem: Item {
            SoftRect {
                x: Theme.dp(14); y: Theme.dp(14)
                width: soberCard.width - Theme.dp(28); height: Theme.dp(54)
                radius: Theme.dp(6)
                color: soberCard.m.paper
                antialiasing: true
                Rectangle {
                    x: Theme.dp(12); y: Theme.dp(14)
                    width: parent.width * 0.4; height: Theme.dp(5); radius: height / 2
                    color: soberCard.m.ink; opacity: 0.7
                }
                Rectangle {
                    x: Theme.dp(12); y: Theme.dp(28)
                    width: parent.width * 0.6; height: Theme.dp(4); radius: height / 2
                    color: soberCard.m.inkSoft; opacity: 0.6
                }
                Rectangle {
                    anchors.right: parent.right; anchors.rightMargin: Theme.dp(12)
                    y: Theme.dp(14)
                    width: Theme.dp(30); height: Theme.dp(12); radius: Theme.dp(4)
                    color: soberCard.m.dark ? "#8EA3BE" : "#46607E"
                }
            }
            Label {
                x: Theme.dp(14)
                y: Theme.dp(82)
                text: soberCard.m.name
                color: soberCard.m.ink
                font.pixelSize: Theme.dp(14)
                font.weight: Font.ExtraBold
            }
        }
    }

    // a mood as a postcard: its ground with the grid, its notes on it, a stamp
    component Postcard: T.AbstractButton {
        id: card
        required property string modelData
        required property int index
        readonly property var m: Theme.moods[modelData]
        readonly property var notes: root.moodNotes[modelData] || root.moodNotes[m.dark ? "ink" : "peach"]
        readonly property bool selected: m.dark ? (Settings.mood === modelData || (Settings.theme === 2 && Theme.nightMood === modelData))
                                                : (Settings.mood === modelData && Settings.theme !== 2)
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.alignment: Qt.AlignTop
        implicitHeight: Theme.dp(136)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.role: Accessible.RadioButton
        Accessible.checked: selected
        Accessible.name: m.name
        rotation: Theme.tilt([-3, 2, -1.5, 2.5, -2, 1.5][index % 6])
        transform: Translate {
            y: card.selected ? -Theme.dp(8) : (card.hovered ? -Theme.dp(3) : 0)
            Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
        }
        onClicked: {
            Settings.mood = modelData
            // (the night mood shown at night, from now on)
            if (m.dark)
                Settings.nightMood = modelData
            // (a light mood after the old Dark: by day, the night mood at night stays off)
            if (!m.dark && Settings.theme === 2)
                Settings.theme = 1
        }
        background: Item {
            Shade {
                target: cardFace
                cornerRadius: cardFace.radius
                color: "#2A2130"
                strength: card.selected ? 0.32 : 0.16
                spread: Theme.dp(16)
                offsetY: Theme.dp(card.selected ? 12 : 8)
            }
            SoftRect {
                id: cardFace
                anchors.fill: parent
                radius: Theme.dp(16)
                color: "#FFFDF9"
                antialiasing: true
            }
            SoftRect {
                anchors.fill: parent
                anchors.margins: -Theme.dp(3)
                radius: Theme.dp(19)
                color: "transparent"
                antialiasing: true
                border.width: Theme.dp(3)
                border.color: Theme.dark ? "#F3EDFA" : "#2A2130"
                visible: card.selected || card.visualFocus
            }
        }
        contentItem: Item {
            Item {
                id: preview
                x: Theme.dp(7)
                y: Theme.dp(7)
                width: card.width - Theme.dp(14)
                height: Theme.dp(86)
                GlassPane {
                    anchors.fill: parent
                    inset: card.rotation !== 0 ? 1 : 0
                    cornerRadius: Theme.dp(11)
                    color: card.m.ground
                    patternKind: 2
                    cellSize: Theme.dp(8)
                    patternColor: card.m.dark ? "#DCCBFA" : "#FFFFFF"
                    patternStrength: card.m.dark ? 0.2 : 0.65
                }
                SoftRect { x: Theme.dp(8); y: Theme.dp(8); width: preview.width * 0.24; height: Theme.dp(70); radius: Theme.dp(8); color: card.notes[0]; antialiasing: true }
                SoftRect { x: preview.width * 0.33; y: Theme.dp(8); width: preview.width * 0.67 - Theme.dp(8); height: Theme.dp(30); radius: Theme.dp(9); color: card.notes[1]; antialiasing: true }
                SoftRect { x: preview.width * 0.33; y: Theme.dp(44); width: preview.width * 0.3; height: Theme.dp(34); radius: Theme.dp(8); rotation: -4; color: card.notes[2]; antialiasing: true }
                SoftRect { x: preview.width * 0.68; y: Theme.dp(46); width: preview.width * 0.27; height: Theme.dp(30); radius: Theme.dp(8); rotation: 3; color: card.notes[3]; antialiasing: true }
            }
            Label {
                x: Theme.dp(9)
                y: preview.y + preview.height + Theme.dp(9)
                width: card.width - Theme.dp(46)
                text: card.m.name
                font.pixelSize: Theme.dp(13)
                font.weight: Font.ExtraBold
                color: "#2A2130"
            }
            // the stamp
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: Theme.dp(8)
                anchors.bottomMargin: Theme.dp(9)
                width: Theme.dp(26)
                height: Theme.dp(20)
                radius: Theme.dp(4)
                color: Qt.rgba(42 / 255, 33 / 255, 48 / 255, 0.25)
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: Theme.dp(1)
                    radius: Theme.dp(3.5)
                    color: "#FFFDF9"
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: Theme.dp(2)
                        radius: Theme.dp(2.5)
                        color: card.m.stamp
                    }
                }
            }
        }
    }

    // a label and its choice, on one line (narrow: the choice under it)
    component ChoiceLine: GridLayout {
        id: choiceLine
        property string label
        property alias model: choice.model
        property alias value: choice.value
        signal picked(var value)
        Layout.fillWidth: true
        // (by the room its row gives it, not by its own width, which follows)
        columns: (parent ? parent.width : width) >= Theme.dp(78) + columnSpacing + choice.implicitWidth ? 3 : 1
        columnSpacing: Theme.dp(12)
        rowSpacing: Theme.dp(6)
        Label {
            Layout.preferredWidth: choiceLine.columns > 1 ? Theme.dp(78) : -1
            text: choiceLine.label
            font.pixelSize: Theme.dp(13.5)
            font.weight: Font.Bold
        }
        Segmented {
            id: choice
            onPicked: (v) => choiceLine.picked(v)
        }
        Item { visible: choiceLine.columns > 1; Layout.fillWidth: true }
    }

    // paper, tinted glass, clear glass: a little window over a little desktop
    component MaterialCard: T.AbstractButton {
        id: mat
        required property var modelData
        readonly property bool selected: Math.max(0, Math.min(2, Settings.windowMaterial)) === modelData.value
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: Theme.dp(110)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.role: Accessible.RadioButton
        Accessible.checked: selected
        Accessible.name: modelData.text
        onClicked: Settings.windowMaterial = modelData.value
        background: SoftRect {
            radius: Theme.dp(18)
            color: mat.hovered && !mat.selected ? Theme.alpha(root.noteField, Math.min(1, root.noteField.a + 0.2)) : root.noteField
            border.width: mat.selected || mat.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.ink
        }
        contentItem: Item {
            Item {
                id: desk
                x: Theme.dp(8)
                y: Theme.dp(8)
                width: mat.width - Theme.dp(16)
                height: Theme.dp(64)
                clip: true
                SoftRect { anchors.fill: parent; radius: Theme.dp(12); color: Theme.sober ? "#C3C7CE" : "#F7B9A2"; antialiasing: true }
                Rectangle { x: Theme.dp(26); y: Theme.dp(18); width: Theme.dp(56); height: width; radius: width / 2; color: Theme.sober ? "#7E8794" : "#8FC9B2"; antialiasing: true }
                GlassPane {
                    x: Theme.dp(8)
                    y: Theme.dp(8)
                    width: desk.width - Theme.dp(16)
                    height: desk.height - Theme.dp(16)
                    cornerRadius: Theme.dp(9)
                    color: mat.modelData.value === 0 ? (Theme.sober ? "#FAFAF9" : "#FFF8F1")
                           : mat.modelData.value === 1 ? (Theme.sober ? Qt.rgba(226 / 255, 228 / 255, 232 / 255, 0.8) : Qt.rgba(220 / 255, 203 / 255, 250 / 255, 0.78)) : Qt.rgba(1, 1, 1, 0.38)
                    patternKind: mat.modelData.value === 0 || Theme.sober ? 0 : (Theme.festiveGridOn ? Theme.pattern : Settings.glassPattern)
                    patternColor: "#FFFFFF"
                    patternStrength: 0.75
                    cellSize: Theme.dp(8)
                    rimStrength: mat.modelData.value === 0 ? 0 : 0.8
                    rimColor: Qt.rgba(1, 1, 1, 0.8)
                }
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                y: desk.y + desk.height + Theme.dp(9)
                text: mat.modelData.text
                font.pixelSize: Theme.dp(13.5)
                font.weight: Font.ExtraBold
            }
        }
    }

    // (its notes, on the page as it was)
    component NoteNotes: Group {
        note: "music"
        lean: 0.8
        title: qsTr("Notes")
        caption: qsTr("How much color the notes carry, and their print.")
        RowBase {
            separator: false
            content: [
                ChoiceLine {
                    label: qsTr("Pastel")
                    model: [ { text: qsTr("Whisper"), value: 0 }, { text: qsTr("Pastel"), value: 1 }, { text: qsTr("Candy"), value: 2 } ]
                    value: Settings.noteStrength
                    onPicked: (v) => Settings.noteStrength = v
                },
                ChoiceLine {
                    label: qsTr("Print")
                    model: [ { text: qsTr("Off"), value: 0 }, { text: qsTr("Fine"), value: 1 }, { text: qsTr("Rich"), value: 2 } ]
                    value: Settings.notePrint
                    onPicked: (v) => Settings.notePrint = v
                },
                ChoiceLine {
                    label: qsTr("Paper")
                    model: [ { text: qsTr("Smooth"), value: 0 }, { text: qsTr("Cotton"), value: 1 }, { text: qsTr("Washi"), value: 2 } ]
                    value: Settings.paperTexture
                    onPicked: (v) => Settings.paperTexture = v
                }
            ]
        }
    }

    component TouchNotes: Group {
        id: touchNotes
        note: "video"
        lean: -1.1
        title: qsTr("Cozy touches")
        SwitchRow {
            separator: false
            title: qsTr("Notes a little askew")
            description: qsTr("Cards sit like paper on a table, not on a grid.")
            checked: Settings.askew
            onToggled: (value) => Settings.askew = value
        }
        SwitchRow {
            title: qsTr("Stickers for what is new")
            description: qsTr("A new episode, or one to catch up on: a round sticker.")
            checked: Settings.stickers
            onToggled: (value) => Settings.stickers = value
        }
        ControlRow {
            title: qsTr("Your sheet of stickers")
            description: qsTr("Put them on any page, wherever you like: they stay there.")
            PillButton { text: qsTr("Take It Out"); onClicked: Theme.sticking = true }
        }
        SwitchRow {
            title: qsTr("Warmer after sunset")
            description: qsTr("The paper takes a little honey in the evening.")
            checked: Settings.warmEvening
            onToggled: (value) => Settings.warmEvening = value
        }
        // the holidays' stickers around the app
        RowBase {
            // (they have a card of their own on the page)
            visible: !touchNotes.bare
            content: ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(10)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(3)
                        Label { Layout.fillWidth: true; text: qsTr("Holiday decorations") }
                        Caption {
                            Layout.fillWidth: true
                            text: qsTr("Eye candy for the holidays: stickers around the app, a decoration in the corner, grids of their own and a mood. Halloween, Christmas and Easter, each in its season, or one always.")
                        }
                    }
                    Image {
                        Layout.preferredWidth: Theme.dp(44)
                        Layout.preferredHeight: Theme.dp(44)
                        // the holiday shown (or the next one, faded)
                        source: "qrc:/stickers/" + (Theme.festiveOn ? Theme.festiveSet.hero
                                                    : Theme.festiveSets[Settings.festive === 1 ? Settings.festiveTheme : "halloween"].hero) + ".png"
                        sourceSize: Qt.size(128, 128)
                        rotation: -8
                        smooth: true
                        opacity: Theme.festiveOn ? 1 : 0.45
                        Behavior on opacity { NumberAnimation { duration: 200 } }
                    }
                }
                Segmented {
                    model: [ { text: qsTr("Off"), value: 0 }, { text: qsTr("In its season"), value: 2 }, { text: qsTr("Always"), value: 1 } ]
                    value: Settings.festive
                    onPicked: (v) => Settings.festive = v
                }
                // always: which one
                RowLayout {
                    visible: Settings.festive === 1
                    Layout.fillWidth: true
                    spacing: Theme.dp(10)
                    Label { text: qsTr("Holiday"); font.weight: Font.DemiBold }
                    PillButton {
                        id: festiveButton
                        text: Theme.festiveNames[Theme.festive] || qsTr("Halloween")
                        iconText: Icons.chevron_down
                        iconRight: true
                        onClicked: festiveMenu.popupAt(festiveButton, 0, festiveButton.height + Theme.dp(6))
                    }
                    Item { Layout.fillWidth: true }
                }
                // in their season: which of them
                Flow {
                    visible: Settings.festive === 2
                    Layout.fillWidth: true
                    spacing: Theme.dp(8)
                    Repeater {
                        model: Theme.festiveOrder
                        delegate: T.AbstractButton {
                            id: feast
                            required property string modelData
                            readonly property bool on: Settings.festiveOff.indexOf(modelData) < 0
                            implicitHeight: Theme.dp(46)
                            implicitWidth: feastRow.implicitWidth + Theme.dp(26)
                            hoverEnabled: true
                            focusPolicy: Qt.TabFocus
                            Accessible.role: Accessible.CheckBox
                            Accessible.name: Theme.festiveNames[modelData]
                            Accessible.checked: on
                            background: SoftRect {
                                radius: Theme.dp(16)
                                color: Theme.alpha(Theme.ink, feast.on ? (feast.hovered ? 0.14 : 0.1) : (feast.hovered ? 0.07 : 0.03))
                                border.width: feast.visualFocus ? Theme.dp(2) : 0
                                border.color: Theme.ink
                            }
                            contentItem: Item {
                                Row {
                                    id: feastRow
                                    anchors.centerIn: parent
                                    spacing: Theme.dp(8)
                                    Image {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Theme.dp(30)
                                        height: width
                                        source: "qrc:/stickers/" + Theme.festiveSets[feast.modelData].hero + ".png"
                                        sourceSize: Qt.size(96, 96)
                                        smooth: true
                                        opacity: feast.on ? 1 : 0.35
                                    }
                                    Label { anchors.verticalCenter: parent.verticalCenter; text: Theme.festiveNames[feast.modelData]; font.weight: Font.DemiBold; opacity: feast.on ? 1 : 0.55 }
                                    IconLabel { anchors.verticalCenter: parent.verticalCenter; text: feast.on ? Icons.check : Icons.close; font.pixelSize: Theme.dp(12); opacity: feast.on ? 1 : 0.45 }
                                }
                            }
                            onClicked: {
                                const off = Settings.festiveOff.filter(k => k !== modelData)
                                Settings.festiveOff = on ? off.concat([modelData]) : off
                            }
                        }
                    }
                }
                Caption {
                    visible: Settings.festive === 2
                    Layout.fillWidth: true
                    text: Theme.festiveOn ? qsTr("Now: %1.").arg(Theme.festiveNames[Theme.festive])
                                          : qsTr("Halloween from 15 October, Christmas from 1 December to 6 January, Easter from Palm Sunday for two weeks.")
                }
                GlassMenu {
                    id: festiveMenu
                    parent: root.contentItem
                    themed: true
                    width: Theme.dp(220)
                    Repeater {
                        model: Theme.festiveOrder
                        delegate: GlassMenu.Entry {
                            required property string modelData
                            text: Theme.festiveNames[modelData]
                            checked: Theme.festive === modelData
                            onClicked: Settings.festiveTheme = modelData
                        }
                    }
                }
            }
        }
    }

    component WindowNotes: Group {
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.alignment: Qt.AlignTop
        note: "explore"
        lean: -0.7
        title: qsTr("Window")
        caption: qsTr("Paper, or a sheet of colored glass over the desktop.")
        RowBase {
            separator: false
            content: [
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(12)
                    Repeater {
                        model: [ { text: qsTr("Paper"), value: 0 }, { text: qsTr("Tinted glass"), value: 1 }, { text: qsTr("Clear glass"), value: 2 } ]
                        delegate: MaterialCard {}
                    }
                },
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(4)
                    spacing: Theme.dp(14)
                    enabled: Theme.glass
                    opacity: enabled ? 1 : 0.4
                    Behavior on opacity { NumberAnimation { duration: 200 } }

                    // the grid printed on the glass: a pane of each, big
                    // enough to see what it is
                    ColumnLayout {
                        visible: !Theme.sober
                        Layout.fillWidth: true
                        spacing: Theme.dp(8)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(8)
                            Label {
                                text: qsTr("Grid")
                                font.pixelSize: Theme.dp(13.5)
                                font.weight: Font.Bold
                            }
                            // (the one shown, or the one under the pointer)
                            Label {
                                Layout.fillWidth: true
                                text: Theme.patternNames[gridSwatches.hoveredIndex >= 0 ? gridSwatches.hoveredIndex : Theme.pattern] || ""
                                font.pixelSize: Theme.dp(12.5)
                                color: Theme.inkSoft
                                elide: Text.ElideRight
                            }
                        }
                        Caption {
                            visible: Theme.festiveGridOn
                            Layout.fillWidth: true
                            text: qsTr("%1 shows its own grid. Choose another to keep yours.").arg(Theme.festiveNames[Theme.festive])
                        }
                        Flow {
                            id: gridSwatches
                            property int hoveredIndex: -1
                            Layout.fillWidth: true
                            spacing: Theme.dp(8)
                            // as many to a row as fit, all the same width
                            readonly property int perRow: Math.max(3, Math.floor((width + spacing) / (Theme.dp(74) + spacing)))
                            readonly property real swatchWidth: (width - (perRow - 1) * spacing) / perRow
                            Repeater {
                                model: Theme.patternNames.length
                                delegate: T.AbstractButton {
                                    id: swatch
                                    required property int index
                                    readonly property bool selected: Theme.pattern === index
                                    readonly property bool festive: index >= 10
                                    width: gridSwatches.swatchWidth
                                    height: Theme.dp(54)
                                    hoverEnabled: true
                                    onHoveredChanged: gridSwatches.hoveredIndex = hovered ? index : (gridSwatches.hoveredIndex === index ? -1 : gridSwatches.hoveredIndex)
                                    focusPolicy: Qt.TabFocus
                                    Accessible.role: Accessible.RadioButton
                                    Accessible.checked: selected
                                    Accessible.name: Theme.patternNames[index]
                                    onClicked: {
                                        Settings.glassPattern = index
                                        // (another than the holiday's: yours stays, holiday or not)
                                        if (Theme.festiveOn)
                                            Settings.festiveGrid = Theme.festiveSet.grids.indexOf(index) >= 0
                                    }
                                    background: Item {
                                        GlassPane {
                                            id: swatchPane
                                            anchors.fill: parent
                                            cornerRadius: Theme.dp(12)
                                            color: Theme.glassBase
                                            patternKind: swatch.index
                                            // (a little stronger than on the ground: it is small)
                                            patternStrength: Math.min(1, Theme.groundPattern * 1.9)
                                            // (the drawings a little smaller, so a few show)
                                            cellSize: swatch.festive ? Theme.dp(swatch.index === 10 ? 4 : 7) : Theme.dp(10)
                                        }
                                        SoftRect {
                                            anchors.fill: swatchPane
                                            anchors.margins: -Theme.dp(3)
                                            radius: Theme.dp(15)
                                            color: "transparent"
                                            border.width: swatch.selected || swatch.visualFocus ? Theme.dp(2) : 0
                                            border.color: Theme.ink
                                        }
                                    }
                                }
                            }
                        }
                    }
                    RowLayout {
                        visible: !Theme.sober
                        Layout.fillWidth: true
                        spacing: Theme.dp(12)
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("On the pages’ sheet too")
                            font.pixelSize: Theme.dp(13.5)
                            wrapMode: Text.Wrap
                        }
                        Switch {
                            checked: Settings.sheetPattern
                            Accessible.name: qsTr("The grid on the pages’ sheet too")
                            onToggled: Settings.sheetPattern = checked
                        }
                    }
                    // how much Windows blurs what is behind (Windows only)
                    ChoiceLine {
                        visible: Platform.backdropAvailable
                        label: qsTr("Blur")
                        model: Platform.systemBackdrop
                               ? [ { text: qsTr("Light"), value: 0 }, { text: qsTr("Frosted"), value: 1 }, { text: qsTr("Acrylic"), value: 2 } ]
                               : [ { text: qsTr("Light"), value: 0 }, { text: qsTr("Frosted"), value: 1 } ]
                        value: Settings.glassBlur === 2 && !Platform.systemBackdrop ? 1 : Settings.glassBlur
                        onPicked: (v) => Settings.glassBlur = v
                    }
                    Caption {
                        Layout.fillWidth: true
                        Layout.topMargin: -Theme.dp(6)
                        visible: Platform.backdropAvailable
                        text: Settings.glassBlur === 0 ? qsTr("Light: the desktop stays recognizable behind the glass.")
                              : Settings.glassBlur === 2 && Platform.systemBackdrop ? qsTr("Acrylic, as Windows draws it: only while the window is active.")
                              : qsTr("Frosted: a deep blur, also while the window is inactive.")
                    }
                    RowLayout {
                        visible: !Theme.sober
                        Layout.fillWidth: true
                        spacing: Theme.dp(12)
                        Label {
                            Layout.preferredWidth: Theme.dp(78)
                            text: qsTr("Tint")
                            font.pixelSize: Theme.dp(13.5)
                            font.weight: Font.Bold
                        }
                        Repeater {
                            model: Theme.glassTintOrder
                            delegate: T.AbstractButton {
                                id: tintChip
                                required property string modelData
                                readonly property bool selected: (Theme.glassTints[Settings.glassTint] ? Settings.glassTint : "peach") === modelData
                                implicitWidth: Theme.dp(30)
                                implicitHeight: Theme.dp(30)
                                hoverEnabled: true
                                focusPolicy: Qt.TabFocus
                                Accessible.role: Accessible.RadioButton
                                Accessible.checked: selected
                                Accessible.name: ({ lavender: qsTr("Lavender"), mint: qsTr("Mint"), peach: qsTr("Peach"), butter: qsTr("Butter"), sky: qsTr("Sky") })[modelData]
                                Tip { visible: tintChip.hovered; text: tintChip.Accessible.name }
                                scale: pressed ? 0.9 : (hovered ? 1.08 : 1)
                                Behavior on scale { NumberAnimation { duration: 140 } }
                                onClicked: Settings.glassTint = modelData
                                background: Item {
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: parent.width + Theme.dp(10)
                                        height: width
                                        radius: width / 2
                                        color: "transparent"
                                        border.width: Theme.dp(2)
                                        border.color: Theme.ink
                                        visible: tintChip.selected || tintChip.visualFocus
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: width / 2
                                        color: Theme.glassTints[tintChip.modelData]
                                        border.width: 1
                                        border.color: Qt.rgba(0, 0, 0, 0.08)
                                    }
                                }
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(8)
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("How clear")
                                font.pixelSize: Theme.dp(13.5)
                                font.weight: Font.Bold
                            }
                            Label {
                                text: Settings.glassClarity < 34 ? qsTr("Milky") : Settings.glassClarity < 67 ? qsTr("Soft") : qsTr("Clear")
                                font.pixelSize: Theme.dp(13.5)
                                font.weight: Font.DemiBold
                                color: Theme.section("explore").deep
                            }
                        }
                        Slider {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Theme.dp(18)
                            value: Settings.glassClarity / 100
                            fillColor: Theme.ink
                            knobAlways: true
                            knobSize: Theme.dp(16)
                            onMoved: (v) => Settings.glassClarity = Math.round(v * 100)
                            Accessible.name: qsTr("How clear")
                        }
                    }
                },
                Caption {
                    Layout.fillWidth: true
                    visible: Settings.reduceTransparency && Settings.windowMaterial > 0
                    text: qsTr("Reduce transparency is on: the window is paper.")
                },
                Caption {
                    Layout.fillWidth: true
                    visible: !Platform.backdropAvailable && Theme.glass
                    text: qsTr("This desktop does not show what lies behind a window: the glass keeps its tint and its grid.")
                }
            ]
        }
    }

    component InterfaceNotes: Group {
        note: "settings"
        lean: -0.5
        title: qsTr("Interface")
        SwitchRow {
            separator: false
            title: qsTr("Reduce transparency")
            description: qsTr("Paper instead of glass, and solid controls over the video. Improves contrast.")
            checked: Settings.reduceTransparency
            onToggled: (value) => Settings.reduceTransparency = value
        }
        RowBase {
            content: RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(16)
                Label { Layout.fillWidth: true; text: qsTr("Interface size"); font.weight: Font.DemiBold }
                Segmented {
                    model: [ { text: qsTr("Small"), value: 0.9 }, { text: qsTr("Normal"), value: 1.0 }, { text: qsTr("Large"), value: 1.15 } ]
                    value: Settings.interfaceScale < 0.95 ? 0.9 : (Settings.interfaceScale > 1.05 ? 1.15 : 1.0)
                    onPicked: (v) => Settings.interfaceScale = v
                }
            }
        }
        RowBase {
            visible: !Platform.mac
            content: RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(16)
                Label { Layout.fillWidth: true; text: qsTr("Window buttons"); font.weight: Font.DemiBold }
                Segmented {
                    model: [ { text: qsTr("Round"), value: 0 }, { text: qsTr("Traffic Lights"), value: 1 } ]
                    value: Settings.windowButtons
                    onPicked: (v) => Settings.windowButtons = v
                }
            }
        }
        SwitchRow {
            title: qsTr("Show the blurred artwork behind the player")
            checked: Settings.artworkBackground
            onToggled: (value) => Settings.artworkBackground = value
        }
    }

    Component {
        id: appearancePage
        Page {
            Group {
                note: "settings"
                lean: 0.4
                title: qsTr("Style")
                caption: qsTr("Cozy, with its moods and touches, or sober and plain. Your cozy choices are kept.")
                RowBase {
                    separator: false
                    content: RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.dp(6)
                        spacing: Theme.dp(12)
                        Repeater {
                            model: [ { text: qsTr("Cozy"), about: qsTr("Pastel paper, notes askew, stickers and holidays."), value: 0 },
                                     { text: qsTr("Sober"), about: qsTr("Neutral greys, everything in line, nothing extra."), value: 1 } ]
                            delegate: StyleCard {}
                        }
                    }
                }
            }

            Group {
                visible: Theme.sober
                note: "home"
                lean: -0.6
                title: qsTr("Ground")
                caption: qsTr("Stone by day, Graphite at night.")
                extra: [
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("%1 at night").arg(Theme.moods[Theme.soberNight].name)
                        font.pixelSize: Theme.dp(14)
                        font.weight: Font.Bold
                    },
                    Switch {
                        anchors.verticalCenter: parent.verticalCenter
                        checked: Settings.theme === 0
                        Accessible.name: qsTr("%1 at night").arg(Theme.moods[Theme.soberNight].name)
                        onToggled: Settings.theme = checked ? 0 : 1
                    }
                ]
                RowBase {
                    separator: false
                    content: RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.dp(6)
                        spacing: Theme.dp(12)
                        Repeater {
                            model: ["stone", "graphite"]
                            delegate: SoberCard {}
                        }
                    }
                }
            }

            Group {
                visible: !Theme.sober
                note: "home"
                lean: -0.6
                title: qsTr("Mood")
                caption: qsTr("The paper the whole app is printed on.")
                extra: [
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("%1 at night").arg(Theme.moods[Theme.nightMood].name)
                        font.pixelSize: Theme.dp(14)
                        font.weight: Font.Bold
                    },
                    Switch {
                        anchors.verticalCenter: parent.verticalCenter
                        checked: Settings.theme === 0
                        Accessible.name: qsTr("%1 at night").arg(Theme.moods[Theme.nightMood].name)
                        onToggled: Settings.theme = checked ? 0 : 1
                    }
                ]
                RowBase {
                    separator: false
                    content: [
                        // the day moods, and the night ones under them
                        GridLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.dp(10)
                            Layout.bottomMargin: Theme.dp(4)
                            // (as many to a row as fit, five at most)
                            columns: Math.max(2, Math.min(5, Math.floor((root.paneWidth - Theme.dp(46) + columnSpacing)
                                                                        / (Theme.dp(116) + columnSpacing))))
                            columnSpacing: Theme.dp(12)
                            rowSpacing: Theme.dp(18)
                            Repeater {
                                model: Theme.moodOrder
                                delegate: Postcard {}
                            }
                        },
                        Caption {
                            Layout.fillWidth: true
                            visible: Settings.theme === 0 && Theme.dark && !Theme.chosenDark
                            text: qsTr("%1 for now: the system is in dark mode. %2 comes back with the light.").arg(Theme.moods[Theme.nightMood].name).arg(Theme.moods[Theme.lightMood].name)
                        }
                    ]
                }
            }


            ColumnLayout {
                // (a column of notes: placed as one, like a note)
                readonly property bool isGroup: true
                visible: !Theme.sober
                spacing: Theme.dp(22)

                NoteNotes {}

                TouchNotes {}
            }

            WindowNotes {}

            InterfaceNotes {}
        }
    }

    Component {
        id: playbackPage
        Page {
            Group {
                SwitchRow {
                    separator: false
                    title: qsTr("Continue where you left off")
                    description: qsTr("Videos resume at the position you stopped them. Music always starts from the beginning.")
                    checked: Settings.resumePlayback
                    onToggled: (value) => Settings.resumePlayback = value
                }
                SwitchRow {
                    title: qsTr("Continue with the folder")
                    description: qsTr("A video or song opened on its own is followed by the next ones in its folder, like the episodes of a season.")
                    checked: Settings.folderPlaylist
                    onToggled: (value) => Settings.folderPlaylist = value
                }
                SwitchRow {
                    title: qsTr("Play the next episode")
                    description: qsTr("Near the end of an episode, or in its credits, the next one starts after a short countdown. Skip Intro appears when the video marks its intro as a chapter.")
                    checked: Settings.autoNextEpisode
                    onToggled: (value) => Settings.autoNextEpisode = value
                }
                SwitchRow {
                    title: qsTr("Learn the intro of a series")
                    description: qsTr("Skip an intro by hand in two episodes and Skip Intro appears at that moment in the others.")
                    checked: Settings.learnIntros
                    onToggled: (value) => Settings.learnIntros = value
                }
                RowBase {
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(3)
                            Label { Layout.fillWidth: true; text: qsTr("Repeat") }
                            Caption { Layout.fillWidth: true; text: qsTr("Stays on for the next videos and songs. Also with the repeat button.") }
                        }
                        Segmented {
                            model: [ { text: qsTr("Off"), value: 0 }, { text: qsTr("All"), value: 1 }, { text: qsTr("One"), value: 2 } ]
                            value: Player.repeatMode
                            onPicked: (v) => Player.repeatMode = v
                        }
                    }
                }
            }
        }
    }

    // a row with a title, a description and a control on the right
    component ControlRow: RowBase {
        id: controlRow
        property string title
        property string description
        default property alias control: controlSlot.data
        content: GridLayout {
            id: controlGrid
            Layout.fillWidth: true
            // (the control under its title when the title would be squeezed)
            columns: (parent ? parent.width : width) - controlSlot.implicitWidth >= Theme.dp(200) ? 2 : 1
            columnSpacing: Theme.dp(16)
            rowSpacing: Theme.dp(8)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(3)
                Label { Layout.fillWidth: true; text: controlRow.title; wrapMode: Text.Wrap; elide: Text.ElideNone }
                Caption { Layout.fillWidth: true; text: controlRow.description; visible: text.length > 0 }
            }
            Item {
                id: controlSlot
                implicitWidth: childrenRect.width
                implicitHeight: childrenRect.height
            }
        }
    }

    // one band of the equalizer: drag up and down, ±12 dB, double click resets
    component EqBand: Item {
        id: band
        property int bandIndex: 0
        property real gain: 0
        property string label: ""
        readonly property real range: 12
        readonly property bool active: bandArea.pressed || bandArea.containsMouse
        implicitWidth: Theme.dp(34)
        implicitHeight: Theme.dp(190)

        Label {
            id: gainLabel
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            text: (band.gain > 0 ? "+" : band.gain < 0 ? "−" : "") + Math.abs(band.gain).toFixed(Math.abs(band.gain % 1) > 0 ? 1 : 0)
            font.pixelSize: Theme.dp(11)
            font.weight: Font.Medium
            color: band.active ? Theme.text : Theme.secondary
        }
        Item {
            id: trackArea
            anchors { top: gainLabel.bottom; bottom: freqLabel.top; topMargin: Theme.dp(8); bottomMargin: Theme.dp(8) }
            width: parent.width
            Rectangle {
                id: track
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.dp(4)
                height: parent.height
                radius: width / 2
                color: Theme.track
            }
            // from the 0 dB line to the knob
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.dp(4)
                radius: width / 2
                readonly property real zero: trackArea.height / 2
                readonly property real at: knob.y + knob.height / 2
                y: Math.min(zero, at)
                height: Math.abs(at - zero)
                color: Settings.equalizer ? Theme.accent : Theme.secondary
                opacity: Settings.equalizer ? 1 : 0.5
            }
            Rectangle {
                id: knob
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.dp(18); height: width; radius: width / 2
                y: (1 - (band.gain + band.range) / (2 * band.range)) * (trackArea.height - height)
                color: "white"
                border.width: 1
                border.color: Qt.rgba(0, 0, 0, 0.18)
                scale: bandArea.pressed ? 1.15 : (band.active ? 1.06 : 1)
                Behavior on scale { NumberAnimation { duration: 120 } }
                Behavior on y { enabled: !bandArea.pressed; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            }
            MouseArea {
                id: bandArea
                anchors.fill: parent
                anchors.leftMargin: -Theme.dp(4)
                anchors.rightMargin: -Theme.dp(4)
                hoverEnabled: true
                preventStealing: true
                cursorShape: Qt.SizeVerCursor
                function update(my) {
                    const t = 1 - Math.max(0, Math.min(1, (my - knob.height / 2) / Math.max(1, trackArea.height - knob.height)))
                    Player.setEqualizerBand(band.bandIndex, -band.range + t * 2 * band.range)
                }
                onPressed: (mouse) => update(mouse.y)
                onPositionChanged: (mouse) => { if (pressed) update(mouse.y) }
                onDoubleClicked: Player.setEqualizerBand(band.bandIndex, 0)
            }
        }
        Label {
            id: freqLabel
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            text: band.label
            font.pixelSize: Theme.dp(11)
            color: Theme.secondary
        }
        Accessible.role: Accessible.Slider
        Accessible.name: qsTr("%1 Hz").arg(band.label)
    }

    Component {
        id: audioPage
        Page {
            id: audioPageRoot
            readonly property var t: Player.tuning
            // the devices of the audio driver in use (mpv lists every driver's)
            readonly property var outputs: {
                const all = t.audioDevices || []
                let prefix = t.ao ? t.ao + "/" : ""
                if (!prefix) {
                    const first = all.find(d => d.name !== "auto")
                    prefix = first ? first.name.split("/")[0] + "/" : ""
                }
                return all.filter(d => d.name === "auto" || (prefix && d.name.startsWith(prefix)))
            }
            readonly property string deviceName: {
                const chosen = Settings.audioDevice || "auto"
                if (chosen === "auto")
                    return qsTr("System default")
                const d = outputs.find(o => o.name === chosen) || (t.audioDevices || []).find(o => o.name === chosen)
                return d ? d.description : qsTr("Not connected")
            }
            readonly property var gains: Settings.equalizerGains.split(",").map(Number)
            readonly property string presetName: {
                if (Settings.equalizerPreset === "custom")
                    return qsTr("Custom")
                const p = Player.equalizerPresets.find(e => e.id === Settings.equalizerPreset)
                return p ? p.name : qsTr("Flat")
            }

            GlassMenu {
                id: deviceMenu
                parent: root.contentItem
                themed: true
                width: Theme.dp(340)
                GlassMenu.Header { text: qsTr("Output Device") }
                Repeater {
                    model: audioPageRoot.outputs
                    delegate: GlassMenu.Entry {
                        required property var modelData
                        text: modelData.name === "auto" ? qsTr("System default") : modelData.description
                        checked: (Settings.audioDevice || "auto") === modelData.name
                        onClicked: Settings.audioDevice = modelData.name
                    }
                }
            }
            GlassMenu {
                id: presetMenu
                parent: root.contentItem
                themed: true
                width: Theme.dp(240)
                GlassMenu.Header { text: qsTr("Presets") }
                Repeater {
                    model: Player.equalizerPresets
                    delegate: GlassMenu.Entry {
                        required property var modelData
                        text: modelData.name
                        checked: Settings.equalizerPreset === modelData.id
                        onClicked: Player.setEqualizerPreset(modelData.id)
                    }
                }
            }

            Group {
                title: qsTr("Output")
                ControlRow {
                    separator: false
                    title: qsTr("Output device")
                    description: qsTr("Where Aris plays its sound. System default follows the device chosen in the system.")
                    PillButton {
                        id: deviceButton
                        text: audioPageRoot.deviceName
                        iconText: Icons.chevron_down
                        iconRight: true
                        width: Math.min(implicitWidth, Theme.dp(260))
                        onClicked: deviceMenu.popupAt(deviceButton, 0, deviceButton.height + Theme.dp(6))
                    }
                }
                SwitchRow {
                    visible: Platform.windows
                    title: qsTr("Exclusive mode")
                    description: qsTr("Aris takes the device for itself and sends the sound untouched, without the Windows mixer. Other apps go silent while it plays.")
                    checked: Settings.audioExclusive
                    onToggled: (value) => Settings.audioExclusive = value
                }
                SwitchRow {
                    title: qsTr("Send Dolby and DTS to the receiver")
                    description: qsTr("Passthrough over HDMI or optical: the AV receiver or soundbar decodes Dolby Digital, Dolby TrueHD (Atmos) and DTS itself. The equalizer and night mode do not apply to that audio.")
                    checked: Settings.audioPassthrough
                    onToggled: (value) => Settings.audioPassthrough = value
                }
                ControlRow {
                    title: qsTr("Speakers")
                    description: qsTr("Surround sound is mixed down when there are fewer speakers.")
                    Segmented {
                        model: [ { text: qsTr("Auto"), value: "auto-safe" }, { text: qsTr("Stereo"), value: "stereo" },
                                 { text: "5.1", value: "5.1" }, { text: "7.1", value: "7.1" } ]
                        value: Settings.audioChannels || "auto-safe"
                        onPicked: (v) => Settings.audioChannels = v
                    }
                }
            }

            Group {
                title: qsTr("Sound")
                ControlRow {
                    separator: false
                    title: qsTr("Maximum volume")
                    description: qsTr("Above 100 % quiet recordings get louder; loud ones may distort.")
                    Segmented {
                        model: [ { text: "100 %", value: 100 }, { text: "130 %", value: 130 }, { text: "200 %", value: 200 } ]
                        value: Settings.volumeMax
                        onPicked: (v) => Settings.volumeMax = v
                    }
                }
                ControlRow {
                    title: qsTr("Same loudness for every song")
                    description: qsTr("ReplayGain, from the files' tags: per song, or per album to keep its quiet and loud tracks.")
                    Segmented {
                        model: [ { text: qsTr("Off"), value: 0 }, { text: qsTr("Song"), value: 1 }, { text: qsTr("Album"), value: 2 } ]
                        value: Settings.replayGain
                        onPicked: (v) => Settings.replayGain = v
                    }
                }
                SwitchRow {
                    title: qsTr("Night mode")
                    description: qsTr("Evens out the volume: quiet dialogue louder, loud scenes softer.")
                    checked: Settings.nightMode
                    onToggled: (value) => Settings.nightMode = value
                }
                SwitchRow {
                    title: qsTr("Gapless playback")
                    description: qsTr("Songs follow each other without a pause, as live albums and mixes are meant to be heard.")
                    checked: Settings.gapless
                    onToggled: (value) => Settings.gapless = value
                }
                SwitchRow {
                    title: qsTr("Keep the pitch at other speeds")
                    description: qsTr("Voices sound natural when playing faster or slower.")
                    checked: Settings.pitchCorrection
                    onToggled: (value) => Settings.pitchCorrection = value
                }
            }

            Group {
                title: qsTr("Equalizer")
                SwitchRow {
                    separator: false
                    title: qsTr("Equalizer")
                    description: qsTr("Shapes the sound of everything Aris plays. Double click a band to reset it.")
                    checked: Settings.equalizer
                    onToggled: (value) => Settings.equalizer = value
                }
                RowBase {
                    content: [
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(10)
                            Label { text: qsTr("Preset"); Layout.fillWidth: true }
                            PillButton {
                                id: presetButton
                                text: audioPageRoot.presetName
                                iconText: Icons.chevron_down
                                iconRight: true
                                onClicked: presetMenu.popupAt(presetButton, 0, presetButton.height + Theme.dp(6))
                            }
                            PillButton {
                                text: qsTr("Reset")
                                enabled: audioPageRoot.gains.some(g => g !== 0)
                                opacity: enabled ? 1 : 0.45
                                onClicked: Player.setEqualizerPreset("flat")
                            }
                        },
                        Item {
                            id: eqArea
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.dp(6)
                            implicitHeight: Theme.dp(200)
                            opacity: Settings.equalizer ? 1 : 0.55
                            Behavior on opacity { NumberAnimation { duration: 200 } }

                            // the response: a smooth line through the bands
                            ShaderEffect {
                                id: curve
                                anchors.fill: bands
                                anchors.topMargin: Theme.dp(22)
                                anchors.bottomMargin: Theme.dp(22)
                                readonly property var g: audioPageRoot.gains
                                readonly property color tint: Settings.equalizer ? Theme.accent : Theme.secondary
                                readonly property size size: Qt.size(width, height)
                                readonly property vector4d gainsA: Qt.vector4d(g[0] || 0, g[1] || 0, g[2] || 0, g[3] || 0)
                                readonly property vector4d gainsB: Qt.vector4d(g[4] || 0, g[5] || 0, g[6] || 0, g[7] || 0)
                                readonly property vector2d gainsC: Qt.vector2d(g[8] || 0, g[9] || 0)
                                readonly property real knob: Theme.dp(18)
                                readonly property real lineWidth: Theme.dp(2)
                                readonly property vector4d lineColor: Qt.vector4d(tint.r * 0.9, tint.g * 0.9, tint.b * 0.9, 0.9)
                                readonly property vector4d fillColor: Qt.vector4d(tint.r * 0.12, tint.g * 0.12, tint.b * 0.12, 0.12)
                                readonly property color sep: Theme.separator
                                readonly property vector4d zeroColor: Qt.vector4d(sep.r * sep.a, sep.g * sep.a, sep.b * sep.a, sep.a)
                                fragmentShader: "qrc:/qt/qml/VISIV/shaders/eqcurve.frag.qsb"
                            }

                            Row {
                                id: bands
                                anchors.horizontalCenter: parent.horizontalCenter
                                height: parent.height
                                readonly property real bandWidth: Math.min(Theme.dp(56), eqArea.width / 10)
                                Repeater {
                                    model: Player.equalizerBands
                                    delegate: EqBand {
                                        required property var modelData
                                        required property int index
                                        width: bands.bandWidth
                                        height: bands.height
                                        bandIndex: index
                                        gain: audioPageRoot.gains[index] || 0
                                        label: modelData >= 1000 ? (modelData / 1000) + "K" : String(modelData)
                                    }
                                }
                            }
                        }
                    ]
                }
            }
        }
    }

    Component {
        id: videoPage
        Page {
            Group {
                title: qsTr("Enhancements")
                SwitchRow {
                    separator: false
                    title: qsTr("Super Resolution")
                    description: Platform.mac ? qsTr("Upscales videos smaller than the window on the GPU: Apple’s neural super resolution for videos up to 720p, MetalFX for the rest.")
                                              : qsTr("Upscales videos smaller than the window on the GPU: NVIDIA RTX Video or Intel Video Super Resolution, or the upscaler chosen below. Off, none of them.")
                    checked: Settings.superResolution
                    onToggled: (value) => Settings.superResolution = value
                }
                SwitchRow {
                    visible: Platform.mac || Platform.windows
                    title: qsTr("Smooth motion")
                    description: Platform.mac ? qsTr("Makes a frame between each two with Apple’s frame interpolation, for films and series of up to 30 frames a second. SDR only.")
                                              : qsTr("Takes the judder out of films and series (24 frames a second on a 60 Hz screen), blending frames at the screen’s rate.")
                    checked: Settings.frameInterpolation
                    onToggled: (value) => Settings.frameInterpolation = value
                }
                // Windows: RIFE, downloaded the first time
                SwitchRow {
                    visible: Motion.supported && Settings.frameInterpolation
                    title: qsTr("Smooth motion: best quality")
                    description: Motion.state === "installing" ? qsTr("Downloading… %1 %").arg(Math.round(Motion.progress * 100))
                               : Motion.state === "failed" ? qsTr("%1. Turn it on again to try again.").arg(Motion.error)
                               : Motion.state === "ready" && Motion.note ? Motion.note
                               : Motion.state === "ready" ? qsTr("A neural network (RIFE) makes frames between each two on any GPU, up to the screen’s rate, for videos up to 1440p. RTX Video Super Resolution and RTX HDR rest while it works.")
                               : qsTr("A neural network (RIFE) makes frames between each two on any GPU, up to the screen’s rate, for videos up to 1440p. It downloads %1 MB the first time. RTX Video Super Resolution and RTX HDR rest while it works.").arg(Motion.downloadMegabytes)
                    checked: Settings.motionAi
                    onToggled: (value) => {
                        Settings.motionAi = value
                        if (value && Motion.state !== "ready")
                            Motion.install()
                        else if (!value && Motion.state === "installing")
                            Motion.cancel()
                    }
                }
                SwitchRow {
                    visible: !Platform.mac
                    title: qsTr("RTX Video HDR")
                    description: qsTr("Turns SDR videos into HDR on HDR displays with NVIDIA RTX GPUs.")
                    checked: Settings.rtxHdr
                    onToggled: (value) => Settings.rtxHdr = value
                }
                RowBase {
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(3)
                            Label { Layout.fillWidth: true; text: qsTr("Upscaling") }
                            Caption {
                                Layout.fillWidth: true
                                text: !Settings.superResolution ? qsTr("The player’s own scaling.")
                                      : [Platform.windows || Platform.mac ? qsTr("Super Resolution where the GPU has it, otherwise the player’s own scaling.")
                                                        : qsTr("The player’s own scaling."),
                                       qsTr("AMD FidelityFX Super Resolution: sharp and light, on any GPU."),
                                       qsTr("A neural network: the most detail, for a strong GPU."),
                                       qsTr("Made for animation: clean lines and flat colors.")][Settings.upscaler] || ""
                            }
                        }
                        Segmented {
                            model: [ { text: qsTr("Auto"), value: 0 }, { text: "FSR", value: 1 },
                                     { text: "ArtCNN", value: 2 }, { text: "Anime4K", value: 3 } ]
                            // (Super Resolution off: none of them)
                            value: Settings.superResolution ? Settings.upscaler : -1
                            onPicked: (v) => { Settings.upscaler = v; Settings.superResolution = true }
                        }
                    }
                }
                SwitchRow {
                    title: qsTr("Sharpen")
                    description: qsTr("AMD FidelityFX contrast adaptive sharpening, for soft videos. SDR only.")
                    checked: Settings.sharpen
                    onToggled: (value) => Settings.sharpen = value
                }
                SwitchRow {
                    title: qsTr("Crop black bars")
                    description: qsTr("Black bars recorded in the picture (a widescreen film in a 16:9 frame) are cut away, so it fills a wide screen.")
                    checked: Settings.autoCrop
                    onToggled: (value) => Settings.autoCrop = value
                }
                SwitchRow {
                    title: qsTr("Turn to fit the window")
                    description: qsTr("A tall video in a wide window, or a wide one in a tall window, is turned on its side to fill it.")
                    checked: Settings.autoRotate
                    onToggled: (value) => Player.rotateTo(value ? "auto" : "0")
                }
                InfoRow {
                    title: qsTr("Now")
                    value: [Player.hdrFormat, Player.enhancementStatus].filter((t) => t.length > 0).join(" · ")
                           || (!Player.hasVideo ? qsTr("Nothing playing")
                               : (Platform.windows && !Platform.enhancementsSupported
                                  ? qsTr("Not available on this GPU") : qsTr("Nothing to improve in this video")))
                }
            }

            Group {
                title: qsTr("HDR")
                RowBase {
                    separator: false
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(3)
                            Label { Layout.fillWidth: true; text: qsTr("HDR videos") }
                            Caption {
                                Layout.fillWidth: true
                                text: Settings.hdrMode === 1
                                      ? qsTr("HDR10, HLG and Dolby Vision are sent as they were mastered; the display adapts them.")
                                      : Platform.windows ? qsTr("HDR10, HLG and Dolby Vision are adapted to the peak brightness Windows reports for the display.")
                                      : qsTr("HDR10, HLG and Dolby Vision are adapted to the brightness your display can reach.")
                            }
                        }
                        Segmented {
                            model: [ { text: qsTr("Fit Display"), value: 0 }, { text: qsTr("As Mastered"), value: 1 } ]
                            value: Settings.hdrMode
                            onPicked: (v) => Settings.hdrMode = v
                        }
                    }
                }
                SwitchRow {
                    title: qsTr("Dolby Vision")
                    description: qsTr("Off: Dolby Vision videos play their HDR10 or HLG base layer instead, to compare. Profile 5 videos have none and always use Dolby Vision.")
                    checked: Settings.dolbyVision
                    onToggled: (value) => Settings.dolbyVision = value
                }
                InfoRow {
                    title: qsTr("Display")
                    value: Platform.hdrDisplay ? qsTr("HDR on") : qsTr("SDR: HDR videos are tone mapped")
                }
                Caption {
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.dp(16)
                    Layout.rightMargin: Theme.dp(16)
                    Layout.bottomMargin: Theme.dp(12)
                    visible: Platform.windows && !Platform.hdrDisplay
                    text: qsTr("To see HDR videos in HDR, turn on “Use HDR” in Windows Settings › System › Display.")
                }
            }

            Group {
                SwitchRow {
                    separator: false
                    title: qsTr("Hardware decoding")
                    description: qsTr("Decodes on the GPU. Required for the enhancements to be efficient.")
                    checked: Settings.hardwareDecoding
                    onToggled: (value) => Settings.hardwareDecoding = value
                }
                InfoRow { title: qsTr("Graphics"); value: Platform.gpuName || qsTr("Unknown") }
            }
        }
    }

    // a folder: where it is, Change…, and back to the default
    component FolderRow: RowBase {
        id: folderRow
        property string title
        property string description
        property string path            // the one chosen ("": the default)
        property string defaultPath
        signal chosen(string path)
        content: RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(16)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(3)
                Label { Layout.fillWidth: true; text: folderRow.title }
                Caption { Layout.fillWidth: true; visible: folderRow.description.length > 0; text: folderRow.description }
                Label {
                    Layout.fillWidth: true
                    text: (folderRow.path || folderRow.defaultPath) + (folderRow.path ? "" : "  ·  " + qsTr("default"))
                    color: Theme.secondary
                    font.pixelSize: Theme.dp(12)
                    elide: Text.ElideMiddle
                }
            }
            PillButton {
                visible: folderRow.path.length > 0
                text: qsTr("Default")
                onClicked: folderRow.chosen("")
            }
            PillButton {
                text: qsTr("Change…")
                onClicked: {
                    const dir = Torrents.pickFolder(folderRow.path || folderRow.defaultPath)
                    if (dir.length > 0) folderRow.chosen(dir)
                }
            }
        }
    }

    Component {
        id: networkPage
        Page {
            Group {
                title: qsTr("Add-ons")
                ControlRow {
                    separator: false
                    title: qsTr("Play first")
                    description: [qsTr("Of an add-on's links, Play takes the best picture (4K, HDR, Atmos) with enough people sharing it."),
                                  qsTr("Of an add-on's links, Play takes 1080p or less, the lighter files first."),
                                  qsTr("Of an add-on's links, Play takes the ones that start at once (direct links) first."),
                                  qsTr("Of an add-on's links, Play weighs the picture, how many people share it and the size together: good quality that starts well, without huge files.")][Settings.addonPreference] || ""
                    Segmented {
                        model: [ { text: qsTr("Balanced"), value: 3 }, { text: qsTr("Best picture"), value: 0 }, { text: qsTr("Lighter"), value: 1 }, { text: qsTr("Soonest"), value: 2 } ]
                        value: Settings.addonPreference
                        onPicked: (v) => Settings.addonPreference = v
                    }
                }
            }
            // yt-dlp (and Deno): downloaded here, or the computer's own
            Group {
                title: qsTr("Videos from websites")
                RowBase {
                    separator: false
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(3)
                            Label { Layout.fillWidth: true; text: qsTr("Play videos from websites") }
                            Caption {
                                Layout.fillWidth: true
                                text: Hosts.helperState === "installing" ? qsTr("Downloading… %1 %").arg(Math.round(Hosts.helperProgress * 100))
                                      : Hosts.helperState === "failed" ? qsTr("%1. Try again?").arg(Hosts.helperError)
                                      : Hosts.helperState === "ready" ? (Hosts.helperYouTube ? qsTr("%1 and Deno: links to video sites and YouTube play in Aris, kept up to date.")
                                                                                             : qsTr("%1: links to video sites play in Aris, kept up to date.")).arg(Hosts.helperVersion ? "yt-dlp " + Hosts.helperVersion : "yt-dlp")
                                      : Hosts.helperState === "system" ? qsTr("The yt-dlp on this computer plays links to video sites in Aris.")
                                      : qsTr("Links to video sites and YouTube, played in Aris instead of the browser, with yt-dlp and Deno: free tools, not part of Aris. About %1 MB, from their official releases, each file checked.").arg(Hosts.helperMegabytes)
                            }
                        }
                        PillButton {
                            visible: Hosts.helperState === "installing"
                            text: qsTr("Cancel")
                            onClicked: Hosts.cancelHelper()
                        }
                        PillButton {
                            visible: Hosts.helperState === "ready"
                            text: qsTr("Remove")
                            onClicked: Hosts.removeHelper()
                        }
                        PillButton {
                            visible: Hosts.helperState === "absent" || Hosts.helperState === "failed"
                            accent: true
                            text: Hosts.helperState === "failed" ? qsTr("Try Again") : qsTr("Download")
                            onClicked: Hosts.installHelper()
                        }
                    }
                }
            }
            // the user's own VPN: the torrents only through it
            Group {
                id: vpnGroup
                title: qsTr("Your VPN")
                caption: qsTr("The one you already have, connected in its own app. Aris does not bring one.")
                Component.onCompleted: Vpn.setShown(true)
                Component.onDestruction: Vpn.setShown(false)
                SwitchRow {
                    separator: false
                    title: qsTr("Torrents only through your VPN")
                    description: qsTr("If it disconnects, they stop at once and go on when it is back. The rest of Aris uses the network as the computer does.")
                    checked: Settings.torrentVpn
                    onToggled: (value) => Settings.torrentVpn = value
                }
                RowBase {
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(12)
                        Rectangle {
                            implicitWidth: Theme.dp(10)
                            implicitHeight: width
                            radius: width / 2
                            color: Vpn.current.length > 0 ? "#3FA66B" : Settings.torrentVpn ? "#D9593B" : Theme.alpha(Theme.ink, 0.3)
                        }
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            elide: Text.ElideNone
                            text: Vpn.current.length > 0
                                  ? (Settings.torrentVpn ? qsTr("Torrents go through “%1”.").arg(Vpn.current) : qsTr("“%1” is connected.").arg(Vpn.current))
                                  : Settings.torrentVpn && Settings.torrentVpnName.length > 0 ? qsTr("“%1” is not connected. Torrents wait for it.").arg(Settings.torrentVpnName)
                                  : Settings.torrentVpn ? qsTr("No VPN is connected. Torrents wait for it.")
                                  : qsTr("No VPN is connected.")
                        }
                    }
                }
                // which one (when there is more than one, or one chosen)
                RowBase {
                    id: vpnWhich
                    readonly property var names: {
                        const all = Vpn.connections.map(c => c.name)
                        return Settings.torrentVpnName.length > 0 && all.indexOf(Settings.torrentVpnName) < 0 ? all.concat([Settings.torrentVpnName]) : all
                    }
                    visible: Settings.torrentVpn && (names.length > 1 || Settings.torrentVpnName.length > 0)
                    content: ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(8)
                        Label { Layout.fillWidth: true; text: qsTr("Which one") }
                        Caption { Layout.fillWidth: true; text: qsTr("If one is your work’s, choose the other.") }
                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.dp(6)
                            NoteChip {
                                text: qsTr("The one connected")
                                selected: Settings.torrentVpnName === ""
                                Accessible.role: Accessible.RadioButton
                                onClicked: Settings.torrentVpnName = ""
                            }
                            Repeater {
                                model: vpnWhich.names
                                delegate: NoteChip {
                                    required property string modelData
                                    text: modelData
                                    selected: Settings.torrentVpnName === modelData
                                    Accessible.role: Accessible.RadioButton
                                    onClicked: Settings.torrentVpnName = modelData
                                }
                            }
                        }
                    }
                }
            }
            Group {
                title: qsTr("Torrents")
                ControlRow {
                    separator: false
                    title: qsTr("Torrents")
                    description: Settings.torrentStorage === 0
                                 ? qsTr("Only what you watch, and a little ahead, is fetched into a cache that is emptied whenever Aris closes. Nothing more is fetched once it stops playing.")
                                 : qsTr("The torrent is downloaded into a folder while it plays, and stays there. When it stops playing it stops downloading, and goes on the next time.")
                    Segmented {
                        model: [ { text: qsTr("Stream"), value: 0 }, { text: qsTr("Download"), value: 1 } ]
                        value: Settings.torrentStorage
                        onPicked: (v) => Settings.torrentStorage = v
                    }
                }
                ControlRow {
                    visible: Settings.torrentStorage === 0
                    title: qsTr("Cache size")
                    description: qsTr("When it is full, the torrents watched longest ago go first. The one playing is never cut.")
                    Segmented {
                        model: [ { text: "2 GB", value: 2 }, { text: "5 GB", value: 5 }, { text: "10 GB", value: 10 },
                                 { text: "25 GB", value: 25 }, { text: qsTr("No limit"), value: 0 } ]
                        value: Settings.torrentCacheLimit
                        onPicked: (v) => Settings.torrentCacheLimit = v
                    }
                }
                FolderRow {
                    visible: Settings.torrentStorage === 0
                    title: qsTr("Cache folder")
                    description: Platform.windows
                                 ? qsTr("By default in Windows' temporary folder. Emptied when Aris closes, and the next time it starts if it could not.")
                                 : qsTr("Emptied when Aris closes, and the next time it starts if it could not.")
                    path: Settings.torrentCacheFolder
                    defaultPath: Torrents.defaultCacheFolder
                    onChosen: (p) => { Torrents.clearCache(); Settings.torrentCacheFolder = p }
                }
                RowBase {
                    visible: Settings.torrentStorage === 0
                    Component.onCompleted: Torrents.refreshCacheSize()
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        Label { Layout.fillWidth: true; text: qsTr("In the cache") }
                        Label { text: Theme.formatSize(Torrents.cacheSize); color: Theme.secondary }
                        PillButton {
                            text: qsTr("Empty Now")
                            enabled: Torrents.cacheSize > 0
                            onClicked: Torrents.clearCache()
                        }
                    }
                }
                FolderRow {
                    visible: Settings.torrentStorage === 1
                    title: qsTr("Download folder")
                    description: qsTr("Each torrent gets a folder of its own inside it.")
                    path: Settings.torrentDownloadFolder
                    defaultPath: Torrents.defaultDownloadFolder
                    onChosen: (p) => Settings.torrentDownloadFolder = p
                }
                SwitchRow {
                    title: qsTr("No sharing")
                    description: Settings.torrentNoSharing
                                 ? qsTr("Download only: Aris sends no pieces to other peers. Torrents with few seeds may load more slowly, since peers favor those who share back. Your address is still seen in the swarm.")
                                 : qsTr("While a torrent plays, Aris shares the pieces it has with other peers, as BitTorrent does.")
                    checked: Settings.torrentNoSharing
                    onToggled: (value) => Settings.torrentNoSharing = value
                }
                ControlRow {
                    visible: !Settings.torrentNoSharing
                    title: qsTr("Upload limit")
                    description: qsTr("How fast Aris shares with other peers.")
                    Segmented {
                        model: [ { text: qsTr("No limit"), value: 0 }, { text: "100 KB/s", value: 100 },
                                 { text: "500 KB/s", value: 500 }, { text: "2 MB/s", value: 2000 } ]
                        value: Settings.torrentUploadLimit
                        onPicked: (v) => Settings.torrentUploadLimit = v
                    }
                }
                // Linux: the port, kept, and how to open it in the firewall
                ControlRow {
                    id: portRow
                    visible: !Platform.windows && Settings.torrentPort > 0
                    readonly property string command: "sudo ufw allow " + Settings.torrentPort
                    title: qsTr("Port for peers")
                    description: qsTr("Peers reach %1 on port %2. If your firewall turns away incoming connections (ufw does on CachyOS and other distributions), torrents find fewer peers: open the port with “%3”.")
                                 .arg(Theme.appName).arg(Settings.torrentPort).arg(portRow.command)
                    PillButton {
                        text: portCopied.running ? qsTr("Copied") : qsTr("Copy Command")
                        onClicked: { portClip.text = portRow.command; portClip.selectAll(); portClip.copy(); portCopied.restart() }
                    }
                    TextEdit { id: portClip; visible: false }
                    Timer { id: portCopied; interval: 1500 }
                }
            }
            Caption {
                Layout.fillWidth: true
                Layout.leftMargin: Theme.dp(4)
                text: Theme.keys(qsTr("Open a magnet link with Open URL (Ctrl+U), or a .torrent file like any other file. Stream or Download, and the folders, apply to the next torrent opened; sharing changes at once."))
            }
        }
    }

    Component {
        id: subtitlesPage
        Page {
            id: subsPage
            property string user: Settings.openSubtitlesUser
            property string password: ""
            property string signInError: ""
            Connections {
                target: Subtitles
                function onSignInFailed(why) { subsPage.signInError = why }
                function onAccountChanged() { if (Subtitles.account) { subsPage.password = ""; subsPage.signInError = "" } }
            }
            // how they look: a style, a color, a typeface, a background
            Group {
                title: qsTr("How they look")
                caption: qsTr("While a video plays: Subtitles and audio › How they look.")
                RowBase {
                    separator: false
                    content: [
                        // a frame with the subtitle on it, as it will look
                        Rectangle {
                            id: subSample
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.round(width * 0.3)
                            radius: Theme.dp(18)
                            clip: true
                            color: "#2B3550"
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#7FA6C9" }
                                GradientStop { position: 0.55; color: "#E7B98C" }
                                GradientStop { position: 0.56; color: "#3E5A4A" }
                                GradientStop { position: 1.0; color: "#22322A" }
                            }
                            readonly property string line: qsTr("Did you hear that? Someone is at the door.")
                            readonly property string family: Settings.subtitleFont === "serif" ? "Georgia" : Settings.subtitleFont === "mono" ? "Courier New"
                                                            : Settings.subtitleFont === "comic" ? "Comic Sans MS" : Theme.fontFamily
                            function lum(c) { return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
                            readonly property color chosen: Settings.subtitleColor
                            readonly property color boxInk: Settings.subtitleBack === "paper" ? (lum(chosen) > 0.62 ? "#1F1B24" : chosen)
                                                                                           : (lum(chosen) < 0.3 ? "#FFFFFF" : chosen)
                            // outline, or on a band
                            Rectangle {
                                visible: Settings.subtitleStyle !== "bubble"
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: parent.height * 0.1
                                width: sampleText.implicitWidth + (Settings.subtitleStyle === "box" ? Theme.dp(22) : 0)
                                height: sampleText.implicitHeight + (Settings.subtitleStyle === "box" ? Theme.dp(10) : 0)
                                radius: Theme.dp(4)
                                color: Settings.subtitleStyle !== "box" ? "transparent"
                                       : Settings.subtitleBack === "black" ? "#000000" : Settings.subtitleBack === "paper" ? "#F2FBF8F3" : "#C0140F1C"
                                Text {
                                    id: sampleText
                                    anchors.centerIn: parent
                                    text: subSample.line
                                    color: Settings.subtitleStyle === "box" ? subSample.boxInk : Settings.subtitleColor
                                    style: Settings.subtitleStyle === "box" ? Text.Normal : Text.Outline
                                    styleColor: "#000000"
                                    font.family: subSample.family
                                    font.pixelSize: Math.max(13, subSample.height * 0.12)
                                    font.weight: Font.DemiBold
                                }
                            }
                            SubtitleBubble {
                                visible: Settings.subtitleStyle === "bubble"
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: parent.height * 0.08
                                text: subSample.line
                                frameHeight: subSample.height * 2.4
                            }
                        },
                        ChoiceLine {
                            label: qsTr("Style")
                            model: [ { text: qsTr("Outline"), value: "outline" }, { text: qsTr("Box"), value: "box" },
                                     { text: qsTr("Bubble"), value: "bubble" } ]
                            value: Settings.subtitleStyle
                            onPicked: (v) => Settings.subtitleStyle = v
                        },
                        // the letters' color: swatches
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(12)
                            Label {
                                Layout.preferredWidth: Theme.dp(78)
                                text: qsTr("Color")
                                font.pixelSize: Theme.dp(13.5)
                                font.weight: Font.Bold
                            }
                            Repeater {
                                model: [ { c: "#FFFFFF", t: qsTr("White") }, { c: "#FFF1CF", t: qsTr("Cream") }, { c: "#FFE45C", t: qsTr("Yellow") },
                                         { c: "#A9E1FF", t: qsTr("Sky") }, { c: "#FFC4DD", t: qsTr("Pink") }, { c: "#BDF3D2", t: qsTr("Mint") },
                                         { c: "#1F1B24", t: qsTr("Ink") } ]
                                delegate: T.AbstractButton {
                                    id: swatch
                                    required property var modelData
                                    readonly property bool selected: Settings.subtitleColor.toUpperCase() === modelData.c
                                    implicitWidth: Theme.dp(30)
                                    implicitHeight: Theme.dp(30)
                                    hoverEnabled: true
                                    Accessible.role: Accessible.RadioButton
                                    Accessible.name: modelData.t
                                    Accessible.checked: selected
                                    background: Rectangle {
                                        radius: width / 2
                                        color: swatch.modelData.c
                                        border.width: swatch.selected ? Theme.dp(3) : Theme.dp(1)
                                        border.color: swatch.selected ? Theme.ink : Theme.alpha(Theme.ink, 0.25)
                                        scale: swatch.hovered ? 1.08 : 1
                                        Behavior on scale { NumberAnimation { duration: 120 } }
                                    }
                                    onClicked: Settings.subtitleColor = modelData.c
                                    Tip { text: swatch.modelData.t; visible: swatch.hovered; delay: 400; y: parent.height + Theme.dp(6) }
                                }
                            }
                            Item { Layout.fillWidth: true }
                        },
                        ChoiceLine {
                            label: qsTr("Typeface")
                            model: [ { text: qsTr("Sans"), value: "sans" }, { text: qsTr("Serif"), value: "serif" },
                                     { text: qsTr("Typewriter"), value: "mono" }, { text: qsTr("Comic"), value: "comic" } ]
                            value: Settings.subtitleFont
                            onPicked: (v) => Settings.subtitleFont = v
                        },
                        ChoiceLine {
                            visible: Settings.subtitleStyle !== "outline"
                            label: qsTr("Behind")
                            model: [ { text: qsTr("Dark"), value: "dark" }, { text: qsTr("Black"), value: "black" },
                                     { text: qsTr("Paper"), value: "paper" } ]
                            value: Settings.subtitleBack
                            onPicked: (v) => Settings.subtitleBack = v
                        }
                    ]
                }
                SwitchRow {
                    title: qsTr("Also on tracks with their own look")
                    description: qsTr("Most anime. The signs translated on the picture stay as they are.")
                    checked: !Settings.subtitleOwnLook
                    onToggled: (value) => Settings.subtitleOwnLook = !value
                }
            }
            Group {
                title: qsTr("Online")
                caption: qsTr("While a video plays: Subtitles and audio › Find Online. What you choose is saved beside the video, named like it, so it is there next time.")
                TextRow {
                    separator: false
                    title: qsTr("OpenSubtitles API key")
                    description: qsTr("Free with an OpenSubtitles.com account (API consumers, in your profile). The add-ons that offer subtitles are asked without one.")
                    placeholder: qsTr("API key")
                    secret: true
                    text: Settings.openSubtitlesKey
                    onChanging: (t) => Settings.openSubtitlesKey = t.trim()
                }
                InfoRow {
                    visible: Subtitles.account.length > 0
                    title: qsTr("Signed in")
                    value: Subtitles.account
                }
                ControlRow {
                    visible: Subtitles.account.length > 0
                    title: qsTr("Sign out of OpenSubtitles")
                    PillButton { text: qsTr("Sign Out"); onClicked: Subtitles.signOut() }
                }
                TextRow {
                    visible: Subtitles.openSubtitles && Subtitles.account.length === 0
                    title: qsTr("OpenSubtitles account")
                    description: qsTr("Optional: signed in, more subtitles can be downloaded each day. The password is not kept.")
                    placeholder: qsTr("Name")
                    text: subsPage.user
                    onChanging: (t) => subsPage.user = t
                }
                TextRow {
                    visible: Subtitles.openSubtitles && Subtitles.account.length === 0
                    title: qsTr("Password")
                    placeholder: qsTr("Password")
                    secret: true
                    text: subsPage.password
                    onChanging: (t) => subsPage.password = t
                }
                ControlRow {
                    visible: Subtitles.openSubtitles && Subtitles.account.length === 0
                    title: subsPage.signInError.length > 0 ? subsPage.signInError : qsTr("Sign in to OpenSubtitles")
                    PillButton {
                        accent: true
                        text: Subtitles.signingIn ? qsTr("Signing In…") : qsTr("Sign In")
                        enabled: !Subtitles.signingIn && subsPage.user.length > 0 && subsPage.password.length > 0
                        opacity: enabled ? 1 : 0.5
                        onClicked: { subsPage.signInError = ""; Subtitles.signIn(subsPage.user, subsPage.password) }
                    }
                }
            }
        }
    }

    // ---- Reading: translating comics, its downloads and what it keeps ----
    function sizeText(bytes) {
        return bytes >= 1e9 ? (bytes / 1e9).toFixed(1) + " GB" : bytes >= 1e6 ? Math.round(bytes / 1e6) + " MB"
             : bytes > 0 ? "<1 MB" : "0 MB"
    }
    Component {
        id: readingPage
        Page {
            Group {
                title: qsTr("Translating comics")
                caption: Lens.supported ? qsTr("%1 reads a page's bubbles and letters them again in your language, on this computer. Nothing leaves it.").arg(Theme.appName)
                                        : qsTr("On Windows and Mac for now.")
                SwitchRow {
                    separator: false
                    enabled: Lens.supported
                    title: qsTr("Translate in Read")
                    description: qsTr("Off, Read has no Translate and nothing of it runs. What you downloaded stays until you remove it.")
                    checked: Lens.supported && Lens.enabled
                    onToggled: (value) => Lens.enabled = value
                }
                SwitchRow {
                    visible: Lens.supported
                    enabled: Lens.enabled
                    title: qsTr("Bring Back the Drawing")
                    description: qsTr("Words over a drawing or shading are wiped and the drawing under them put back, as if they were never there. Slower. Off, a plain patch of the color around them covers them.")
                    checked: Lens.fineCleaning
                    onToggled: (value) => Lens.fineCleaning = value
                }
                TextRow {
                    visible: Lens.supported
                    title: qsTr("Your own translator")
                    description: qsTr("The address of one you run yourself, like Ollama (http://localhost:11434) or LM Studio (http://localhost:1234). Only the words go there.")
                    placeholder: "http://localhost:11434"
                    text: Lens.serverUrl
                    onEdited: (t) => Lens.serverUrl = t.trim()
                }
                TextRow {
                    visible: Lens.supported && Lens.serverUrl.length > 0
                    title: qsTr("Its model")
                    description: qsTr("The name it has there, like qwen3.5:9b.")
                    placeholder: "qwen3.5:9b"
                    text: Lens.serverModel
                    onEdited: (t) => Lens.serverModel = t.trim()
                }
            }
            Group {
                id: downloaded
                visible: Lens.supported
                title: qsTr("What it downloaded")
                caption: qsTr("What translating comics keeps on this computer. Anything removed comes back the next time you translate, in Read.")
                // (read again whenever any of it changes)
                readonly property var sizes: {
                    Lens.kits; Lens.state; Lens.device
                    return { all: Lens.diskBytes(""), lens: Lens.diskBytes("lens"), fast: Lens.diskBytes("fast"),
                             careful: Lens.diskBytes("careful"), pages: Lens.cacheBytes() }
                }
                ControlRow {
                    separator: false
                    title: qsTr("Reading the pages")
                    description: Lens.state === "installing" ? qsTr("Downloading… %1 %").arg(Math.round(Lens.progress * 100))
                                 : Lens.state === "failed" ? Lens.error
                                 : Lens.kits.indexOf("lens") >= 0 ? qsTr("Finds the words, reads them and wipes them. %1.").arg(root.sizeText(downloaded.sizes.lens))
                                 : qsTr("Not downloaded.")
                }
                ControlRow {
                    title: qsTr("Fast translator")
                    description: Lens.kits.indexOf("fast") >= 0 ? qsTr("Hy-MT2-1.8B (Tencent). %1.").arg(root.sizeText(downloaded.sizes.fast)) : qsTr("Not downloaded.")
                    PillButton {
                        visible: Lens.kits.indexOf("fast") >= 0 && Lens.state !== "installing"
                        text: qsTr("Remove")
                        onClicked: Lens.remove("fast")
                    }
                }
                ControlRow {
                    title: qsTr("Careful translator")
                    description: Lens.kits.indexOf("careful") >= 0 ? qsTr("Qwen3.5-4B (Alibaba). %1.").arg(root.sizeText(downloaded.sizes.careful)) : qsTr("Not downloaded.")
                    PillButton {
                        visible: Lens.kits.indexOf("careful") >= 0 && Lens.state !== "installing"
                        text: qsTr("Remove")
                        onClicked: Lens.remove("careful")
                    }
                }
                ControlRow {
                    title: qsTr("Pages read and translated")
                    description: qsTr("Kept so a page is read only once. %1.").arg(root.sizeText(downloaded.sizes.pages))
                    PillButton {
                        visible: downloaded.sizes.pages > 0
                        text: qsTr("Clear")
                        onClicked: Lens.clearCache()
                    }
                }
                ControlRow {
                    title: qsTr("All of it")
                    description: downloaded.sizes.all + downloaded.sizes.pages > 0
                                 ? qsTr("The reader, the translators and the pages: %1 in all.").arg(root.sizeText(downloaded.sizes.all + downloaded.sizes.pages))
                                 : qsTr("Nothing on this computer.")
                    PillButton {
                        visible: downloaded.sizes.all + downloaded.sizes.pages > 0 && Lens.state !== "installing"
                        text: qsTr("Remove All")
                        onClicked: Lens.remove("")
                    }
                }
            }
        }
    }

    Component {
        id: shortcutsPage
        Page {
            Group {
                InfoRow { separator: false; title: qsTr("Play / pause"); value: qsTr("Space or K") }
                InfoRow { title: qsTr("Back / forward 10 s"); value: "← / →" }
                InfoRow { title: qsTr("Back / forward 1 min"); value: Theme.keys("Shift+← / Shift+→") }
                InfoRow { title: qsTr("Go to 0 %, 10 % … 90 %"); value: "0 … 9" }
                InfoRow { title: qsTr("Jump to time"); value: Theme.keys("Ctrl+T") }
                InfoRow { title: qsTr("Previous / next frame"); value: ", / ." }
                InfoRow { title: qsTr("Previous / next item"); value: "P / N" }
                InfoRow { title: qsTr("Previous / next chapter"); value: "Page Up / Page Down" }
                InfoRow { title: qsTr("Slower / faster / normal speed"); value: "[ / ] / Backspace" }
                InfoRow { title: qsTr("A-B loop"); value: "L" }
            }
            Group {
                InfoRow { separator: false; title: qsTr("Volume"); value: "↑ / ↓" }
                InfoRow { title: qsTr("Mute"); value: "M" }
                InfoRow { title: qsTr("Audio delay − / +"); value: Theme.keys("J / Shift+J") }
                InfoRow { title: qsTr("Subtitle delay − / +"); value: "G / H" }
                InfoRow { title: qsTr("Show / hide subtitles"); value: "V" }
            }
            Group {
                InfoRow { separator: false; title: qsTr("Full screen"); value: "F" }
                InfoRow { title: qsTr("Picture in picture"); value: Theme.keys("Ctrl+Shift+P") }
                InfoRow { title: qsTr("Aspect ratio"); value: "A" }
                InfoRow { title: qsTr("Fit / fill the window"); value: "Z" }
                InfoRow { title: qsTr("Rotate"); value: "R" }
                InfoRow { title: qsTr("Screenshot (with / without subtitles)"); value: Theme.keys("S / Shift+S") }
                InfoRow { title: qsTr("Media information"); value: Theme.keys("Ctrl+I") }
            }
            Group {
                InfoRow { separator: false; title: qsTr("Open file"); value: Theme.keys("Ctrl+O") }
                InfoRow { title: qsTr("Open folder"); value: Theme.keys("Ctrl+Shift+O") }
                InfoRow { title: qsTr("Open URL"); value: Theme.keys("Ctrl+U") }
                InfoRow { title: qsTr("Settings"); value: Theme.keys("Ctrl+,") }
                InfoRow { title: qsTr("Quit"); value: Theme.keys("Ctrl+Q") }
            }
        }
    }

    Component {
        id: aboutPage
        Page {
            Group {
                InfoRow { separator: false; title: "Aris Player"; value: qsTr("Version %1").arg(Platform.version) }
                InfoRow { title: qsTr("Playback engine"); value: "mpv (libmpv)" }
                InfoRow { title: qsTr("Interface"); value: "Qt Quick" }
                InfoRow { title: qsTr("Made by"); value: "Seyven" }
                // (is this the author's copy? an official build carries the
                // author's signature; a modified one does not)
                InfoRow {
                    title: qsTr("This copy")
                    value: Release.build === "official" ? qsTr("Official, signed by Seyven")
                         : Release.build === "unofficial" ? qsTr("Not official: modified, or from somewhere else")
                         : Release.build === "checking" ? qsTr("Checking…")
                         : qsTr("Built from the source")
                    valueColor: Release.build === "unofficial" ? Theme.sections.video.deep : Theme.secondary
                }
                RowBase {
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(10)
                        Caption {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: qsTr("© 2026 Seyven. Free software under the GPL 3. Only copies from the official page are official.")
                        }
                        PillButton { text: qsTr("License"); onClicked: Release.openTerms() }
                        PillButton { text: qsTr("Third-Party Notices"); onClicked: Release.openNotices() }
                    }
                }
                // (the only place of the app that asks: nothing comes of it,
                // and nothing is missing without it)
                RowBase {
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(3)
                            Label { Layout.fillWidth: true; text: qsTr("Support the project") }
                            Caption {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                text: qsTr("One person makes Aris Player, with no ads. If it keeps you company, you can help it go on. It unlocks nothing: you already have it all.")
                            }
                        }
                        PillButton { text: "Ko-fi"; onClicked: Release.openSupport() }
                    }
                }
            }
            // the same video on two monitors, to compare them (VsNote)
            Group {
                visible: Platform.windows || Platform.mac
                note: "settings"
                title: qsTr("VS mode")
                caption: qsTr("To compare two monitors: the same video on both, in sync, each with the picture made for it (its HDR, its brightness), without mirroring the screen.")
                SwitchRow {
                    separator: false
                    title: qsTr("VS button in the player")
                    description: qsTr("It opens a note with what each monitor is, the picture untouched and test pictures. The sound comes from the main one.")
                    checked: Settings.labsVersus
                    onToggled: (value) => { Settings.labsVersus = value; if (!value) Mirror.stop() }
                }
                SwitchRow {
                    visible: Settings.labsVersus
                    title: qsTr("VS over the whole monitor")
                    description: Platform.mac ? qsTr("Over its menu bar and Dock too. Off, they stay and other windows can go over it: that monitor is still yours to use. A double click on the picture switches between the two.")
                                 : qsTr("Over its taskbar too. Off, the taskbar stays and other windows can go over it: that monitor is still yours to use. A double click on the picture switches between the two.")
                    checked: Settings.labsVersusFull
                    onToggled: (value) => Settings.labsVersusFull = value
                }
            }
            // new versions (Windows: found, downloaded and installed from here)
            Group {
                visible: Updater.supported
                RowBase {
                    separator: false
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        readonly property string st: Updater.state
                        readonly property bool busy: st === "checking" || st === "downloading" || st === "installing"
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(3)
                            Label { Layout.fillWidth: true; text: qsTr("Updates") }
                            Caption {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                readonly property string st: Updater.state
                                text: st === "checking" ? qsTr("Looking for a new version…")
                                      : st === "current" ? qsTr("%1 %2 is the latest version.").arg(Theme.appName).arg(Updater.currentVersion)
                                      : st === "available" ? qsTr("%1 %2 is ready to install.").arg(Theme.appName).arg(Updater.latestVersion)
                                                             + (Updater.full ? " " + qsTr("It is the full installer (a new playback engine).") : "")
                                                             + (Updater.notes ? "\n" + Updater.notes : "")
                                      : st === "downloading" ? qsTr("Downloading… %1 %").arg(Math.round(Updater.progress * 100))
                                      : st === "installing" ? qsTr("Installing: %1 closes and opens again in a moment.").arg(Theme.appName)
                                      : st === "error" ? Updater.error
                                      : qsTr("Version %1. Settings, library and playlists stay through updates.").arg(Updater.currentVersion)
                            }
                        }
                        PillButton {
                            readonly property bool ready: Updater.state === "available"
                            accent: ready
                            enabled: !parent.busy
                            opacity: enabled ? 1 : 0.5
                            text: ready ? qsTr("Update to %1").arg(Updater.latestVersion) : qsTr("Check Now")
                            onClicked: ready ? Updater.install() : Updater.check(true)
                        }
                    }
                }
                SwitchRow {
                    title: qsTr("Look for updates automatically")
                    description: qsTr("Every time %1 opens, and twice a day while it stays open: a note says what is new. Nothing is installed until you say so.").arg(Theme.appName)
                    checked: Settings.autoUpdate
                    onToggled: (value) => Settings.autoUpdate = value
                }
                TextRow {
                    // (only a private copy needs one)
                    visible: Settings.updateToken !== "" || Updater.state === "error"
                    title: qsTr("Access key")
                    description: qsTr("Only for private versions: a read-only GitHub key for them. Without one, updates come from the public page.")
                    secret: true
                    placeholder: "github_pat_…"
                    text: Settings.updateToken
                    onEdited: (value) => {
                        if (value.trim() === Settings.updateToken)
                            return
                        Settings.updateToken = value.trim()
                        if (value.trim().length > 0)
                            Updater.check(true)
                    }
                }
            }
            Group {
                visible: !Updater.supported
                RowBase {
                    separator: false
                    content: RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(16)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(3)
                            Label { Layout.fillWidth: true; text: qsTr("Updates") }
                            Caption {
                                Layout.fillWidth: true
                                text: qsTr("New versions come as one installer (ARIS-Setup). Run it over this one: settings, library and playlists stay.")
                            }
                        }
                        PillButton { text: qsTr("Check for Updates"); onClicked: Platform.openReleases() }
                    }
                }
            }
        }
    }
}
