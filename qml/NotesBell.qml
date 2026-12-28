// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the notes for you, as a small taped note with a bell: how many are
// new on its sticker (it opens them all). In the band, by the window's
// buttons; only while there are notes.
import QtQuick
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: notesButton
    // (the panel of notes is open: no count, no tip)
    property bool open: false
    signal openNotes()
    readonly property var list: Notices.items.filter(n => (n.kind || "episode") !== "episode")
    readonly property int fresh: Settings.notifyCounts ? list.filter(n => n.unseen).length : 0
    readonly property var sec: Theme.sections.video
    visible: list.length > 0
    implicitWidth: Theme.dp(40)
    implicitHeight: Theme.dp(40)
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.name: (fresh > 0 ? qsTr("%1 new notes for you").arg(fresh) + ". " : "") + qsTr("Notes for you")
    onClicked: notesButton.openNotes()
    rotation: Theme.tilt(hovered ? -1 : 3)
    Behavior on rotation { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
    Tip { text: qsTr("Notes for you"); visible: notesButton.hovered && !notesButton.open; delay: 400
          x: notesButton.width - implicitWidth; y: notesButton.height + Theme.dp(8) }
    background: Item {
        Shade {
            target: notesFace
            cornerRadius: notesFace.radius
            color: Theme.shadowColor
            strength: 0.14
            spread: Theme.dp(10)
            offsetY: Theme.dp(5)
        }
        SoftRect {
            id: notesFace
            anchors.fill: parent
            radius: Theme.dp(12)
            antialiasing: true
            color: Theme.notePaper
            border.width: notesButton.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.ink
        }
        // its tape
        Rectangle {
            x: (parent.width - width) / 2
            y: -Theme.dp(6)
            width: Theme.dp(24)
            height: Theme.dp(11)
            radius: Theme.dp(2)
            rotation: -4
            antialiasing: true
            color: Theme.alpha(Theme.sections.explore.fill, 0.9)
        }
    }
    contentItem: Item {
        IconLabel {
            anchors.centerIn: parent
            text: Icons.bell
            font.pixelSize: Theme.dp(18)
            color: Theme.inkSoft
        }
        Rectangle {
            visible: notesButton.fresh > 0 && !notesButton.open
            x: parent.width - width / 2 - Theme.dp(2)
            y: -Theme.dp(8)
            width: Math.max(Theme.dp(22), notesCount.implicitWidth + Theme.dp(10))
            height: Theme.dp(22)
            radius: height / 2
            rotation: 8
            antialiasing: true
            color: notesButton.sec.candy
            border.width: Theme.dp(2)
            border.color: Theme.notePaper
            Label {
                id: notesCount
                anchors.centerIn: parent
                text: notesButton.fresh > 9 ? "9+" : notesButton.fresh
                font.pixelSize: Theme.dp(11)
                font.weight: Font.ExtraBold
                color: notesButton.sec.onFill
            }
        }
    }
}
