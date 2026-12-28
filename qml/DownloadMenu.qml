// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: what can be done with a film or an episode downloaded to watch
// offline (or not yet): download it, pause it, go on, try again, play it,
// show its file, remove it (its file too), see all the downloads
import QtQuick
import VISIV.Core

GlassMenu {
    id: menu
    themed: true
    width: Theme.dp(230)
    // as for Addons.play: {type, id, videoId, name, …}
    property var item: null
    readonly property string videoId: item ? (item.videoId || item.id || "") : ""
    readonly property var download: { Downloads.revision; return menu.videoId ? Downloads.stateOf(menu.videoId) : ({}) }
    readonly property string state: download.state || ""
    // the Downloads page (from a film's or a series' page)
    property bool offersPage: true
    signal openPage()
    // its film's or series' page (from the Downloads page)
    property bool offersItemPage: false
    signal openItemPage(var item)

    function openFor(item, from, x, y) {
        menu.item = item
        popupAt(from, x, y)
        // under a button: when there is no room below, above the button,
        // not over it (a second press would land on one of its entries)
        if (y >= from.height) {
            menu.aboveAt = from.mapToItem(menu.parent, 0, 0).y - Theme.dp(4)
            menu.place()
        }
    }

    GlassMenu.Entry {
        visible: menu.state === ""
        text: qsTr("Download")
        onClicked: Downloads.add(menu.item)
    }
    GlassMenu.Entry {
        visible: menu.state === "done"
        text: qsTr("Play")
        onClicked: Downloads.play(menu.videoId)
    }
    GlassMenu.Entry {
        visible: menu.state === "downloading" || menu.state === "queued" || menu.state === "looking"
        text: qsTr("Pause Download")
        onClicked: Downloads.pause(menu.videoId)
    }
    GlassMenu.Entry {
        visible: menu.state === "paused"
        text: qsTr("Resume Download")
        onClicked: Downloads.resume(menu.videoId)
    }
    GlassMenu.Entry {
        visible: menu.state === "failed"
        text: qsTr("Try Again")
        onClicked: Downloads.retry(menu.videoId)
    }
    GlassMenu.Entry {
        visible: menu.state === "done"
        text: Platform.mac ? qsTr("Show in Finder") : qsTr("Show in Folder")
        onClicked: Downloads.showFile(menu.videoId)
    }
    GlassMenu.Entry {
        visible: menu.offersItemPage && !!menu.item && !!menu.item.addonUrl
        text: menu.item && menu.item.episode !== undefined ? qsTr("Go to Series") : qsTr("Go to Film")
        onClicked: menu.openItemPage(menu.item)
    }
    GlassMenu.Separator { visible: menu.state !== "" }
    GlassMenu.Entry {
        visible: menu.state !== ""
        text: menu.state === "done" || menu.state === "failed" ? qsTr("Remove Download") : qsTr("Cancel Download")
        onClicked: Downloads.remove(menu.videoId)
    }
    GlassMenu.Separator { visible: menu.offersPage && menu.state === "" }
    GlassMenu.Entry {
        visible: menu.offersPage
        text: qsTr("All Downloads")
        onClicked: menu.openPage()
    }
}
