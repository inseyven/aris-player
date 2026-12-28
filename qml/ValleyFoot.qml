// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the valley at the foot of a film's or a series' page, past all
// that is on it (`view`: the page, a Flickable or a list)
import QtQuick
import QtQuick.Window
import VISIV.Core

Item {
    id: root
    property Flickable view
    property string place: "home"
    // the room a page leaves for it at its end
    readonly property real room: shown ? Theme.dp(92) : 0
    // (what plays has the foot of the page: not two hills one on another)
    readonly property bool shown: !Theme.sober && !!view && !(view.bottomInset > Theme.dp(30))

    parent: view ? view.contentItem : null
    z: -1
    visible: shown
    width: view ? view.width : 0
    height: Theme.dp(140)
    y: view ? view.originY + Math.max(view.contentHeight, view.height) - height : 0

    property size drawn: Qt.size(0, 0)
    function settle() { if (width > 0 && visible) drawn = Qt.size(Math.round(width * Screen.devicePixelRatio), Math.round(height * Screen.devicePixelRatio)) }
    onWidthChanged: drawn.width === 0 ? settle() : later.restart()
    onVisibleChanged: settle()
    Component.onCompleted: settle()
    Timer { id: later; interval: 180; onTriggered: root.settle() }

    SquircleClip {
        // (only its lower corners: the page's)
        y: -Theme.dp(60)
        width: parent.width
        height: parent.height + Theme.dp(60)
        radius: Theme.corner(Theme.dp(28))
        smoothness: Theme.cornerSmoothness
        Image {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: root.drawn.width / Screen.devicePixelRatio
            height: root.drawn.height / Screen.devicePixelRatio
            source: root.drawn.width > 0 ? Theme.valleyScene(root.place, 70).replace("/scene-", "/land-") : ""
            sourceSize: root.drawn
            asynchronous: true
            retainWhileLoading: true
            opacity: Theme.dark ? 0.9 : 0.8
            Accessible.ignored: true
        }
    }
}
