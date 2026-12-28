// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — one catalog of an add-on, as a row of volumes (its first page)
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

ColumnLayout {
    id: row
    // an entry of Addons.catalogs
    property var catalog: ({})
    property var items: []
    property string error: ""
    property bool loading: true
    property int request: -1
    signal openWork(var item)
    // its menu (NSFW): the page holds it
    signal menuAsked(var work, Item from, real x, real y)
    signal seeAll()

    spacing: Theme.dp(10)
    visible: loading || items.length > 0

    Component.onCompleted: {
        // (as it was the last time, until the add-on answers)
        const extra = catalog.requiredGenre ? { genre: catalog.requiredGenre } : {}
        items = Addons.kept(catalog.key, extra).slice(0, 30)
        loading = items.length === 0
        request = Addons.catalog(catalog.key, extra)
    }
    Connections {
        target: Addons
        function onCatalogReady(request, items, error) {
            if (request !== row.request)
                return
            const list = items.slice(0, 30)
            if ((list.length > 0 || !error) && JSON.stringify(list) !== JSON.stringify(row.items))
                row.items = list
            row.error = row.items.length > 0 ? "" : error
            row.loading = false
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Label {
            text: row.catalog.name || ""
            font.pixelSize: Theme.dp(20)
            font.weight: Font.ExtraBold
            color: Theme.ink
        }
        Label {
            text: row.catalog.addon ? "· " + row.catalog.addon : ""
            font.pixelSize: Theme.dp(14)
            color: Theme.inkSoft
        }
        Item { Layout.fillWidth: true }
        PillButton {
            implicitHeight: Theme.dp(32)
            text: qsTr("See all")
            onClicked: row.seeAll()
        }
    }

    ListView {
        id: catalogStrip
        Layout.fillWidth: true
        Layout.preferredHeight: Theme.dp(118) * 1.5 + Theme.dp(64)
        // (the ends melt into the page while there is more past them)
        layer.enabled: true
        layer.effect: EdgeFade { strip: catalogStrip; fade: Theme.dp(56) }
        orientation: ListView.Horizontal
        spacing: Theme.dp(20)
        clip: true
        leftMargin: Theme.dp(12)
        topMargin: Theme.dp(12)
        boundsBehavior: Flickable.StopAtBounds
        // (the works marked NSFW out, unless shown)
        model: Reader.showNsfw ? row.items : row.items.filter(i => Reader.nsfwKeys.indexOf(Reader.keyOf(i.type, i.id, i.addonUrl || "")) < 0)
        delegate: Column {
            required property var modelData
            width: Theme.dp(118)
            spacing: Theme.dp(10)
            ReadTomo {
                width: parent.width
                height: Math.round(width * 1.5)
                work: ({ type: modelData.type, id: modelData.id, addonUrl: modelData.addonUrl, name: modelData.name, poster: modelData.poster })
                progress: -1
                fresh: 0
                hasMenu: true
                onMenuAsked: (from, x, y) => row.menuAsked(work, from, x, y)
                onClicked: row.openWork(modelData)
            }
            Label {
                width: parent.width
                text: modelData.name
                font.pixelSize: Theme.dp(13)
                font.weight: Font.Bold
                color: Theme.ink
                elide: Text.ElideRight
            }
        }
        LoadingDots {
            anchors.centerIn: parent
            visible: row.loading
            color: Theme.inkSoft
        }
    }
}
