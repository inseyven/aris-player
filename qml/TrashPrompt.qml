// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// asks before files go to the recycle bin (Move to Recycle Bin…)
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root
    onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))

    property string title: ""
    property string message: ""
    // (after: what could not go, said; only OK)
    property bool telling: false
    readonly property string acceptText: telling ? qsTr("OK") : Platform.windows ? qsTr("Move to Recycle Bin") : qsTr("Move to Trash")
    property var onAccept: null      // function()

    // `count` files, the first called `name`
    function ask(count, name, callback) {
        // (Windows: the Recycle Bin; elsewhere: the Trash)
        title = Platform.windows ? (count === 1 ? qsTr("Move “%1” to the Recycle Bin?").arg(name)
                                                : qsTr("Move %n files to the Recycle Bin?", "", count))
                                 : (count === 1 ? qsTr("Move “%1” to the Trash?").arg(name)
                                                : qsTr("Move %n files to the Trash?", "", count))
        message = count === 1 ? qsTr("You can bring it back from there until it is emptied.")
                              : qsTr("You can bring them back from there until it is emptied.")
        onAccept = callback
        telling = false
        open()
    }
    function tell(t, m) {
        title = t
        message = m
        onAccept = null
        telling = true
        open()
    }

    parent: T.Overlay.overlay
    width: Theme.dp(380)
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? parent.height * 0.28 : 0
    padding: Theme.dp(24)
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    modal: true
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160; easing.type: Easing.OutQuad }
        NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120; easing.type: Easing.InQuad }
        NumberAnimation { property: "scale"; from: 1; to: 0.97; duration: 120; easing.type: Easing.InQuad }
    }
    onOpened: acceptButton.forceActiveFocus()

    function accept() {
        const callback = onAccept
        close()
        if (callback)
            callback()
    }

    T.Overlay.modal: SoftRect { radius: Theme.mainCorner; color: Qt.rgba(0.12, 0.09, 0.08, 0.32) }

    // ARIS: a printed note in the playlists' ink
    background: PaperNote { printColor: Theme.sections.lists.deep; cornerRadius: Theme.dp(26) }

    contentItem: ColumnLayout {
        spacing: Theme.dp(14)
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: root.title
            font.family: Theme.displayFamily
            font.pixelSize: Theme.dp(24)
            font.weight: Font.Bold
            font.letterSpacing: -0.025 * Theme.dp(24)
            color: Theme.ink
        }
        Label {
            Layout.fillWidth: true
            text: root.message
            wrapMode: Text.Wrap
            color: Theme.inkSoft
        }
        Row {
            Layout.alignment: Qt.AlignRight
            spacing: Theme.dp(10)
            PillButton { visible: !root.telling; text: qsTr("Cancel"); onClicked: root.close() }
            PillButton { id: acceptButton; accent: true; text: root.acceptText; onClicked: root.accept(); Keys.onReturnPressed: root.accept() }
        }
    }
}
