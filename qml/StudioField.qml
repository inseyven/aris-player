// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Studio: a field with its label over it
import QtQuick
import QtQuick.Layouts
import VISIV.Core

ColumnLayout {
    id: root
    property string label
    property alias text: input.text
    property string placeholder
    property bool enabledField: true
    signal edited()
    spacing: Theme.dp(5)
    Label {
        Layout.fillWidth: true
        text: root.label
        elide: Text.ElideRight
        font.pixelSize: Theme.dp(12)
        font.weight: Font.DemiBold
        color: Theme.inkSoft
    }
    SoftRect {
        Layout.fillWidth: true
        implicitHeight: Theme.dp(38)
        radius: Theme.dp(10)
        opacity: root.enabledField ? 1 : 0.5
        color: Theme.dark ? "#1B1A1F" : "#FFFFFF"
        border.width: Math.max(1, Theme.dp(1.5))
        border.color: input.activeFocus ? Theme.sections.studio.deep : Theme.alpha(Theme.ink, 0.2)
        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: Theme.dp(12)
            anchors.rightMargin: Theme.dp(12)
            verticalAlignment: TextInput.AlignVCenter
            enabled: root.enabledField
            clip: true
            color: Theme.ink
            selectionColor: Theme.sections.studio.fill
            font.family: Theme.fontFamily
            font.pixelSize: Theme.dp(15)
            font.weight: Font.DemiBold
            selectByMouse: true
            onTextEdited: root.edited()
            Accessible.name: root.label
            Label {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: input.text.length === 0
                text: root.placeholder
                color: Theme.alpha(Theme.ink, 0.4)
                font.pixelSize: Theme.dp(15)
            }
        }
    }
}
