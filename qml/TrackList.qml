// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// list of songs / videos (Songs, album, artist, genre, playlist, search)
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

ListView {
    id: list

    property var items: []
    property Component headerContent: null
    property bool showNumber: false     // album track numbers
    property bool showCover: true
    property bool showArtist: true
    property bool showAlbum: true
    property real bottomInset: 0
    property string emptyText: ""
    property string emptyGlyph: Icons.topbar_music
    signal activated(int index)
    signal contextRequested(var item, Item row, real x, real y)

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    model: items
    readonly property string playingUrl: Player.url.toString()

    header: Loader {
        x: Theme.pageMargin
        width: list.width - 2 * Theme.pageMargin
        sourceComponent: list.headerContent
    }
    footer: Item { width: 1; height: list.bottomInset + Theme.dp(28) }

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
            readonly property int index: slot.index
            readonly property bool playing: modelData.url === list.playingUrl

            x: Theme.pageMargin - Theme.dp(10)
            width: list.width - 2 * Theme.pageMargin + Theme.dp(20)
            height: list.showCover ? Theme.dp(52) : Theme.dp(42)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: modelData.title

            background: SoftRect {
                radius: Theme.dp(8)
                color: row.hovered ? Theme.hover : (row.index % 2 ? "transparent" : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.025))
                border.width: row.visualFocus ? Theme.dp(2) : 0
                border.color: Theme.accent
            }

            contentItem: RowLayout {
                spacing: Theme.dp(12)

                // number / cover, replaced by a play mark on hover and while playing
                Item {
                    Layout.leftMargin: Theme.dp(10)
                    Layout.preferredWidth: list.showCover ? Theme.dp(38) : Theme.dp(26)
                    Layout.preferredHeight: list.showCover ? Theme.dp(38) : Theme.dp(26)

                    SquircleRect {
                        anchors.fill: parent
                        visible: list.showCover
                        radius: Theme.dp(6)
                        color: Theme.tile
                        IconLabel {
                            anchors.centerIn: parent
                            visible: cover.status !== Image.Ready
                            text: row.modelData.kind === "video" || row.modelData.kind === "episode" ? Icons.topbar_video : Icons.topbar_music
                            font.pixelSize: Theme.dp(16)
                            color: Theme.secondary
                        }
                        RoundedImage {
                            id: cover
                            anchors.fill: parent
                            radius: Theme.dp(6)
                            source: list.showCover ? (row.modelData.art || Theme.thumbnail(row.modelData.url)) : ""
                            visible: status === Image.Ready
                        }
                        SquircleRect {
                            anchors.fill: parent
                            radius: Theme.dp(6)
                            color: Qt.rgba(0, 0, 0, 0.45)
                            visible: row.hovered || row.playing
                        }
                    }
                    Label {
                        anchors.centerIn: parent
                        visible: !list.showCover && !row.hovered && !row.playing
                        text: row.modelData.track > 0 ? row.modelData.track : (row.index + 1)
                        color: Theme.secondary
                    }
                    IconLabel {
                        anchors.centerIn: parent
                        visible: row.hovered || row.playing
                        text: row.playing && Player.playing ? Icons.visualization : Icons.play_filled
                        font.pixelSize: Theme.dp(16)
                        color: list.showCover ? "white" : Theme.accent
                    }
                }

                Label {
                    Layout.fillWidth: true
                    Layout.preferredWidth: Theme.dp(300)
                    text: row.modelData.title
                    color: row.playing ? Theme.accent : Theme.text
                    font.weight: row.playing ? Font.DemiBold : Font.Normal
                }
                Label {
                    visible: list.showArtist && list.width > Theme.dp(520)
                    Layout.fillWidth: true
                    Layout.preferredWidth: Theme.dp(200)
                    text: row.modelData.artist || (row.modelData.show || "")
                    color: Theme.secondary
                }
                Label {
                    visible: list.showAlbum && list.width > Theme.dp(760)
                    Layout.fillWidth: true
                    Layout.preferredWidth: Theme.dp(200)
                    text: row.modelData.album || ""
                    color: Theme.secondary
                }
                Label {
                    Layout.preferredWidth: Theme.dp(56)
                    Layout.rightMargin: Theme.dp(10)
                    horizontalAlignment: Text.AlignRight
                    text: row.modelData.duration > 0 ? Theme.formatTime(row.modelData.duration) : ""
                    color: Theme.secondary
                }
            }

            onClicked: list.activated(index)
            onDoubleClicked: list.activated(index)
            MouseArea {
                anchors.fill: parent
                z: 10
                acceptedButtons: Qt.RightButton
                onClicked: (mouse) => list.contextRequested(row.modelData, row, mouse.x, mouse.y)
            }
        }
    }

    EmptyState {
        visible: list.count === 0 && list.emptyText.length > 0
        glyph: list.emptyGlyph
        text: list.emptyText
    }

    // back to the top, once well down
    BackToTop {
        view: list
        bottomMargin: Theme.dp(20)
    }
}
