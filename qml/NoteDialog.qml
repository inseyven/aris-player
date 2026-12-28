// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a dialog as a printed note — an eyebrow, a title, and what it holds
// (as high as it needs, never higher than the window)
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root
    onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))

    property string eyebrow
    property string title
    property var sec: Theme.sections.explore
    default property alias body: bodyColumn.data
    // room the body may take (a list in it scrolls within it)
    readonly property real bodyRoom: (parent ? parent.height : 600) - Theme.dp(96) - topPadding - bottomPadding - Theme.dp(80)

    parent: T.Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(Theme.dp(580), (parent ? parent.width : 640) - Theme.dp(48))
    padding: Theme.dp(28)
    topPadding: Theme.dp(26)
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
    T.Overlay.modal: SoftRect {
        radius: Theme.mainCorner
        color: Qt.rgba(0.12, 0.09, 0.08, 0.32)
        Behavior on opacity { NumberAnimation { duration: 160 } }
    }

    background: PaperNote { printColor: root.sec.deep }

    contentItem: ColumnLayout {
        spacing: 0
        Label {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.eyebrow
            font.pixelSize: Theme.dp(12)
            font.weight: Font.Bold
            font.letterSpacing: Theme.dp(12) * 0.14
            font.capitalization: Font.AllUppercase
            color: root.sec.deep
        }
        Label {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(4)
            text: root.title
            elide: Text.ElideRight
            font.family: Theme.displayFamily
            font.pixelSize: Theme.dp(26)
            font.weight: Font.Bold
            font.letterSpacing: -0.025 * Theme.dp(26)
            color: Theme.ink
            Accessible.role: Accessible.Heading
        }
        ColumnLayout {
            id: bodyColumn
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(16)
            spacing: Theme.dp(10)
        }
    }
}
