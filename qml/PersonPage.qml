// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: one person, from a film's cast or the search ("person|<name>"): all
// of theirs — in your library, in what your add-ons have told, and the rest
// of their filmography from the web (with a TMDB key) — and whom they work
// with most.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    // "<name>", or "<name>|local": only what is in the library
    property string name: ""
    readonly property string who: name.split("|")[0]
    property bool localOnly: name.endsWith("|local")
    property real bottomInset: 0
    signal navigateTo(string page)

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + bottomInset + Theme.dp(56)
    function toTop() { contentY = originY }

    onWhoChanged: { kind = "all"; Details.lookUpPerson(who) }
    onNameChanged: localOnly = name.endsWith("|local")
    Component.onCompleted: Details.lookUpPerson(who)

    readonly property var p: { Details.revision; Library.revision; return Details.person(who) }
    // what is shown: all, films or series; newest first, or oldest
    property string kind: "all"
    property bool oldest: false
    function shown(list) {
        const l = (list || []).filter(w => kind === "all" || (kind === "movie" ? w.kind === "movie" : w.kind === "series"))
        return l.slice().sort((a, b) => oldest ? (a.year || 9999) - (b.year || 9999) : (b.year || 0) - (a.year || 0))
    }
    readonly property var local: shown(p.local)
    readonly property var online: localOnly ? [] : shown(p.online)
    readonly property var web: localOnly ? [] : shown(p.web)
    readonly property int total: (p.local || []).length + (localOnly ? 0 : (p.online || []).length + (p.web || []).length)
    // (their color, and their glyph on the tile when there is no photo)
    readonly property var tint: Object.assign({}, Theme.section(p.job === "director" ? "discover" : "lists"), { glyph: Icons.artist })

    // what is shown, and in which order
    component Filters: Flow {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(12)
        spacing: Theme.dp(6)
        Repeater {
            model: [{ v: "all", t: qsTr("All") }, { v: "movie", t: qsTr("Films") }, { v: "series", t: qsTr("Series") }]
            delegate: NoteChip {
                required property var modelData
                text: modelData.t
                selected: root.kind === modelData.v
                Accessible.role: Accessible.RadioButton
                onClicked: root.kind = modelData.v
            }
        }
        Item { width: Theme.dp(12); height: 1 }
        NoteChip {
            text: qsTr("Newest first")
            selected: !root.oldest
            Accessible.role: Accessible.RadioButton
            onClicked: root.oldest = false
        }
        NoteChip {
            text: qsTr("Oldest first")
            selected: root.oldest
            Accessible.role: Accessible.RadioButton
            onClicked: root.oldest = true
        }
        Item { width: Theme.dp(12); height: 1 }
        NoteChip {
            visible: (root.p.local || []).length > 0
            text: qsTr("Only Your Files")
            selected: root.localOnly
            Accessible.role: Accessible.CheckBox
            onClicked: root.localOnly = !root.localOnly
        }
    }

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: 0


        // their photo, taped to the page, and beside it who they are
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(34)
            Layout.bottomMargin: Theme.dp(26)
            spacing: Theme.dp(34)
            Item {
                Layout.preferredWidth: Theme.dp(root.width < Theme.dp(760) ? 140 : 186)
                Layout.preferredHeight: width * 1.22
                Layout.leftMargin: Theme.dp(6)
                rotation: Theme.tilt(-1.8)
                Shade { target: frame; cornerRadius: Theme.dp(18); strength: 0.24; spread: Theme.dp(15); offsetY: Theme.dp(8) }
                SoftRect { id: frame; anchors.fill: parent; radius: Theme.dp(18); color: Theme.dark ? (Theme.sober ? "#2E3035" : "#3A3452") : "#FFFEFA" }
                SoftRect {
                    anchors.fill: parent
                    anchors.margins: Theme.dp(9)
                    visible: face.status !== Image.Ready
                    radius: Theme.dp(12)
                    color: root.tint.fill
                    Label { anchors.centerIn: parent; text: root.who.split(" ").map(w => w.charAt(0)).slice(0, 2).join(""); font.family: Theme.displayFamily; font.weight: Font.ExtraBold; font.pixelSize: Theme.dp(52); color: Theme.alpha(root.tint.onFill, 0.75) }
                }
                RoundedImage { id: face; anchors.fill: parent; anchors.margins: Theme.dp(9); radius: Theme.dp(12); inset: 1; source: root.p.picture || ""; fillMode: Image.PreserveAspectCrop }
                Rectangle {
                    visible: !Theme.sober
                    x: (parent.width - width) / 2
                    y: -Theme.dp(11)
                    width: Theme.dp(74)
                    height: Theme.dp(23)
                    radius: Theme.dp(3)
                    rotation: 2
                    antialiasing: true
                    color: Theme.alpha(root.tint.fill, 0.92)
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: Theme.dp(4)
                Label { Layout.fillWidth: true; text: root.p.job === "director" ? qsTr("Director") : qsTr("Actor"); font.pixelSize: Theme.dp(15); color: Theme.inkSoft }
                Label {
                    Layout.fillWidth: true
                    text: root.who
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    font.family: Theme.displayFamily
                    font.weight: Font.ExtraBold
                    font.pixelSize: Theme.dp(root.width < Theme.dp(760) ? 34 : 46)
                    font.letterSpacing: -0.025 * Theme.dp(46)
                    color: Theme.ink
                    Accessible.role: Accessible.Heading
                }
                Label {
                    Layout.fillWidth: true
                    visible: root.total > 0
                    text: root.total === 1 ? qsTr("1 film or series") : qsTr("%1 films and series").arg(root.total)
                    font.pixelSize: Theme.dp(15)
                    color: Theme.inkSoft
                }
                Filters { }
            }
        }

        // the people they work with most: each a way to theirs
        Flow {
            visible: (root.p.partners || []).length > 0
            Layout.fillWidth: true
            Layout.bottomMargin: Theme.dp(22)
            spacing: Theme.dp(6)
            Label {
                height: Theme.dp(30)
                verticalAlignment: Text.AlignVCenter
                rightPadding: Theme.dp(6)
                text: qsTr("Most often with")
                font.family: Theme.cineFamily
                font.pixelSize: Theme.dp(13)
                font.letterSpacing: Theme.dp(1.6)
                font.capitalization: Font.AllUppercase
                color: Theme.inkSoft
            }
            Repeater {
                model: root.p.partners || []
                delegate: NoteChip {
                    required property var modelData
                    text: modelData.name
                    onClicked: root.navigateTo("person|" + modelData.name)
                }
            }
        }

        Shelf { title: qsTr("In your library"); works: root.local }
        Shelf { title: qsTr("In your add-ons"); works: root.online }
        Shelf {
            title: qsTr("More of theirs")
            note: qsTr("From the web. Pick one to open it in your add-ons.")
            works: root.web
        }

        // nothing yet: how more would come
        Label {
            visible: root.total === 0 || !Settings.webDetails
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(8)
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(13.5)
            color: Theme.inkSoft
            text: Settings.webDetails
                  ? qsTr("Nothing of theirs yet: their films show up here as your library and your add-ons get to know them.")
                  : qsTr("Here is what %1 knows of theirs: your library and the films your add-ons have shown. With Details from the web (Settings › Library) their whole filmography comes too.").arg(Theme.appName)
        }
        PillButton {
            visible: !Settings.webDetails
            Layout.topMargin: Theme.dp(10)
            text: qsTr("Details from the web…")
            onClicked: root.navigateTo("settings|6")
        }
    }

    // a row of their works, wrapping
    component Shelf: ColumnLayout {
        id: shelf
        property string title
        property string note: ""
        property var works: []
        visible: works.length > 0
        Layout.fillWidth: true
        Layout.bottomMargin: Theme.dp(30)
        spacing: Theme.dp(14)
        RowLayout {
            spacing: Theme.dp(10)
            Label {
                text: shelf.title
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(22)
                font.weight: Font.Bold
                color: Theme.ink
            }
            Label {
                text: shelf.works.length
                font.family: Theme.cineFamily
                font.pixelSize: Theme.dp(15)
                font.weight: Font.Bold
                color: Theme.inkSoft
            }
            Label {
                visible: shelf.note.length > 0
                Layout.leftMargin: Theme.dp(6)
                text: shelf.note
                font.pixelSize: Theme.dp(13)
                color: Theme.inkSoft
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.dp(20)
            Repeater {
                model: shelf.works.slice(0, 60)
                delegate: MediaTile {
                    required property var modelData
                    width: Theme.dp(150)
                    aspect: 2 / 3
                    showPlay: false
                    title: modelData.title
                    subtitle: [modelData.year > 0 ? String(modelData.year) : "", modelData.role || ""].filter(x => x.length > 0).join(" · ")
                    image: modelData.poster || ""
                    glyph: modelData.kind === "series" ? Icons.tv : Icons.topbar_video
                    onClicked: root.navigateTo(modelData.page)
                }
            }
        }
    }
}
