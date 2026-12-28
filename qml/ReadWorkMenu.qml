// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — what can be done with a work from where it stands (a volume
// on the shelf, its page): mark it NSFW (its cover blurred wherever it
// shows) or take it off the shelf
import QtQuick
import VISIV.Core

GlassMenu {
    id: menu
    // {key | type, id, addonUrl, name, poster…}
    property var work: ({})
    readonly property string workKey: work.key || (work.type && work.id ? Reader.keyOf(work.type, work.id, work.addonUrl || "") : "")
    readonly property bool marked: Reader.nsfwKeys.indexOf(workKey) >= 0
    readonly property bool shelved: { Reader.shelf; return workKey !== "" && Reader.onShelf(workKey) }
    // (removal asks first: where it was left is forgotten)
    signal removeAsked(var work)

    themed: true
    width: Theme.dp(240)

    function openFor(w, item, x, y) {
        work = w || ({})
        popupAt(item, x, y)
    }

    GlassMenu.Entry {
        text: menu.marked ? qsTr("Not NSFW") : qsTr("Mark as NSFW")
        onClicked: Reader.setNsfw(Object.assign({}, menu.work, { key: menu.workKey }), !menu.marked)
    }
    GlassMenu.Entry {
        visible: menu.shelved
        text: qsTr("Remove From the Shelf…")
        onClicked: menu.removeAsked(Object.assign({}, menu.work, { key: menu.workKey }))
    }
}
