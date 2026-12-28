// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a TV guide on an add-on's tab — its channels down the side, what is
// on each along the hours, now a line across them all. The hours slide
// sideways (its arrows, Now, a wheel turned sideways or with Shift, a drag);
// a channel pressed: what it does (it plays); a programme: its own, else its
// channel's
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

ColumnLayout {
    id: root
    property string title: ""
    property var channels: []
    property var tint: Theme.section("video")
    signal activated(var item, var action)
    spacing: Theme.dp(14)

    property real now: Date.now()
    Timer { interval: 30000; running: root.visible; repeat: true; onTriggered: root.now = Date.now() }
    readonly property real halfHour: 1800000
    readonly property real hourWidth: Theme.dp(300)
    readonly property real rowHeight: Theme.dp(62)
    readonly property real nameWidth: Math.min(Theme.dp(230), width * 0.3)
    readonly property real msWidth: hourWidth / 3600000
    readonly property real lineWidth: Math.max(1, width - nameWidth)
    // where its hours start (half an hour before now, on the half hour)
    property real viewStart: Math.floor((Date.now() - halfHour) / halfHour) * halfHour
    readonly property real viewEnd: viewStart + lineWidth / msWidth
    function xOf(t) { return (t - viewStart) * msWidth }
    // what the guide has, first to last
    readonly property var span: {
        let a = Infinity, b = 0
        for (const c of channels)
            for (const p of c.programmes) {
                a = Math.min(a, p.start)
                b = Math.max(b, p.end)
            }
        return a < b ? { from: a, to: b } : { from: now - 3600000, to: now + 6 * 3600000 }
    }
    function slideTo(t) {
        const least = span.from - halfHour, most = Math.max(least, span.to + halfHour - lineWidth / msWidth)
        viewStart = Math.max(least, Math.min(most, t))
    }
    // the programmes a row makes: of a few hours around those shown, made
    // again only when the hours shown move past them (not at every step)
    readonly property real windowFrom: Math.floor(viewStart / (2 * 3600000)) * 2 * 3600000 - 2 * 3600000
    readonly property real windowTo: windowFrom + 6 * 3600000 + lineWidth / msWidth
    function hhmm(ms) { return Qt.formatTime(new Date(ms), "HH:mm") }
    function dayName(ms) {
        const d = new Date(ms), t = new Date(now)
        const same = d.toDateString() === t.toDateString()
        const tomorrow = new Date(t.getFullYear(), t.getMonth(), t.getDate() + 1).toDateString() === d.toDateString()
        if (same) return qsTr("Today")
        if (tomorrow) return qsTr("Tomorrow")
        const s = Qt.locale().dayName(d.getDay(), Locale.LongFormat) + " " + Qt.locale().toString(d, "d MMM")
        return s.charAt(0).toUpperCase() + s.slice(1)
    }
    function initials(name) {
        return (name || "").split(/[\s\-_.,:]+/).filter(w => w.length > 0).slice(0, 2).map(w => w.charAt(0).toUpperCase()).join("")
    }

    // its title, the day, and the ways along the hours
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.dp(10)
        Label {
            visible: text.length > 0
            text: root.title
            font.family: Theme.displayFamily
            font.weight: Font.Bold
            font.pixelSize: Theme.dp(22)
            font.letterSpacing: -0.02 * Theme.dp(22)
            color: Theme.ink
            Accessible.role: Accessible.Heading
        }
        Label {
            Layout.alignment: Qt.AlignBaseline
            text: root.dayName(root.viewStart + root.lineWidth / root.msWidth / 2)
            font.pixelSize: Theme.dp(14)
            font.weight: Font.DemiBold
            color: Theme.inkSoft
        }
        Item { Layout.fillWidth: true }
        PillButton {
            implicitHeight: Theme.dp(34)
            text: qsTr("Now")
            enabled: root.now < root.viewStart || root.now > root.viewEnd - root.halfHour
            onClicked: root.slideTo(Math.floor((root.now - root.halfHour) / root.halfHour) * root.halfHour)
        }
        ToolButton {
            size: Theme.dp(34)
            radius: size / 2
            iconText: Icons.ic_fluent_chevron_left_24
            iconSize: Theme.dp(16)
            description: qsTr("Earlier")
            onClicked: root.slideTo(root.viewStart - 3 * root.halfHour)
        }
        ToolButton {
            size: Theme.dp(34)
            radius: size / 2
            iconText: Icons.ic_fluent_chevron_right_24
            iconSize: Theme.dp(16)
            description: qsTr("Later")
            onClicked: root.slideTo(root.viewStart + 3 * root.halfHour)
        }
    }

    SoftRect {
        id: sheet
        Layout.fillWidth: true
        implicitHeight: ruler.height + root.channels.length * root.rowHeight + Theme.dp(10)
        radius: Theme.dp(24)
        color: root.tint.card
        clip: true

        // the hours, every half hour
        Item {
            id: ruler
            x: root.nameWidth
            width: root.lineWidth
            height: Theme.dp(38)
            clip: true
            Repeater {
                model: Math.max(0, Math.ceil(root.lineWidth / (root.hourWidth / 2)) + 2)
                delegate: Item {
                    required property int index
                    readonly property real t: Math.floor(root.viewStart / root.halfHour) * root.halfHour + index * root.halfHour
                    x: root.xOf(t)
                    height: ruler.height
                    Rectangle { y: Theme.dp(26); width: 1; height: Theme.dp(12); color: Theme.alpha(Theme.ink, 0.18) }
                    Label {
                        x: Theme.dp(6)
                        y: Theme.dp(12)
                        text: root.hhmm(parent.t)
                        font.pixelSize: Theme.dp(12.5)
                        font.weight: Font.Bold
                        color: Theme.inkSoft
                    }
                }
            }
        }

        // the channels
        Column {
            id: rows
            y: ruler.height
            width: parent.width
            Repeater {
                model: root.channels
                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    width: rows.width
                    height: root.rowHeight
                    Rectangle {
                        visible: row.index > 0
                        width: parent.width
                        height: 1
                        color: Theme.alpha(Theme.ink, 0.07)
                    }
                    // the channel itself
                    T.AbstractButton {
                        id: channel
                        width: root.nameWidth
                        height: parent.height
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        Accessible.name: row.modelData.title
                        onClicked: root.activated(row.modelData, row.modelData.action)
                        background: Rectangle {
                            color: channel.hovered ? Theme.alpha(Theme.ink, 0.05) : "transparent"
                            border.width: channel.visualFocus ? Theme.dp(2) : 0
                            border.color: Theme.ink
                        }
                        contentItem: Item {
                            SoftRect {
                                id: logo
                                x: Theme.dp(16)
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.dp(42)
                                height: width
                                radius: Theme.dp(12)
                                color: Theme.alpha(root.tint.fill, Theme.dark ? 0.9 : 1)
                                RoundedImage {
                                    anchors.fill: parent
                                    anchors.margins: Theme.dp(5)
                                    radius: 0
                                    source: row.modelData.image || ""
                                    fillMode: Image.PreserveAspectFit
                                    decodeSize: Qt.size(128, 128)
                                    visible: status === Image.Ready
                                }
                                Label {
                                    anchors.centerIn: parent
                                    visible: !row.modelData.image
                                    text: root.initials(row.modelData.title)
                                    font.pixelSize: Theme.dp(14)
                                    font.weight: Font.ExtraBold
                                    color: root.tint.onFill
                                }
                            }
                            Label {
                                anchors.left: logo.right
                                anchors.leftMargin: Theme.dp(12)
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.dp(10)
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.modelData.title
                                elide: Text.ElideRight
                                maximumLineCount: 2
                                wrapMode: Text.Wrap
                                font.pixelSize: Theme.dp(14)
                                font.weight: Font.Bold
                                color: Theme.ink
                            }
                        }
                    }
                    // what is on it
                    Item {
                        x: root.nameWidth
                        width: root.lineWidth
                        height: parent.height
                        clip: true
                        Repeater {
                            model: row.modelData.programmes.filter(p => p.end > root.windowFrom && p.start < root.windowTo)
                            delegate: T.AbstractButton {
                                id: show
                                required property var modelData
                                readonly property bool onNow: root.now >= modelData.start && root.now < modelData.end
                                readonly property bool over: modelData.end <= root.now
                                readonly property real startX: root.xOf(modelData.start)
                                x: startX + Theme.dp(3)
                                y: Theme.dp(6)
                                width: Math.max(Theme.dp(4), root.xOf(modelData.end) - startX - Theme.dp(6))
                                height: parent.height - Theme.dp(12)
                                hoverEnabled: true
                                focusPolicy: Qt.TabFocus
                                Accessible.name: modelData.title + ", " + root.hhmm(modelData.start) + " – " + root.hhmm(modelData.end)
                                onClicked: root.activated(row.modelData, modelData.action || row.modelData.action)
                                background: SoftRect {
                                    radius: Theme.dp(12)
                                    color: show.onNow ? root.tint.fill
                                           : show.over ? "transparent"
                                           : Theme.alpha(Theme.ink, show.hovered ? 0.1 : 0.06)
                                    border.width: show.visualFocus ? Theme.dp(2) : show.over ? Math.max(1, Theme.dp(1)) : 0
                                    border.color: show.visualFocus ? Theme.ink : Theme.alpha(Theme.ink, 0.1)
                                    // on now: how far along, darker behind
                                    SoftRect {
                                        visible: show.onNow
                                        width: parent.width * (root.now - show.modelData.start) / (show.modelData.end - show.modelData.start)
                                        height: parent.height
                                        radius: parent.radius
                                        color: Theme.alpha(root.tint.onFill, 0.1)
                                    }
                                }
                                contentItem: Item {
                                    clip: true
                                    // (its name stays in sight while it began before the hours shown)
                                    Column {
                                        x: Math.max(Theme.dp(12), -show.startX + Theme.dp(12))
                                        width: Math.max(0, show.width - x - Theme.dp(8))
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: Theme.dp(2)
                                        Label {
                                            width: parent.width
                                            text: show.modelData.title
                                            elide: Text.ElideRight
                                            font.pixelSize: Theme.dp(13.5)
                                            font.weight: Font.Bold
                                            color: show.onNow ? root.tint.onFill : show.over ? Theme.inkSoft : Theme.ink
                                        }
                                        Label {
                                            width: parent.width
                                            text: root.hhmm(show.modelData.start) + (show.modelData.subtitle ? " · " + show.modelData.subtitle : "")
                                            elide: Text.ElideRight
                                            font.pixelSize: Theme.dp(12)
                                            color: show.onNow ? Theme.alpha(root.tint.onFill, 0.8) : Theme.inkSoft
                                        }
                                    }
                                }
                                Tip {
                                    visible: show.hovered && show.width < Theme.dp(260)
                                    delay: 500
                                    text: show.modelData.title + "\n" + root.hhmm(show.modelData.start) + " – " + root.hhmm(show.modelData.end)
                                    y: show.height + Theme.dp(6)
                                }
                            }
                        }
                    }
                }
            }
        }

        // now, across them all
        Item {
            readonly property real at: root.nameWidth + root.xOf(root.now)
            visible: at > root.nameWidth && at < sheet.width
            x: at
            height: sheet.height
            Rectangle {
                x: -1
                y: ruler.height - Theme.dp(4)
                width: 2
                height: parent.height - y
                color: Theme.dark ? root.tint.deep : root.tint.onFill
            }
            Rectangle {
                x: -width / 2
                y: Theme.dp(8)
                width: nowLabel.implicitWidth + Theme.dp(14)
                height: Theme.dp(22)
                radius: height / 2
                color: Theme.dark ? root.tint.deep : root.tint.onFill
                Label {
                    id: nowLabel
                    anchors.centerIn: parent
                    text: root.hhmm(root.now)
                    font.pixelSize: Theme.dp(12)
                    font.weight: Font.ExtraBold
                    color: root.tint.card
                }
            }
        }

        // sideways: a drag along the hours, a wheel turned sideways (or with Shift)
        Item {
            x: root.nameWidth
            width: root.lineWidth
            height: sheet.height
            DragHandler {
                id: drag
                target: null
                xAxis.enabled: true
                yAxis.enabled: false
                property real from: 0
                onActiveChanged: if (active) from = root.viewStart
                onTranslationChanged: if (active) root.slideTo(from - translation.x / root.msWidth)
            }
            // (a wheel turned down without Shift: the page's, it scrolls)
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                onWheel: (wheel) => {
                    const sideways = Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y)
                    if (!sideways && !(wheel.modifiers & Qt.ShiftModifier)) {
                        wheel.accepted = false
                        return
                    }
                    const d = sideways ? wheel.angleDelta.x : wheel.angleDelta.y
                    root.slideTo(root.viewStart - d / 120 * root.halfHour / 2)
                }
            }
        }
    }
}
