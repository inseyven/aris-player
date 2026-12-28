// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Explore: where things come from — the network, folders, streams,
// torrents — and a field to play any link
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root

    signal navigateTo(string page)
    signal settingsRequested(int page)
    property real bottomInset: 0
    readonly property string arisSection: "explore"
    readonly property var sec: Theme.sections.explore

    contentHeight: column.implicitHeight + Theme.dp(40) + bottomInset
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    function folderNames(list) {
        return list.map(f => f.replace(/\/$/, "").split("/").pop()).filter(n => n).join(", ")
    }

    component SourceCard: T.AbstractButton {
        id: card
        property string glyph
        property Component glyphItem: null
        property string detail
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        implicitHeight: Theme.dp(84)
        Accessible.name: text
        scale: pressed ? 0.98 : 1
        Behavior on scale { NumberAnimation { duration: 120 } }
        background: SoftRect {
            radius: Theme.dp(22)
            color: card.hovered ? (Theme.dark ? Qt.lighter(root.sec.soft, 1.12) : Qt.darker(root.sec.soft, 1.03)) : root.sec.soft
            border.width: card.visualFocus ? Theme.dp(2) : 0
            border.color: root.sec.deep
        }
        contentItem: RowLayout {
            spacing: Theme.dp(16)
            Item {
                Layout.leftMargin: Theme.dp(20)
                Layout.preferredWidth: Theme.dp(28)
                Layout.preferredHeight: Theme.dp(28)
                IconLabel {
                    anchors.centerIn: parent
                    visible: card.glyphItem === null
                    text: card.glyph
                    font.pixelSize: Theme.dp(26)
                    color: root.sec.deep
                }
                Loader { anchors.centerIn: parent; sourceComponent: card.glyphItem }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(2)
                Label { Layout.fillWidth: true; text: card.text; font.pixelSize: Theme.dp(15); font.weight: Font.DemiBold }
                Label { Layout.fillWidth: true; text: card.detail; font.pixelSize: Theme.dp(13); color: root.sec.deep }
            }
            IconLabel {
                Layout.rightMargin: Theme.dp(18)
                text: Icons.ic_fluent_chevron_right_24
                font.pixelSize: Theme.dp(16)
                color: root.sec.deep
            }
        }
    }

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: 0

        HeaderCard {
            Layout.fillWidth: true
            section: "explore"
            windowKind: "wide"
            title: qsTr("Sources")
            subtitle: qsTr("Network, folders, streams and torrents")
            plusDescription: qsTr("Add a folder")
            onPlusClicked: {
                const f = Platform.pickFolder(qsTr("Add a folder to Aris"))
                if (f !== "")
                    Settings.addFolder(f)
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: width > Theme.dp(560) ? 2 : 1
            columnSpacing: Theme.dp(20)
            rowSpacing: Theme.dp(20)

            SourceCard {
                Layout.fillWidth: true
                text: qsTr("Local Network")
                glyph: Icons.topbar_network
                detail: Settings.networkFolders.length === 0 ? qsTr("Add a share of your NAS or another computer")
                        : (Settings.networkFolders.length === 1 ? qsTr("1 share") : qsTr("%1 shares").arg(Settings.networkFolders.length))
                          + " · " + root.folderNames(Settings.networkFolders)
                onClicked: root.navigateTo("network")
            }
            SourceCard {
                Layout.fillWidth: true
                text: qsTr("Folders")
                glyph: Icons.folder
                detail: Settings.folders.length === 0 ? qsTr("Add the folders with your videos and music")
                                                      : root.folderNames(Settings.folders)
                onClicked: root.navigateTo("folders")
            }
            SourceCard {
                Layout.fillWidth: true
                text: qsTr("Streams")
                glyph: Icons.stream
                detail: Library.streams.length === 0 ? qsTr("Radio and TV links you keep")
                        : (Library.streams.length === 1 ? qsTr("1 saved") : qsTr("%1 saved").arg(Library.streams.length))
                onClicked: root.navigateTo("streams")
            }
            SourceCard {
                Layout.fillWidth: true
                text: qsTr("Torrents")
                glyphItem: Component { MagnetGlyph { color: root.sec.deep; size: Theme.dp(26) } }
                detail: (Settings.torrentStorage === 0
                         ? (Settings.torrentCacheLimit > 0 ? qsTr("Streamed through a %1 GB cache").arg(Settings.torrentCacheLimit)
                                                           : qsTr("Streamed through a cache"))
                         : qsTr("Downloaded into a folder"))
                        + (Settings.torrentNoSharing ? " · " + qsTr("no sharing") : "")
                onClicked: root.settingsRequested(7)
            }

            // any link
            SoftRect {
                Layout.fillWidth: true
                Layout.columnSpan: parent.columns
                Layout.preferredHeight: Theme.dp(56)
                radius: Theme.dp(20)
                color: "transparent"
                border.width: Math.max(1, Theme.dp(1.5))
                border.color: link.activeFocus ? root.sec.deep : Theme.alpha(root.sec.deep, 0.3)
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.dp(20)
                    anchors.rightMargin: Theme.dp(8)
                    spacing: Theme.dp(12)
                    Label {
                        text: qsTr("Open")
                        font.pixelSize: Theme.dp(15)
                        font.weight: Font.DemiBold
                        color: root.sec.deep
                    }
                    TextInput {
                        id: link
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.dp(15)
                        color: Theme.ink
                        selectByMouse: true
                        Accessible.role: Accessible.EditableText
                        Accessible.name: qsTr("Link to play")
                        onAccepted: playLink.clicked()
                        Label {
                            anchors.fill: parent
                            visible: link.text.length === 0
                            text: qsTr("Paste a link: https://… or magnet:…")
                            color: Theme.inkSoft
                            font.pixelSize: Theme.dp(15)
                        }
                    }
                    PillButton {
                        id: playLink
                        accent: true
                        text: qsTr("Play")
                        enabled: link.text.trim().length > 0
                        opacity: enabled ? 1 : 0.5
                        onClicked: {
                            Hosts.openPage(link.text.trim())
                            link.text = ""
                        }
                    }
                }
            }
        }
    }
}
