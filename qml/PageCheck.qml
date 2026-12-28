// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// A website an add-on reads asks to check that a person is there: its page,
// for a moment, in this sheet (the page itself in the room left for it).
// ARIS never answers the check; the sheet goes away by itself once it is done.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

NoteDialog {
    id: root
    eyebrow: qsTr("A check from %1").arg(Pages.checkingSite)
    title: qsTr("Are you there?")
    sec: Theme.sections.explore
    width: Math.min(Theme.dp(720), (parent ? parent.width : 760) - Theme.dp(48))
    closePolicy: T.Popup.NoAutoClose

    // (the page goes where the room is; again when the window moves)
    function place() {
        if (!opened || !room.visible)
            return
        const p = room.mapToItem(null, 0, 0)
        Pages.placeCheck(room.Window.window, p.x, p.y, room.width, room.height)
    }
    onOpened: Qt.callLater(place)
    Connections {
        target: Pages
        function onCheckingChanged() {
            if (Pages.checking)
                root.open()
            else if (root.opened)
                root.close()
        }
    }
    Connections {
        target: room.Window.window
        enabled: root.opened
        function onXChanged() { root.place() }
        function onYChanged() { root.place() }
        function onWidthChanged() { Qt.callLater(root.place) }
        function onHeightChanged() { Qt.callLater(root.place) }
    }

    Label {
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.rightMargin: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(14)
        lineHeight: 1.15
        text: qsTr("%1 wants to check that a person is there before %2 can read it. Do it below: this closes by itself once it is done.")
              .arg(Pages.checkingSite).arg(Pages.checkingAddon || qsTr("the add-on"))
    }
    // the room for the page (its own window lies over it)
    SoftRect {
        id: room
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(Theme.dp(520), root.bodyRoom - Theme.dp(120))
        radius: Theme.dp(10)
        color: "#ffffff"
        onWidthChanged: Qt.callLater(root.place)
        onHeightChanged: Qt.callLater(root.place)
        LoadingDots { anchors.centerIn: parent }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(6)
        Item { Layout.fillWidth: true }
        PillButton {
            text: qsTr("Cancel")
            onClicked: Pages.cancelCheck()
        }
    }
}
