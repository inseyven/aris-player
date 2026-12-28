// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: where a film or an episode plays — the add-ons' links in our words
// (quality, HDR, sound, size, seeds), the best first
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

NoteDialog {
    id: root
    eyebrow: qsTr("Sources")
    title: item ? (item.title || item.name || "") : ""

    property var item: null
    property var streams: []
    property bool done: false
    property var errors: []
    property int request: 0
    readonly property var playable: streams.filter(s => s.kind !== "external")
    // a film or an episode (not a channel): its links can be downloaded
    readonly property bool downloadable: !!item && item.type !== "tv" && item.type !== "channel" && !item.live && !offline.state
    // (already downloaded, or coming: from its menu, not another link over it)
    readonly property var offline: { Downloads.revision; return item ? Downloads.stateOf(item.videoId || item.id) : ({}) }

    function openFor(it) {
        item = it
        streams = []
        errors = []
        done = false
        request = Addons.streams(it.type, it.videoId || it.id)
        open()
    }
    Connections {
        target: Addons
        function onStreamsReady(r, list, finished) {
            if (r !== root.request)
                return
            root.streams = list
            root.done = finished
        }
        function onStreamsFailed(r, errs) {
            if (r === root.request)
                root.errors = errs
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.dp(10)
        PillButton {
            accent: true
            iconText: Icons.play_filled
            text: qsTr("Play the Best")
            enabled: root.playable.length > 0
            opacity: enabled ? 1 : 0.45
            onClicked: { Addons.play(root.playable[0], root.item); root.close() }
        }
        LoadingDots {
            visible: !root.done
            running: visible
            color: root.sec.deep
        }
        Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            font.pixelSize: Theme.dp(13)
            color: Theme.inkSoft
            text: root.done && root.streams.length === 0 ? ""
                  : root.streams.length === 1 ? qsTr("1 link") : qsTr("%1 links").arg(root.streams.length)
        }
    }

    Label {
        visible: root.done && root.streams.length === 0
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(6)
        wrapMode: Text.Wrap
        color: Theme.inkSoft
        text: Addons.installed.length === 0 ? qsTr("Add an add-on that has links first (Discover › +).")
                                            : qsTr("Your add-ons have no links for it.")
    }
    // the ones that did not answer, and why
    Label {
        visible: root.errors.length > 0
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(12)
        color: Theme.sections.video.deep
        text: root.errors.join("\n")
    }

    ListView {
        id: list
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(4)
        Layout.preferredHeight: Math.min(contentHeight, Math.max(Theme.dp(160), root.bodyRoom - Theme.dp(60)))
        visible: count > 0
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        spacing: Theme.dp(6)
        model: root.streams
        delegate: T.AbstractButton {
            id: row
            required property var modelData
            required property int index
            width: list.width
            implicitHeight: content.implicitHeight + Theme.dp(22)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: modelData.provider + " " + modelData.line
            onClicked: { Addons.play(modelData, root.item); if (modelData.kind !== "external") root.close() }
            background: SoftRect {
                radius: Theme.dp(18)
                color: row.pressed ? Theme.alpha(root.sec.fill, 0.75)
                       : Theme.alpha(root.sec.soft, row.hovered ? 0.9 : 0.45)
                border.width: row.visualFocus ? Theme.dp(2) : 0
                border.color: root.sec.deep
            }
            ColumnLayout {
                id: content
                x: Theme.dp(16)
                y: Theme.dp(11)
                width: parent.width - Theme.dp(32)
                spacing: Theme.dp(4)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(8)
                    Label {
                        text: row.modelData.provider
                        font.pixelSize: Theme.dp(12)
                        font.weight: Font.Bold
                        color: root.sec.deep
                        elide: Text.ElideRight
                        Layout.maximumWidth: Theme.dp(200)
                    }
                    Label {
                        Layout.fillWidth: true
                        text: row.modelData.facts.join(" · ")
                        font.pixelSize: Theme.dp(12)
                        color: Theme.inkSoft
                        elide: Text.ElideRight
                    }
                    // this one, downloaded to watch offline (a film's or an
                    // episode's: a torrent, or a direct link to a file)
                    ToolButton {
                        visible: root.downloadable && Downloads.canDownload(row.modelData)
                        Layout.topMargin: -Theme.dp(6)
                        Layout.bottomMargin: -Theme.dp(6)
                        size: Theme.dp(26)
                        radius: size / 2
                        iconText: Icons.ic_fluent_arrow_download_24_regular
                        iconSize: Theme.dp(13)
                        iconColor: root.sec.deep
                        opacity: row.hovered || hovered || activeFocus ? 1 : 0.4
                        description: qsTr("Download This One")
                        onClicked: { Downloads.addWith(row.modelData, root.item); root.close() }
                    }
                    IconLabel {
                        text: row.modelData.kind === "external" ? Icons.stream : Icons.play_filled
                        font.pixelSize: Theme.dp(13)
                        color: root.sec.deep
                        opacity: row.hovered ? 1 : 0.4
                    }
                }
                Label {
                    Layout.fillWidth: true
                    text: row.modelData.line
                    font.pixelSize: Theme.dp(14)
                    font.weight: Font.Medium
                    elide: Text.ElideMiddle
                }
                Flow {
                    Layout.fillWidth: true
                    visible: row.modelData.chips.length > 0
                    spacing: Theme.dp(5)
                    Repeater {
                        model: row.modelData.chips
                        delegate: Rectangle {
                            required property string modelData
                            implicitWidth: chipText.implicitWidth + Theme.dp(14)
                            implicitHeight: Theme.dp(20)
                            radius: height / 2
                            color: "transparent"
                            border.width: Math.max(1, Theme.dp(1.2))
                            border.color: Theme.alpha(root.sec.deep, 0.55)
                            Label {
                                id: chipText
                                anchors.centerIn: parent
                                text: modelData
                                font.pixelSize: Theme.dp(10.5)
                                font.weight: Font.Bold
                                color: root.sec.deep
                            }
                        }
                    }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(6)
        Label {
            Layout.fillWidth: true
            font.pixelSize: Theme.dp(12)
            color: Theme.inkSoft
            text: [qsTr("Best picture first"), qsTr("Lighter files first"), qsTr("What starts soonest first")][Settings.addonPreference] || ""
        }
        PillButton { text: qsTr("Close"); onClicked: root.close() }
    }
}
