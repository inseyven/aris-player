// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// internet radio, live streams and video links the user saved
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

ListView {
    id: root
    property real bottomInset: 0
    signal navigateTo(string page)
    signal openUrl()

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    model: Library.streams

    header: ColumnLayout {
        id: form
        function add() {
            if (urlField.text.trim().length === 0)
                return
            Library.addStream(nameField.text, urlField.text)
            nameField.text = ""
            urlField.text = ""
        }
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: Theme.dp(12)
        LibraryTitle {
            Layout.fillWidth: true
            title: qsTr("Streams")
            showScan: false
            // the "+" saves one (into the address below); out of it, a link played once
            plusDescription: qsTr("Save a stream")
            plus: () => { root.positionViewAtBeginning(); urlField.focusInput() }
            plusMore: [{ glyph: Icons.stream, description: qsTr("Play a link once"), action: () => root.openUrl() }]
            detail: Library.streams.length === 0 ? "" : Library.streams.length === 1 ? qsTr("1 saved") : qsTr("%1 saved").arg(Library.streams.length)
        }
        Label {
            Layout.fillWidth: true
            text: qsTr("Radio stations, live streams and video links (YouTube and other sites work through yt-dlp when it is installed).")
            color: Theme.secondary
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(10)
            Field { id: nameField; Layout.preferredWidth: Theme.dp(200); placeholder: qsTr("Name (optional)") }
            Field { id: urlField; Layout.fillWidth: true; placeholder: "https://…"; onAccepted: form.add() }
            PillButton { accent: true; iconText: Icons.add; text: qsTr("Add"); onClicked: form.add() }
        }
        Item { Layout.preferredHeight: Theme.dp(6) }
    }
    footer: Item { width: 1; height: root.bottomInset + Theme.dp(28) }

    delegate: Item {
        // ListView places its delegates at x = 0 (Qt 6.5+): the row is inset inside
        id: slot
        required property var modelData
        required property int index
        width: ListView.view ? ListView.view.width : 0
        height: row.height

        T.ItemDelegate {
            id: row
            readonly property var modelData: slot.modelData
            readonly property bool playing: Player.url.toString() === modelData.url
            x: Theme.pageMargin - Theme.dp(10)
            width: root.width - 2 * Theme.pageMargin + Theme.dp(20)
            height: Theme.dp(54)
            hoverEnabled: true
            background: SoftRect { radius: Theme.dp(10); color: row.hovered ? Theme.hover : "transparent" }
            contentItem: RowLayout {
                spacing: Theme.dp(12)
                Rectangle {
                    Layout.leftMargin: Theme.dp(10)
                    Layout.preferredWidth: Theme.dp(36)
                    Layout.preferredHeight: Theme.dp(36)
                    radius: width / 2
                    color: row.playing ? Theme.accentSurface : Theme.tile
                    IconLabel {
                        anchors.centerIn: parent
                        text: row.hovered && !row.playing ? Icons.play_filled : Icons.stream
                        color: row.playing ? Theme.inkOnAccentSurface : Theme.secondary
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(2)
                    Label { Layout.fillWidth: true; text: row.modelData.name; font.weight: Font.Medium; color: row.playing ? Theme.accent : Theme.text }
                    Label { Layout.fillWidth: true; text: row.modelData.url; color: Theme.secondary; font.pixelSize: Theme.fontSmall; elide: Text.ElideMiddle }
                }
                ToolButton {
                    visible: row.hovered
                    size: Theme.dp(28); radius: size / 2
                    iconText: Icons.close
                    iconColor: Theme.secondary
                    description: qsTr("Remove")
                    onClicked: Library.removeStream(row.modelData.url)
                }
            }
            onClicked: Hosts.openPage(modelData.url)
        }
    }

    EmptyState {
        visible: root.count === 0
        anchors.verticalCenterOffset: Theme.dp(80)
        glyph: Icons.stream
        text: qsTr("No streams saved yet")
    }

    component Field: SoftRect {
        id: field
        property alias text: input.text
        property string placeholder
        signal accepted()
        function focusInput() { input.forceActiveFocus() }
        implicitHeight: Theme.dp(34)
        radius: Theme.dp(9)
        color: Theme.field
        border.width: input.activeFocus ? Theme.dp(2) : 0
        border.color: Theme.accent
        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: Theme.dp(12)
            anchors.rightMargin: Theme.dp(12)
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            color: Theme.text
            selectionColor: Theme.accent
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontBody
            selectByMouse: true
            onAccepted: field.accepted()
            Label {
                anchors.fill: parent
                visible: input.text.length === 0
                text: field.placeholder
                color: Theme.secondary
            }
        }
    }
}
