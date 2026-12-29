// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: an add-on's note, from its stall: what it is, its rows in Discover,
// on or off, and the way to its settings (a page of its own)
import QtQuick
import QtQuick.Layouts
import VISIV.Core

AddonPaper {
    id: root
    property string url: ""
    property bool paused: false
    signal settingsWanted()
    signal message(string text)
    readonly property var addon: Addons.installed.find(a => a.url === url) || null
    readonly property var pkg: addon && addon.native ? (NativeAddons.packages.find(p => p.url === url) || null) : null
    readonly property bool inDiscover: Settings.discoverHidden.indexOf(url) < 0
    function show(u) { url = u; open() }
    onAddonChanged: if (!addon && opened) close()
    width: Math.min(Theme.dp(420), (parent ? parent.width : 460) - Theme.dp(40))
    tapeColor: Theme.sections.video.fill

    RowLayout {
        Layout.fillWidth: true
        Layout.rightMargin: Theme.dp(40)
        spacing: Theme.dp(16)
        AddonTile { size: Theme.dp(62); addon: root.addon }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Label {
                Layout.fillWidth: true
                text: root.addon ? root.addon.name : ""
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(24)
                font.weight: Font.Bold
                color: Theme.ink
                elide: Text.ElideRight
                Accessible.role: Accessible.Heading
            }
            Label {
                Layout.fillWidth: true
                text: (root.addon && root.addon.version ? qsTr("Version %1").arg(root.addon.version) + " · " : "")
                      + (!root.pkg ? qsTr("of the web") : root.pkg.folder ? qsTr("in development") : root.pkg.installed ? qsTr("from a file") : qsTr("from Aris"))
                font.pixelSize: Theme.dp(13)
                color: Theme.inkSoft
                elide: Text.ElideRight
            }
        }
    }
    Label {
        visible: text.length > 0
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(14)
        text: root.addon ? root.addon.description || "" : ""
        wrapMode: Text.Wrap
        maximumLineCount: 4
        elide: Text.ElideRight
        font.pixelSize: Theme.dp(14)
        lineHeight: 1.15
        color: Theme.ink
    }
    RowLayout {
        visible: rows.all.length > 0
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(16)
        Label {
            Layout.fillWidth: true
            text: qsTr("Its rows in Discover")
            font.pixelSize: Theme.dp(14.5)
            font.weight: Font.Bold
            color: Theme.ink
        }
        Label {
            text: qsTr("%1 of %2").arg(root.inDiscover ? rows.shownCount : 0).arg(rows.all.length)
            font.pixelSize: Theme.dp(13)
            color: Theme.inkSoft
        }
        AddonSwitch {
            text: qsTr("In Discover")
            checked: root.inDiscover
            onFlip: {
                const list = Settings.discoverHidden.filter(u => u !== root.url)
                if (root.inDiscover)
                    list.push(root.url)
                Settings.discoverHidden = list
            }
        }
    }
    Flickable {
        id: flick
        visible: rows.all.length > 0
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(8)
        Layout.preferredHeight: Math.min(rows.implicitHeight, Theme.dp(212), Math.max(Theme.dp(100), root.room - Theme.dp(330)))
        contentHeight: rows.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        AddonRows { id: rows; width: flick.width; url: root.url }
    }
    Line {
        visible: !!root.addon
        title: "NSFW"
        words: root.addon && root.addon.adult ? qsTr("It says so itself") : qsTr("Kept in the drawer, out of sight")
        AddonSwitch {
            text: "NSFW"
            enabled: !(root.addon && root.addon.adult)
            checked: !!root.addon && root.addon.nsfw
            onFlip: Addons.setNsfw(root.url, !root.addon.nsfw)
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(18)
        spacing: Theme.dp(8)
        PillButton { onPaper: true;
            visible: root.paused
            accent: true
            text: qsTr("Resume")
            onClicked: NativeAddons.resume(NativeAddons.idOf(root.url))
        }
        AddonSwitch {
            visible: !root.paused
            text: qsTr("Turned on")
            checked: !!root.addon && root.addon.enabled
            onFlip: Addons.setEnabled(root.url, !root.addon.enabled)
        }
        Label {
            visible: !root.paused
            Layout.fillWidth: true
            text: root.addon && root.addon.enabled ? qsTr("On") : qsTr("Off")
            font.pixelSize: Theme.dp(14)
            font.weight: Font.Bold
            color: Theme.ink
        }
        Item { visible: root.paused; Layout.fillWidth: true }
        PillButton { onPaper: true;
            text: qsTr("Remove")
            onClicked: { root.message(""); Addons.remove(root.url) }
        }
        PillButton { onPaper: true;
            accent: true
            text: qsTr("Settings")
            onClicked: { root.close(); root.settingsWanted() }
        }
    }

    component Line: RowLayout {
        id: line
        property string title
        property string words
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(14)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Label { text: line.title; font.pixelSize: Theme.dp(14.5); font.weight: Font.DemiBold; color: Theme.ink }
            Label { Layout.fillWidth: true; text: line.words; font.pixelSize: Theme.dp(13); color: Theme.inkSoft; elide: Text.ElideRight }
        }
    }
}
