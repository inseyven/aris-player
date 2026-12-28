// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// A video on a website (YouTube, another) and no yt-dlp here: offered once
// it is asked for, downloaded from the note, and then the video plays.
// (Or, as before, the website in the browser.)
import QtQuick
import QtQuick.Layouts
import VISIV.Core

NoteDialog {
    id: root
    eyebrow: qsTr("Videos from websites")
    title: qsTr("Play it here, in Aris?")
    sec: Theme.sections.explore

    readonly property bool installing: Hosts.helperState === "installing"
    readonly property bool failed: Hosts.helperState === "failed"
    // what to play once it is there: a link from an add-on (and what it is
    // for), or a page's address
    property var stream: null
    property var item: null
    property string url

    function offerStream(s, i) {
        stream = s
        item = i
        url = ""
        open()
    }
    function offerUrl(u) {
        stream = null
        item = null
        url = u
        open()
    }
    // the website, where it opened before
    function pageUrl() {
        if (url.length > 0)
            return url
        if (!stream)
            return ""
        return stream.kind === "youtube" ? "https://www.youtube.com/watch?v=" + stream.ytId : stream.externalUrl
    }

    Connections {
        target: Hosts
        function onHelperChanged() {
            if (!Hosts.helperReady || !root.opened)
                return
            root.close()
            if (root.stream)
                Addons.play(root.stream, root.item)
            else if (root.url.length > 0)
                Player.openUrl(root.url)
        }
    }

    Label {
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.rightMargin: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(14)
        lineHeight: 1.15
        text: root.failed ? qsTr("%1. Try again?").arg(Hosts.helperError)
              : qsTr("This video is on a website. yt-dlp, a free tool that knows a great many video sites, lets Aris play it right here, YouTube’s too (with Deno). They are not part of Aris: about %1 MB, downloaded once from their official releases, each file checked, and kept up to date.").arg(Hosts.helperMegabytes)
    }
    // the download, as it goes
    ColumnLayout {
        visible: root.installing
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.rightMargin: Theme.dp(4)
        Layout.topMargin: Theme.dp(4)
        spacing: Theme.dp(6)
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.dp(8)
            radius: height / 2
            color: Theme.alpha(Theme.ink, 0.1)
            Rectangle {
                width: Math.max(height, parent.width * Hosts.helperProgress)
                height: parent.height
                radius: height / 2
                color: root.sec.fill
                Behavior on width { NumberAnimation { duration: 200 } }
            }
        }
        Label {
            Layout.fillWidth: true
            font.pixelSize: Theme.dp(12)
            color: Theme.inkSoft
            text: qsTr("Downloading… %1 %").arg(Math.round(Hosts.helperProgress * 100))
        }
    }
    Label {
        visible: !root.installing
        Layout.fillWidth: true
        Layout.leftMargin: Theme.dp(4)
        Layout.rightMargin: Theme.dp(4)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(12)
        color: Theme.inkSoft
        text: qsTr("Settings › Network & Streaming removes them any time.")
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(10)
        spacing: Theme.dp(10)
        Item { Layout.fillWidth: true }
        PillButton {
            visible: root.installing
            text: qsTr("Cancel")
            onClicked: { Hosts.cancelHelper(); root.close() }
        }
        PillButton {
            visible: !root.installing && root.pageUrl().length > 0
            text: qsTr("Open in the Browser")
            onClicked: { Qt.openUrlExternally(root.pageUrl()); root.close() }
        }
        PillButton {
            visible: !root.installing
            accent: true
            text: root.failed ? qsTr("Try Again") : qsTr("Download")
            onClicked: Hosts.installHelper()
        }
    }
}
