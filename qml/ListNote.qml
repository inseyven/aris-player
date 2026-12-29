// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// A playlist of YouTube's, kept as one of ARIS's: its link, then what is in it
// and the name it will have. (yt-dlp reads it: the names and the links, no
// video; it is offered here when it is not on the computer.)
import QtQuick
import QtQuick.Layouts
import VISIV.Core

NoteDialog {
    id: root
    eyebrow: "YouTube"
    title: fetching ? qsTr("Your Own Mix") : found ? qsTr("Keep this playlist?") : qsTr("A Playlist from YouTube")
    sec: Theme.sections.lists
    signal made(string name)

    readonly property string link: linkField.text.trim()
    readonly property string address: Hosts.listAddress(link)
    readonly property bool installing: Hosts.helperState === "installing"
    property int asked: -1
    property var found: null
    property string error: ""

    // a mix is made for each person: theirs comes from their own browser
    readonly property bool mix: Hosts.isMix(link)
    property bool fetching: false       // (how it is done, on show)
    function lookCopied() {
        if (opened && fetching && asked < 0 && Hosts.copiedCount(link) > 1) {
            fetching = false
            error = ""
            asked = Hosts.readCopied(link)
        }
    }
    Connections {
        target: Platform
        enabled: root.opened && root.fetching
        function onClipboardChanged() { root.lookCopied() }
    }
    function openFor(url) {
        fetching = false
        found = null
        error = ""
        asked = -1
        linkField.text = url || ""
        open()
        linkField.forceActiveFocus()
        if (address.length > 0 && Hosts.helperReady)
            read()
    }
    function read() {
        if (address.length === 0)
            return
        error = ""
        if (!Hosts.helperReady) {
            Hosts.installHelper()
            return
        }
        asked = Hosts.readList(link)
    }
    function keep() {
        const name = Library.importPlaylist(nameField.text, found.source, found.items)
        if (name.length === 0) {
            error = qsTr("The playlist could not be saved")
            return
        }
        close()
        made(name)
    }
    onClosed: asked = -1
    Connections {
        target: Hosts
        function onHelperChanged() {
            if (root.opened && Hosts.helperReady && root.asked < 0 && !root.found)
                root.read()
            else if (root.opened && Hosts.helperState === "failed")
                root.error = Hosts.helperError
        }
        function onListRead(request, list, why) {
            if (request !== root.asked)
                return
            root.asked = -1
            if (why.length > 0) {
                root.error = why
                return
            }
            // (theirs, under the name YouTube gives the mix)
            nameField.text = (list.own && root.found ? root.found.title : list.title) || "YouTube"
            root.found = list
            nameField.forceActiveFocus()
            nameField.selectAll()
        }
    }

    component Field: SoftRect {
        id: field
        property alias input: line
        property string hint
        Layout.fillWidth: true
        implicitHeight: Theme.dp(48)
        radius: Theme.dp(16)
        color: Theme.alpha(Theme.ink, 0.06)
        border.width: line.activeFocus ? Theme.dp(2) : 0
        border.color: Theme.alpha(root.sec.deep, 0.6)
        Label {
            visible: line.text.length === 0
            anchors.fill: line
            verticalAlignment: Text.AlignVCenter
            text: field.hint
            font.pixelSize: Theme.dp(15)
            color: Theme.inkSoft
        }
        TextInput {
            id: line
            anchors.fill: parent
            anchors.leftMargin: Theme.dp(16)
            anchors.rightMargin: Theme.dp(16)
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            selectByMouse: true
            font.family: Theme.fontFamily
            font.pixelSize: Theme.dp(15)
            color: Theme.ink
            selectionColor: Theme.alpha(root.sec.deep, 0.3)
            selectedTextColor: Theme.ink
            Accessible.name: field.hint
        }
    }

    // ---- its link ----
    Field {
        id: linkBox
        visible: !root.found
        enabled: root.asked < 0 && !root.installing
        opacity: enabled ? 1 : 0.6
        hint: "https://www.youtube.com/playlist?list=…"
        input.onAccepted: root.read()
    }
    Label {
        visible: !root.found
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.rightMargin: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(13.5)
        lineHeight: 1.15
        color: root.error.length > 0 ? Theme.ink : Theme.inkSoft
        text: root.installing ? qsTr("Downloading… %1 %").arg(Math.round(Hosts.helperProgress * 100))
              : root.asked >= 0 ? qsTr("Reading the playlist…")
              : root.error.length > 0 ? root.error + "."
              : root.link.length > 0 && root.address.length === 0 ? qsTr("Paste the link of a playlist, public or unlisted, or of a mix. The private ones (Watch later, Liked videos) cannot be kept.")
              : Hosts.helperReady ? qsTr("Its videos stay on YouTube: Aris keeps the list, and plays each one from there. Played here they most likely do not count as views: each one’s menu opens it on YouTube, where they do.")
              : qsTr("Read with yt-dlp, a free tool that is not part of Aris: about %1 MB, downloaded once from its official releases.").arg(Hosts.helperMegabytes)
    }

    // ---- what is in it ----
    Field {
        id: nameBox
        visible: !!root.found && !root.fetching
        hint: qsTr("Playlist name")
        input.onAccepted: root.keep()
    }
    RowLayout {
        visible: !!root.found && !root.fetching
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(4)
        spacing: Theme.dp(10)
        Repeater {
            model: root.found ? root.found.items.slice(0, 4) : []
            delegate: ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                spacing: Theme.dp(5)
                SoftRect {
                    Layout.fillWidth: true
                    Layout.preferredHeight: width * 9 / 16
                    radius: Theme.dp(10)
                    color: root.sec.fill
                    RoundedImage {
                        anchors.fill: parent
                        radius: Theme.dp(10)
                        source: "image://addonimg/" + encodeURIComponent(modelData.art)
                        fillMode: Image.PreserveAspectCrop
                        visible: status === Image.Ready
                    }
                }
                Label {
                    Layout.fillWidth: true
                    text: modelData.title
                    font.pixelSize: Theme.dp(12)
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
            }
        }
    }
    Label {
        visible: !!root.found && !root.fetching
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(13)
        color: Theme.inkSoft
        readonly property int unseen: root.found ? root.found.unseen || 0 : 0
        text: !root.found ? ""
              : [root.found.by, root.found.items.length === 1 ? qsTr("1 video") : qsTr("%1 videos").arg(root.found.items.length),
                 unseen > 0 ? qsTr("%1 private or gone").arg(unseen) : ""].filter(t => t).join(" · ")
    }

    // (a mix: YouTube makes one for each person)
    RowLayout {
        visible: !!root.found && !root.found.own && root.mix && !root.fetching && root.asked < 0
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.topMargin: Theme.dp(6)
        spacing: Theme.dp(14)
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(13.5)
            lineHeight: 1.15
            text: qsTr("YouTube makes a mix for each person. Aris does not go into your account, so this is the general one, not yours.")
        }
        PillButton { text: qsTr("Bring Mine…"); onClicked: root.fetching = true }
    }
    ColumnLayout {
        visible: root.fetching
        Layout.fillWidth: true
        spacing: Theme.dp(12)
        Repeater {
            model: [qsTr("Open the mix in your browser, with your account."), Theme.keys(qsTr("On its page: Ctrl+A, then Ctrl+C.")), qsTr("Come back: Aris sees it on its own and takes only the mix’s videos.")]
            delegate: RowLayout {
                required property string modelData
                required property int index
                Layout.fillWidth: true
                spacing: Theme.dp(12)
                SoftRect {
                    implicitWidth: Theme.dp(28)
                    implicitHeight: Theme.dp(28)
                    radius: Theme.dp(9)
                    color: root.sec.fill
                    Label { anchors.centerIn: parent; text: index + 1; font.weight: Font.Bold; color: root.sec.onFill }
                }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: modelData; font.pixelSize: Theme.dp(14.5) }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(10)
        spacing: Theme.dp(10)
        LoadingDots { visible: root.asked >= 0; running: visible; color: root.sec.deep }
        Item { Layout.fillWidth: true }
        PillButton {
            text: root.fetching ? qsTr("Back") : qsTr("Cancel")
            onClicked: if (root.fetching) root.fetching = false; else { if (root.installing) Hosts.cancelHelper(); root.close() }
        }
        PillButton {
            visible: root.fetching
            accent: true
            text: qsTr("Open the Mix")
            onClicked: Qt.openUrlExternally(root.address)
        }
        PillButton {
            visible: !root.fetching
            accent: true
            enabled: root.asked >= 0 ? false : root.found ? nameField.text.trim().length > 0 : root.address.length > 0 && root.asked < 0 && !root.installing
            opacity: enabled ? 1 : 0.45
            text: root.found ? qsTr("Keep It") : Hosts.helperReady ? qsTr("Continue") : qsTr("Download and Continue")
            onClicked: root.found ? root.keep() : root.read()
        }
    }
    readonly property TextInput linkField: linkBox.input
    readonly property TextInput nameField: nameBox.input
}
