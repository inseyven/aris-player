// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: an add-on's rows in Discover (its catalogs): each shown or not, and
// in the order they are put, by their dots
import QtQuick
import VISIV.Core

Item {
    id: root
    property string url: ""
    readonly property var all: Addons.catalogs.filter(c => c.addonUrl === url && c.browsable && !c.reading)
    readonly property bool inDiscover: Settings.discoverHidden.indexOf(url) < 0
    readonly property int shownCount: all.filter(c => Settings.catalogsHidden.indexOf(c.key) < 0).length
    readonly property real pitch: Theme.dp(54)
    // (the rows are made once for the same catalogs; their order moves them)
    property var keys: []
    property var order: []
    property string taken: ""
    property real takenY: 0
    readonly property string told: all.map(c => c.key).join("\n")
    onToldChanged: read()
    Component.onCompleted: read()
    function read() {
        const now = all.map(c => c.key)
        if (taken)
            return
        if (now.slice().sort().join("\n") !== keys.slice().sort().join("\n"))
            keys = now
        order = now
    }
    function put(key, at) {
        const o = order.filter(k => k !== key)
        o.splice(Math.max(0, Math.min(o.length, at)), 0, key)
        order = o
    }
    function setShown(key, v) {
        const list = Settings.catalogsHidden.filter(k => k !== key)
        if (!v)
            list.push(key)
        Settings.catalogsHidden = list
    }
    function typeName(t) {
        return ({ movie: qsTr("Films"), series: qsTr("Series"), tv: qsTr("TV"), channel: qsTr("TV"), manga: qsTr("Manga"), comic: qsTr("Comics") })[t] || t
    }
    implicitHeight: keys.length * pitch - (keys.length > 0 ? Theme.dp(6) : 0)

    Repeater {
        model: root.keys
        delegate: SoftRect {
            id: row
            required property string modelData
            readonly property var its: root.all.find(c => c.key === modelData) || ({})
            readonly property bool shown: Settings.catalogsHidden.indexOf(modelData) < 0
            readonly property bool held: root.taken === modelData
            width: root.width
            height: Theme.dp(48)
            radius: Theme.dp(14)
            z: held ? 5 : 0
            y: held ? root.takenY : root.order.indexOf(modelData) * root.pitch
            Behavior on y { enabled: !row.held; NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
            color: held ? Theme.mix(Theme.notePaper, Theme.ink, 0.12) : Theme.alpha(Theme.ink, 0.055)
            border.width: activeFocus ? Theme.dp(2) : 0
            border.color: Theme.ink
            activeFocusOnTab: root.keys.length > 1
            Accessible.role: Accessible.ListItem
            Accessible.name: its.name || ""
            Accessible.description: qsTr("Alt and the arrows move it")
            Keys.onPressed: (event) => {
                if (!(event.modifiers & Qt.AltModifier) || (event.key !== Qt.Key_Up && event.key !== Qt.Key_Down))
                    return
                root.put(modelData, root.order.indexOf(modelData) + (event.key === Qt.Key_Up ? -1 : 1))
                Addons.setShelfOrder(root.url, root.order)
                event.accepted = true
            }
            AddonGrip {
                visible: root.keys.length > 1
                x: Theme.dp(13)
                anchors.verticalCenter: parent.verticalCenter
            }
            MouseArea {
                enabled: root.keys.length > 1
                width: Theme.dp(34)
                height: parent.height
                preventStealing: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property real from: 0
                onPressed: (mouse) => { from = mouse.y; root.takenY = row.y; root.taken = row.modelData }
                onPositionChanged: (mouse) => {
                    const p = mapToItem(root, 0, mouse.y - from)
                    root.takenY = Math.max(0, Math.min((root.keys.length - 1) * root.pitch, p.y))
                    const at = Math.round(root.takenY / root.pitch)
                    if (root.order.indexOf(row.modelData) !== at)
                        root.put(row.modelData, at)
                }
                onReleased: { root.taken = ""; Addons.setShelfOrder(root.url, root.order) }
                onCanceled: { root.taken = ""; root.read() }
            }
            Column {
                x: Theme.dp(root.keys.length > 1 ? 34 : 16)
                width: knob.x - x - Theme.dp(10)
                anchors.verticalCenter: parent.verticalCenter
                opacity: row.shown && root.inDiscover ? 1 : 0.6
                Label {
                    width: parent.width
                    text: row.its.name || ""
                    font.pixelSize: Theme.dp(14)
                    font.weight: Font.Bold
                    color: Theme.ink
                    elide: Text.ElideRight
                }
                Label {
                    width: parent.width
                    text: root.typeName(row.its.type || "") + (row.its.searchable ? " · " + qsTr("Search") : "")
                    font.pixelSize: Theme.dp(12.5)
                    color: Theme.inkSoft
                    elide: Text.ElideRight
                }
            }
            AddonSwitch {
                id: knob
                anchors.right: parent.right
                anchors.rightMargin: Theme.dp(12)
                anchors.verticalCenter: parent.verticalCenter
                text: row.its.name || ""
                enabled: root.inDiscover
                checked: row.shown && root.inDiscover
                onFlip: root.setShown(row.modelData, !row.shown)
            }
        }
    }
}
