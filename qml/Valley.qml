// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the valley over the top of a page, cut out of paper — a place in
// it for each section, by day and by night, dressed for the holidays (the
// sober style: two quiet hills). Drawn by ValleyProvider for its own size.
import QtQuick
import QtQuick.Window

Item {
    id: root
    property string place: "home"
    property real radius: Theme.dp(28)
    // where the words over it end: its things stay past them, smaller when
    // the window is narrow, and not there at all when they would not be seen
    property real words: 0
    // (nothing drawn: its ground alone, under a card that says something)
    property bool plain: false
    readonly property int things: {
        if (drawn.width === 0)
            return 100
        const w = drawn.width / Screen.devicePixelRatio, h = drawn.height / Screen.devicePixelRatio
        const unit = Math.min(h / 170, 1.35 * Theme.dp(1))
        const k = (w - words - Theme.dp(8)) / (495 * unit)
        return k >= 1 ? 100 : k < 0.5 ? 0 : Math.floor(k * 20) * 5
    }

    // (drawn again once it has stopped changing size; meanwhile, the last one
    // held at its foot and its right, where its things are)
    property size drawn: Qt.size(0, 0)
    function settle() {
        if (width > 0 && height > 0)
            drawn = Qt.size(Math.round(width * Screen.devicePixelRatio), Math.round(height * Screen.devicePixelRatio))
    }
    onWidthChanged: drawn.width === 0 ? settle() : later.restart()
    onHeightChanged: drawn.width === 0 ? settle() : later.restart()
    Component.onCompleted: settle()
    Timer { id: later; interval: 180; onTriggered: root.settle() }

    SquircleClip {
        anchors.fill: parent
        radius: Theme.corner(root.radius)
        smoothness: Theme.cornerSmoothness
        Rectangle {
            anchors.fill: parent
            color: Theme.sober ? Theme.section(root.place).card : Theme.valleySky(root.place)
            Behavior on color { ColorAnimation { duration: 320 } }
        }
        Image {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: root.drawn.width / Screen.devicePixelRatio
            height: root.drawn.height / Screen.devicePixelRatio
            source: root.drawn.width === 0 || root.plain ? ""
                    : Theme.sober ? "image://valley/relief-" + (Theme.dark ? "2C2E33-34373D" : "E8EAED-DDE1E6")
                    : Theme.valleyScene(root.place, root.things)
            sourceSize: root.drawn
            asynchronous: true
            retainWhileLoading: true
            opacity: status === Image.Ready || status === Image.Loading && implicitWidth > 0 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 260 } }
            Accessible.ignored: true
        }
    }
}
