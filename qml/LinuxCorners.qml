// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Linux: a frameless window's corners, rounded by the scene (Windows rounds
// them itself, and there this does nothing). Placed in the window, it takes
// the scene's items in (popups too) and cuts all of them to the corners,
// with `sceneColor` below them; the window's own color goes transparent
// (`active`), so the desktop shows outside the corners. (A layer on the
// window's root item itself draws nothing: hence an item of its own.)
import QtQuick
import QtQuick.Window
import VISIV.Core

Item {
    id: corners
    property Window window: null
    property color sceneColor: "transparent"
    readonly property bool active: !Platform.windows && !Platform.mac && window !== null && window.visibility === Window.Windowed
    readonly property real radius: active ? Theme.windowRadius : 0

    parent: !Platform.windows && !Platform.mac && window ? window.contentItem : null
    anchors.fill: parent

    Rectangle {
        anchors.fill: parent
        z: -100000
        visible: corners.active
        color: corners.sceneColor
    }

    property bool _gathered: false
    function apply() {
        if (Platform.windows || Platform.mac || !window)
            return
        if (!_gathered) {
            _gathered = true
            const items = window.contentItem.children.slice()
            for (let i = 0; i < items.length; ++i)
                if (items[i] !== corners)
                    items[i].parent = corners
        }
        layer.enabled = active
    }
    onActiveChanged: apply()
    Component.onCompleted: Qt.callLater(apply)

    layer.effect: ShaderEffect {
        readonly property size size: Qt.size(width, height)
        readonly property real radius: corners.radius
        readonly property real exponent: 2
        readonly property real inset: 0
        fragmentShader: "qrc:/qt/qml/VISIV/shaders/squircleclip.frag.qsb"
    }
}
