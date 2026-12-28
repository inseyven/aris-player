// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — a work off the shelf, asked first (where it was left in it is
// forgotten; what was downloaded of it stays, in Files and Downloads)
import QtQuick
import QtQuick.Layouts
import VISIV.Core

NoteDialog {
    id: root
    property var work: ({})
    eyebrow: qsTr("Your shelf")
    title: qsTr("Remove “%1”?").arg(work.name || qsTr("this work"))
    sec: Theme.sections.read

    function ask(w) {
        work = w || ({})
        open()
    }

    Label {
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.rightMargin: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(14)
        lineHeight: 1.15
        text: qsTr("It leaves your shelf, and where you were in it is forgotten. Its downloaded chapters stay, in Files and Downloads.")
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(10)
        spacing: Theme.dp(10)
        Item { Layout.fillWidth: true }
        PillButton {
            text: qsTr("Cancel")
            onClicked: root.close()
        }
        PillButton {
            accent: true
            text: qsTr("Remove")
            onClicked: {
                if (root.work.key)
                    Reader.removeFromShelf(root.work.key)
                root.close()
            }
        }
    }
}
