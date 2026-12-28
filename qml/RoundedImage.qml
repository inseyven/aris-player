// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// image cut to round corners (`radius`); half the size makes a circle
import QtQuick

Item {
    id: root
    property alias source: image.source
    property real radius: 0
    // (tilted: the picture's edge a pixel inside, anti-aliased)
    property real inset: 0
    property alias status: image.status
    property alias fillMode: image.fillMode
    readonly property bool circle: radius > 0 && radius >= Math.min(width, height) / 2 - 0.5

    // The image is decoded at a size that only grows, in steps, and only once
    // the item has stopped changing size: decoding again at every size while
    // the window is resized made it blink (each decode starts from nothing)
    property size decodeSize: Qt.size(512, 512)
    function grow() {
        const step = 256
        const w = Math.ceil(width * 2 / step) * step, h = Math.ceil(height * 2 / step) * step
        if (w > decodeSize.width || h > decodeSize.height)
            decodeSize = Qt.size(Math.max(w, decodeSize.width), Math.max(h, decodeSize.height))
    }
    onWidthChanged: settle.restart()
    onHeightChanged: settle.restart()
    Timer { id: settle; interval: 160; onTriggered: root.grow() }
    Component.onCompleted: grow()

    SquircleClip {
        anchors.fill: parent
        // ARIS: plain round corners (circular arcs), like its cards
        radius: root.circle ? Math.min(root.width, root.height) / 2 : Theme.corner(root.radius)
        smoothness: root.circle || root.radius >= Math.min(root.width, root.height) / 2 - 0.5 ? 2 : Theme.cornerSmoothness
        inset: root.inset

        Image {
            id: image
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize: root.decodeSize
            smooth: true
            mipmap: true
        }
    }
}
