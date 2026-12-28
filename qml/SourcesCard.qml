// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// where a film or an episode plays, on a note of paper beside it —
// the best one ready to press, a few more under it, and the way to them all.
// `versions` as FilmSheet's: [{stub, kicker, meta, title, chips, offline}]
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root
    property string title: ""
    property string note: ""
    property var versions: []
    property bool loading: false
    property string more: ""
    property var pal: Theme.sections.explore
    signal picked(int index)
    signal offlinePicked(int index, Item from)
    signal allPicked()

    readonly property var best: versions[0] || null
    // a version in a line: its quality and what is said of it
    function headOf(v) {
        return [v.stub && v.stub !== "▶" ? (/^\d+$/.test(v.stub) ? v.stub + "p" : v.stub) : ""].concat(v.chips || []).filter(s => s).slice(0, 4).join(" · ") || v.title || ""
    }
    implicitHeight: column.implicitHeight + Theme.dp(40)

    Shade { target: paper; cornerRadius: Theme.dp(20); strength: 0.17; spread: Theme.dp(15); offsetY: Theme.dp(7) }
    SoftRect {
        id: paper
        anchors.fill: parent
        radius: Theme.dp(20)
        color: Theme.dark ? (Theme.sober ? "#2A2C30" : "#352F4B") : "#FFFEFA"
    }
    Rectangle {
        visible: !Theme.sober
        x: (parent.width - width) / 2
        y: -Theme.dp(10)
        width: Theme.dp(66)
        height: Theme.dp(20)
        radius: Theme.dp(3)
        rotation: 2
        antialiasing: true
        color: Theme.alpha(root.pal.fill, 0.92)
    }
    ColumnLayout {
        id: column
        x: Theme.dp(18)
        y: Theme.dp(20)
        width: parent.width - Theme.dp(36)
        spacing: Theme.dp(10)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Label {
                Layout.fillWidth: true
                text: root.title
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(20)
                font.letterSpacing: -0.02 * Theme.dp(20)
                color: Theme.ink
                elide: Text.ElideRight
                Accessible.role: Accessible.Heading
            }
            Label { visible: text.length > 0; Layout.fillWidth: true; text: root.note; font.pixelSize: Theme.dp(13); color: Theme.inkSoft; elide: Text.ElideRight }
        }
        LoadingDots { visible: root.loading; running: visible; color: root.pal.deep }
        // the best
        SoftRect {
            visible: root.best !== null
            Layout.fillWidth: true
            implicitHeight: bestColumn.implicitHeight + Theme.dp(26)
            radius: Theme.dp(15)
            color: Theme.alpha(Theme.sections.read.fill, Theme.dark ? 0.2 : 0.62)
            ColumnLayout {
                id: bestColumn
                x: Theme.dp(14)
                y: Theme.dp(13)
                width: parent.width - Theme.dp(28)
                spacing: Theme.dp(2)
                Label { Layout.fillWidth: true; text: qsTr("The best one"); font.pixelSize: Theme.dp(14); font.weight: Font.Bold; color: Theme.sections.read.deep; elide: Text.ElideRight }
                Label { Layout.fillWidth: true; text: root.best ? root.headOf(root.best) : ""; font.pixelSize: Theme.dp(13.5); font.weight: Font.DemiBold; color: Theme.ink; elide: Text.ElideRight }
                Label { Layout.fillWidth: true; text: root.best ? [root.best.kicker, root.best.meta].filter(s => s).join(" · ") : ""; font.pixelSize: Theme.dp(12.5); color: Theme.inkSoft; elide: Text.ElideRight }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(8)
                    spacing: Theme.dp(8)
                    PillButton { Layout.fillWidth: true; accent: true; iconText: Icons.play_filled; text: qsTr("Watch This One"); onClicked: root.picked(0) }
                    KeepKey { index: 0; version: root.best || ({}) }
                }
            }
        }
        // the others
        Repeater {
            model: root.versions.slice(1, 4)
            delegate: ColumnLayout {
                id: other
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                Item {
                    visible: other.index > 0
                    Layout.fillWidth: true
                    implicitHeight: 1
                    clip: true
                    Row {
                        spacing: Theme.dp(4)
                        Repeater { model: Math.ceil(root.width / Theme.dp(8)); delegate: Rectangle { width: Theme.dp(4); height: 1; color: Theme.alpha(Theme.ink, 0.2) } }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(6)
                    T.AbstractButton {
                        id: line
                        Layout.fillWidth: true
                        implicitHeight: lineColumn.implicitHeight + Theme.dp(8)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        Accessible.name: root.headOf(other.modelData) + ". " + (other.modelData.kicker || "")
                        onClicked: root.picked(other.index + 1)
                        background: SoftRect {
                            anchors.fill: parent
                            anchors.leftMargin: -Theme.dp(8)
                            radius: Theme.dp(10)
                            color: line.hovered ? Theme.alpha(Theme.ink, 0.06) : "transparent"
                            border.width: line.visualFocus ? Theme.dp(2) : 0
                            border.color: Theme.ink
                        }
                        contentItem: Item {
                            Column {
                                id: lineColumn
                                width: parent.width
                                anchors.verticalCenter: parent.verticalCenter
                                Label { width: parent.width; text: root.headOf(other.modelData); font.pixelSize: Theme.dp(13.5); font.weight: Font.Bold; color: Theme.ink; elide: Text.ElideRight }
                                Label { width: parent.width; text: [other.modelData.kicker, other.modelData.meta].filter(s => s).join(" · "); font.pixelSize: Theme.dp(12.5); color: Theme.inkSoft; elide: Text.ElideRight }
                            }
                        }
                    }
                    KeepKey { index: other.index + 1; version: other.modelData }
                }
            }
        }
        PillButton {
            visible: root.more.length > 0
            Layout.fillWidth: true
            implicitHeight: Theme.dp(34)
            text: root.more
            onClicked: root.allPicked()
        }
    }

    // to keep one, or how it is coming
    component KeepKey: ToolButton {
        id: keep
        property int index: 0
        property var version: ({})
        visible: (version.offline || "").length > 0
        size: Theme.dp(34)
        radius: Theme.dp(12)
        iconText: version.offline === "done" ? Icons.check : Icons.ic_fluent_arrow_download_24_regular
        iconSize: Theme.dp(15)
        iconColor: Theme.ink
        baseColor: Theme.keyPaper(false)
        description: version.offline === "download" ? qsTr("Download This One") : qsTr("Downloads")
        onClicked: root.offlinePicked(index, keep)
    }
}
