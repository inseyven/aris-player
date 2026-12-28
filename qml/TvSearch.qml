// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: search with the controller: a keyboard of letters on the
// left, what is found on the right (your library, then your add-ons)
import QtQuick
import VISIV.Core

Item {
    id: root
    signal act(string what, var item)
    signal toRail()
    property string query: ""
    // Read's: manga and comics, from the add-ons that have them
    property bool reading: false

    // the keyboard: letters, or digits and signs
    property bool digits: false
    readonly property var keys: digits ? "1234567890-'.,:&!?()#@+".split("").concat(["ñ"])
                                       : "abcdefghijklmnopqrstuvwxyz".split("").concat(["ñ", "ç"])
    readonly property int cols: 7
    readonly property var extra: [qsTr("Space"), qsTr("Erase"), digits ? "abc" : "123"]
    property int key: 0
    // the keys' last row: its three wide keys
    readonly property int keyRows: Math.ceil(keys.length / cols) + 1
    function keyRowOf(i) { return i >= keys.length ? keyRows - 1 : Math.floor(i / cols) }

    // what is found
    readonly property var library: !reading && query.trim().length > 1 ? Library.search(query.trim()) : ({})
    property var addonGroups: []
    property int addonRequest: -1
    onQueryChanged: { addonGroups = []; askLater.restart() }
    Timer {
        id: askLater
        interval: 450
        onTriggered: root.addonRequest = Addons.canSearch && root.query.trim().length > 1 ? Addons.search(root.query.trim(), root.reading ? "reading" : "watching") : -1
    }
    Connections {
        target: Addons
        function onSearchReady(r, groups, done) {
            if (r === root.addonRequest)
                root.addonGroups = groups
        }
    }
    readonly property var rows: {
        const out = []
        const vids = (library.videos || []).slice(0, 30).map(v => ({ kind: "movie", title: v.show ? v.show + " · " + v.title : v.title,
                                                                      url: v.url, picture: Theme.thumbnail(v.url) }))
        if (vids.length > 0) out.push({ title: qsTr("In your library"), items: vids, shape: "wide" })
        const albums = (library.albums || []).slice(0, 30).map(a => ({ kind: "album", title: a.title, sub: a.artist || "",
                                                                         key: a.key, picture: Theme.thumbnail(a.cover) }))
        if (albums.length > 0) out.push({ title: qsTr("Albums"), items: albums, shape: "square" })
        for (const g of addonGroups) {
            if (!g.items || g.items.length === 0)
                continue
            out.push({ title: g.addon, items: g.items.slice(0, 30).map(m => ({ kind: "meta", title: m.name, picture: m.poster || "", m: m })),
                       shape: "poster" })
        }
        return out
    }

    // the focus: on the keyboard, or on a row of results
    property bool inKeys: true
    property int row: 0
    function type(t) { query = (query + t).slice(0, 80) }
    function erase() { query = query.slice(0, -1) }
    function pressKey(i) {
        if (i < keys.length) { type(keys[i]); return }
        const e = i - keys.length
        if (e === 0) type(" ")
        else if (e === 1) erase()
        else digits = !digits
    }
    // B: from the results back to the keyboard first (false: there already)
    function toTop() {
        if (inKeys)
            return false
        inKeys = true
        row = 0
        return true
    }
    readonly property bool atTop: inKeys ? key < cols : row === 0
    function handle(action, text) {
        if (action === "char") { type(text); return true }
        if (action === "erase") { erase(); return true }
        if (action === "play") { type(" "); return true }
        if (inKeys) {
            const r = keyRowOf(key)
            const last = keyRows - 1
            if (action === "up") {
                if (r === last) key = Math.min(keys.length - 1, (r - 1) * cols + Math.min(cols - 1, (key - keys.length) * 3))
                else if (r > 0) key -= cols
                return true
            }
            if (action === "down") {
                if (r === last - 1 || key + cols >= keys.length) key = keys.length + Math.min(2, Math.floor((key % cols) / 3))
                else if (r < last) key += cols
                return true
            }
            if (action === "left") {
                if (r === last) { if (key > keys.length) key--; else root.toRail() }
                else if (key % cols > 0) key--
                else root.toRail()
                return true
            }
            if (action === "right") {
                const atEnd = r === last ? key === keys.length + 2 : (key % cols === cols - 1 || key === keys.length - 1)
                if (atEnd) { if (rows.length > 0) { inKeys = false; row = Math.min(row, rows.length - 1) } }
                else key++
                return true
            }
            if (action === "accept") { pressKey(key); return true }
            if (action === "options") { erase(); return true }
            return false
        }
        const it = results.itemAt(row)
        if (action === "up") { row = Math.max(0, row - 1); follow(); return true }
        if (action === "down") { row = Math.min(rows.length - 1, row + 1); follow(); return true }
        if (action === "left") { if (!it || !it.move(-1)) inKeys = true; return true }
        if (action === "right") { if (it) it.move(1); return true }
        if (!it || !it.current)
            return false
        if (action === "accept") { root.act("open", it.current); return true }
        if (action === "options") { root.act("options", it.current); return true }
        return false
    }
    onRowsChanged: if (!inKeys && rows.length === 0) inKeys = true
    function follow() {
        const it = results.itemAt(row)
        if (!it) return
        glide.to = Math.max(0, Math.min(it.y - TvStyle.px(20), flick.contentHeight - flick.height))
        glide.restart()
    }
    NumberAnimation { id: glide; target: flick; property: "contentY"; duration: 280; easing.type: Easing.OutCubic }
    Component.onCompleted: Gamepad.typing = true
    Component.onDestruction: Gamepad.typing = false

    // ---- the keyboard ----
    SoftRect {
        id: pad
        x: TvStyle.px(24)
        y: TvStyle.px(24)
        width: TvStyle.px(620)
        height: root.height - TvStyle.px(48)
        radius: TvStyle.px(TvStyle.radius * 1.8)
        color: TvStyle.note
        Column {
            x: TvStyle.px(40)
            y: TvStyle.px(44)
            width: parent.width - TvStyle.px(80)
            spacing: TvStyle.px(26)
            Text {
                text: (root.reading ? qsTr("Read") + " · " + qsTr("Search") : qsTr("Search")).toUpperCase()
                color: TvStyle.soft
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(22)
                font.weight: Font.Bold
                font.letterSpacing: TvStyle.px(3)
            }
            SoftRect {
                width: parent.width
                height: TvStyle.px(88)
                radius: TvStyle.px(TvStyle.radius)
                color: TvStyle.sheet
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    x: TvStyle.px(28)
                    width: parent.width - TvStyle.px(56)
                    text: root.query.length > 0 ? root.query : (root.reading ? qsTr("Manga, comics…") : qsTr("Films, series, music…"))
                    color: root.query.length > 0 ? TvStyle.ink : TvStyle.quiet
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(38)
                    font.weight: root.query.length > 0 ? Font.Bold : Font.Normal
                    elide: Text.ElideLeft
                }
                Rectangle {
                    // the caret
                    visible: root.inKeys
                    x: TvStyle.px(28) + Math.min(parent.width - TvStyle.px(60), measure.implicitWidth) + TvStyle.px(4)
                    anchors.verticalCenter: parent.verticalCenter
                    width: TvStyle.px(3); height: TvStyle.px(44)
                    color: TvStyle.ink
                    SequentialAnimation on opacity { loops: Animation.Infinite; running: root.visible
                        NumberAnimation { to: 0; duration: 500 } NumberAnimation { to: 1; duration: 500 } }
                }
                Text { id: measure; visible: false; text: root.query; font.family: TvStyle.font; font.pixelSize: TvStyle.px(38); font.weight: Font.Bold }
            }
            Grid {
                columns: root.cols
                spacing: TvStyle.px(12)
                Repeater {
                    model: root.keys
                    delegate: SoftRect {
                        required property string modelData
                        required property int index
                        readonly property bool focused: root.inKeys && root.key === index
                        width: (pad.width - TvStyle.px(80) - TvStyle.px(12) * (root.cols - 1)) / root.cols
                        height: TvStyle.px(64)
                        radius: TvStyle.px(16)
                        color: focused ? TvStyle.ink : TvStyle.raised
                        scale: focused ? 1.1 : 1
                        Behavior on scale { NumberAnimation { duration: 120 } }
                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            color: parent.focused ? TvStyle.ground : TvStyle.ink
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(28)
                            font.weight: Font.Bold
                        }
                        MouseArea { anchors.fill: parent; onClicked: { root.inKeys = true; root.key = index; root.pressKey(index) } }
                    }
                }
            }
            Row {
                spacing: TvStyle.px(12)
                Repeater {
                    model: root.extra
                    delegate: SoftRect {
                        required property string modelData
                        required property int index
                        readonly property bool focused: root.inKeys && root.key === root.keys.length + index
                        width: (pad.width - TvStyle.px(80) - TvStyle.px(24)) / 3
                        height: TvStyle.px(64)
                        radius: TvStyle.px(16)
                        color: focused ? TvStyle.ink : TvStyle.raised
                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            color: parent.focused ? TvStyle.ground : TvStyle.ink
                            font.family: TvStyle.font
                            font.pixelSize: TvStyle.px(24)
                            font.weight: Font.Bold
                        }
                        MouseArea { anchors.fill: parent; onClicked: { root.inKeys = true; root.key = root.keys.length + index; root.pressKey(root.key) } }
                    }
                }
            }
            Row {
                spacing: TvStyle.px(12)
                TvGlyph { anchors.verticalCenter: parent.verticalCenter; action: "options"; filled: false; ink: TvStyle.soft; size: TvStyle.px(30) }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("erases")
                    color: TvStyle.soft
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(22)
                }
                Item { width: TvStyle.px(18); height: 1 }
                TvGlyph { anchors.verticalCenter: parent.verticalCenter; action: "play"; filled: false; ink: TvStyle.soft; size: TvStyle.px(30) }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("a space")
                    color: TvStyle.soft
                    font.family: TvStyle.font
                    font.pixelSize: TvStyle.px(22)
                }
            }
        }
    }

    // ---- what is found ----
    Flickable {
        id: flick
        x: pad.x + pad.width + TvStyle.px(48)
        y: TvStyle.px(24)
        width: root.width - x
        height: root.height - TvStyle.px(24)
        contentHeight: results.height + TvStyle.px(200)
        interactive: false
        clip: true
        Text {
            visible: root.rows.length === 0
            y: TvStyle.px(40)
            width: flick.width - TvStyle.px(96)
            text: root.query.trim().length < 2 ? qsTr("Type with the letters on the left: the results come here as you go.")
                                               : qsTr("Nothing found for “%1”.").arg(root.query.trim())
            color: TvStyle.soft
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(30)
            wrapMode: Text.Wrap
        }
        Column {
            id: results
            width: flick.width
            spacing: TvStyle.px(40)
            function itemAt(i) { return rep.itemAt(i) }
            Repeater {
                id: rep
                model: root.rows.length
                delegate: TvRow {
                    required property int index
                    readonly property var spec: root.rows[index] || ({})
                    width: results.width
                    title: spec.title || ""
                    items: spec.items || []
                    shape: spec.shape || "poster"
                    focused: !root.inKeys && root.row === index
                    onActivated: (item) => root.act("open", item)
                    onPointed: { root.inKeys = false; root.row = index }
                }
            }
        }
    }
}
