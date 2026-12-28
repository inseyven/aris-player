// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// what a holiday leaves on a section's tile — snow on its top, a
// web in its corner with its spider, the ears of a bunny behind it
import QtQuick
import VISIV.Core

Item {
    id: root
    // drawn under the tile (the ears) or over it (the rest)
    property bool behind: false
    readonly property string what: Theme.festive
    anchors.fill: parent
    visible: what !== "" && behind === (what === "easter")

    // (its shadow is drawn in it)
    Image {
        visible: root.what === "christmas"
        x: -parent.width * 0.085
        y: -parent.height * 0.12
        width: parent.width * 1.17
        height: width * 36 / 100
        sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
        // (by what it is, not by being in sight: drawn again each time the
        // library came back, it held the page up)
        source: root.what === "christmas" ? "image://valley/cap-snow-" + (Theme.dark ? 1 : 0) : ""
        asynchronous: true
    }
    Image {
        visible: root.what === "easter"
        x: parent.width * 0.27
        y: -parent.height * 0.25
        width: parent.width * 0.46
        height: width
        sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
        source: root.what === "easter" ? "image://valley/cap-ears-" + (Theme.dark ? 1 : 0) : ""
        asynchronous: true
    }
    Image {
        visible: root.what === "halloween"
        anchors.right: parent.right
        anchors.top: parent.top
        width: parent.width * 0.6
        height: width
        mirror: true
        source: root.what === "halloween" ? "qrc:/stickers/cobweb-ink.png" : ""
        sourceSize: Qt.size(160, 160)
        opacity: 0.55
        smooth: true
    }
    Item {
        id: hanging
        visible: root.what === "halloween"
        x: parent.width * 0.8
        y: parent.height * 0.06
        width: parent.width * 0.27
        height: parent.height * 0.62
        transformOrigin: Item.Top
        rotation: 0
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: Math.max(1, Theme.dp(1.2)); height: parent.height - parent.width * 0.7; color: Theme.alpha("#2E1B36", 0.6) }
        Image { anchors.bottom: parent.bottom; width: parent.width; height: width; source: root.what === "halloween" ? "qrc:/stickers/spider.png" : ""; sourceSize: Qt.size(96, 96); smooth: true; mipmap: true }
        // (it sways a moment as the page comes)
        SequentialAnimation on rotation {
            running: hanging.visible
            NumberAnimation { to: 7; duration: 700; easing.type: Easing.InOutSine }
            NumberAnimation { to: -5; duration: 1000; easing.type: Easing.InOutSine }
            NumberAnimation { to: 2; duration: 900; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0; duration: 700; easing.type: Easing.InOutSine }
        }
    }
}
