// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Video's "+" — an add-on with catalogs as a tab of Video (beside the
// library's tile, in a color of its own), another add-on, or a folder
import QtQuick
import QtQuick.Layouts
import VISIV.Core

NoteDialog {
    id: root
    eyebrow: qsTr("Video")
    title: qsTr("Add a tab")
    sec: Theme.sections.video
    signal showTab(string url)

    // the add-ons that have films and series to browse
    readonly property var candidates: Addons.installed.filter(a => a.enabled && a.hasCatalogs)
    function catalogsOf(url) {
        const names = []
        for (const c of Addons.catalogs)
            if (c.addonUrl === url && c.browsable && names.indexOf(c.name) < 0)
                names.push(c.name)
        return names
    }

    Label {
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(13)
        color: Theme.inkSoft
        text: root.candidates.length > 0
              ? qsTr("An add-on with catalogs becomes a tab of Video, beside your own videos: its films and series, on a card of its own color.")
              : qsTr("None of your add-ons has catalogs of films and series. Add one by its address and it can be a tab here; add-ons that only give links play what the tabs show.")
    }

    ListView {
        id: list
        visible: count > 0
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(4)
        Layout.preferredHeight: Math.min(contentHeight, Math.max(Theme.dp(140), root.bodyRoom - Theme.dp(170)))
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        spacing: Theme.dp(6)
        model: root.candidates
        delegate: SoftRect {
            id: row
            required property var modelData
            readonly property var tint: Theme.addonTint(modelData)
            width: list.width
            height: Theme.dp(66)
            radius: Theme.dp(18)
            color: modelData.tab ? Theme.alpha(tint.fill, 0.38) : Theme.alpha(root.sec.soft, rowHover.hovered ? 0.85 : 0.5)
            HoverHandler { id: rowHover }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.dp(12)
                anchors.rightMargin: Theme.dp(10)
                spacing: Theme.dp(12)
                // its logo on the note it has (or will have)
                SoftRect {
                    Layout.preferredWidth: Theme.dp(42)
                    Layout.preferredHeight: Theme.dp(42)
                    radius: Theme.dp(13)
                    color: row.modelData.tab ? row.tint.fill : Theme.alpha(root.sec.fill, 0.6)
                    IconLabel {
                        anchors.centerIn: parent
                        visible: logo.status !== Image.Ready
                        text: Icons.topbar_discover
                        font.pixelSize: Theme.dp(18)
                        color: row.modelData.tab ? row.tint.onFill : root.sec.deep
                    }
                    RoundedImage {
                        id: logo
                        anchors.centerIn: parent
                        width: Theme.dp(26)
                        height: width
                        radius: Theme.dp(7)
                        source: row.modelData.logo
                        fillMode: Image.PreserveAspectFit
                        visible: status === Image.Ready
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(1)
                    Label {
                        Layout.fillWidth: true
                        text: row.modelData.name
                        font.pixelSize: Theme.dp(14)
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.fillWidth: true
                        text: root.catalogsOf(row.modelData.url).join(" · ")
                        font.pixelSize: Theme.dp(12)
                        color: Theme.inkSoft
                        elide: Text.ElideRight
                    }
                }
                PillButton {
                    visible: !row.modelData.tab
                    accent: true
                    iconText: Icons.add
                    text: qsTr("Add")
                    onClicked: {
                        // (this row goes when the list changes: everything else first)
                        const url = row.modelData.url
                        const note = root
                        note.close()
                        note.showTab(url)
                        Addons.setTab(url, true)
                    }
                }
                // already a tab: go there, or take it away
                PillButton {
                    visible: row.modelData.tab
                    text: qsTr("Show")
                    onClicked: {
                        const url = row.modelData.url
                        root.close()
                        root.showTab(url)
                    }
                }
                ToolButton {
                    visible: row.modelData.tab
                    size: Theme.dp(30)
                    radius: size / 2
                    iconText: Icons.close
                    iconSize: Theme.dp(13)
                    iconColor: Theme.inkSoft
                    description: qsTr("Remove tab")
                    onClicked: Addons.setTab(row.modelData.url, false)
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(10)
        spacing: Theme.dp(10)
        PillButton {
            iconText: Icons.topbar_discover
            text: qsTr("Another Add-on…")
            onClicked: { root.close(); addonsNote.open() }
        }
        PillButton {
            iconText: Icons.folder
            text: qsTr("A Folder…")
            onClicked: {
                root.close()
                const f = Platform.pickFolder(qsTr("Add a folder to Aris"))
                if (f !== "")
                    Settings.addFolder(f)
            }
        }
        Item { Layout.fillWidth: true }
        PillButton { text: qsTr("Done"); onClicked: root.close() }
    }

    AddonsNote { id: addonsNote }
}
