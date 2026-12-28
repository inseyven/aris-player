// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a cinema ticket — its stub on the left (a date, or a word: a
// quality, a time) in a note's color, torn along a dashed line from the rest.
// On paper: what it is for, its name, a line more, a small button. On the
// page's card (a version of a film): where it comes from and what it weighs,
// its own line, its chips — as Sources shows a link
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root

    // the stub: a date (its day of the week, day and month: `date` in ms
    // since 1970) or a word (`stub`, a line break for two)
    property real date: 0
    property string stub: ""
    property var stubPal: Theme.sections.video
    // the rest: paper (a ticket) or the page's card (a version of a film)
    property bool paper: true
    property var cardPal: Theme.sections.video
    // over its name: what it is for (a version: where it comes from), and by
    // it, quieter, `meta` (a version: its size, seeds, kind)
    property string kicker: ""
    property string meta: ""
    property string title: ""
    property string subtitle: ""
    // small outlined words under it (a version: its languages, sound, codec)
    property var chips: []
    // a small button on it ("" none)
    property string buttonText: ""
    property bool buttonDone: false
    signal buttonClicked()
    // its proportions: tall (a date) or short (a version)
    property bool compact: false
    // (a version: what is on its right — play, or a way on)
    property string glyph: Icons.play_filled
    // a version: downloaded to watch offline from here, a button beside play
    // ("": none; "download": it can be; "coming", "paused", "failed", "done":
    // this one is, or is coming)
    property string offline: ""
    signal offlineClicked(Item from)
    // a long one (a column of versions): its chips on its right, in a line
    readonly property bool chipsBeside: compact && width >= Theme.dp(620) && chips.length > 0

    readonly property color paperColor: "#F6EFDC"
    readonly property color body: paper ? paperColor : cardPal.soft
    readonly property color bodyInk: paper ? "#1B1622" : Theme.ink
    readonly property color bodySoft: paper ? "#5A4E62" : Theme.inkSoft
    readonly property color accentInk: paper ? Qt.darker(stubPal.onFill, 1.05) : cardPal.deep
    readonly property real stubWidth: compact ? Theme.dp(74) : Theme.dp(96)
    readonly property real radius: Theme.dp(14)
    readonly property real padY: compact ? Theme.dp(11) : Theme.dp(14)

    implicitWidth: Theme.dp(360)
    implicitHeight: Math.max(compact ? Theme.dp(64) : Theme.dp(124), lines.implicitHeight + 2 * padY)
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.name: [root.stub.replace("\n", " "), root.kicker, root.meta, root.title, root.subtitle].concat(root.chips)
                     .filter(s => s).join(". ")

    property real lift: hovered ? (pressed ? 0.4 : 1) : 0
    Behavior on lift { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

    background: Item {
        Shade {
            target: whole
            cornerRadius: root.radius
            strength: 0.16 + 0.1 * root.lift
            spread: Theme.dp(12)
            offsetY: Theme.dp(8) + Theme.dp(4) * root.lift
        }
        Item {
            id: whole
            width: parent.width
            height: parent.height
            y: -Theme.dp(2) * root.lift
            // the stub
            Rectangle {
                id: stubBox
                width: root.stubWidth
                height: parent.height
                topLeftRadius: root.radius
                bottomLeftRadius: root.radius
                color: root.stubPal.fill
                antialiasing: true
                Column {
                    anchors.centerIn: parent
                    visible: root.date > 0
                    // (a short ticket's date is smaller: it stays on its stub)
                    scale: Math.min(1, (parent.height - Theme.dp(12)) / implicitHeight)
                    readonly property date d: new Date(root.date)
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.locale().dayName(parent.d.getDay(), Locale.ShortFormat).replace(".", "").toUpperCase()
                        font.family: Theme.cineFamily
                        font.weight: Font.DemiBold
                        font.pixelSize: Theme.dp(13)
                        font.letterSpacing: Theme.dp(2)
                        color: root.stubPal.onFill
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: String(parent.d.getDate()).padStart(2, "0")
                        font.family: Theme.cineFamily
                        font.weight: Font.Bold
                        font.pixelSize: Theme.dp(44)
                        height: Theme.dp(46)
                        color: root.stubPal.onFill
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.locale().monthName(parent.d.getMonth(), Locale.ShortFormat).replace(".", "").toUpperCase()
                        font.family: Theme.cineFamily
                        font.weight: Font.DemiBold
                        font.pixelSize: Theme.dp(13)
                        font.letterSpacing: Theme.dp(2)
                        color: root.stubPal.onFill
                    }
                }
                Label {
                    anchors.centerIn: parent
                    width: parent.width - Theme.dp(10)
                    visible: root.date <= 0
                    text: root.stub
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideNone
                    wrapMode: Text.NoWrap
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Theme.dp(10)
                    lineHeight: 1.05
                    font.family: Theme.cineFamily
                    font.weight: Font.Bold
                    font.pixelSize: root.compact ? Theme.dp(17) : Theme.dp(22)
                    font.letterSpacing: Theme.dp(1.2)
                    color: root.stubPal.onFill
                }
            }
            // the rest, torn from it
            Rectangle {
                id: bodyBox
                x: stubBox.width
                width: parent.width - stubBox.width
                height: parent.height
                topRightRadius: root.radius
                bottomRightRadius: root.radius
                color: root.body
                antialiasing: true
                border.width: root.visualFocus ? Theme.dp(2) : 0
                border.color: root.bodyInk
            }
            // the dashed line it tears along, from edge to edge
            CinePerforation {
                x: stubBox.width - width / 2
                height: parent.height
                color: root.paper ? "#CDBFA0" : Theme.alpha(root.bodyInk, 0.28)
            }
        }
    }

    component Chip: Rectangle {
        required property string modelData
        implicitWidth: chipText.implicitWidth + Theme.dp(14)
        implicitHeight: Theme.dp(20)
        radius: height / 2
        color: "transparent"
        border.width: Math.max(1, Theme.dp(1.2))
        border.color: Theme.alpha(root.accentInk, 0.55)
        Label {
            id: chipText
            anchors.centerIn: parent
            text: parent.modelData
            font.pixelSize: Theme.dp(10.5)
            font.weight: Font.Bold
            color: root.accentInk
        }
    }

    contentItem: Item {
        y: -Theme.dp(2) * root.lift
        ColumnLayout {
            id: lines
            x: root.stubWidth + Theme.dp(16)
            y: root.padY
            width: root.width - x - (root.compact ? Theme.dp(40) : Theme.dp(14)) - (root.chipsBeside ? besideChips.implicitWidth + Theme.dp(20) : 0)
                   - (offlineButton.visible ? Theme.dp(34) : 0)
            height: root.height - 2 * root.padY
            spacing: root.compact ? Theme.dp(4) : Theme.dp(3)
            // what it is for (where it comes from), and by it, quieter, the rest
            RowLayout {
                visible: root.kicker.length > 0 || root.meta.length > 0
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                Label {
                    visible: text.length > 0
                    Layout.fillWidth: root.meta.length === 0
                    Layout.maximumWidth: root.meta.length > 0 ? lines.width * 0.6 : lines.width
                    text: root.paper ? root.kicker.toUpperCase() : root.kicker
                    font.family: root.paper ? Theme.cineFamily : Theme.fontFamily
                    font.weight: root.paper ? Font.DemiBold : Font.Bold
                    font.pixelSize: root.paper ? Theme.dp(11) : Theme.dp(12)
                    font.letterSpacing: root.paper ? Theme.dp(2) : 0
                    color: root.accentInk
                }
                Label {
                    visible: text.length > 0
                    Layout.fillWidth: true
                    text: root.meta
                    font.pixelSize: Theme.dp(12)
                    color: root.bodySoft
                }
            }
            Label {
                visible: text.length > 0
                Layout.fillWidth: true
                text: root.title
                font.family: root.compact ? Theme.fontFamily : Theme.displayFamily
                font.weight: root.compact ? Font.Medium : Font.ExtraBold
                font.pixelSize: root.compact ? Theme.dp(14) : Theme.dp(20)
                maximumLineCount: root.compact ? 1 : 2
                wrapMode: root.compact ? Text.NoWrap : Text.Wrap
                elide: root.compact ? Text.ElideMiddle : Text.ElideRight
                lineHeight: 1.05
                color: root.bodyInk
            }
            Label {
                visible: text.length > 0
                Layout.fillWidth: true
                text: root.subtitle
                font.pixelSize: root.compact ? Theme.dp(12.5) : Theme.dp(13)
                color: root.bodySoft
            }
            // its chips, outlined
            Flow {
                visible: root.chips.length > 0 && !root.chipsBeside
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(2)
                spacing: Theme.dp(5)
                Repeater {
                    model: root.chipsBeside ? [] : root.chips
                    delegate: Chip {}
                }
            }
            Item { visible: !root.compact; Layout.fillHeight: true }
            // its button (it says what it did: done, filled)
            T.AbstractButton {
                id: small
                visible: root.buttonText.length > 0 && !root.compact
                Layout.topMargin: Theme.dp(6)
                implicitWidth: smallLabel.implicitWidth + Theme.dp(24)
                implicitHeight: Theme.dp(30)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                onClicked: root.buttonClicked()
                background: SoftRect {
                    radius: Theme.pill(height)
                    color: root.buttonDone ? root.bodyInk : (small.hovered ? Theme.alpha(root.bodyInk, 0.08) : "transparent")
                    border.width: root.buttonDone ? 0 : Theme.dp(1.5)
                    border.color: root.paper ? "#CDBFA0" : Theme.alpha(root.bodyInk, 0.3)
                }
                contentItem: Label {
                    id: smallLabel
                    text: root.buttonText
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: Theme.dp(12.5)
                    font.weight: Font.Bold
                    color: root.buttonDone ? root.body : root.bodyInk
                }
            }
        }
        // (a long one: its chips here, in a line)
        Row {
            id: besideChips
            visible: root.chipsBeside
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(44) + (offlineButton.visible ? Theme.dp(34) : 0)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.dp(5)
            Repeater {
                model: root.chipsBeside ? root.chips : []
                delegate: Chip {}
            }
        }
        // a version downloaded to watch offline, from here: a button by play
        // (its state when this is the one: coming, a check once here)
        T.AbstractButton {
            id: offlineButton
            visible: root.compact && root.offline.length > 0
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(36)
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.dp(30)
            height: width
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            readonly property bool mine: root.offline !== "download"
            Accessible.name: mine ? Theme.offlineTitle({ state: root.offline === "coming" ? "downloading" : root.offline })
                                  : qsTr("Download This One")
            Tip { text: offlineButton.Accessible.name; visible: offlineButton.hovered && !offlineButton.pressed; delay: 500 }
            onClicked: root.offlineClicked(offlineButton)
            background: SoftRect {
                radius: Theme.disc(width)
                color: root.offline === "done" ? root.stubPal.fill
                       : offlineButton.hovered ? Theme.alpha(root.accentInk, 0.14) : "transparent"
                border.width: offlineButton.visualFocus ? Theme.dp(2) : 0
                border.color: root.accentInk
                scale: offlineButton.pressed ? 0.9 : 1
            }
            contentItem: IconLabel {
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: root.offline === "done" ? Icons.check : root.offline === "failed" ? Icons.info
                      : root.offline === "paused" ? Icons.pause_filled : Icons.ic_fluent_arrow_download_24_regular
                font.pixelSize: Theme.dp(14)
                color: root.offline === "done" ? root.stubPal.onFill : root.accentInk
                opacity: offlineButton.mine || root.hovered || offlineButton.hovered ? 1 : 0.4
                SequentialAnimation on opacity {
                    running: root.offline === "coming"
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { to: 0.4; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                }
            }
        }
        // a version plays: said on its right, plainer under the pointer
        IconLabel {
            visible: root.compact
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(16)
            anchors.verticalCenter: parent.verticalCenter
            text: root.glyph
            font.pixelSize: Theme.dp(13)
            color: root.accentInk
            opacity: root.hovered ? 1 : 0.4
        }
    }
}
