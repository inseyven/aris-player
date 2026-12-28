// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode, 2.0: the picture that fills the screen. Another one fades in
// over it once it has come; with no wide picture, the poster far out of focus
// (and with nothing at all, the valley).
import QtQuick
import QtQuick.Effects
import VISIV.Core

Item {
    id: root
    property string source: ""
    // only a poster: out of focus, as it would be cut otherwise
    property bool soft: false
    // out of focus and dark: behind the rows
    property bool away: false
    property color ground: TvStyle.sheet
    clip: true
    Rectangle { anchors.fill: parent; color: "#17132A" }
    Loader {
        anchors.fill: parent
        active: root.source === ""
        sourceComponent: Valley { place: "home"; radius: 0; words: root.width * 0.6 }
    }
    property int front: 0
    function put() {
        const back = front === 0 ? second : first
        // (told by the text asked for: an address comes back written another way)
        back.asked = source
        back.unclear = soft
        back.source = source
        if (back.status === Image.Ready || source === "" || soft)
            front = 1 - front
    }
    onSourceChanged: Qt.callLater(put)
    Component.onCompleted: put()
    component Layer: Image {
        property int which: 0
        property string asked: ""
        property bool unclear: false
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        verticalAlignment: Image.AlignTop
        asynchronous: true
        cache: false
        smooth: true
        sourceSize: Qt.size(Math.min(3840, Math.ceil(root.width * Screen.devicePixelRatio)), 0)
        opacity: root.front === which && status === Image.Ready && asked !== "" && !unclear ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 520; easing.type: Easing.InOutQuad } }
        onStatusChanged: if (status === Image.Ready && root.front !== which && asked === root.source) root.front = which
    }
    Layer { id: first; which: 0 }
    Layer { id: second; which: 1 }
    // (small, blurred once, and drawn as large as the screen)
    Item {
        id: far
        property bool wanted: false
        property bool now: root.away || root.soft
        onNowChanged: if (now) wanted = true
        Component.onCompleted: if (now) wanted = true
        width: 384
        height: Math.max(1, 384 * root.height / Math.max(1, root.width))
        transformOrigin: Item.TopLeft
        scale: root.width / width
        opacity: now ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 320 } }
        layer.enabled: visible
        layer.smooth: true
        layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 40; autoPaddingEnabled: false; saturation: 0.1 }
        Rectangle { anchors.fill: parent; color: "#17132A" }
        Image {
            anchors.fill: parent
            anchors.margins: -24
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            retainWhileLoading: true
            source: far.wanted ? root.source : ""
            sourceSize: Qt.size(256, 0)
        }
    }
    Rectangle {
        anchors.fill: parent
        color: "#120E20"
        opacity: root.soft && !root.away ? 0.34 : 0
        Behavior on opacity { NumberAnimation { duration: 320 } }
    }
}
