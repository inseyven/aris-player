// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: a row of cards under its name; left and right go along it,
// and it keeps where you were when the focus comes back
import QtQuick
import VISIV.Core

Item {
    id: root
    property string title: ""
    property var items: []
    property string shape: "wide"
    property bool focused: false
    // (still coming: the row holds its place with empty cards)
    property bool loading: false
    property alias currentIndex: list.currentIndex
    readonly property var current: items.length > 0 && list.currentIndex >= 0 ? items[Math.min(list.currentIndex, items.length - 1)] : null
    signal activated(var item, int index)
    // the mouse chose a card (the row is the focused one now)
    signal pointed()
    // (chosen by the mouse: the row stays still under it)
    property bool byPointer: false
    readonly property real cardH: shape === "wide" ? TvStyle.px(169 + 84) : (shape === "poster" ? TvStyle.px(282) : TvStyle.px(188)) + TvStyle.px(90)
    // where it starts, and where "Back to the start" goes (a catalog's: past its "See all")
    property int startIndex: 0
    function goStart() {
        byPointer = false
        list.currentIndex = Math.min(startIndex, Math.max(0, items.length - 1))
        keep = list.currentIndex
    }
    implicitHeight: heading.height + TvStyle.px(26) + cardH
    opacity: focused ? 1 : 0.86
    Behavior on opacity { NumberAnimation { duration: 200 } }
    Accessible.role: Accessible.List
    Accessible.name: title

    // along the row: false at its ends (the rail is past the first)
    function move(d) {
        const n = items.length
        if (n === 0)
            return false
        const i = list.currentIndex + d
        if (i < 0 || i >= n)
            return false
        byPointer = false
        list.currentIndex = i
        keep = i
        return true
    }
    // (new contents, a poster arriving: the focus stays where it was)
    property int keep: startIndex
    onItemsChanged: Qt.callLater(() => {
        const i = Math.max(0, Math.min(keep, items.length - 1))
        list.currentIndex = i
        list.positionViewAtIndex(i, ListView.Contain)
    })

    Text {
        id: heading
        x: TvStyle.px(26)
        text: root.title
        color: root.focused ? TvStyle.ink : TvStyle.soft
        font.family: Theme.displayFamily
        font.pixelSize: TvStyle.px(33)
        font.weight: Font.Bold
        font.letterSpacing: -0.02 * TvStyle.px(33)
    }
    ListView {
        id: list
        y: heading.height + TvStyle.px(26)
        width: root.width
        height: root.cardH + TvStyle.px(40)
        orientation: ListView.Horizontal
        spacing: TvStyle.px(30)
        // (room for the focused card to grow without being cut)
        topMargin: TvStyle.px(14)
        leftMargin: TvStyle.px(26)
        rightMargin: TvStyle.px(96)
        clip: false
        interactive: false
        model: root.loading && root.items.length === 0 ? 6 : root.items
        currentIndex: root.startIndex
        highlightRangeMode: root.byPointer ? ListView.NoHighlightRange : ListView.ApplyRange
        preferredHighlightBegin: TvStyle.px(26)
        preferredHighlightEnd: width * 0.62
        highlightMoveDuration: 220
        highlightMoveVelocity: -1
        cacheBuffer: TvStyle.px(1600)
        delegate: TvCard {
            required property int index
            readonly property bool placeholder: typeof list.model === "number"
            item: placeholder ? ({}) : root.items[index]
            slot: index
            shape: root.shape
            focused: root.focused && !placeholder && ListView.isCurrentItem
            opacity: placeholder ? 0.35 : 1
            onPointed: if (!placeholder) { root.byPointer = true; list.currentIndex = index; root.keep = index; root.pointed() }
            onClicked: if (!placeholder) { list.currentIndex = index; root.keep = index; root.activated(root.items[index], index) }
        }
    }
}
