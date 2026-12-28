// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: an add-on's TV guide for the remote — a few channels at a
// time, what is on them along three hours; up and down a channel, left and
// right a programme (the hours follow); A plays the channel
import QtQuick
import VISIV.Core

Item {
    id: root
    property string title: ""
    property var channels: []
    property var tint: Theme.section("video")
    property bool focused: false
    signal activated(var item, var action)

    property real now: Date.now()
    Timer { interval: 30000; running: true; repeat: true; onTriggered: root.now = Date.now() }
    readonly property real halfHour: 1800000
    readonly property int shownRows: Math.min(6, channels.length)
    readonly property real rowHeight: TvStyle.px(96)
    readonly property real nameWidth: TvStyle.px(300)
    readonly property real lineWidth: Math.max(1, width - nameWidth)
    readonly property real span: 3 * 3600000
    readonly property real msWidth: lineWidth / span

    // the channel lit, and the moment the focus is at along it
    property int row: 0
    property real at: Date.now()
    readonly property var channel: channels.length > 0 ? channels[Math.min(row, channels.length - 1)] : null
    function showAt(c, t) {
        const list = c ? c.programmes : []
        for (let i = 0; i < list.length; ++i)
            if (list[i].start <= t && list[i].end > t)
                return i
        return -1
    }
    readonly property int show: showAt(channel, at)
    readonly property var current: channel
    // the hours shown: the focus in them, half an hour in from the left
    property real viewStart: Math.floor((Date.now() - halfHour) / halfHour) * halfHour
    function follow() {
        const p = channel && show >= 0 ? channel.programmes[show] : null
        const a = p ? Math.max(p.start, at - halfHour) : at
        if (a < viewStart + halfHour / 2 || (p ? Math.min(p.end, a + halfHour) : a) > viewStart + span - halfHour / 2)
            viewStart = Math.floor((a - halfHour) / halfHour) * halfHour
    }
    // the first row shown (the lit one kept in sight)
    property int first: 0
    onRowChanged: {
        if (row < first) first = row
        else if (row >= first + shownRows) first = row - shownRows + 1
        follow()
    }

    function move(d) {
        const r = row + d
        if (r < 0 || r >= channels.length)
            return false
        row = r
        return true
    }
    function step(d) {
        const list = channel ? channel.programmes : []
        const i = show + d
        if (show < 0 || i < 0 || i >= list.length)
            return false
        // (on to the next one: where it begins; back: the same)
        at = d > 0 ? list[i].start + 1 : Math.max(list[i].start + 1, Math.min(at - 1, list[i].end - 1))
        follow()
        return true
    }
    function press() {
        if (!channel)
            return
        const p = show >= 0 ? channel.programmes[show] : null
        root.activated(channel, (p && p.action) || channel.action)
    }
    function hhmm(ms) { return Qt.formatTime(new Date(ms), "HH:mm") }
    function xOf(t) { return (t - viewStart) * msWidth }

    implicitHeight: heading.height + TvStyle.px(26) + TvStyle.px(56) + shownRows * rowHeight + TvStyle.px(16) + TvStyle.px(52)

    Text {
        id: heading
        text: root.title
        color: root.focused ? TvStyle.ink : TvStyle.soft
        font.family: TvStyle.font
        font.pixelSize: TvStyle.px(30)
        font.weight: Font.ExtraBold
    }

    SoftRect {
        id: sheet
        y: heading.height + TvStyle.px(26)
        width: root.width
        height: TvStyle.px(56) + root.shownRows * root.rowHeight + TvStyle.px(16)
        radius: TvStyle.px(TvStyle.radius * 1.4)
        color: root.tint.card
        clip: true

        // the hours
        Item {
            id: ruler
            x: root.nameWidth
            width: root.lineWidth
            height: TvStyle.px(56)
            clip: true
            Repeater {
                model: 7
                delegate: Text {
                    required property int index
                    readonly property real t: root.viewStart + index * root.halfHour
                    x: root.xOf(t) + TvStyle.px(10)
                    y: TvStyle.px(16)
                    text: root.hhmm(t)
                    color: TvStyle.soft
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(20)
                    font.weight: Font.Bold
                }
            }
        }

        Column {
            y: ruler.height
            width: parent.width
            Repeater {
                model: root.channels.slice(root.first, root.first + root.shownRows)
                delegate: Item {
                    id: line
                    required property var modelData
                    required property int index
                    readonly property bool lit: root.focused && root.first + index === root.row
                    width: sheet.width
                    height: root.rowHeight
                    Rectangle {
                        visible: line.index > 0
                        width: parent.width
                        height: 1
                        color: Theme.alpha(TvStyle.ink, 0.08)
                    }
                    // the channel
                    SoftRect {
                        x: TvStyle.px(22)
                        anchors.verticalCenter: parent.verticalCenter
                        width: TvStyle.px(64)
                        height: width
                        radius: TvStyle.px(16)
                        color: root.tint.fill
                        RoundedImage {
                            anchors.fill: parent
                            anchors.margins: TvStyle.px(8)
                            radius: 0
                            source: line.modelData.image || ""
                            fillMode: Image.PreserveAspectFit
                            visible: status === Image.Ready
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: !line.modelData.image
                            text: (line.modelData.title || "").split(/[\s\-_.,:]+/).filter(w => w.length > 0).slice(0, 2).map(w => w.charAt(0).toUpperCase()).join("")
                            color: root.tint.onFill
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(22)
                            font.weight: Font.ExtraBold
                        }
                    }
                    Text {
                        x: TvStyle.px(104)
                        width: root.nameWidth - x - TvStyle.px(16)
                        anchors.verticalCenter: parent.verticalCenter
                        text: line.modelData.title
                        elide: Text.ElideRight
                        color: line.lit ? TvStyle.ink : TvStyle.soft
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(24)
                        font.weight: Font.ExtraBold
                    }
                    // what is on it
                    Item {
                        x: root.nameWidth
                        width: root.lineWidth
                        height: parent.height
                        clip: true
                        Repeater {
                            model: line.modelData.programmes.filter(p => p.end > root.viewStart - 3600000 && p.start < root.viewStart + root.span + 3600000)
                            delegate: SoftRect {
                                id: block
                                required property var modelData
                                readonly property bool onNow: root.now >= modelData.start && root.now < modelData.end
                                // (its start says which: the lists are copies, never the same object)
                                readonly property bool lit: line.lit && root.show >= 0 && root.channel.programmes[root.show].start === modelData.start
                                readonly property real startX: root.xOf(modelData.start)
                                x: startX + TvStyle.px(4)
                                y: TvStyle.px(8)
                                width: Math.max(TvStyle.px(6), root.xOf(modelData.end) - startX - TvStyle.px(8))
                                height: parent.height - TvStyle.px(16)
                                radius: TvStyle.px(16)
                                color: onNow ? root.tint.fill : Theme.alpha(TvStyle.ink, modelData.end <= root.now ? 0.03 : 0.08)
                                border.width: lit ? TvStyle.px(5) : 0
                                border.color: TvStyle.ink
                                Column {
                                    x: Math.max(TvStyle.px(16), -block.startX + TvStyle.px(16))
                                    width: Math.max(0, block.width - x - TvStyle.px(10))
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: TvStyle.px(2)
                                    Text {
                                        width: parent.width
                                        text: block.modelData.title
                                        elide: Text.ElideRight
                                        color: block.onNow ? root.tint.onFill : TvStyle.ink
                                        font.family: TvStyle.font
                                        font.pixelSize: TvStyle.px(22)
                                        font.weight: Font.ExtraBold
                                    }
                                    Text {
                                        width: parent.width
                                        text: root.hhmm(block.modelData.start)
                                        elide: Text.ElideRight
                                        color: block.onNow ? Theme.alpha(root.tint.onFill, 0.8) : TvStyle.soft
                                        font.family: TvStyle.font
                                        font.pixelSize: TvStyle.px(18)
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // now
        Rectangle {
            readonly property real atX: root.nameWidth + root.xOf(root.now)
            visible: atX > root.nameWidth && atX < sheet.width
            x: atX - 1
            y: ruler.height - TvStyle.px(6)
            width: TvStyle.px(3)
            height: sheet.height - y
            color: Theme.dark ? root.tint.deep : root.tint.onFill
        }
    }

    // the programme lit, in words under the guide
    Text {
        anchors.top: sheet.bottom
        anchors.topMargin: TvStyle.px(14)
        width: root.width
        visible: root.focused && !!root.channel && root.show >= 0
        readonly property var p: root.channel && root.show >= 0 ? root.channel.programmes[root.show] : null
        text: p ? root.hhmm(p.start) + " – " + root.hhmm(p.end) + "  ·  " + p.title + (p.description ? "  ·  " + p.description : "") : ""
        elide: Text.ElideRight
        color: TvStyle.soft
        font.family: TvStyle.font
        font.pixelSize: TvStyle.px(22)
        font.weight: Font.DemiBold
    }
}
