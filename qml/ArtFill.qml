// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: what a window shows: an image (cover, video frame), or, without one,
// a quiet composition in the section's colors
import QtQuick

Item {
    id: root
    property url source
    property color base: "#2E2350"
    property color light: "#E9B872"
    property color low: "#8C6FD6"
    // (once shown, the picture stays through a reload: no flash of the
    // placeholder while the window is resized)
    property bool shown: false
    // where the crop sits, top (0) to bottom (1), for a picture taller than
    // the window; -1: centered (Discover's card pans it)
    property real panY: -1
    onSourceChanged: shown = false
    readonly property bool hasImage: shown || image.status === Image.Ready

    // decoded at a size that only grows, once the size has settled:
    // decoding again at every step of a resize made the picture blink
    property real decodeWidth: 256
    function grow() {
        const w = Math.ceil(width * 1.5 / 256) * 256
        if (w > decodeWidth)
            decodeWidth = w
    }
    onWidthChanged: settle.restart()
    Component.onCompleted: grow()
    Timer { id: settle; interval: 220; onTriggered: root.grow() }

    clip: true

    Rectangle { anchors.fill: parent; color: root.base; visible: !root.hasImage }
    Rectangle {
        visible: !root.hasImage
        width: Math.min(parent.width, parent.height) * 0.56
        height: width
        radius: width / 2
        x: parent.width / 2 - width / 2
        y: parent.height * 0.18
        color: root.light
    }
    Rectangle {
        visible: !root.hasImage
        width: parent.width
        height: parent.height * 0.36
        y: parent.height - height
        color: root.low
    }

    Image {
        id: image
        readonly property bool panned: root.panY >= 0 && implicitWidth > 0 && implicitHeight > 0
        readonly property real cover: panned ? Math.max(root.width / implicitWidth, root.height / implicitHeight) : 1
        x: panned ? (root.width - width) / 2 : 0
        y: panned ? (root.height - height) * root.panY : 0
        width: panned ? implicitWidth * cover : root.width
        height: panned ? implicitHeight * cover : root.height
        source: root.source
        fillMode: panned ? Image.Stretch : Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
        mipmap: true
        sourceSize: Qt.size(root.decodeWidth, 0)
        onStatusChanged: if (status === Image.Ready) root.shown = true
        opacity: root.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 260 } }
    }
}
