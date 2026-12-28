// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a row of what one catalog has (or what was left halfway) — its name,
// where it comes from, as many as fit with arrows to page, and See all
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

ColumnLayout {
    id: shelf

    property string title: ""
    property string source: ""
    // shown beside the arrows ("See all", "Open Discover"); "" none
    property string linkText: ""
    signal linkClicked()
    property real tileWidth: Theme.dp(150)
    property int count: 0
    property int offset: 0
    readonly property real gap: Theme.dp(20)
    // (eleven at most: on a wide page they grow instead of being more)
    property int maxPerPage: 11
    readonly property int perPage: Math.max(2, Math.min(maxPerPage, Math.floor((width + gap) / (tileWidth + gap))))
    // (posters fill the row; wider cards keep their size)
    property bool stretch: true
    readonly property real tileSize: stretch ? (width - gap * (perPage - 1)) / perPage : tileWidth
    // beside the title (chips)
    property alias extra: extraRow.data
    default property alias tiles: tileRow.data
    onPerPageChanged: offset = Math.min(offset, Math.max(0, count - perPage))
    onCountChanged: offset = Math.min(offset, Math.max(0, count - perPage))

    Layout.fillWidth: true
    spacing: Theme.dp(16)

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.dp(10)
        Label {
            text: shelf.title
            font.family: Theme.displayFamily
            font.weight: Font.Bold
            font.pixelSize: Theme.dp(22)
            font.letterSpacing: -0.02 * Theme.dp(22)
            color: Theme.ink
            Accessible.role: Accessible.Heading
        }
        Label {
            visible: text.length > 0
            Layout.alignment: Qt.AlignBaseline
            text: shelf.source
            font.pixelSize: Theme.dp(14)
            color: Theme.inkSoft
            elide: Text.ElideRight
            Layout.maximumWidth: Theme.dp(220)
        }
        Row {
            id: extraRow
            Layout.leftMargin: children.length > 0 ? Theme.dp(6) : 0
            spacing: Theme.dp(6)
        }
        Item { Layout.fillWidth: true }
        RoundArrow {
            visible: shelf.count > shelf.perPage
            enabled: shelf.offset > 0
            glyph: Icons.ic_fluent_chevron_left_24
            description: qsTr("Back")
            onClicked: shelf.offset = Math.max(0, shelf.offset - shelf.perPage)
        }
        RoundArrow {
            visible: shelf.count > shelf.perPage
            enabled: shelf.offset + shelf.perPage < shelf.count
            glyph: Icons.ic_fluent_chevron_right_24
            description: qsTr("More")
            onClicked: shelf.offset = Math.min(shelf.count - shelf.perPage, shelf.offset + shelf.perPage)
        }
        // See all: a pill, as everywhere
        PillButton {
            id: link
            visible: shelf.linkText.length > 0
            Layout.leftMargin: Theme.dp(6)
            implicitHeight: Theme.dp(32)
            text: shelf.linkText
            onClicked: shelf.linkClicked()
        }
    }
    Row {
        id: tileRow
        Layout.fillWidth: true
        spacing: shelf.gap
    }

    component RoundArrow: T.AbstractButton {
        id: arrow
        property string glyph
        property string description
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        implicitWidth: Theme.dp(30)
        implicitHeight: Theme.dp(30)
        opacity: enabled ? 1 : 0.35
        Accessible.name: description
        background: SoftRect {
            radius: Theme.disc(width)
            color: arrow.hovered ? Theme.alpha(Theme.ink, 0.1) : "transparent"
            border.width: arrow.visualFocus ? Theme.dp(2) : Math.max(1, Theme.dp(1.5))
            border.color: arrow.visualFocus ? Theme.ink : Theme.alpha(Theme.ink, 0.2)
        }
        contentItem: IconLabel {
            text: arrow.glyph
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: Theme.dp(11)
            color: Theme.ink
        }
    }
}
