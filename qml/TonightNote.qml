// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the notes for you, taped to the rail while nothing plays — the first
// one on top (a new episode tonight, what came into your folders…), the
// others peeking out under it, and how many are new on a sticker. It opens
// them all (Notes for you).
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: root

    signal openNotes(Item note)
    // the notes are open beside it
    property bool open: false

    // (new episodes are on their cards on Home: not here as well)
    readonly property var list: Notices.items.filter(n => (n.kind || "episode") !== "episode")
    // the first one not yet seen (or the newest)
    readonly property var entry: list.find(n => n.unseen) || list[0] || null
    readonly property int count: list.length
    readonly property int fresh: Settings.notifyCounts ? list.filter(n => n.unseen).length : 0
    readonly property var sec: Theme.sections.video

    function eyebrowOf(n) {
        if (!n)
            return ""
        const h = new Date().getHours()
        const now = h >= 17 || h < 5 ? qsTr("Tonight") : qsTr("Today")
        switch (n.kind) {
        case "episode": return n.today ? now : qsTr("New episode")
        case "soon": return qsTr("Tomorrow")
        case "library": return qsTr("In your folders")
        case "addon": return qsTr("This week")
        case "version": return qsTr("New version")
        }
        return ""
    }
    function sentenceOf(n) {
        if (!n)
            return ""
        switch (n.kind) {
        case "episode": return qsTr("A new episode of %1 is out.").arg(n.title)
        case "soon": return qsTr("%1: a new episode tomorrow.").arg(n.title)
        case "library": return qsTr("%1, in your folders.").arg(n.title)
        case "addon": return (n.addon ? n.addon + ": " : "") + n.title + "."
        case "version": return n.title + "."
        }
        return n.title || ""
    }

    implicitHeight: body.implicitHeight + Theme.dp(30) + (count > 1 ? Theme.dp(8) : 0)
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.name: (fresh > 0 ? qsTr("%1 new notes for you").arg(fresh) + ". " : "") + body.text
    onClicked: root.openNotes(root)

    // the others, under it
    Repeater {
        model: Math.min(2, Math.max(0, root.count - 1))
        delegate: SoftRect {
            required property int index
            x: Theme.dp(index === 0 ? 6 : 10)
            y: Theme.dp(index === 0 ? 2 : -6)
            width: root.width - Theme.dp(index === 0 ? 10 : 18)
            height: face.height - Theme.dp(4)
            radius: Theme.dp(20)
            rotation: index === 0 ? 3 : -5
            antialiasing: true
            color: Theme.mix(Theme.notePaper, Theme.cycleNote(index === 0 ? 4 : 1).fill, Theme.dark ? 0.16 : 0.3)
        }
    }

    Item {
        id: top
        y: root.count > 1 ? Theme.dp(8) : 0
        width: root.width
        height: root.height - y
        rotation: Theme.tilt(1.5)

        Shade {
            target: face
            cornerRadius: face.cornerRadius
            strength: 0.16
            spread: Theme.dp(14)
            offsetY: Theme.dp(8)
        }
        Face {
            id: face
            anchors.fill: parent
            tilted: top.rotation !== 0
            color: root.hovered ? Theme.mix(Theme.notePaper, root.sec.soft, 0.5) : Theme.notePaper
            Behavior on color { ColorAnimation { duration: 160 } }
            printColor: root.sec.deep
            cornerRadius: Theme.dp(20)
            guilloche: "none"
        }
        // (open: ringed in the section's ink)
        SoftRect {
            anchors.fill: parent
            radius: face.cornerRadius
            antialiasing: true
            color: "transparent"
            visible: root.open || root.visualFocus
            border.width: Theme.dp(2)
            border.color: root.sec.deep
        }
        // a strip of tape holding it
        Rectangle {
            visible: !root.open
            x: Theme.dp(64)
            y: -Theme.dp(9)
            width: Theme.dp(62)
            height: Theme.dp(20)
            radius: Theme.dp(3)
            rotation: -3
            color: Theme.alpha(Theme.sections.explore.fill, 0.92)
        }
        ColumnLayout {
            id: body
            readonly property string text: root.open ? qsTr("%1: %2").arg(root.eyebrowOf(root.entry)).arg(root.entry ? root.entry.title : "")
                                                     : root.sentenceOf(root.entry)
            x: Theme.dp(14)
            y: Theme.dp(16)
            width: root.width - Theme.dp(28)
            spacing: Theme.dp(4)
            Label {
                Layout.fillWidth: true
                text: (root.open && root.count > 1 ? qsTr("%1 notes for you").arg(root.count) : root.eyebrowOf(root.entry)).toUpperCase()
                font.pixelSize: Theme.dp(11.5)
                font.weight: Font.ExtraBold
                font.letterSpacing: 0.04 * Theme.dp(11.5)
                color: root.sec.deep
                elide: Text.ElideRight
            }
            Label {
                Layout.fillWidth: true
                text: body.text
                font.pixelSize: Theme.dp(13.5)
                lineHeight: 1.15
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                maximumLineCount: 3
                color: root.open ? Theme.inkSoft : Theme.ink
            }
        }
        // the holiday: a candy corn (a gingerbread man, an egg) on the note
        FestiveSticker {
            visible: Theme.festiveOn && !root.open
            x: -Theme.dp(14)
            y: parent.height - size + Theme.dp(12)
            name: Theme.festiveSet.note
            size: Theme.dp(40)
            tilt: -14
        }
        // how many are new
        Rectangle {
            visible: root.fresh > 0 && !root.open
            x: parent.width - width + Theme.dp(8)
            y: -Theme.dp(12)
            width: Math.max(Theme.dp(32), countLabel.implicitWidth + Theme.dp(16))
            height: Theme.dp(32)
            radius: height / 2
            rotation: 8
            antialiasing: true
            color: root.sec.candy
            border.width: Theme.dp(3)
            border.color: Theme.notePaper
            Label {
                id: countLabel
                anchors.centerIn: parent
                text: root.fresh > 9 ? "9+" : root.fresh
                font.pixelSize: Theme.dp(14)
                font.weight: Font.ExtraBold
                color: root.sec.onFill
            }
        }
    }
}
