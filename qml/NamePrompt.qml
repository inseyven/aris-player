// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// asks for a name (new playlist, rename)
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root
    onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))

    property string title: qsTr("New Playlist")
    property string placeholder: qsTr("Playlist name")
    property string acceptText: qsTr("Create")
    property var onAccept: null      // function(name)

    function ask(t, callback, initial) {
        title = t
        onAccept = callback
        field.text = initial || ""
        open()
    }

    parent: T.Overlay.overlay
    width: Theme.dp(340)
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
    onOpened: field.forceActiveFocus()

    function accept() {
        const name = field.text.trim()
        if (name.length === 0)
            return
        if (onAccept)
            onAccept(name)
        close()
    }

    T.Overlay.modal: SoftRect { radius: Theme.mainCorner; color: Qt.rgba(0.12, 0.09, 0.08, 0.32) }

    // ARIS: a printed note in the playlists' ink
    background: PaperNote { printColor: Theme.sections.lists.deep; cornerRadius: Theme.dp(26) }

    contentItem: ColumnLayout {
        spacing: Theme.dp(14)
        Label {
            text: root.title
            font.family: Theme.displayFamily
            font.pixelSize: Theme.dp(24)
            font.weight: Font.Bold
            font.letterSpacing: -0.025 * Theme.dp(24)
            color: Theme.ink
        }
        SoftRect {
            Layout.fillWidth: true
            implicitHeight: Theme.dp(46)
            radius: Theme.dp(16)
            color: Theme.alpha(Theme.sections.lists.soft, 0.7)
            border.width: Theme.dp(2)
            border.color: Theme.sections.lists.deep
            TextInput {
                id: field
                anchors.fill: parent
                anchors.leftMargin: Theme.dp(16)
                anchors.rightMargin: Theme.dp(16)
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.ink
                selectionColor: Theme.sections.lists.fill
                font.family: Theme.fontFamily
                font.pixelSize: Theme.dp(15)
                selectByMouse: true
                onAccepted: root.accept()
                Label { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: field.text.length === 0; text: root.placeholder; color: Theme.inkSoft; font.pixelSize: Theme.dp(15) }
            }
        }
        Row {
            Layout.alignment: Qt.AlignRight
            spacing: Theme.dp(10)
            PillButton { text: qsTr("Cancel"); onClicked: root.close() }
            PillButton { accent: true; text: root.acceptText; onClicked: root.accept() }
        }
    }
}
