// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a menu is a small printed note — paper, a fine guilloche from its
// corner, the ink of the section it belongs to (the film's coral over the
// video); a note can have a little round window onto what lies below
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root

    default property alias content: column.data

    // (kept for callers: library menus print in plain ink, the video's in coral)
    property bool themed: false
    // on dark glass, over a film
    property bool night: false
    readonly property color ink: night ? "#FFFDF6" : Theme.ink
    readonly property color ink2: night ? Qt.rgba(1, 0.96, 0.9, 0.74) : Theme.inkSoft
    property color printColor: night ? "#F6E2C4" : themed ? Theme.inkSoft : Theme.sections.video.deep
    // a round window at the top right, onto what lies below
    property bool windowed: false
    readonly property color textColor: ink
    readonly property color secondaryColor: ink2

    width: Theme.dp(300)
    padding: Theme.dp(8)

    modal: false
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
    onAboutToHide: Theme.popupClosedAt = Date.now()
    // (while it is open, Escape is its own: the window's shortcut waits)
    onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))
    Component.onDestruction: if (opened) Theme.openDialogs = Math.max(0, Theme.openDialogs - 1)

    // long menus (many subtitle tracks, chapters) scroll instead of leaving the window
    property real maxHeight: parent ? parent.height - Theme.dp(32) : 100000
    // the height it would have without scrolling
    readonly property real fullHeight: column.implicitHeight + topPadding + bottomPadding
    implicitHeight: Math.min(fullHeight, maxHeight)

    // open with the bottom edge at `bottomY` (above a bar), horizontally centered on
    // `centerX`, kept inside the parent. The bottom edge stays put while the
    // content (laid out lazily) settles its height.
    property real anchorBottom: -1
    function popupAbove(centerX, bottomY, topLimit) {
        const top = topLimit === undefined ? Theme.dp(16) : topLimit
        maxHeight = Math.max(Theme.dp(120), bottomY - top)
        anchorBottom = bottomY
        const w = parent ? parent.width : width
        x = Math.max(Theme.dp(16), Math.min(w - width - Theme.dp(16), centerX - width / 2))
        y = bottomY - implicitHeight
        growFrom = Qt.point(centerX - x, implicitHeight)
        open()
    }
    // context menu at a point of `item`, kept inside the parent: below the
    // point when it fits, above it otherwise (near the bottom), and if neither
    // fits, as low as it can go without leaving the window
    property point anchorPoint: Qt.point(-1, -1)
    // when it goes above the point: its bottom here instead (a menu under a
    // button goes above the button, not over it); -1, at the point
    property real aboveAt: -1
    function popupAt(item, px, py) {
        const p = item.mapToItem(parent, px, py)
        anchorBottom = -1
        // (under a button: when there is no room, over it, not on it)
        aboveAt = py >= item.height && item.height > 0 ? item.mapToItem(parent, px, 0).y - Theme.dp(6) : -1
        const seen = seenPart()
        maxHeight = seen.bottom - seen.top - Theme.dp(16)
        anchorPoint = p
        x = Math.max(Theme.dp(8), Math.min((parent ? parent.width : 0) - width - Theme.dp(8), p.x))
        place()
        open()
    }
    // what of the parent is on screen, in its own coordinates: one that scrolls
    // is far taller than the window, and a menu at the window's foot was cut
    function seenPart() {
        if (!parent)
            return { top: 0, bottom: 100000 }
        const h = parent.Window.height > 0 ? parent.Window.height : parent.height
        const a = parent.mapFromItem(null, 0, 0).y, b = parent.mapFromItem(null, 0, h).y
        return { top: Math.max(0, a), bottom: Math.min(parent.height, b) }
    }
    function place() {
        const h = height > 0 ? height : implicitHeight
        if (anchorBottom >= 0) {
            y = anchorBottom - h
            growFrom = Qt.point(growFrom.x, h)
            return
        }
        if (anchorPoint.y < 0 || !parent)
            return
        const m = Theme.dp(8), seen = seenPart()
        if (anchorPoint.y + h + m <= seen.bottom)
            y = anchorPoint.y
        else if ((aboveAt >= 0 ? aboveAt : anchorPoint.y) - h >= seen.top + m)
            y = (aboveAt >= 0 ? aboveAt : anchorPoint.y) - h
        else
            y = Math.max(seen.top + m, seen.bottom - h - m)
        growFrom = Qt.point(anchorPoint.x - x, Math.max(0, Math.min(h, anchorPoint.y - y)))
    }
    onHeightChanged: place()
    onImplicitHeightChanged: if (!opened) place()
    onClosed: { anchorBottom = -1; aboveAt = -1; anchorPoint = Qt.point(-1, -1) }

    // show the checked entry when the list scrolls
    // (not one of settings of its own, which begins at its top)
    property bool fromTop: false
    onOpened: if (!fromTop) Qt.callLater(scrollToChecked)
    function scrollToChecked() {
        flick.contentY = 0
        for (let i = 0; i < column.children.length; ++i) {
            const c = column.children[i]
            if (c.checked && c.visible) {
                flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height,
                                                      c.y + c.height / 2 - flick.height / 2))
                break
            }
        }
    }

    // ---- motion: the menu grows out of what opened it, with a little spring,
    // and its rows follow one after another; it leaves quickly ----
    property point growFrom: Qt.point(width / 2, 0)   // in the menu's coordinates
    property real grow: 1
    property real reveal: 1
    function revealAt(itemY) {
        const h = Math.max(1, column.implicitHeight)
        return Math.max(0, Math.min(1, reveal * 1.7 - itemY / h * 0.7))
    }
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 130; easing.type: Easing.OutQuad }
        NumberAnimation { property: "grow"; from: 0; to: 1; duration: 340; easing.type: Easing.OutBack; easing.overshoot: 1.25 }
        NumberAnimation { property: "reveal"; from: 0; to: 1; duration: 300; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 110; easing.type: Easing.InQuad }
        NumberAnimation { property: "grow"; from: 1; to: 0.6; duration: 110; easing.type: Easing.InQuad }
    }

    // the hovered entry: a faint wash of the print
    readonly property color highlightColor: Theme.alpha(printColor, night ? 0.16 : 0.09)
    readonly property color highlightText: ink
    readonly property color lineColor: Theme.alpha(printColor, night ? 0.2 : 0.14)

    // the background scales with the content as it grows
    background: Item {
        transform: Scale {
            origin.x: root.growFrom.x
            origin.y: root.growFrom.y
            xScale: 0.88 + 0.12 * root.grow
            yScale: 0.78 + 0.22 * root.grow
        }
        Shade {
            visible: !root.night
            target: face
            hollow: true        // (the note's window shows the film undimmed)
            cornerRadius: face.cornerRadius
            color: "#0A0618"
            strength: root.themed ? 0.22 : 0.45
            spread: Theme.dp(30)
            offsetY: Theme.dp(16)
        }
        SoftRect {
            anchors.fill: parent
            visible: root.night
            radius: Theme.dp(26)
            color: Theme.onVideo(Theme.sober ? Qt.rgba(0.09, 0.1, 0.12, 0.84) : Qt.rgba(0.115, 0.09, 0.13, 0.82))
            border.width: 1
            border.color: Qt.rgba(1, 0.97, 0.9, 0.1)
        }
        Face {
            id: face
            visible: !root.night
            anchors.fill: parent
            color: Theme.notePaper
            printColor: root.printColor
            cornerRadius: Theme.dp(24)
            guilloche: "tile"
            windowShape: root.windowed ? "circles" : "none"
            windowA: Qt.vector4d(width - Theme.dp(48), Theme.dp(46), 0, 0)
            windowB: Qt.vector4d(0, 0, Theme.dp(28), 1)
            frames: 2
        }
    }

    contentItem: Flickable {
        id: flick
        transform: Scale {
            origin.x: root.growFrom.x - root.leftPadding
            origin.y: root.growFrom.y - root.topPadding
            xScale: 0.88 + 0.12 * root.grow
            yScale: 0.78 + 0.22 * root.grow
        }
        clip: contentHeight > height
        contentWidth: width
        contentHeight: column.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        ColumnLayout {
            id: column
            width: flick.width
            // inline components reach the menu through their parent
            readonly property var menu: root
            spacing: Theme.dp(2)
        }

        // scroll position
        Rectangle {
            visible: flick.interactive
            parent: flick
            anchors.right: parent.right
            anchors.rightMargin: -Theme.dp(4)
            y: flick.visibleArea.yPosition * flick.height
            width: Theme.dp(3)
            height: flick.visibleArea.heightRatio * flick.height
            radius: width / 2
            color: Theme.alpha(root.printColor, 0.3)
        }
    }

    component MenuText: Label {
        color: (parent && parent.menu ? parent.menu.ink : Theme.ink)
    }

    // the note's name: what it is about, small and spaced, over its title
    component Title: ColumnLayout {
        id: title
        property string eyebrow
        property string text
        readonly property var menu: parent ? parent.menu : null
        opacity: menu ? menu.revealAt(y) : 1
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(14)
        Layout.rightMargin: menu && menu.windowed ? Theme.dp(80) : Theme.dp(14)
        Layout.topMargin: Theme.dp(12)
        Layout.bottomMargin: Theme.dp(10)
        spacing: Theme.dp(4)
        Label {
            Layout.fillWidth: true
            visible: text.length > 0
            text: title.eyebrow
            font.pixelSize: Theme.dp(12)
            font.weight: Font.Bold
            font.letterSpacing: Theme.dp(12) * 0.14
            font.capitalization: Font.AllUppercase
            color: title.menu ? title.menu.printColor : (title.menu ? title.menu.ink : Theme.ink)
        }
        Label {
            Layout.fillWidth: true
            text: title.text
            font.family: Theme.displayFamily
            font.weight: Font.Bold
            font.pixelSize: Theme.dp(24)
            font.letterSpacing: -0.025 * Theme.dp(24)
            color: (title.menu ? title.menu.ink : Theme.ink)
            Accessible.role: Accessible.Heading
        }
    }

    // a setting that is on or off: its name (and what it does), a switch
    component Toggle: T.AbstractButton {
        id: toggle
        property string detail: ""
        readonly property var menu: parent ? parent.menu : null
        opacity: (menu ? menu.revealAt(y) : 1) * (enabled ? 1 : 0.55)
        transform: Translate { y: (1 - toggle.opacity) * Theme.dp(-6) }
        Layout.fillWidth: true
        implicitHeight: Math.max(Theme.dp(52), texts.implicitHeight + Theme.dp(16))
        hoverEnabled: true
        focusPolicy: Qt.StrongFocus
        Accessible.role: Accessible.CheckBox
        Accessible.checked: checked
        Accessible.name: text
        background: Item {
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: Theme.dp(14); rightMargin: Theme.dp(14) }
                height: 1
                color: toggle.menu ? toggle.menu.lineColor : Theme.separator
            }
            SoftRect {
                anchors.fill: parent
                anchors.topMargin: Theme.dp(3)
                anchors.bottomMargin: Theme.dp(2)
                radius: Theme.dp(14)
                color: toggle.menu ? toggle.menu.highlightColor : "transparent"
                opacity: toggle.hovered || toggle.visualFocus ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
        }
        contentItem: RowLayout {
            spacing: Theme.dp(16)
            ColumnLayout {
                id: texts
                Layout.fillWidth: true
                Layout.leftMargin: Theme.dp(14)
                spacing: Theme.dp(1)
                Label {
                    Layout.fillWidth: true
                    text: toggle.text
                    font.pixelSize: Theme.dp(15)
                    font.weight: Font.DemiBold
                    color: (toggle.menu ? toggle.menu.ink : Theme.ink)
                }
                Label {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: toggle.detail
                    font.pixelSize: Theme.dp(13)
                    color: (toggle.menu ? toggle.menu.ink2 : Theme.inkSoft)
                    wrapMode: Text.Wrap
                }
            }
            SoftRect {
                Layout.rightMargin: Theme.dp(14)
                implicitWidth: Theme.dp(46)
                implicitHeight: Theme.dp(28)
                radius: Theme.pill(height)
                color: toggle.checked ? (toggle.menu && toggle.menu.night ? (Theme.sober ? "#8FACC8" : "#F3BE62") : Theme.accent) : Theme.alpha((toggle.menu ? toggle.menu.ink : Theme.ink), 0.18)
                Behavior on color { ColorAnimation { duration: 160 } }
                SoftRect {
                    width: Theme.dp(22)
                    height: width
                    radius: Theme.disc(width)
                    y: Theme.dp(3)
                    x: toggle.checked ? parent.width - width - Theme.dp(3) : Theme.dp(3)
                    Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    color: Theme.cream
                    border.width: 1
                    border.color: Qt.rgba(0, 0, 0, 0.12)
                }
            }
        }
    }

    component Header: MenuText {
        id: header
        readonly property var menu: parent ? parent.menu : null
        opacity: menu ? menu.revealAt(y) : 1
        transform: Translate { y: (1 - header.opacity) * Theme.dp(-6) }
        Layout.fillWidth: true
        leftPadding: Theme.dp(12)
        topPadding: Theme.dp(8)
        bottomPadding: Theme.dp(4)
        font.pixelSize: Theme.dp(11)
        font.weight: Font.Bold
        font.letterSpacing: Theme.dp(11) * 0.14
        font.capitalization: Font.AllUppercase
        color: (menu ? menu.printColor : (menu ? menu.ink2 : Theme.inkSoft))
    }

    component Separator: Rectangle {
        readonly property var menu: parent ? parent.menu : null
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(12)
        Layout.rightMargin: Theme.dp(12)
        Layout.topMargin: Theme.dp(6)
        Layout.bottomMargin: Theme.dp(6)
        implicitHeight: 1
        color: menu ? menu.lineColor : Theme.separator
    }

    component Entry: T.ItemDelegate {
        id: item

        property string trailingText: ""
        readonly property var menu: parent ? parent.menu : null
        property bool hasSubmenu: false
        property bool closeOnClick: true
        // (in the place of the check: "‹" of a way back)
        property string iconText: ""

        Layout.fillWidth: true
        implicitHeight: Theme.dp(34)
        hoverEnabled: true
        focusPolicy: Qt.StrongFocus
        leftPadding: Theme.dp(12)
        rightPadding: Theme.dp(12)

        // the hovered entry: a wash of the print, that fades where it is
        background: SoftRect {
            id: lit
            readonly property bool on: item.hovered || item.visualFocus
            radius: Theme.dp(14)
            color: menu ? menu.highlightColor : Theme.alpha((item.menu ? item.menu.ink : Theme.ink), 0.08)
            opacity: lit.on ? 1 : 0
            scale: lit.on ? 1 : 0.96
            Behavior on opacity { NumberAnimation { duration: lit.on ? 60 : 170; easing.type: Easing.OutQuad } }
            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
        }
        opacity: menu ? menu.revealAt(y) : 1
        transform: Translate { y: (1 - item.opacity) * Theme.dp(-6) }

        contentItem: RowLayout {
            spacing: Theme.dp(10)

            IconLabel {
                Layout.preferredWidth: Theme.dp(16)
                text: item.checked ? Icons.check : item.iconText
                font.pixelSize: Theme.dp(16)
                color: menu ? menu.printColor : (item.menu ? item.menu.ink : Theme.ink)
            }

            MenuText {
                color: item.menu ? item.menu.ink : Theme.ink
                Layout.fillWidth: true
                // (its name whole: what is beside it, on the right, gets cut short first)
                Layout.minimumWidth: Math.min(implicitWidth, Theme.dp(170))
                text: item.text
                font.weight: item.checked ? Font.DemiBold : Font.Normal
            }

            MenuText {
                visible: item.trailingText.length > 0
                Layout.fillWidth: true
                Layout.maximumWidth: implicitWidth
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
                text: Theme.keys(item.trailingText)
                color: (item.menu ? item.menu.ink2 : Theme.inkSoft)
            }

            IconLabel {
                visible: item.hasSubmenu
                text: Icons.breadcrumb_sep
                font.pixelSize: Theme.dp(14)
                color: (item.menu ? item.menu.ink2 : Theme.inkSoft)
            }
        }

        onClicked: if (closeOnClick && menu) menu.close()
    }

    // label, value and − / + buttons; clicking the value resets it
    component Stepper: Item {
        id: stepper
        opacity: menu ? menu.revealAt(y) : 1
        transform: Translate { y: (1 - stepper.opacity) * Theme.dp(-6) }
        property string text
        property string valueText
        property bool isDefault: true
        signal decrease()
        signal increase()
        signal reset()
        readonly property var menu: parent ? parent.menu : null
        readonly property color fg: (stepper.menu ? stepper.menu.ink : Theme.ink)
        readonly property color dim: (stepper.menu ? stepper.menu.ink2 : Theme.inkSoft)

        Layout.fillWidth: true
        implicitHeight: Theme.dp(34)

        Label {
            anchors.left: parent.left
            anchors.leftMargin: Theme.dp(12 + 16 + 10)
            anchors.verticalCenter: parent.verticalCenter
            text: stepper.text
            color: stepper.fg
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(6)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.dp(2)
            StepButton { glyph: "−"; fg: stepper.fg; onClicked: stepper.decrease(); Accessible.name: qsTr("Decrease %1").arg(stepper.text) }
            T.AbstractButton {
                id: valueButton
                implicitWidth: Theme.dp(64)
                implicitHeight: Theme.dp(26)
                hoverEnabled: true
                enabled: !stepper.isDefault
                Accessible.name: qsTr("Reset %1").arg(stepper.text)
                contentItem: Label {
                    text: stepper.valueText
                    horizontalAlignment: Text.AlignHCenter
                    color: stepper.isDefault ? stepper.dim : stepper.fg
                    font.weight: stepper.isDefault ? Font.Normal : Font.DemiBold
                }
                background: SoftRect {
                    radius: Theme.pill(height)
                    color: valueButton.hovered ? Qt.rgba(stepper.fg.r, stepper.fg.g, stepper.fg.b, 0.12) : "transparent"
                }
                onClicked: stepper.reset()
            }
            StepButton { glyph: "+"; fg: stepper.fg; onClicked: stepper.increase(); Accessible.name: qsTr("Increase %1").arg(stepper.text) }
        }

    }

    component StepButton: T.AbstractButton {
        id: sb
        property string glyph
        property color fg: Theme.ink
        implicitWidth: Theme.dp(26)
        implicitHeight: Theme.dp(26)
        hoverEnabled: true
        autoRepeat: true
        contentItem: Label {
            text: sb.glyph
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: Theme.dp(16)
            color: sb.fg
        }
        background: SoftRect {
            radius: Theme.pill(height)
            color: sb.pressed ? Qt.rgba(sb.fg.r, sb.fg.g, sb.fg.b, 0.24)
                              : (sb.hovered ? Qt.rgba(sb.fg.r, sb.fg.g, sb.fg.b, 0.14)
                                            : Qt.rgba(sb.fg.r, sb.fg.g, sb.fg.b, 0.07))
        }
    }

    // a row of small choices (aspect ratio, fit)
    component Choices: Item {
        id: choices
        opacity: menu ? menu.revealAt(y) : 1
        transform: Translate { y: (1 - choices.opacity) * Theme.dp(-6) }
        property string text
        property var model: []          // [{ text, value }]
        property var value
        signal picked(var value)
        readonly property var menu: parent ? parent.menu : null
        readonly property color fg: (choices.menu ? choices.menu.ink : Theme.ink)

        Layout.fillWidth: true
        implicitHeight: plain ? Theme.dp(38) : Theme.dp(52)
        // (on a note of toggles it lines up with them, rule above)
        property bool plain: false

        Rectangle {
            visible: !choices.plain
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: Theme.dp(14); rightMargin: Theme.dp(14) }
            height: 1
            color: choices.menu ? choices.menu.lineColor : Theme.separator
        }
        Label {
            anchors.left: parent.left
            anchors.leftMargin: choices.plain ? Theme.dp(12 + 16 + 10) : Theme.dp(14)
            anchors.verticalCenter: parent.verticalCenter
            text: choices.text
            color: choices.fg
            font.pixelSize: choices.plain ? Theme.fontBody : Theme.dp(15)
            font.weight: choices.plain ? Font.Normal : Font.DemiBold
        }
        // a segmented pill: the chosen one in ink
        SoftRect {
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(6)
            anchors.verticalCenter: parent.verticalCenter
            width: segments.implicitWidth + Theme.dp(6)
            height: choices.plain ? Theme.dp(30) : Theme.dp(38)
            radius: Theme.pill(height)
            color: Theme.alpha(choices.menu ? choices.menu.printColor : (choices.menu ? choices.menu.ink : Theme.ink), 0.09)
        Row {
            id: segments
            anchors.centerIn: parent
            spacing: 0
            Repeater {
                model: choices.model
                delegate: T.AbstractButton {
                    id: chip
                    required property var modelData
                    readonly property bool selected: modelData.value === choices.value
                    implicitHeight: choices.plain ? Theme.dp(24) : Theme.dp(32)
                    implicitWidth: chipLabel.implicitWidth + (choices.plain ? Theme.dp(14) : Theme.dp(28))
                    hoverEnabled: true
                    Accessible.name: choices.text + " " + modelData.text
                    contentItem: Label {
                        id: chipLabel
                        text: chip.modelData.text
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: choices.plain ? Theme.dp(12) : Theme.dp(13)
                        font.weight: Font.DemiBold
                        color: chip.selected ? (choices.menu && choices.menu.night ? "#3A2A08" : Theme.paper) : (choices.menu ? choices.menu.ink : Theme.ink)
                    }
                    background: SoftRect {
                        radius: Theme.pill(height)
                        color: chip.selected ? (choices.menu && choices.menu.night ? (Theme.sober ? "#C4D6E8" : "#FCDD8C") : choices.menu ? choices.menu.ink : Theme.ink) : (chip.hovered ? Theme.alpha((choices.menu ? choices.menu.ink : Theme.ink), 0.08) : "transparent")
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }
                    onClicked: choices.picked(modelData.value)
                }
            }
        }
        }
    }
}
