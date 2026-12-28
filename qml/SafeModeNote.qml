// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Safe mode, said when ARIS opens in it: why, which add-on was busy when it
// stopped answering, and turning them back on (all, all but that one, or
// later, one by one in Add-ons)
import QtQuick
import QtQuick.Layouts
import VISIV.Core

NoteDialog {
    id: root
    signal showAddons()
    eyebrow: qsTr("Safe mode")
    title: qsTr("Aris opened in safe mode")
    sec: Theme.sections.settings

    readonly property var suspects: SafeMode.suspects.filter(id => NativeAddons.paused.indexOf(id) >= 0)
    readonly property string suspectNames: suspects.map(id => (NativeAddons.packages.find(p => p.id === id) || { name: id }).name).join(", ")

    Label {
        Layout.fillWidth: true
        leftPadding: Theme.dp(4)
        rightPadding: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(14)
        lineHeight: 1.15
        text: (SafeMode.reason === "hung" ? qsTr("Last time, the Aris window stopped answering.")
               : SafeMode.reason === "hangs" ? qsTr("The last two times, Aris stopped answering or was closed soon after opening.")
               : SafeMode.reason === "shift" ? qsTr("You held Shift while Aris opened.")
               : qsTr("Aris was asked to open in safe mode."))
              + " " + qsTr("So that it opens well, your Aris add-ons are paused: their scripts do not run until you turn them back on. The rest is as you left it.")
    }
    // the one that was busy
    SoftRect {
        visible: root.suspects.length > 0
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(2)
        implicitHeight: suspectLabel.implicitHeight + Theme.dp(20)
        radius: Theme.dp(12)
        color: Theme.alpha(Theme.sections.settings.fill, 0.45)
        Label {
            id: suspectLabel
            x: Theme.dp(12)
            y: Theme.dp(10)
            width: parent.width - Theme.dp(24)
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(13.5)
            text: qsTr("<b>%1</b> was working when Aris stopped answering. It is likely the one: turn it back on last, or update it first.").arg(root.suspectNames)
            textFormat: Text.StyledText
        }
    }
    Label {
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.topMargin: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(12)
        color: Theme.inkSoft
        text: qsTr("Next time, hold Shift while Aris opens to open it like this.")
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(10)
        spacing: Theme.dp(10)
        PillButton {
            text: qsTr("Show Add-ons")
            onClicked: { root.close(); root.showAddons() }
        }
        Item { Layout.fillWidth: true }
        PillButton {
            visible: root.suspects.length > 0 && root.suspects.length < NativeAddons.paused.length
            text: qsTr("All but That One")
            onClicked: {
                for (const id of Array.from(NativeAddons.paused))
                    if (root.suspects.indexOf(id) < 0)
                        NativeAddons.resume(id)
                root.close()
            }
        }
        PillButton {
            accent: true
            text: root.suspects.length > 0 ? qsTr("Keep Paused") : qsTr("Turn All Back On")
            onClicked: {
                if (root.suspects.length === 0)
                    NativeAddons.resume("")
                root.close()
            }
        }
    }
}
