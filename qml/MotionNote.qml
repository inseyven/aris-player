// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Smooth motion turned on in the player without RIFE here (Windows): its
// best quality offered, downloaded from the note, its progress in it
import QtQuick
import QtQuick.Layouts
import VISIV.Core

NoteDialog {
    id: root
    eyebrow: qsTr("Smooth motion")
    title: qsTr("Best quality, with RIFE?")
    sec: Theme.sections.video

    readonly property bool installing: Motion.state === "installing"
    readonly property bool failed: Motion.state === "failed"
    // (it is there: nothing more to ask)
    Connections {
        target: Motion
        function onChanged() { if (Motion.state === "ready") root.close() }
    }

    Label {
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.rightMargin: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(14)
        lineHeight: 1.15
        text: root.failed ? qsTr("%1. Try again?").arg(Motion.error)
              : qsTr("RIFE, a neural network, makes frames between each two on your graphics card, up to the screen’s rate, for films and series up to 1440p. It is not part of Aris: about %1 MB, downloaded once from its official sources, each file checked.").arg(Motion.downloadMegabytes)
    }
    // the download, as it goes
    ColumnLayout {
        visible: root.installing
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.rightMargin: Theme.dp(4)
        Layout.topMargin: Theme.dp(4)
        spacing: Theme.dp(6)
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.dp(8)
            radius: height / 2
            color: Theme.alpha(Theme.ink, 0.1)
            Rectangle {
                width: Math.max(height, parent.width * Motion.progress)
                height: parent.height
                radius: height / 2
                color: root.sec.fill
                Behavior on width { NumberAnimation { duration: 200 } }
            }
        }
        Label {
            Layout.fillWidth: true
            font.pixelSize: Theme.dp(12)
            color: Theme.inkSoft
            text: qsTr("Downloading… %1 %").arg(Math.round(Motion.progress * 100))
        }
    }
    Label {
        visible: !root.installing
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.rightMargin: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(12)
        color: Theme.inkSoft
        text: qsTr("Without it, smooth motion blends frames at the screen’s rate. Settings › Video changes it any time.")
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(10)
        spacing: Theme.dp(10)
        Item { Layout.fillWidth: true }
        // (while it downloads: the note away, the download on; or stopped)
        PillButton {
            visible: root.installing
            text: qsTr("Cancel")
            onClicked: { Motion.cancel(); Settings.motionAi = false; root.close() }
        }
        PillButton {
            visible: root.installing
            accent: true
            text: qsTr("Hide")
            onClicked: root.close()
        }
        PillButton {
            visible: !root.installing
            text: qsTr("Blend Only")
            onClicked: { Settings.motionAi = false; Settings.motionAiOffered = true; root.close() }
        }
        PillButton {
            visible: !root.installing
            accent: true
            text: root.failed ? qsTr("Try Again") : qsTr("Download")
            onClicked: { Settings.motionAiOffered = true; Settings.motionAi = true; Motion.install() }
        }
    }
}
