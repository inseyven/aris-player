// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: one add-on, inside ("aset|<its address>"): what it is and gives, on
// or off, each of its catalogs in Discover or not, its settings (ARIS's own:
// here; one of the web: on its own page), what it can reach and what it
// sees, and — one being made — its folder and what its script says
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    property string url: ""
    property real bottomInset: 0
    signal navigateTo(string page)

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + bottomInset + Theme.dp(56)
    function toTop() { contentY = originY }

    readonly property var addon: Addons.installed.find(a => a.url === url) || null
    readonly property bool isNative: !!addon && !!addon.native
    readonly property string nativeId: isNative ? NativeAddons.idOf(url) : ""
    readonly property var pkg: isNative ? (NativeAddons.packages.find(p => p.id === nativeId) || null) : null
    readonly property bool paused: isNative && NativeAddons.paused.indexOf(nativeId) >= 0
    readonly property bool on: !!addon && addon.enabled
    readonly property bool inDiscover: Settings.discoverHidden.indexOf(url) < 0
    readonly property var catalogs: Addons.catalogs.filter(c => c.addonUrl === url)
    readonly property var sec: Theme.sections.addons
    readonly property int columns: width > Theme.dp(1060) ? 2 : 1

    function setInDiscover(v) {
        const list = Settings.discoverHidden.filter(u => u !== url)
        if (!v)
            list.push(url)
        Settings.discoverHidden = list
    }
    function setCatalogShown(key, v) {
        const list = Settings.catalogsHidden.filter(k => k !== key)
        if (!v)
            list.push(key)
        Settings.catalogsHidden = list
    }
    function typeName(t) {
        return ({ movie: qsTr("Films"), series: qsTr("Series"), tv: qsTr("TV"), channel: qsTr("TV"), manga: qsTr("Manga"), comic: qsTr("Comics") })[t] || t
    }
    // what it gives, in words
    readonly property var gives: {
        if (!addon)
            return []
        const out = []
        const r = addon.resources || []
        const types = addon.types || []
        if (r.indexOf("pages") >= 0) out.push(qsTr("Pages to read"))
        if (types.indexOf("movie") >= 0) out.push(qsTr("Films"))
        if (types.indexOf("series") >= 0) out.push(qsTr("Series"))
        if (types.indexOf("tv") >= 0 || types.indexOf("channel") >= 0) out.push(qsTr("TV"))
        if (r.indexOf("stream") >= 0) out.push(qsTr("Links to play"))
        if (r.indexOf("subtitles") >= 0) out.push(qsTr("Subtitles"))
        if (catalogs.some(c => c.searchable)) out.push(qsTr("Search"))
        return out
    }

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: 0

        HeaderCard {
            Layout.fillWidth: true
            section: "addons"
            tileLogo: root.addon ? (root.addon.logo || (root.pkg ? root.pkg.icon : "") || "") : ""
            showPlus: false
            windowKind: "none"
            cardHeight: Theme.dp(176) + Theme.dp(40)
            eyebrow: !root.addon ? "" : !root.isNative ? qsTr("An add-on of the web") + (root.addon.version ? " · v" + root.addon.version : "")
                     : (root.pkg && root.pkg.folder ? qsTr("Aris add-on · in development") : root.pkg && root.pkg.installed ? qsTr("Aris add-on · from a file") : qsTr("Aris add-on"))
                       + (root.pkg && root.pkg.version ? " · v" + root.pkg.version : "")
            title: root.addon ? root.addon.name : qsTr("Add-on")
            subtitle: root.addon ? (root.addon.description || "") : qsTr("This add-on is no longer installed.")

            // what it gives
            Flow {
                visible: root.gives.length > 0
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(12)
                spacing: Theme.dp(6)
                Repeater {
                    model: root.gives
                    delegate: Rectangle {
                        required property string modelData
                        implicitWidth: giveLabel.implicitWidth + Theme.dp(22)
                        implicitHeight: Theme.dp(28)
                        radius: height / 2
                        color: Theme.alpha(Theme.ink, 0.1)
                        Label {
                            id: giveLabel
                            anchors.centerIn: parent
                            text: parent.modelData
                            font.pixelSize: Theme.dp(12.5)
                            font.weight: Font.DemiBold
                            color: Theme.ink
                        }
                    }
                }
            }
            aside: [
                ColumnLayout {
                    visible: !!root.addon
                    spacing: Theme.dp(10)
                    Label {
                        text: (root.paused ? qsTr("Paused") : root.on ? qsTr("On") : qsTr("Off")).toUpperCase()
                        font.family: Theme.cineFamily
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.DemiBold
                        font.letterSpacing: Theme.dp(1.2)
                        color: root.sec.deep
                    }
                    PillButton {
                        visible: root.paused
                        accent: true
                        text: qsTr("Turn Back On")
                        onClicked: NativeAddons.resume(root.nativeId)
                    }
                    Toggle {
                        visible: !root.paused
                        text: qsTr("Turned on")
                        checked: root.on
                        onFlip: Addons.setEnabled(root.url, !root.on)
                    }
                    Toggle {
                        visible: !root.paused && root.on && root.catalogs.some(c => !c.reading)
                        text: qsTr("In Discover")
                        checked: root.inDiscover
                        onFlip: root.setInDiscover(!root.inDiscover)
                    }
                    // NSFW: out of Discover, Home and search unless shown there
                    // (one whose manifest says so stays NSFW)
                    Toggle {
                        visible: !root.paused && root.catalogs.some(c => !c.reading)
                        text: "NSFW"
                        checked: !!root.addon && root.addon.nsfw
                        enabled: !(root.addon && root.addon.adult)
                        onFlip: Addons.setNsfw(root.url, !root.addon.nsfw)
                    }
                }
            ]
        }

        GridLayout {
            visible: !!root.addon
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(6)
            columns: root.columns
            columnSpacing: Theme.dp(40)
            rowSpacing: Theme.dp(30)

            // ---- the left: its catalogs and its settings ----
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                spacing: Theme.dp(10)

                Heading { visible: root.catalogs.length > 0; text: qsTr("Its catalogs") }
                Label {
                    visible: root.catalogs.length > 0
                    Layout.fillWidth: true
                    Layout.bottomMargin: Theme.dp(4)
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(13)
                    color: Theme.inkSoft
                    text: root.catalogs.every(c => c.reading)
                          ? qsTr("Where it shows its works: in Read.")
                          : qsTr("Where they show: turning one off takes it out of Home and Discover, not out of the add-on.")
                }
                Repeater {
                    model: root.catalogs
                    delegate: SoftRect {
                        id: catRow
                        required property var modelData
                        readonly property bool shown: Settings.catalogsHidden.indexOf(modelData.key) < 0
                        Layout.fillWidth: true
                        implicitHeight: Theme.dp(58)
                        radius: Theme.dp(16)
                        color: Theme.alpha(Theme.ink, 0.045)
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.dp(16)
                            anchors.rightMargin: Theme.dp(16)
                            spacing: Theme.dp(14)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: Theme.dp(1)
                                Label {
                                    Layout.fillWidth: true
                                    text: catRow.modelData.name || ""
                                    font.pixelSize: Theme.dp(14.5)
                                    font.weight: Font.Bold
                                    color: Theme.ink
                                    elide: Text.ElideRight
                                }
                                Label {
                                    Layout.fillWidth: true
                                    text: [root.typeName(catRow.modelData.type), catRow.modelData.searchable ? qsTr("Search") : ""].filter(x => x).join(" · ")
                                    font.pixelSize: Theme.dp(12.5)
                                    color: Theme.inkSoft
                                    elide: Text.ElideRight
                                }
                            }
                            Toggle {
                                visible: catRow.modelData.browsable && !catRow.modelData.reading
                                Layout.fillWidth: false
                                Layout.preferredWidth: implicitWidth
                                text: qsTr("In Discover")
                                checked: catRow.shown && root.inDiscover
                                enabled: root.inDiscover
                                onFlip: root.setCatalogShown(catRow.modelData.key, !catRow.shown)
                            }
                        }
                    }
                }

                // its settings: ARIS's own here, one of the web's on its page
                Heading {
                    visible: (root.isNative && root.pkg && root.pkg.settings.length > 0) || (!root.isNative && root.addon && root.addon.configurable)
                    Layout.topMargin: root.catalogs.length > 0 ? Theme.dp(22) : 0
                    text: qsTr("Settings")
                }
                NativeAddonFields {
                    visible: root.isNative && !!root.pkg && root.pkg.settings.length > 0
                    Layout.fillWidth: true
                    addonId: root.nativeId
                    sec: root.sec
                }
                Label {
                    visible: !root.isNative && !!root.addon && root.addon.configurable
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(13.5)
                    color: Theme.inkSoft
                    text: qsTr("An add-on of the web keeps its settings on its own page; set it up again there and its new address comes back here.")
                }
                PillButton {
                    visible: !root.isNative && !!root.addon && root.addon.configurable
                    text: qsTr("Set It Up Again…")
                    onClicked: Qt.openUrlExternally(Addons.configureUrl(root.url))
                }
            }

            // ---- the right: what it can do, what it sees, its files ----
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                spacing: Theme.dp(22)

                // (a note on the page, taped)
                Item {
                    Layout.fillWidth: true
                    implicitHeight: canColumn.implicitHeight + Theme.dp(40)
                    SoftRect {
                        anchors.fill: parent
                        radius: Theme.dp(20)
                        color: Theme.notePaper
                        rotation: Theme.tilt(0.6)
                        antialiasing: true
                        Rectangle {
                            x: parent.width / 2 - Theme.dp(32)
                            y: -Theme.dp(8)
                            width: Theme.dp(64)
                            height: Theme.dp(17)
                            radius: Theme.dp(3)
                            rotation: -2
                            antialiasing: true
                            color: Theme.alpha(root.sec.fill, 0.92)
                        }
                        ColumnLayout {
                            id: canColumn
                            x: Theme.dp(22)
                            y: Theme.dp(20)
                            width: parent.width - Theme.dp(44)
                            spacing: Theme.dp(6)
                            Label {
                                text: qsTr("What it can do")
                                font.pixelSize: Theme.dp(16)
                                font.weight: Font.Bold
                                color: Theme.ink
                            }
                            Repeater {
                                model: root.pkg ? root.pkg.permissions : []
                                delegate: Label {
                                    required property string modelData
                                    Layout.fillWidth: true
                                    text: "•  " + modelData
                                    wrapMode: Text.Wrap
                                    font.pixelSize: Theme.dp(13.5)
                                    color: Theme.inkSoft
                                }
                            }
                            Label {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                font.pixelSize: Theme.dp(12.5)
                                color: Theme.inkSoft
                                text: root.isNative
                                      ? qsTr("It runs inside Aris, closed off: it cannot open your files, run programs or reach anything else of your computer.")
                                      : qsTr("It is a service on the web: Aris asks it for catalogs, details and links, and nothing of it runs on your computer.")
                            }
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(6)
                    Heading { text: qsTr("What it sees") }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(13.5)
                        color: Theme.inkSoft
                        text: qsTr("What you look for in it and what of it you open. Your library, what you watch through other add-ons and your history stay in Aris.")
                    }
                }

                // one being made: its folder and what its script says
                ColumnLayout {
                    visible: !!root.pkg && root.pkg.folder.length > 0
                    Layout.fillWidth: true
                    spacing: Theme.dp(8)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(10)
                        Label {
                            Layout.fillWidth: true
                            text: root.pkg ? root.pkg.folder : ""
                            elide: Text.ElideMiddle
                            font.pixelSize: Theme.dp(12.5)
                            color: Theme.inkSoft
                        }
                        NoteChip {
                            text: qsTr("Read Again")
                            onClicked: NativeAddons.reload(root.nativeId)
                        }
                    }
                    SoftRect {
                        Layout.fillWidth: true
                        implicitHeight: Math.min(Theme.dp(200), logColumn.implicitHeight + Theme.dp(20))
                        radius: Theme.dp(14)
                        color: Theme.alpha(Theme.ink, 0.06)
                        clip: true
                        Flickable {
                            anchors.fill: parent
                            anchors.margins: Theme.dp(10)
                            contentHeight: logColumn.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            Column {
                                id: logColumn
                                width: parent.width
                                spacing: Theme.dp(3)
                                Repeater {
                                    model: NativeAddons.logLines.filter(l => l.id === root.nativeId).slice(-40)
                                    delegate: Label {
                                        required property var modelData
                                        width: logColumn.width
                                        text: Qt.formatTime(modelData.time, "HH:mm:ss") + "  " + modelData.line
                                        wrapMode: Text.Wrap
                                        font.family: "monospace"
                                        font.pixelSize: Theme.dp(11.5)
                                        color: modelData.error ? Theme.sections.video.deep : Theme.inkSoft
                                    }
                                }
                                Label {
                                    visible: NativeAddons.logLines.every(l => l.id !== root.nativeId)
                                    text: qsTr("What its script writes (aris.log, console) shows here.")
                                    font.pixelSize: Theme.dp(12)
                                    color: Theme.inkSoft
                                }
                            }
                        }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.dp(8)
                    PillButton {
                        visible: root.isNative && !root.paused
                        text: qsTr("Pause It")
                        onClicked: NativeAddons.pause(root.nativeId)
                    }
                    PillButton {
                        text: qsTr("Remove This Add-on")
                        onClicked: { Addons.remove(root.url); root.navigateTo("addons") }
                    }
                }
            }
        }
    }

    component Heading: Label {
        font.family: Theme.displayFamily
        font.pixelSize: Theme.dp(21)
        font.weight: Font.Bold
        color: Theme.ink
    }
    // a switch, with its words
    component Toggle: T.AbstractButton {
        id: sw
        signal flip()
        implicitHeight: Theme.dp(26)
        implicitWidth: swRow.implicitWidth
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        opacity: enabled ? 1 : 0.5
        Accessible.role: Accessible.CheckBox
        Accessible.name: text
        Accessible.checked: checked
        onClicked: flip()
        contentItem: RowLayout {
            id: swRow
            spacing: Theme.dp(9)
            SoftRect {
                Layout.preferredWidth: Theme.dp(38)
                Layout.preferredHeight: Theme.dp(22)
                radius: Theme.pill(height)
                color: sw.checked ? root.sec.fill : Theme.alpha(Theme.ink, 0.16)
                Behavior on color { ColorAnimation { duration: 140 } }
                border.width: sw.visualFocus ? Theme.dp(2) : 0
                border.color: Theme.ink
                SoftRect {
                    width: parent.height - Theme.dp(6)
                    height: width
                    radius: Theme.disc(width)
                    y: Theme.dp(3)
                    x: sw.checked ? parent.width - width - Theme.dp(3) : Theme.dp(3)
                    Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    color: sw.checked ? root.sec.onFill : Theme.notePaper
                }
            }
            Label {
                text: sw.text
                font.pixelSize: Theme.dp(13)
                font.weight: Font.Bold
                color: sw.hovered ? Theme.ink : Theme.inkSoft
            }
        }
    }
}
