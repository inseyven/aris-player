// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the slips of one stall (or of the NSFW drawer) in their places: each
// at its slot, and a gap where the one being moved would go
import QtQuick
import VISIV.Core

Item {
    id: root
    property var market              // AddonsPage: what is taken, and where it goes
    property string stall: ""
    property var told: []
    // (only when they change: the slips stay while an add-on is turned on or off)
    property var urls: []
    onToldChanged: if (told.join("\n") !== urls.join("\n")) urls = told
    property int across: 1
    property color ink: Theme.ink
    readonly property real pitch: Theme.dp(70)
    readonly property real gutter: Theme.dp(12)
    readonly property real slipWidth: (width - (across - 1) * gutter) / across
    readonly property bool aimed: market.taken.length > 0 && market.aimStall === stall
    readonly property var others: urls.filter(u => u !== market.taken)
    readonly property int slots: others.length + (aimed ? 1 : 0)
    implicitHeight: Math.ceil(slots / across) * pitch
    Behavior on implicitHeight { enabled: root.market.taken.length > 0; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

    function slotX(i) { return (i % across) * (slipWidth + gutter) }
    function slotY(i) { return Math.floor(i / across) * pitch }
    // the slot under a point of the window
    function slotAt(p) {
        const q = mapFromItem(null, p.x, p.y)
        const row = Math.max(0, Math.round((q.y - Theme.dp(31)) / pitch))
        const col = Math.max(0, Math.min(across - 1, Math.floor(q.x / (slipWidth + gutter))))
        return Math.max(0, Math.min(others.length, row * across + col))
    }

    SoftRect {
        visible: root.aimed
        x: root.slotX(root.market.aimAt)
        y: root.slotY(root.market.aimAt)
        width: root.slipWidth
        height: Theme.dp(62)
        radius: Theme.dp(17)
        color: Theme.alpha(root.ink, 0.1)
        border.width: Theme.dp(2)
        border.color: Theme.alpha(root.ink, 0.45)
    }
    Repeater {
        model: root.urls
        delegate: AddonSlip {
            id: slip
            required property string modelData
            readonly property bool mine: root.market.taken === modelData
            readonly property int among: root.others.indexOf(modelData)
            readonly property int slot: among + (root.aimed && among >= root.market.aimAt ? 1 : 0)
            addon: root.market.byUrl[modelData] || ({})
            words: root.market.wordsOf(addon)
            paused: root.market.isPaused(addon)
            width: root.slipWidth
            // (the one taken: unseen where it was, its pointer still held)
            opacity: mine ? 0 : 1
            x: mine ? 0 : root.slotX(slot)
            y: mine ? 0 : root.slotY(slot)
            Behavior on x { enabled: root.market.taken.length > 0; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on y { enabled: root.market.taken.length > 0; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            onOpened: root.market.openNote(modelData)
            onMenuWanted: root.market.openMenu(slip, modelData)
            onFlipped: Addons.setEnabled(modelData, !addon.enabled)
            onResumed: NativeAddons.resume(NativeAddons.idOf(modelData))
            onShifted: (dx, dy) => root.market.shift(modelData, dx, dy)
            onTaken: (at) => root.market.take(modelData, slip, at)
            onCarried: (at) => root.market.carry(at)
            onDropped: root.market.drop()
            onLetGo: root.market.letGo()
            Component.onCompleted: if (root.market.focusUrl === modelData) { root.market.focusUrl = ""; forceActiveFocus() }
        }
    }
}
