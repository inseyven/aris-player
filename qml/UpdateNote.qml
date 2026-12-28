// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// A new version, said when the app opens: what is new, and to update now
// or later (the toolbar keeps its button meanwhile)
import QtQuick
import QtQuick.Layouts
import VISIV.Core

NoteDialog {
    id: root
    eyebrow: qsTr("New version")
    title: qsTr("%1 %2 is here").arg(Qt.application.displayName).arg(Updater.latestVersion)
    sec: Theme.sections.home

    Flickable {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(notes.implicitHeight, Math.max(Theme.dp(120), root.bodyRoom - Theme.dp(150)))
        contentHeight: notes.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        Label {
            id: notes
            width: parent.width
            leftPadding: Theme.dp(4)
            rightPadding: Theme.dp(4)
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(14)
            lineHeight: 1.15
            text: Updater.notes.length > 0 ? Updater.notes : qsTr("Fixes and improvements.")
        }
    }
    Label {
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.topMargin: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(12)
        color: Theme.inkSoft
        text: qsTr("You have %1. Settings, library and playlists stay.").arg(Updater.currentVersion)
              + (Updater.full ? " " + qsTr("It is the full installer (a new playback engine).") : "")
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(10)
        spacing: Theme.dp(10)
        Item { Layout.fillWidth: true }
        PillButton { text: qsTr("Later"); onClicked: root.close() }
        PillButton {
            accent: true
            text: qsTr("Update Now")
            onClicked: { root.close(); Updater.install() }
        }
    }
}
