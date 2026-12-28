// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Leer — a chapter ends: your reading card, stamped, and what comes
// next as a photograph beside it, with the way on
import QtQuick
import VISIV.Core

Item {
    id: end
    required property Item reader
    property real room: 0                 // how wide it may be
    readonly property bool flat: Theme.sober
    readonly property bool both: room >= Theme.dp(700)
    readonly property color paper: flat ? "#26282C" : "#FFFDF6"
    readonly property color ink: flat ? "#EDEEF0" : "#33291F"
    readonly property color faint: Theme.alpha(ink, 0.72)
    readonly property color mark: flat ? "#8FA5C0" : "#D8604F"
    readonly property var next: reader.nextChapter
    width: row.width
    height: row.height

    // the last four read, this one the last
    readonly property var lines: {
        if (!visible)
            return []
        const at = reader.chapterIndex, out = []
        for (let i = Math.max(0, at - 3); i <= at; ++i) {
            const c = reader.chapters[i]
            if (!c)
                continue
            const p = Reader.progressOf(reader.workKey, c.id)
            const day = p.at ? new Date(p.at * (p.at < 1e12 ? 1000 : 1)) : null
            const today = new Date()
            out.push({ number: c.number > 0 ? c.number : i + 1, title: c.title || qsTr("Chapter %1").arg(c.number || i + 1),
                       when: i === at || day && day.toDateString() === today.toDateString() ? qsTr("Today") : day ? Qt.locale().toString(day, "d MMM") : "" })
        }
        return out
    }
    readonly property int readCount: { if (!visible) return 0; const m = Reader.readMap(reader.workKey); return reader.chapters.filter(c => m[c.id] || c.id === reader.chapter.id).length }

    Row {
        id: row
        spacing: Theme.dp(44)
        Item {
            visible: end.both
            width: Theme.dp(340)
            height: Theme.dp(372)
            rotation: end.flat ? 0 : -2
            Shade { target: card; cornerRadius: Theme.corner(Theme.dp(20)); color: "#1A0D06"; strength: 0.42; spread: Theme.dp(26); offsetY: Theme.dp(12) }
            SoftRect { id: card; anchors.fill: parent; radius: Theme.dp(20); color: end.paper }
            Column {
                x: Theme.dp(24)
                y: Theme.dp(20)
                width: parent.width - 2 * x
                Label { text: qsTr("Your Reading Card"); font.pixelSize: Theme.dp(13); color: end.faint }
                Label {
                    width: parent.width
                    text: end.reader.work.name || ""
                    font.family: Theme.displayFamily
                    font.weight: Font.ExtraBold
                    font.pixelSize: Theme.dp(23)
                    elide: Text.ElideRight
                    color: end.ink
                    bottomPadding: Theme.dp(10)
                }
                Rectangle { width: parent.width; height: Theme.dp(2.5); color: end.mark }
                Repeater {
                    model: 6
                    Item {
                        required property int index
                        readonly property var line: end.lines[index]
                        width: parent.width
                        height: Theme.dp(36)
                        Label { visible: !!parent.line; anchors.verticalCenter: parent.verticalCenter; text: parent.line ? parent.line.number : ""; font.pixelSize: Theme.dp(14); font.weight: Font.Bold; color: end.ink }
                        Label {
                            visible: !!parent.line
                            x: Theme.dp(38)
                            width: when.x - x - Theme.dp(8)
                            anchors.verticalCenter: parent.verticalCenter
                            text: parent.line ? parent.line.title : ""
                            font.pixelSize: Theme.dp(14)
                            elide: Text.ElideRight
                            color: end.ink
                        }
                        Label { id: when; x: parent.width - width; anchors.verticalCenter: parent.verticalCenter; text: parent.line ? parent.line.when : ""; font.pixelSize: Theme.dp(13); color: end.faint }
                        Rectangle { y: parent.height - height; width: parent.width; height: Math.max(1, Theme.dp(1.4)); color: Theme.alpha(end.ink, 0.14) }
                    }
                }
                Label {
                    topPadding: Theme.dp(14)
                    text: qsTr("%1 of %2 chapters read").arg(end.readCount).arg(end.reader.chapters.length)
                    font.pixelSize: Theme.dp(14)
                    color: end.ink
                }
            }
            // the stamp
            SoftRect {
                x: parent.width - width - Theme.dp(26)
                y: Theme.dp(96) + Math.min(4, Math.max(2, end.lines.length)) * Theme.dp(36) - Theme.dp(4)
                width: stamp.implicitWidth + Theme.dp(28)
                height: Theme.dp(50)
                radius: Theme.dp(13)
                color: "transparent"
                border.width: Theme.dp(3.5)
                border.color: end.mark
                rotation: end.flat ? 0 : -11
                opacity: 0.86
                Label { id: stamp; anchors.centerIn: parent; text: qsTr("Finished!").toUpperCase(); font.family: Theme.displayFamily; font.weight: Font.ExtraBold; font.pixelSize: Theme.dp(22); color: end.mark }
            }
        }
        Column {
            width: Theme.dp(320)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.dp(22)
            Item {
                width: parent.width
                height: words.y + words.height + Theme.dp(18)
                rotation: end.flat ? 0 : 1.5
                Shade { target: photo; cornerRadius: Theme.corner(Theme.dp(20)); color: "#1A0D06"; strength: 0.42; spread: Theme.dp(26); offsetY: Theme.dp(12) }
                SoftRect { id: photo; anchors.fill: parent; radius: Theme.dp(20); color: end.paper }
                RoundedImage {
                    id: picture
                    x: Theme.dp(14)
                    y: x
                    width: parent.width - 2 * x
                    height: end.next && status === Image.Ready ? Theme.dp(180) : 0
                    visible: height > 0
                    radius: Theme.dp(12)
                    fillMode: Image.PreserveAspectCrop
                    source: end.next ? (end.next.thumbnail || end.reader.work.poster || "") : ""
                }
                Column {
                    id: words
                    x: Theme.dp(20)
                    y: picture.height > 0 ? picture.y + picture.height + Theme.dp(12) : Theme.dp(22)
                    width: parent.width - 2 * x
                    Label {
                        width: parent.width
                        text: end.next ? (end.next.number > 0 ? qsTr("Chapter %1").arg(end.next.number) : qsTr("the next chapter")) : qsTr("You are up to date")
                        font.pixelSize: Theme.dp(13)
                        elide: Text.ElideRight
                        color: end.faint
                    }
                    Label {
                        width: parent.width
                        visible: text.length > 0
                        text: end.next ? (end.next.title || end.reader.work.name || "") : qsTr("There are no more chapters for now. New ones show up on your shelf.")
                        wrapMode: Text.Wrap
                        maximumLineCount: end.next ? 2 : 4
                        elide: Text.ElideRight
                        font.family: end.next ? Theme.displayFamily : Theme.fontFamily
                        font.weight: end.next ? Font.ExtraBold : Font.Medium
                        font.pixelSize: Theme.dp(end.next ? 21 : 15)
                        color: end.ink
                    }
                }
                Rectangle {
                    visible: !end.flat
                    x: (parent.width - width) / 2
                    y: -height * 0.5
                    width: Theme.dp(80)
                    height: Theme.dp(22)
                    radius: Theme.dp(3)
                    rotation: -3
                    antialiasing: true
                    color: Theme.alpha("#F3BE62", 0.94)
                }
            }
            Row {
                spacing: Theme.dp(10)
                PillButton {
                    accent: true
                    text: end.next ? qsTr("Keep Reading") : qsTr("Close")
                    onClicked: end.next ? end.reader.load(end.next) : end.reader.close()
                }
                PillButton { visible: !!end.next; text: qsTr("Back to the Shelf"); onClicked: end.reader.close() }
            }
        }
    }
}
