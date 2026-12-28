// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Leer — the reader's tray at the foot: the lamp (the light and the
// place), the glasses (translated), the pages (how it reads), the hourglass
// (the strip by itself), the ruler (a mark for each page, the ribbon where
// you are) and the ribbon of the chapters. In the sober style, a plain bar.
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: tray
    required property Item reader
    readonly property bool flat: Theme.sober
    readonly property bool hovered: hover.hovered
    readonly property bool pressed: rule.pressed
    // (a narrow window: the drawings alone, without their names)
    readonly property bool tight: width < Theme.dp(820)
    readonly property color wood: "#E8BE8C"
    readonly property color woodIn: "#F0CC9E"
    readonly property color ink: flat ? "#EDEEF0" : "#4A2C16"
    readonly property color mark: flat ? "#8FA5C0" : "#D8604F"
    height: Theme.dp(flat ? 56 : tight ? 70 : 84)
    HoverHandler { id: hover }
    // (a click on it is not one on the page)
    MouseArea { anchors.fill: parent; onWheel: (w) => w.accepted = true }
    Shade { target: body; cornerRadius: Theme.corner(body.radius); color: "#1A0D06"; strength: 0.42; spread: Theme.dp(20); offsetY: Theme.dp(8) }
    SoftRect { id: body; anchors.fill: parent; radius: Theme.dp(tray.flat ? 18 : 24); color: tray.flat ? "#26282C" : tray.wood }
    SoftRect {
        visible: !tray.flat
        anchors.fill: parent
        anchors.margins: Theme.dp(6)
        radius: Theme.dp(19)
        color: tray.woodIn
    }

    component Thing: T.AbstractButton {
        id: thing
        property string art
        property string glyph
        property real artHeight: Theme.dp(tray.tight ? 38 : 36)
        property bool on: false
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        anchors.verticalCenter: parent.verticalCenter
        implicitHeight: tray.flat ? Theme.dp(40) : tray.height - Theme.dp(18)
        implicitWidth: tray.flat ? flatRow.implicitWidth + Theme.dp(26)
                                 : tray.tight ? Theme.dp(58) : Math.max(Theme.dp(74), name.implicitWidth + Theme.dp(18))
        Accessible.name: text
        background: SoftRect {
            radius: Theme.dp(tray.flat ? 13 : 16)
            color: Theme.alpha(tray.flat ? "#FFFFFF" : "#7A4E2E", thing.on ? 0.18 : thing.hovered ? 0.1 : 0)
            border.width: thing.visualFocus ? Theme.dp(2) : 0
            border.color: tray.ink
        }
        contentItem: Item {
            Row {
                id: flatRow
                visible: tray.flat
                anchors.centerIn: parent
                spacing: Theme.dp(8)
                Glyph { anchors.verticalCenter: parent.verticalCenter; name: thing.glyph; size: Theme.dp(20); color: tray.ink }
                Label { visible: !tray.tight; anchors.verticalCenter: parent.verticalCenter; text: thing.text; font.pixelSize: Theme.dp(13.5); font.weight: Font.DemiBold; color: tray.ink }
            }
            Image {
                visible: !tray.flat
                x: (parent.width - width) / 2
                y: tray.tight ? (parent.height - height) / 2 : Theme.dp(4)
                height: thing.artHeight
                width: implicitHeight > 0 ? height * implicitWidth / implicitHeight : height
                source: tray.flat ? "" : "qrc:/reading/" + thing.art + ".png"
                mipmap: true
                smooth: true
                rotation: thing.hovered ? -4 : 0
                scale: thing.pressed ? 0.94 : thing.hovered ? 1.06 : 1
                Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            }
            Label {
                id: name
                visible: !tray.flat && !tray.tight
                x: (parent.width - width) / 2
                y: parent.height - height - Theme.dp(4)
                text: thing.text
                font.pixelSize: Theme.dp(12.5)
                font.weight: Font.Bold
                color: tray.ink
            }
        }
        Tip { text: thing.text; visible: thing.hovered && tray.tight; delay: 400 }
    }

    Row {
        id: left
        x: Theme.dp(tray.flat ? 8 : 12)
        height: parent.height
        spacing: Theme.dp(2)
        Thing {
            art: "lamp"
            glyph: "sun"
            text: qsTr("Lamp")
            on: tray.reader.settingsOpen
            onClicked: tray.reader.openNote("light")
        }
        Thing {
            visible: Lens.supported && Lens.enabled
            art: "glasses"
            artHeight: Theme.dp(30)
            glyph: "translate"
            text: tray.reader.translating ? (tray.reader.languageNames[tray.reader.tTo] || tray.reader.tTo) : qsTr("Translate")
            on: tray.reader.translating || tray.reader.translateOpen
            onClicked: tray.reader.openNote("translate")
        }
        Thing {
            art: "pages-" + tray.reader.mode
            glyph: "book"
            text: tray.reader.mode === "spread" ? qsTr("Two Pages") : tray.reader.mode === "strip" ? qsTr("Strip") : qsTr("Page")
            on: tray.reader.layoutOpen
            onClicked: tray.reader.openNote("layout")
        }
        Thing {
            visible: tray.reader.mode === "strip"
            art: "hourglass"
            glyph: tray.reader.autoGoing ? "pause" : "play"
            text: qsTr("Auto-scroll")
            on: tray.reader.autoOn
            onClicked: tray.reader.autoOn ? tray.reader.autoStop() : tray.reader.autoToggle()
        }
    }
    Row {
        id: right
        x: parent.width - width - Theme.dp(tray.flat ? 8 : 12)
        height: parent.height
        Label {
            id: where
            visible: !tray.tight || tray.flat
            anchors.verticalCenter: parent.verticalCenter
            rightPadding: Theme.dp(8)
            text: tray.reader.whereText
            width: Math.ceil(widest.advanceWidth) + rightPadding + 1
            horizontalAlignment: Text.AlignHCenter
            TextMetrics {
                id: widest
                font: where.font
                text: tray.reader.whereWidest
            }
            font.pixelSize: Theme.dp(13)
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
            color: Theme.alpha(tray.ink, 0.85)
        }
        Thing {
            visible: tray.reader.chapters.length > 1 || !tray.reader.local
            art: "ribbon"
            glyph: "list"
            text: qsTr("Chapters")
            on: tray.reader.chaptersOpen
            onClicked: tray.reader.openNote("chapters")
        }
    }

    // ---- the ruler: a mark for each page, in the way they are read ----
    T.Slider {
        id: rule
        readonly property int count: tray.reader.pages.length
        readonly property real pad: Theme.dp(22)
        readonly property real step: count > 1 ? (width - 2 * pad) / (count - 1) : 0
        // (too many to tell apart: a mark every so many)
        readonly property int every: step <= 0 ? 1 : [1, 2, 5, 10, 20, 50].find(n => n * step >= Theme.dp(6)) || 100
        readonly property int label: step <= 0 ? 1 : [1, 5, 10, 20, 50, 100].find(n => n >= every && n * step >= Theme.dp(42)) || 200
        // (two pages: between them)
        readonly property real mark: value + (!rule.pressed && tray.reader.mode === "spread" && tray.reader.shownPages.length === 2 ? 0.5 : 0)
        function placeOf(i) { return pad + (tray.reader.rtl ? count - 1 - i : i) * step }
        x: left.x + left.width + Theme.dp(14)
        width: right.x - x - Theme.dp(14)
        height: Theme.dp(tray.flat ? 34 : 40)
        y: (parent.height - height) / 2
        visible: width > Theme.dp(120) && count > 1
        // (with the mouse only: the arrows are the pages', never the slider's)
        focusPolicy: Qt.NoFocus
        hoverEnabled: true
        leftPadding: pad
        rightPadding: pad
        from: 0
        to: Math.max(1, count - 1)
        stepSize: 1
        snapMode: T.Slider.SnapAlways
        LayoutMirroring.enabled: tray.reader.rtl
        Binding on value { when: !rule.pressed; value: tray.reader.mode === "strip" ? tray.reader.stripIndex : tray.reader.page }
        Accessible.name: qsTr("Page")
        onMoved: tray.reader.jumpTo(Math.round(value))
        background: Item {
            Shade { visible: !tray.flat; target: stick; cornerRadius: Theme.dp(9); color: "#3A1E0C"; strength: 0.26; spread: Theme.dp(8); offsetY: Theme.dp(3) }
            SoftRect { id: stick; visible: !tray.flat; anchors.fill: parent; radius: Theme.dp(10); color: tray.wood }
            SoftRect {
                visible: tray.flat
                x: rule.pad
                y: (parent.height - height) / 2
                width: parent.width - 2 * rule.pad
                height: Theme.dp(4)
                radius: Theme.dp(2)
                color: "#44484F"
                SoftRect {
                    x: tray.reader.rtl ? parent.width - width : 0
                    width: parent.width * rule.mark / Math.max(1, rule.count - 1)
                    height: parent.height
                    radius: Theme.dp(2)
                    color: tray.mark
                }
            }
            Repeater {
                model: tray.flat || rule.count < 2 ? 0 : Math.floor((rule.count - 1) / rule.every) + 1
                Rectangle {
                    required property int index
                    readonly property int number: index * rule.every + (rule.every > 1 && index > 0 ? 0 : 1)
                    readonly property bool tall: number === 1 || number % rule.label === 0
                    x: rule.placeOf(number - 1) - width / 2
                    width: Theme.dp(tall ? 2.2 : 1.4)
                    height: Theme.dp(tall ? 15 : 9)
                    color: "#7A4E2E"
                }
            }
            Repeater {
                model: tray.flat || rule.count < 2 ? 0 : Math.floor(rule.count / rule.label) + 1
                Label {
                    required property int index
                    readonly property int number: index === 0 ? 1 : index * rule.label
                    visible: index === 0 || (number > 1 && Math.abs(rule.placeOf(number - 1) - rule.placeOf(0)) > Theme.dp(24)
                                             && (number === rule.count || Math.abs(rule.placeOf(number - 1) - rule.placeOf(rule.count - 1)) > Theme.dp(30)))
                    x: rule.placeOf(number - 1) - width / 2
                    y: parent.height - height - Theme.dp(3)
                    text: number
                    font.pixelSize: Theme.dp(11.5)
                    font.weight: Font.Bold
                    color: "#5A351C"
                }
            }
            Label {
                visible: !tray.flat && rule.count > 1 && rule.count % rule.label !== 0
                x: rule.placeOf(rule.count - 1) - width / 2
                y: parent.height - height - Theme.dp(3)
                text: rule.count
                font.pixelSize: Theme.dp(11.5)
                font.weight: Font.Bold
                color: "#5A351C"
            }
        }
        handle: Item {
            x: rule.placeOf(rule.mark) - width / 2
            width: Theme.dp(tray.flat ? 10 : 18)
            height: parent.height
            SoftRect { visible: tray.flat; anchors.centerIn: parent; width: parent.width; height: Theme.dp(20); radius: Theme.dp(4); color: tray.mark }
            Image {
                visible: !tray.flat
                y: -Theme.dp(11)
                width: parent.width
                height: Theme.dp(38)
                source: "qrc:/reading/ribbon.png"
                mipmap: true
            }
        }
        HoverHandler { id: ruleHover; cursorShape: Qt.PointingHandCursor }
        Tip {
            readonly property int at: {
                const p = Math.max(0, Math.min(1, (ruleHover.point.position.x - rule.pad) / Math.max(1, rule.width - 2 * rule.pad)))
                return rule.pressed ? rule.value : Math.round((tray.reader.rtl ? 1 - p : p) * (rule.count - 1))
            }
            visible: rule.pressed || ruleHover.hovered
            delay: 0
            text: at + 1
            x: Math.max(0, Math.min(rule.width - implicitWidth, rule.placeOf(at) - implicitWidth / 2))
            y: -implicitHeight - Theme.dp(12)
        }
    }
}
