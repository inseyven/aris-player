// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the introduction, the first time ARIS opens (and from Settings ›
// General): a few notes that show what it does and let it be set up right
// there — its paper, the folders of the library, the picture, opening
// everything, add-ons
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root
    onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))

    parent: T.Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(Theme.dp(780), (parent ? parent.width : 800) - Theme.dp(48))
    height: Math.min(Theme.dp(560), (parent ? parent.height : 600) - Theme.dp(48))
    padding: 0
    modal: true
    focus: true
    closePolicy: T.Popup.CloseOnEscape
    onClosed: Settings.introSeen = true
    onAboutToShow: page = 0

    // the pages (the picture only says what this computer can do)
    readonly property var pages: ["welcome", "mood", "library", "picture", "open", "addons"]
    // each page a note of a section's color
    readonly property var pageSections: ["home", "settings", "music", "video", "explore", "lists"]
    readonly property var sec: Theme.section(pageSections[page])
    property int page: 0
    property int direction: 1
    function go(i) {
        if (i < 0 || i >= pages.length)
            return
        direction = i > page ? 1 : -1
        page = i
    }
    readonly property bool last: page === pages.length - 1

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 220; easing.type: Easing.OutQuad }
        NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 380; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 160; easing.type: Easing.InQuad }
        NumberAnimation { property: "scale"; from: 1; to: 0.97; duration: 160; easing.type: Easing.InQuad }
    }
    T.Overlay.modal: Rectangle {
        radius: Theme.mainCorner
        color: Qt.rgba(0.12, 0.09, 0.08, 0.4)
    }

    background: Item {
        PaperNote {
            anchors.fill: parent
            cornerRadius: Theme.dp(30)
            printColor: root.sec.deep
        }
        // a strip of tape in the page's color
        Rectangle {
            x: parent.width / 2 - width / 2
            y: -Theme.dp(12)
            width: Theme.dp(96)
            height: Theme.dp(26)
            radius: Theme.dp(3)
            rotation: -2
            antialiasing: true
            color: Theme.alpha(root.sec.fill, 0.92)
            Behavior on color { ColorAnimation { duration: 300 } }
        }
    }

    contentItem: Item {
        Keys.onLeftPressed: root.go(root.page - 1)
        Keys.onRightPressed: root.go(root.page + 1)

        // ---- the pages ----
        Item {
            id: stage
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: footer.top }
            anchors.margins: Theme.dp(40)
            anchors.bottomMargin: Theme.dp(12)
            clip: true

            Repeater {
                model: [welcomePage, moodPage, libraryPage, picturePage, openPage, addonsPage]
                delegate: Loader {
                    required property var modelData
                    required property int index
                    readonly property bool current: index === root.page
                    width: stage.width
                    height: stage.height
                    sourceComponent: modelData
                    active: Math.abs(index - root.page) <= 1
                    opacity: current ? 1 : 0
                    visible: opacity > 0.01
                    x: current ? 0 : (index < root.page ? -1 : 1) * Theme.dp(40)
                    Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutQuad } }
                    Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                }
            }
        }

        // ---- where you are, and the way on ----
        RowLayout {
            id: footer
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            anchors.margins: Theme.dp(28)
            anchors.leftMargin: Theme.dp(40)
            height: Theme.dp(40)
            spacing: Theme.dp(10)
            Row {
                spacing: Theme.dp(7)
                Repeater {
                    model: root.pages.length
                    delegate: Rectangle {
                        required property int index
                        anchors.verticalCenter: parent.verticalCenter
                        width: index === root.page ? Theme.dp(22) : Theme.dp(7)
                        height: Theme.dp(7)
                        radius: height / 2
                        color: index === root.page ? root.sec.deep : Theme.alpha(Theme.ink, 0.18)
                        Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                        TapHandler { onTapped: root.go(index) }
                    }
                }
            }
            Item { Layout.fillWidth: true }
            T.AbstractButton {
                id: skip
                visible: !root.last
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                implicitWidth: skipLabel.implicitWidth + Theme.dp(20)
                implicitHeight: Theme.dp(36)
                Accessible.name: qsTr("Skip")
                onClicked: root.close()
                background: Item {}
                contentItem: Label {
                    id: skipLabel
                    text: qsTr("Skip")
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    color: skip.hovered ? Theme.ink : Theme.inkSoft
                }
            }
            PillButton {
                visible: root.page > 0
                implicitHeight: Theme.dp(36)
                text: qsTr("Back")
                onClicked: root.go(root.page - 1)
            }
            PillButton {
                accent: true
                implicitHeight: Theme.dp(36)
                text: root.page === 0 ? qsTr("Get Started") : root.last ? qsTr("Start Using %1").arg(Theme.appName) : qsTr("Continue")
                onClicked: root.last ? root.close() : root.go(root.page + 1)
            }
        }
    }

    // ---- the pieces of a page ----
    component Eyebrow: Label {
        font.pixelSize: Theme.dp(12)
        font.weight: Font.ExtraBold
        font.letterSpacing: Theme.dp(1.2)
        color: root.sec.deep
    }
    component Heading: Label {
        Layout.fillWidth: true
        font.family: Theme.displayFamily
        font.pixelSize: Theme.dp(32)
        font.weight: Font.Bold
        font.letterSpacing: -0.025 * Theme.dp(32)
        color: Theme.ink
        wrapMode: Text.Wrap
    }
    component Body: Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        lineHeight: 1.25
        font.pixelSize: Theme.dp(14.5)
        color: Theme.inkSoft
    }
    component Switch: T.Switch {
        id: sw
        implicitWidth: Theme.dp(42)
        implicitHeight: Theme.dp(26)
        focusPolicy: Qt.StrongFocus
        indicator: SoftRect {
            anchors.fill: parent
            radius: Theme.pill(height)
            color: sw.checked ? Theme.accentSurface : Theme.off
            border.width: sw.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.alpha(Theme.accent, 0.5)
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
    // a line with a switch
    component Toggle: RowLayout {
        id: toggle
        property string title
        property string detail
        property bool checked
        signal toggled(bool on)
        Layout.fillWidth: true
        spacing: Theme.dp(14)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(2)
            Label { Layout.fillWidth: true; text: toggle.title; font.weight: Font.DemiBold }
            Label { Layout.fillWidth: true; text: toggle.detail; visible: text.length > 0; wrapMode: Text.Wrap; font.pixelSize: Theme.dp(12); color: Theme.secondary }
        }
        Switch {
            checked: toggle.checked
            Accessible.name: toggle.title
            onToggled: toggle.toggled(checked)
        }
    }

    // ---- 1. welcome ----
    Component {
        id: welcomePage
        Item {
            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width, Theme.dp(560))
                spacing: Theme.dp(14)
                ArisMark {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: Theme.dp(112)
                    Layout.preferredHeight: Theme.dp(112)
                    size: Theme.dp(112)
                    // (it settles in)
                    scale: 0.8
                    opacity: 0
                    Component.onCompleted: { scale = 1; opacity = 1 }
                    Behavior on scale { NumberAnimation { duration: 700; easing.type: Easing.OutBack; easing.overshoot: 1.4 } }
                    Behavior on opacity { NumberAnimation { duration: 400 } }
                }
                Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: "aris"
                    font.family: Theme.displayFamily
                    font.weight: Font.ExtraBold
                    font.pixelSize: Theme.dp(56)
                    font.letterSpacing: -0.04 * Theme.dp(56)
                    color: Theme.ink
                }
                Body {
                    Layout.topMargin: Theme.dp(2)
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: Theme.dp(16)
                    text: qsTr("Your films, series and music, laid out like notes on paper — with the best picture your screen can give.")
                }
                // (in a narrow card or a long language, the row made smaller to fit)
                Item {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(18)
                    implicitHeight: perks.height * perks.scale
                    Row {
                      id: perks
                      anchors.centerIn: parent
                      scale: Math.min(1, parent.width / Math.max(1, implicitWidth))
                      spacing: Theme.dp(10)
                      Repeater {
                        model: [{ g: Icons.topbar_video, t: qsTr("A library that sorts itself"), s: "music" },
                                { g: Icons.sparkle, t: qsTr("Upscaling and HDR"), s: "video" },
                                { g: Icons.stream, t: qsTr("Files, links and torrents"), s: "explore" }]
                        delegate: Rectangle {
                            required property var modelData
                            implicitWidth: perkRow.implicitWidth + Theme.dp(26)
                            implicitHeight: Theme.dp(36)
                            radius: height / 2
                            color: Theme.section(modelData.s).fill
                            rotation: Theme.tilt(modelData.s === "video" ? 1.5 : -1.5)
                            Row {
                                id: perkRow
                                anchors.centerIn: parent
                                spacing: Theme.dp(8)
                                IconLabel { anchors.verticalCenter: parent.verticalCenter; text: parent.parent.modelData.g; font.pixelSize: Theme.dp(14); color: Theme.section(parent.parent.modelData.s).onFill }
                                Label { anchors.verticalCenter: parent.verticalCenter; text: parent.parent.modelData.t; font.pixelSize: Theme.dp(13); font.weight: Font.Bold; color: Theme.section(parent.parent.modelData.s).onFill }
                            }
                        }
                      }
                    }
                }
            }
        }
    }


    // ---- 2. its paper (ARIS) ----
    Component {
        id: moodPage
        ColumnLayout {
            spacing: Theme.dp(10)
            Item { Layout.fillHeight: true }
            Eyebrow { text: qsTr("YOUR PAPER") }
            Heading { text: qsTr("Pick a mood") }
            Body { text: qsTr("Every page is a note on paper, each section its own pastel. Choose the paper it is printed on, light or dark. Later, in Settings › Appearance, a night one can take over in the evening.") }
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(10)
                spacing: Theme.dp(12)
                Repeater {
                    model: Theme.moodOrder.slice(0, 13)
                    delegate: T.AbstractButton {
                        id: moodButton
                        required property string modelData
                        readonly property var m: Theme.moods[modelData]
                        readonly property bool selected: Settings.mood === modelData
                        implicitWidth: Theme.dp(78)
                        implicitHeight: Theme.dp(96)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        Accessible.role: Accessible.RadioButton
                        Accessible.checked: selected
                        Accessible.name: m.name
                        onClicked: {
                            Settings.mood = modelData
                            if (m.dark)
                                Settings.nightMood = modelData
                            // (what is picked is what is seen: a light paper
                            // is not covered by the night one, even when the
                            // system is in dark mode)
                            else
                                Settings.theme = 1
                        }
                        background: Item {
                            Rectangle {
                                id: swatch
                                width: parent.width
                                height: Theme.dp(70)
                                radius: Theme.dp(16)
                                antialiasing: true
                                color: moodButton.m.ground
                                border.width: moodButton.selected || moodButton.visualFocus ? Theme.dp(3) : 1
                                border.color: moodButton.selected || moodButton.visualFocus ? Theme.ink : Theme.alpha(Theme.ink, 0.12)
                                rotation: moodButton.hovered ? Theme.tilt(-3) : 0
                                Behavior on rotation { NumberAnimation { duration: 180 } }
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width - Theme.dp(18)
                                    height: parent.height - Theme.dp(18)
                                    radius: Theme.dp(10)
                                    color: moodButton.m.paper
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: Theme.dp(4)
                                        Repeater {
                                            model: moodButton.m.dark ? ["#F2DCA4", "#CDBDF1", "#EDB9A6"] : ["#FCE2A6", "#DCCBFA", "#F9C9B6"]
                                            delegate: Rectangle {
                                                required property string modelData
                                                width: Theme.dp(10)
                                                height: Theme.dp(16)
                                                radius: Theme.dp(3)
                                                color: modelData
                                            }
                                        }
                                    }
                                }
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: swatch.height + Theme.dp(6)
                                text: moodButton.m.name
                                font.pixelSize: Theme.dp(12.5)
                                font.weight: moodButton.selected ? Font.ExtraBold : Font.DemiBold
                                color: Theme.ink
                            }
                        }
                    }
                }
            }
            RowLayout {
                Layout.topMargin: Theme.dp(6)
                spacing: Theme.dp(8)
                Label { text: qsTr("The window"); font.weight: Font.Bold; color: Theme.ink }
                Repeater {
                    model: [{ v: 0, t: qsTr("Paper") }, { v: 1, t: qsTr("Tinted glass") }, { v: 2, t: qsTr("Clear glass") }]
                    delegate: NoteChip {
                        required property var modelData
                        text: modelData.t
                        selected: Settings.windowMaterial === modelData.v
                        onClicked: Settings.windowMaterial = modelData.v
                    }
                }
            }
            Item { Layout.fillHeight: true }
        }
    }

    // ---- 2. the library ----
    Component {
        id: libraryPage
        RowLayout {
            spacing: Theme.dp(36)
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignVCenter
                spacing: Theme.dp(10)
                Eyebrow { text: qsTr("YOUR LIBRARY") }
                Heading { text: qsTr("Point it at your folders") }
                Body { text: qsTr("Aris looks through them and sorts what it finds: films and series with their posters and episodes, albums with their covers. New files show up on their own, and a notification tells you.") }
                Body { text: qsTr("Nothing is moved or renamed: your folders stay as they are."); font.pixelSize: Theme.dp(12.5) }
            }
            ColumnLayout {
                id: folders
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignVCenter
                spacing: Theme.dp(8)
                // the system's folders, and the ones already added
                readonly property var choices: {
                    const out = []
                    for (const f of Platform.standardFolders())
                        out.push(f)
                    for (const p of Settings.folders)
                        if (!out.some(f => f.path === p))
                            out.push({ path: p, kind: "folder" })
                    return out
                }
                Repeater {
                    model: folders.choices
                    delegate: T.AbstractButton {
                        id: folderRow
                        required property var modelData
                        readonly property bool on: Settings.folders.indexOf(modelData.path) >= 0
                        Layout.fillWidth: true
                        implicitHeight: Theme.dp(58)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        Accessible.role: Accessible.CheckBox
                        Accessible.checked: on
                        Accessible.name: modelData.path
                        onClicked: on ? Settings.removeFolder(modelData.path) : Settings.addFolder(modelData.path)
                        background: Rectangle {
                            radius: Theme.dp(18)
                            color: folderRow.on ? Theme.alpha(root.sec.fill, Theme.dark ? 0.3 : 0.6) : (folderRow.hovered ? Theme.alpha(Theme.ink, 0.07) : Theme.alpha(Theme.ink, 0.04))
                            border.width: folderRow.visualFocus ? Theme.dp(2) : 0
                            border.color: Theme.accent
                        }
                        contentItem: RowLayout {
                            spacing: Theme.dp(12)
                            Item { Layout.preferredWidth: Theme.dp(4) }
                            IconLabel {
                                text: folderRow.modelData.kind === "music" ? Icons.topbar_music : folderRow.modelData.kind === "video" ? Icons.topbar_video : Icons.folder
                                font.pixelSize: Theme.dp(18)
                                color: folderRow.on ? root.sec.deep : Theme.inkSoft
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Label {
                                    Layout.fillWidth: true
                                    text: folderRow.modelData.path.split("/").filter(s => s).pop() || folderRow.modelData.path
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: folderRow.modelData.path
                                    font.pixelSize: Theme.dp(11.5)
                                    color: Theme.secondary
                                    elide: Text.ElideMiddle
                                }
                            }
                            Rectangle {
                                Layout.rightMargin: Theme.dp(14)
                                implicitWidth: Theme.dp(22)
                                implicitHeight: Theme.dp(22)
                                radius: width / 2
                                color: folderRow.on ? Theme.ink : "transparent"
                                border.width: folderRow.on ? 0 : Theme.dp(1.5)
                                border.color: Theme.alpha(Theme.ink, 0.25)
                                IconLabel {
                                    anchors.centerIn: parent
                                    visible: folderRow.on
                                    text: Icons.check
                                    font.pixelSize: Theme.dp(11)
                                    color: Theme.paper
                                }
                            }
                        }
                    }
                }
                PillButton {
                    Layout.topMargin: Theme.dp(4)
                    iconText: Icons.add
                    text: qsTr("Add Another Folder…")
                    onClicked: {
                        const f = Platform.pickFolder(qsTr("Add a folder to %1").arg(Theme.appName))
                        if (f !== "")
                            Settings.addFolder(f)
                    }
                }
            }
        }
    }

    // ---- 3. the picture ----
    Component {
        id: picturePage
        RowLayout {
            spacing: Theme.dp(32)
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignVCenter
                spacing: Theme.dp(10)
                Eyebrow { text: qsTr("THE BEST PICTURE") }
                Heading { text: qsTr("Sharper, brighter, as it was made") }
                Body {
                    text: Platform.mac && Platform.enhancementsSupported
                          ? qsTr("Your Mac (%1) upscales every video with MetalFX, and FSR, ArtCNN and Anime4K are there too.").arg(Platform.gpuName)
                          : Platform.windows && Platform.enhancementsSupported
                          ? qsTr("Your graphics card (%1) can upscale every video and turn ordinary ones into HDR. Aris shows HDR and Dolby Vision as they were mastered.").arg(Platform.gpuName)
                          : qsTr("FSR, ArtCNN and Anime4K upscale every video, and Aris shows HDR and Dolby Vision as they were mastered.")
                }
                Toggle {
                    visible: (Platform.windows || Platform.mac) && Platform.enhancementsSupported
                    Layout.topMargin: Theme.dp(6)
                    title: qsTr("Super Resolution")
                    detail: qsTr("Upscales with your graphics card. Also in the player, a tap away.")
                    checked: Settings.superResolution
                    onToggled: (on) => Settings.superResolution = on
                }
                Toggle {
                    visible: Platform.windows && Platform.enhancementsSupported
                    title: qsTr("RTX Video HDR")
                    detail: qsTr("Ordinary videos as HDR, on an HDR screen.")
                    checked: Settings.rtxHdr
                    onToggled: (on) => Settings.rtxHdr = on
                }
            }
            // before and after, with a handle to slide
            Item {
                id: compare
                Layout.fillWidth: true
                Layout.preferredWidth: 1.2
                Layout.preferredHeight: width * 9 / 16
                Layout.alignment: Qt.AlignVCenter
                property real split: 0.5
                SequentialAnimation on split {
                    id: hint
                    running: true
                    NumberAnimation { to: 0.3; duration: 700; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0.62; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0.5; duration: 600; easing.type: Easing.InOutSine }
                }
                SquircleClip {
                    anchors.fill: parent
                    radius: Theme.dp(18) * Theme.squircleScale
                    Image {
                        anchors.fill: parent
                        source: "qrc:/intro/scene.jpg"
                        sourceSize: Qt.size(1280, 720)
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        mipmap: true
                    }
                    // before: the same at a low resolution
                    Item {
                        width: parent.width * compare.split
                        height: parent.height
                        clip: true
                        Image {
                            width: compare.width
                            height: compare.height
                            source: "qrc:/intro/scene.jpg"
                            sourceSize: Qt.size(240, 135)
                            fillMode: Image.PreserveAspectCrop
                            smooth: false
                        }
                    }
                }
                Rectangle {
                    x: compare.width * compare.split - width / 2
                    width: Theme.dp(2)
                    height: parent.height
                    color: "white"
                    Rectangle {
                        anchors.centerIn: parent
                        width: Theme.dp(30)
                        height: width
                        radius: width / 2
                        color: "white"
                        IconLabel { anchors.centerIn: parent; text: "‹ ›"; font.pixelSize: Theme.dp(12); color: "#1C1C1F" }
                    }
                }
                Label {
                    x: Theme.dp(12); y: Theme.dp(10)
                    text: qsTr("Before")
                    font.pixelSize: Theme.dp(11); font.weight: Font.Bold; color: "white"
                }
                Label {
                    anchors.right: parent.right; anchors.rightMargin: Theme.dp(12); y: Theme.dp(10)
                    text: qsTr("With %1").arg(Theme.appName)
                    font.pixelSize: Theme.dp(11); font.weight: Font.Bold; color: "white"
                }
                DragHandler {
                    target: null
                    xAxis.enabled: true
                    yAxis.enabled: false
                    onActiveChanged: if (active) hint.stop()
                    onCentroidChanged: if (active) compare.split = Math.max(0.03, Math.min(0.97, centroid.position.x / compare.width))
                }
                TapHandler { onTapped: (p) => { hint.stop(); compare.split = Math.max(0.03, Math.min(0.97, p.position.x / compare.width)) } }
            }
        }
    }

    // ---- 4. opening everything ----
    Component {
        id: openPage
        ColumnLayout {
            spacing: Theme.dp(10)
            Item { Layout.fillHeight: true }
            Eyebrow { text: qsTr("OPEN ANYTHING") }
            Heading { text: qsTr("Files, links, magnets, whole folders") }
            Body { text: qsTr("Drop them anywhere on the window, or use the + on Home's card. A torrent plays while it downloads; a folder plays in order.") }
            GridLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(10)
                columns: 4
                columnSpacing: Theme.dp(10)
                Repeater {
                    model: [{ g: Icons.ic_fluent_document_add_24_regular, t: qsTr("Files"), d: qsTr("MKV, MP4, FLAC…") },
                            { g: Icons.stream, t: qsTr("Links"), d: qsTr("Streams and radio") },
                            { g: Icons.ic_fluent_arrow_download_24_regular, t: qsTr("Magnets"), d: qsTr("Plays as it downloads") },
                            { g: Icons.folder, t: qsTr("Folders"), d: qsTr("One after another") }]
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: Theme.dp(108)
                        radius: Theme.dp(20)
                        color: Theme.cycleNote(index).soft
                        rotation: Theme.tilt([-1.2, 0.8, -0.6, 1.1][index])
                        required property int index
                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: Theme.dp(5)
                            IconLabel { Layout.alignment: Qt.AlignHCenter; text: parent.parent.modelData.g; font.pixelSize: Theme.dp(26); color: Theme.cycleNote(parent.parent.index).deep }
                            Label { Layout.alignment: Qt.AlignHCenter; text: parent.parent.modelData.t; font.weight: Font.DemiBold }
                            Label { Layout.alignment: Qt.AlignHCenter; text: parent.parent.modelData.d; font.pixelSize: Theme.dp(11.5); color: Theme.inkSoft }
                        }
                    }
                }
            }
            RowLayout {
                visible: Platform.windows
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(12)
                spacing: Theme.dp(14)
                property string message: ""
                Body {
                    text: parent.message.length > 0 ? parent.message
                          : Associations.isDefault ? qsTr("%1 already opens your videos and music.").arg(Theme.appName)
                          : qsTr("Open every video, song and playlist with %1, in one click.").arg(Theme.appName)
                }
                PillButton {
                    visible: !Associations.isDefault
                    accent: true
                    text: qsTr("Make Default Player")
                    onClicked: parent.message = Associations.makeDefault()
                }
            }
            Item { Layout.fillHeight: true }
        }
    }

    // ---- 5. add-ons ----
    Component {
        id: addonsPage
        ColumnLayout {
            spacing: Theme.dp(10)
            Item { Layout.fillHeight: true }
            Eyebrow { text: qsTr("ADD-ONS · OPTIONAL") }
            Heading { text: qsTr("Films and series from the web") }
            Body { text: qsTr("Add-ons are web services with catalogs of films and series and where they play. %1 starts with none: add the ones you use by their address, and their catalogs show up in Discover and on Home.").arg(Theme.appName) }
            Body { text: qsTr("It works with most add-ons made for Stremio: catalogs, details, streams and subtitles.") }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(8)
                spacing: Theme.dp(8)
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: Theme.dp(42)
                    radius: height / 2
                    color: Theme.alpha(Theme.ink, 0.05)
                    border.width: introAddress.activeFocus ? Theme.dp(2) : Math.max(1, Theme.dp(1.5))
                    border.color: introAddress.activeFocus ? root.sec.deep : Theme.alpha(Theme.ink, 0.16)
                    TextInput {
                        id: introAddress
                        anchors.fill: parent
                        anchors.leftMargin: Theme.dp(14)
                        anchors.rightMargin: Theme.dp(14)
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.dp(13.5)
                        color: Theme.ink
                        selectByMouse: true
                        Accessible.role: Accessible.EditableText
                        Accessible.name: qsTr("Add-on address")
                        onAccepted: if (text.trim().length > 0) Addons.install(text.trim())
                        Label {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            visible: introAddress.text.length === 0
                            text: qsTr("Paste an add-on’s address: https://…/manifest.json")
                            color: Theme.inkSoft
                        }
                    }
                }
                PillButton {
                    implicitHeight: Theme.dp(42)
                    accent: introAddress.text.trim().length > 0
                    enabled: introAddress.text.trim().length > 0 && !Addons.installing
                    opacity: enabled ? 1 : 0.5
                    text: Addons.installing ? qsTr("Adding…") : qsTr("Add")
                    onClicked: Addons.install(introAddress.text.trim())
                }
            }
            // or a whole set at once: a file exported from ARIS or VISIV
            Label {
                Layout.alignment: Qt.AlignLeft
                Layout.topMargin: Theme.dp(10)
                text: qsTr("Or import a set of add-ons from a file…")
                font.pixelSize: Theme.dp(13)
                font.weight: Font.DemiBold
                font.underline: true
                color: root.sec.deep
                Accessible.role: Accessible.Link
                Accessible.name: text
                Accessible.description: qsTr("Add the add-ons of a file exported from Aris or VISIV, a list of addresses, or Stremio's collection")
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Theme.dp(6)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { addonMessage.text = Addons.importSet() }
                }
            }
            SampleAddonCard {
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(4)
            }
            Label {
                id: addonMessage
                Layout.fillWidth: true
                visible: text.length > 0
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(12.5)
                color: Theme.secondary
                Connections {
                    target: Addons
                    function onInstalled(name) { addonMessage.text = qsTr("“%1” is in. Its catalogs are in Discover.").arg(name); introAddress.text = "" }
                    function onInstallFailed(error, configureUrl) { addonMessage.text = error }
                }
            }
            Body {
                Layout.topMargin: Theme.dp(6)
                font.pixelSize: Theme.dp(11)
                text: qsTr("You can add them later in Video › Discover. Stremio is a trademark of Smart Code OOD; %1 is not affiliated with it or endorsed by it.").arg(Theme.appName)
            }
            Item { Layout.fillHeight: true }
        }
    }
}
