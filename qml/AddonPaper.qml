// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a note taped over the page (an add-on's, and the one to add with):
// as high as what it holds; a click outside, Escape or its cross close it
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root
    default property alias body: column.data
    property color tapeColor: Theme.sections.explore.fill
    property color printColor: Theme.sections.addons.deep
    // the room there is for what it holds
    readonly property real room: (parent ? parent.height : 700) - Theme.dp(72) - topPadding - bottomPadding
    onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))
    Component.onDestruction: if (opened) Theme.openDialogs = Math.max(0, Theme.openDialogs - 1)

    parent: T.Overlay.overlay
    anchors.centerIn: parent
    padding: Theme.dp(24)
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    modal: true
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 150; easing.type: Easing.OutQuad }
        NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 280; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 110; easing.type: Easing.InQuad }
        NumberAnimation { property: "scale"; from: 1; to: 0.97; duration: 110; easing.type: Easing.InQuad }
    }
    T.Overlay.modal: SoftRect {
        radius: Theme.mainCorner
        color: Qt.rgba(0.12, 0.09, 0.08, 0.2)
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }
    background: PaperNote {
        printColor: root.printColor
        Rectangle {
            visible: !Theme.sober
            anchors.horizontalCenter: parent.horizontalCenter
            y: -Theme.dp(9)
            width: Theme.dp(88)
            height: Theme.dp(20)
            radius: Theme.dp(3)
            rotation: -2
            antialiasing: true
            color: Theme.alpha(root.tapeColor, 0.94)
        }
    }
    contentItem: Item {
        implicitHeight: column.implicitHeight
        ColumnLayout {
            id: column
            width: parent.width
            spacing: 0
        }
        ToolButton {
            anchors.right: parent.right
            y: -Theme.dp(4)
            size: Theme.dp(34)
            radius: Theme.disc(size)
            iconText: Icons.close
            iconSize: Theme.dp(12)
            iconColor: Theme.inkSoft
            description: qsTr("Close")
            onClicked: root.close()
        }
    }
}
