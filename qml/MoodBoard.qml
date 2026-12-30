// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Settings › Appearance. The moods as paint cards, those of the day
// on one shelf and those of the night on another; at the left the one that is
// on, as its landscape, and the ways into its details, each in a note; under
// the shelves, what everyone should find: the glass and the holidays.
// A new mood is one entry of Theme.moods and its name in Theme.moodOrder.
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root
    // what is seen of the page under the categories, and how far it is scrolled
    property real viewHeight: 0
    property real scrolled: 0
    signal noteAsked(string key)

    readonly property bool sober: Theme.sober
    readonly property var order: sober ? Theme.soberOrder : Theme.moodOrder
    readonly property var dayMoods: order.filter(k => !Theme.moods[k].dark)
    readonly property var nightMoods: order.filter(k => Theme.moods[k].dark)
    readonly property string shown: Theme.moodKey
    readonly property string nightOne: sober ? Theme.soberNight : Theme.nightMood
    readonly property string dayOne: sober ? Theme.soberLight : Theme.lightMood
    // the night one comes by itself when the system is in dark mode
    readonly property bool byNight: Settings.theme === 0 && !Theme.chosenDark

    readonly property bool across: width >= Theme.dp(760)
    readonly property real leftWidth: across ? Math.min(Theme.dp(380), width * 0.31) : width
    readonly property real gap: Theme.dp(40)
    // how tall a paint card is: with the glass and the holidays in sight under them
    readonly property real stripHeight: Math.round(Math.max(Theme.dp(124), Math.min(Theme.dp(196), (viewHeight - Theme.dp(356)) / 2)))
    readonly property real dpr: Screen.devicePixelRatio

    implicitHeight: across ? Math.max(left.implicitHeight, right.implicitHeight) : left.implicitHeight + Theme.dp(26) + right.implicitHeight

    function choose(k) { Theme.wear(k) }
    // a new one of one's own: like the one that is on, to begin with
    function make() {
        const m = Theme.mood, from = Qt.color(m.dark ? m.note : m.ground)
        const key = "own-" + Date.now().toString(36)
        Theme.keepOwnMood({ key: key, name: qsTr("Mine"), hue: Math.max(0, from.hslHue), vivid: 0.6, dark: !!m.dark, sober: sober, land: m.land ? m.land[0] : "house" })
        Theme.wear(key)
        noteAsked("mood")
    }
    function hex(c) { return String(c).slice(-6) }
    function sceneOf(k, w, r) {
        const m = Theme.moods[k], a = m.land
        return "image://valley/" + (a ? "mood-" + a[0] + "-" + (m.dark ? 1 : 0) + "-" + a.slice(1).map(hex).join("-")
                                      : "sober-" + hex(m.paper) + "-" + m.relief.map(hex).join("-")) + "-" + Math.round(r * dpr)
    }
    // its four colors (one with no landscape of its own: from its papers)
    function stripOf(k, r) {
        const m = Theme.moods[k], a = m.land
        const four = a ? [a[1], a[3], a[4], a[6]] : m.dark ? [m.ground, m.paper, m.relief[0], m.relief[1]] : [m.paper, m.ground, m.relief[0], m.relief[1]]
        return "image://valley/strip-" + four.map(hex).join("-") + "-" + hex(m.dark ? m.sheet : m.paper) + "-" + Math.round(r * dpr)
    }

    // ---- the one that is on ----
    ColumnLayout {
        id: left
        width: root.leftWidth
        // (it stays in sight while the shelves go by)
        y: root.across ? Math.max(0, Math.min(root.scrolled - Theme.dp(60), root.height - implicitHeight)) : 0
        spacing: Theme.dp(6)

        Segments {
            Layout.fillWidth: true
            Layout.bottomMargin: Theme.dp(8)
            model: [{ text: qsTr("Cozy"), value: 0 }, { text: qsTr("Sober"), value: 1 }]
            value: Settings.style
            onPicked: (v) => Settings.style = v
        }
        Item {
            Layout.fillWidth: true
            implicitHeight: Math.round(root.across ? Math.max(Theme.dp(150), Math.min(root.leftWidth * 0.72, root.viewHeight - Theme.dp(root.sober ? 200 : 330))) : Theme.dp(190))
            Shade { target: picture; cornerRadius: Theme.corner(Theme.dp(24)); strength: 0.2; spread: Theme.dp(18); offsetY: Theme.dp(9) }
            Rectangle { id: picture; anchors.fill: parent; anchors.margins: Theme.dp(6); color: "transparent" }
            Image {
                anchors.fill: parent
                source: root.sceneOf(root.shown, width, Theme.dp(38))
                sourceSize: Qt.size(Math.round(width * root.dpr), Math.round(height * root.dpr))
                asynchronous: true
                retainWhileLoading: true
            }
        }
        Label {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(8)
            Layout.leftMargin: Theme.dp(2)
            text: Theme.moods[root.shown].name
            font.family: Theme.displayFamily
            font.pixelSize: Theme.dp(32)
            font.weight: Font.ExtraBold
            font.letterSpacing: -0.5
            Accessible.role: Accessible.Heading
        }
        Label {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.dp(2)
            visible: root.byNight && Theme.dark
            text: qsTr("%1 for now: the system is in dark mode. %2 comes back with the light.").arg(Theme.moods[root.nightOne].name).arg(Theme.moods[root.dayOne].name)
            font.pixelSize: Theme.dp(12.5)
            color: Theme.inkSoft
            wrapMode: Text.Wrap
            elide: Text.ElideNone
        }
        Item { implicitHeight: Theme.dp(2) }
        Repeater {
            model: (root.shown.startsWith("own-") ? ["mood"] : []).concat(root.sober ? ["window"] : ["notes", "touches", "window"])
            delegate: T.AbstractButton {
                id: way
                required property string modelData
                Layout.fillWidth: true
                implicitHeight: Theme.dp(56)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                text: ({ notes: qsTr("Notes"), touches: qsTr("Touches"), window: qsTr("Window"), mood: qsTr("Change This Mood") })[modelData]
                readonly property string now: modelData === "notes" ? [[qsTr("Whisper"), qsTr("Pastel"), qsTr("Candy")][Settings.noteStrength], [qsTr("Smooth"), qsTr("Cotton"), qsTr("Washi")][Settings.paperTexture]].filter(t => t).join(" · ")
                                              : modelData === "mood" ? qsTr("Its color, its landscape, its name")
                                              : modelData === "touches" ? (Settings.stickers ? qsTr("Stickers") : "")
                                              : [Settings.interfaceScale < 0.95 ? qsTr("Small") : Settings.interfaceScale > 1.05 ? qsTr("Large") : qsTr("Normal")].join(" · ")
                Accessible.name: text
                Accessible.description: now
                onClicked: root.noteAsked(modelData)
                background: SoftRect {
                    radius: Theme.dp(17)
                    color: Theme.dark ? Qt.rgba(1, 1, 1, way.hovered ? 0.11 : 0.07) : Qt.rgba(1, 1, 1, way.hovered ? 0.95 : 0.72)
                    border.width: way.visualFocus ? Theme.dp(2) : 0
                    border.color: Theme.ink
                }
                contentItem: Item {
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        x: Theme.dp(18)
                        width: parent.width - Theme.dp(58)
                        Label { width: parent.width; text: way.text; font.pixelSize: Theme.dp(15); font.weight: Font.Bold }
                        Label { width: parent.width; visible: text.length > 0; text: way.now; font.pixelSize: Theme.dp(13); color: Theme.inkSoft }
                    }
                    IconLabel {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.dp(16)
                        text: Icons.ic_fluent_chevron_right_24
                        font.pixelSize: Theme.dp(15)
                        color: Theme.inkSoft
                    }
                }
            }
        }
    }

    // ---- the shelves ----
    ColumnLayout {
        id: right
        x: root.across ? root.leftWidth + root.gap : 0
        y: root.across ? 0 : left.implicitHeight + Theme.dp(26)
        width: root.width - x
        spacing: Theme.dp(14)
        RowLayout {
            Layout.fillWidth: true
            Layout.minimumHeight: Theme.dp(30)
            Label { Layout.fillWidth: true; text: qsTr("By Day"); font.pixelSize: Theme.dp(15); font.weight: Font.Bold }
            HeadButton { glyph: Icons.folder; text: qsTr("From a File…"); onClicked: { const m = Platform.pickMood(); if (m.error || m.vivid !== undefined) root.Window.window.takeMood(m) } }
            HeadButton { glyph: Icons.add; text: qsTr("New Mood"); onClicked: root.make() }
        }
        Shelf { moods: root.dayMoods }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(4)
            Layout.minimumHeight: Theme.dp(30)
            spacing: Theme.dp(12)
            Label { Layout.fillWidth: true; text: qsTr("By Night"); font.pixelSize: Theme.dp(15); font.weight: Font.Bold }
            Label { text: qsTr("With the system’s dark mode"); font.pixelSize: Theme.dp(13.5); color: Theme.inkSoft }
            SoftSwitch {
                checked: Settings.theme === 0
                Accessible.name: qsTr("With the system’s dark mode")
                onToggled: Settings.theme = checked ? 0 : 1
            }
        }
        Shelf { moods: root.nightMoods }

        // ---- always in sight: the glass and the holidays ----
        GridLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(8)
            columns: !root.sober && right.width >= Theme.dp(560) ? 2 : 1
            columnSpacing: Theme.dp(14)
            rowSpacing: Theme.dp(14)
            GlassCard { Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true }
            HolidayCard { visible: !root.sober; Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true }
        }
    }

    // a button over the shelves
    component HeadButton: T.AbstractButton {
        id: headButton
        property string glyph
        implicitHeight: Theme.dp(30)
        implicitWidth: headRow.implicitWidth + Theme.dp(24)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: text
        background: SoftRect {
            radius: Theme.dp(11)
            color: Theme.dark ? Qt.rgba(1, 1, 1, headButton.hovered ? 0.13 : 0.08) : Qt.rgba(1, 1, 1, headButton.hovered ? 0.95 : 0.72)
            border.width: headButton.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.ink
        }
        contentItem: Item {
            Row {
                id: headRow
                anchors.centerIn: parent
                spacing: Theme.dp(6)
                IconLabel { anchors.verticalCenter: parent.verticalCenter; text: headButton.glyph; font.pixelSize: Theme.dp(13); color: Theme.ink }
                Label { anchors.verticalCenter: parent.verticalCenter; text: headButton.text; font.pixelSize: Theme.dp(13.5); font.weight: Font.Bold }
            }
        }
    }
    // a card of them: its name and, at its right, the way to the rest of it
    component Sheet: SoftRect {
        id: sheet
        property string title
        property string aside: ""
        property string moreText: ""
        signal more()
        default property alias rows: sheetRows.data
        implicitHeight: sheetRows.implicitHeight + Theme.dp(30)
        radius: Theme.dp(20)
        color: Theme.dark ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(1, 1, 1, 0.72)
        ColumnLayout {
            id: sheetRows
            x: Theme.dp(16)
            y: Theme.dp(13)
            width: parent.width - Theme.dp(32)
            spacing: Theme.dp(10)
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.dp(26)
                spacing: Theme.dp(8)
                Label { text: sheet.title; font.pixelSize: Theme.dp(15); font.weight: Font.Bold }
                Label { Layout.fillWidth: true; text: sheet.aside; font.pixelSize: Theme.dp(13); color: Theme.inkSoft }
                T.AbstractButton {
                    id: moreButton
                    visible: sheet.moreText.length > 0
                    implicitWidth: moreLabel.implicitWidth + Theme.dp(22)
                    implicitHeight: Theme.dp(28)
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.name: sheet.moreText
                    onClicked: sheet.more()
                    background: SoftRect {
                        radius: Theme.dp(10)
                        color: Theme.alpha(Theme.ink, moreButton.hovered ? 0.13 : 0.07)
                        border.width: moreButton.visualFocus ? Theme.dp(2) : 0
                        border.color: Theme.ink
                    }
                    contentItem: Item { Label { id: moreLabel; anchors.centerIn: parent; text: sheet.moreText; font.pixelSize: Theme.dp(12.5); font.weight: Font.DemiBold } }
                }
            }
        }
    }

    // the window, over the landscape of the mood: paper, tinted or clear
    component GlassCard: Sheet {
        id: glassCard
        title: qsTr("Glass")
        aside: Settings.reduceTransparency ? qsTr("Reduce transparency is on: the window is paper.") : ""
        moreText: root.sober ? qsTr("Blur") : qsTr("Grid and blur")
        onMore: root.noteAsked("glass")
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(8)
            Repeater {
                model: [{ text: qsTr("Paper"), value: 0 }, { text: qsTr("Tinted glass"), value: 1 }, { text: qsTr("Clear glass"), value: 2 }]
                delegate: T.AbstractButton {
                    id: pane
                    required property var modelData
                    readonly property bool on: Theme.material === modelData.value
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: Theme.dp(78)
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: on
                    Accessible.name: modelData.text
                    onClicked: {
                        if (Settings.reduceTransparency && modelData.value > 0)
                            Settings.reduceTransparency = false
                        Settings.windowMaterial = modelData.value
                    }
                    background: Item {}
                    contentItem: Item {
                        SoftRect {
                            width: parent.width
                            height: Theme.dp(58)
                            radius: Theme.dp(15)
                            color: pane.on ? Theme.ink : Theme.alpha(Theme.ink, pane.hovered ? 0.16 : 0)
                        }
                        Image {
                            id: view
                            x: Theme.dp(3)
                            y: Theme.dp(3)
                            width: parent.width - Theme.dp(6)
                            height: Theme.dp(52)
                            source: root.sceneOf(root.shown, width, Theme.dp(19))
                            sourceSize: Qt.size(Math.round(width * root.dpr), Math.round(height * root.dpr))
                            asynchronous: true
                            retainWhileLoading: true
                        }
                        // the little window: as much of the landscape through
                        // it as the desktop will show
                        SoftRect {
                            x: view.x + view.width * 0.2
                            y: view.y + Theme.dp(9)
                            width: view.width * 0.6
                            height: Theme.dp(34)
                            radius: Theme.dp(9)
                            readonly property real clear: Theme.clarity
                            color: pane.modelData.value === 0 ? Theme.ground
                                   : Theme.alpha(Theme.mix(Theme.ground, Theme.glassTint, Theme.dark ? 0.12 : 0.55), pane.modelData.value === 1 ? 0.88 - 0.36 * clear : 0.56 - 0.36 * clear)
                            border.width: pane.modelData.value === 0 ? 0 : 1
                            border.color: Qt.rgba(1, 1, 1, Theme.dark ? 0.3 : 0.7)
                            SoftRect { x: Theme.dp(6); y: Theme.dp(6); width: parent.width * 0.4; height: Theme.dp(5); radius: Theme.dp(2.5); color: Theme.alpha(Theme.ink, 0.6) }
                            SoftRect { x: Theme.dp(6); y: Theme.dp(15); width: parent.width * 0.62; height: Theme.dp(5); radius: Theme.dp(2.5); color: Theme.alpha(Theme.ink, 0.3) }
                        }
                        Label {
                            width: parent.width
                            y: Theme.dp(61)
                            horizontalAlignment: Text.AlignHCenter
                            text: pane.modelData.text
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: Theme.dp(9.5)
                            font.pixelSize: Theme.dp(12)
                            font.weight: pane.on ? Font.Bold : Font.DemiBold
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.minimumHeight: Theme.dp(34)
            spacing: Theme.dp(5)
            enabled: Theme.glass
            opacity: enabled ? 1 : 0.4
            Repeater {
                model: root.sober ? [] : Theme.glassTintOrder
                delegate: T.AbstractButton {
                    id: tint
                    required property string modelData
                    readonly property bool on: (Theme.glassTints[Settings.glassTint] ? Settings.glassTint : "peach") === modelData
                    implicitWidth: Theme.dp(28)
                    implicitHeight: Theme.dp(28)
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: on
                    Accessible.name: ({ lavender: qsTr("Lavender"), mint: qsTr("Mint"), peach: qsTr("Peach"), butter: qsTr("Butter"), sky: qsTr("Sky") })[modelData]
                    Tip { visible: tint.hovered; text: tint.Accessible.name }
                    onClicked: Settings.glassTint = modelData
                    background: SoftRect { radius: Theme.dp(10); color: tint.on || tint.visualFocus ? Theme.ink : Theme.alpha(Theme.ink, tint.hovered ? 0.2 : 0) }
                    contentItem: Item { SoftRect { anchors.fill: parent; anchors.margins: Theme.dp(2.5); radius: Theme.dp(8); color: Theme.glassTints[tint.modelData] } }
                }
            }
            Slider {
                Layout.fillWidth: true
                Layout.leftMargin: root.sober ? 0 : Theme.dp(8)
                Layout.preferredHeight: Theme.dp(18)
                value: Settings.glassClarity / 100
                fillColor: Theme.ink
                knobAlways: true
                knobSize: Theme.dp(16)
                onMoved: (v) => Settings.glassClarity = Math.round(v * 100)
                Accessible.name: qsTr("How clear")
            }
            Label {
                Layout.leftMargin: Theme.dp(4)
                Layout.preferredWidth: Theme.dp(44)
                text: Settings.glassClarity < 34 ? qsTr("Milky") : Settings.glassClarity < 67 ? qsTr("Soft") : qsTr("Clear")
                font.pixelSize: Theme.dp(12.5)
                color: Theme.inkSoft
            }
        }
    }

    // each holiday, by its sticker: on or off with a click
    component HolidayCard: Sheet {
        title: qsTr("Holidays")
        aside: Theme.festiveOn ? qsTr("Now: %1.").arg(Theme.festiveNames[Theme.festive]) : Settings.festive === 0 ? qsTr("Off") : ""
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(8)
            Repeater {
                model: Theme.festiveOrder
                delegate: T.AbstractButton {
                    id: feast
                    required property string modelData
                    readonly property bool on: Settings.festive === 1 ? Theme.festive === modelData
                                               : Settings.festive === 2 && Settings.festiveOff.indexOf(modelData) < 0
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: Theme.dp(78)
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.role: Accessible.CheckBox
                    Accessible.checked: on
                    Accessible.name: Theme.festiveNames[modelData]
                    onClicked: {
                        const others = Settings.festiveOff.filter(k => k !== modelData)
                        if (Settings.festive === 1)
                            Settings.festiveTheme = modelData
                        else if (Settings.festive === 0) {
                            // (all were off: this one, in its season)
                            Settings.festiveOff = Theme.festiveOrder.filter(k => k !== modelData)
                            Settings.festive = 2
                        } else
                            Settings.festiveOff = on ? others.concat([modelData]) : others
                    }
                    background: SoftRect {
                        radius: Theme.dp(15)
                        color: Theme.alpha(Theme.ink, feast.on ? (feast.hovered ? 0.12 : 0.08) : (feast.hovered ? 0.06 : 0.025))
                        border.width: feast.visualFocus ? Theme.dp(2) : 0
                        border.color: Theme.ink
                    }
                    contentItem: Item {
                        Image {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: Theme.dp(6)
                            width: Theme.dp(46)
                            height: width
                            source: "qrc:/stickers/" + Theme.festiveSets[feast.modelData].hero + ".png"
                            sourceSize: Qt.size(128, 128)
                            smooth: true
                            rotation: feast.on ? -6 : 0
                            opacity: feast.on ? 1 : 0.32
                            Behavior on opacity { NumberAnimation { duration: 160 } }
                            Behavior on rotation { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                        }
                        Label {
                            width: parent.width
                            y: Theme.dp(55)
                            horizontalAlignment: Text.AlignHCenter
                            text: Theme.festiveNames[feast.modelData]
                            font.pixelSize: Theme.dp(12.5)
                            font.weight: Font.DemiBold
                            opacity: feast.on ? 1 : 0.55
                        }
                        SoftRect {
                            visible: feast.on
                            x: parent.width - width - Theme.dp(6)
                            y: Theme.dp(6)
                            width: Theme.dp(20)
                            height: width
                            radius: Theme.dp(7)
                            color: Theme.ink
                            Image {
                                anchors.centerIn: parent
                                width: Theme.dp(13)
                                height: width
                                source: "image://valley/glyph-check-" + root.hex(Theme.paper)
                                sourceSize: Qt.size(Math.round(width * root.dpr), Math.round(height * root.dpr))
                            }
                        }
                    }
                }
            }
        }
        Segments {
            Layout.fillWidth: true
            implicitHeight: Theme.dp(34)
            model: [{ text: qsTr("Off"), value: 0 }, { text: qsTr("In its season"), value: 2 }, { text: qsTr("Always"), value: 1 }]
            value: Settings.festive
            onPicked: (v) => {
                // (in their season with every one of them off would be off)
                if (v === 2 && Theme.festiveOrder.every(k => Settings.festiveOff.indexOf(k) >= 0))
                    Settings.festiveOff = []
                Settings.festive = v
            }
        }
    }

    component Shelf: Flow {
        id: shelf
        property var moods: []
        Layout.fillWidth: true
        // as many to a row as fit, all the same width, up to a point
        readonly property int most: Math.max(3, Math.floor((width + spacing) / (Theme.dp(62) + spacing)))
        readonly property int perRow: Math.max(1, Math.min(most, Math.max(moods.length, Math.ceil(width / Theme.dp(190)))))
        readonly property real cardWidth: Math.floor((width - (perRow - 1) * spacing) / perRow)
        spacing: Theme.dp(9)
        Repeater {
            model: shelf.moods
            delegate: T.AbstractButton {
                id: paint
                required property string modelData
                readonly property var m: Theme.moods[modelData]
                readonly property bool on: root.shown === modelData
                // (the one that waits for the other half of the day)
                readonly property bool waits: !on && Settings.theme === 0 && !Theme.chosenDark && (m.dark ? root.nightOne : root.dayOne) === modelData
                width: shelf.cardWidth
                height: root.stripHeight + Theme.dp(10)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.role: Accessible.RadioButton
                Accessible.checked: on
                Accessible.name: m.name
                onClicked: root.choose(modelData)
                background: Item {}
                contentItem: Item {
                    Item {
                        id: face
                        width: parent.width
                        height: root.stripHeight
                        y: paint.on ? 0 : paint.hovered ? Theme.dp(4) : Theme.dp(10)
                        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        Shade { target: inner; cornerRadius: Theme.corner(Theme.dp(12)); strength: paint.on ? 0.26 : 0.15; spread: Theme.dp(9); offsetY: Theme.dp(5) }
                        Rectangle { id: inner; anchors.fill: parent; anchors.margins: Theme.dp(2); color: "transparent" }
                        Image {
                            anchors.fill: parent
                            source: root.stripOf(paint.modelData, Theme.dp(19))
                            sourceSize: Qt.size(Math.round(width * root.dpr), Math.round(height * root.dpr))
                            asynchronous: true
                        }
                        Label {
                            x: Theme.dp(3)
                            width: parent.width - Theme.dp(6)
                            y: parent.height * 0.826
                            height: parent.height * 0.174
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: paint.m.name
                            color: paint.m.ink
                            font.pixelSize: Theme.dp(13)
                            font.weight: Font.Bold
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: Theme.dp(9)
                        }
                        SoftRect {
                            visible: paint.visualFocus
                            anchors.fill: parent
                            anchors.margins: -Theme.dp(3)
                            radius: Theme.dp(15)
                            color: "transparent"
                            border.width: Theme.dp(2)
                            border.color: Theme.ink
                        }
                    }
                    SoftRect {
                        visible: paint.on || paint.waits
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: face.y - Theme.dp(12)
                        width: Theme.dp(26)
                        height: width
                        radius: Theme.dp(9)
                        color: paint.on ? Theme.ink : Theme.notePaper
                        border.width: paint.on ? 0 : Theme.dp(1.5)
                        border.color: Theme.ink
                        Image {
                            anchors.centerIn: parent
                            width: Theme.dp(16)
                            height: width
                            source: "image://valley/glyph-" + (paint.on ? "check" : paint.m.dark ? "night" : "sun") + "-" + root.hex(paint.on ? Theme.paper : Theme.ink)
                            sourceSize: Qt.size(Math.round(width * root.dpr), Math.round(height * root.dpr))
                        }
                    }
                }
            }
        }
    }

    component SoftSwitch: T.Switch {
        id: sw
        implicitWidth: Theme.dp(44)
        implicitHeight: Theme.dp(26)
        focusPolicy: Qt.StrongFocus
        indicator: SoftRect {
            anchors.fill: parent
            radius: Theme.dp(10)
            color: sw.checked ? Theme.ink : Theme.alpha(Theme.ink, 0.22)
            border.width: sw.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.alpha(Theme.ink, 0.5)
            SoftRect {
                width: Theme.dp(20)
                height: width
                radius: Theme.dp(8)
                y: Theme.dp(3)
                x: sw.checked ? parent.width - width - Theme.dp(3) : Theme.dp(3)
                color: sw.checked ? Theme.paper : "#FFFFFF"
                Behavior on x { NumberAnimation { duration: Theme.durationShort; easing.type: Easing.OutCubic } }
            }
        }
    }

    component Segments: SoftRect {
        id: segments
        property var model: []
        property var value
        signal picked(var value)
        implicitHeight: Theme.dp(38)
        radius: Theme.dp(13)
        color: Theme.alpha(Theme.ink, 0.07)
        // (each as wide as its words ask)
        RowLayout {
            spacing: 0
            anchors.fill: parent
            anchors.margins: Theme.dp(3)
            Repeater {
                model: segments.model
                delegate: T.AbstractButton {
                    id: seg
                    required property var modelData
                    readonly property bool on: segments.value === modelData.value
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: segments.model.length > 2 ? words.implicitWidth : 1
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: on
                    Accessible.name: modelData.text
                    onClicked: segments.picked(modelData.value)
                    background: SoftRect {
                        radius: Theme.dp(10)
                        color: seg.on ? Theme.ink : Theme.alpha(Theme.ink, seg.hovered ? 0.07 : 0)
                        border.width: seg.visualFocus ? Theme.dp(2) : 0
                        border.color: Theme.alpha(Theme.ink, 0.5)
                    }
                    contentItem: Label {
                        id: words
                        leftPadding: Theme.dp(7)
                        rightPadding: Theme.dp(7)
                        text: seg.modelData.text
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: Theme.dp(13.5)
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: Theme.dp(10)
                        font.weight: Font.Bold
                        color: seg.on ? Theme.paper : Theme.ink
                    }
                }
            }
        }
    }
}
