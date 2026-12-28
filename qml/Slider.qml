// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// thin capsule slider of the mockups (progress, volume)
// the track grows slightly while hovered or dragged, like Apple Music
import QtQuick
import QtQuick.Templates as T

T.Control {
    id: root

    property real value: 0                  // 0 .. 1
    property real bufferValue: 0
    property var marks: []                  // chapters: 0 .. 1 positions or {position, title}
    // seek bar: time / chapter bubble while hovering, snapping to chapter starts
    property real duration: 0
    property bool preview: false
    // (seconds) => image url of the frame there, for the hover bubble
    property var previewImage: null

    function markPosition(m) { return typeof m === "object" ? m.position : m }
    // the chapter (mark) containing `v`
    function markAt(v) {
        let found = null
        for (let i = 0; i < marks.length; ++i)
            if (markPosition(marks[i]) <= v + 0.0005) found = marks[i]
        return found
    }

    property real thickness: Theme.dp(4)
    property real hoverThickness: thickness + Theme.dp(2)

    property color trackColor: Theme.track
    property color fillColor: Theme.text
    property color markColor: Theme.accent
    property bool showKnob: true
    // ARIS: the knob can stay, in its own color, with a halo
    property bool knobAlways: false
    property color knobColor: fillColor
    property real knobSize: Theme.dp(12)
    property color knobHalo: "transparent"
    property bool wheelAdjusts: false
    // (the chapters as pieces of the line, a little apart)
    property bool gaps: false

    readonly property bool pressed: mouseArea.pressed
    readonly property real visualValue: mouseArea.pressed ? mouseArea.dragValue : value
    function snap(px) { return Math.round(px) }

    signal moved(real value)
    signal released(real value)

    implicitHeight: Theme.dp(16)
    implicitWidth: Theme.dp(84)

    hoverEnabled: true
    focusPolicy: Qt.TabFocus

    Accessible.role: Accessible.Slider

    Keys.onLeftPressed: root.moved(Math.max(0, root.value - 0.02))
    Keys.onRightPressed: root.moved(Math.min(1, root.value + 0.02))

    readonly property real _thickness: (hovered || pressed || visualFocus) ? hoverThickness : thickness

    Rectangle {
        id: track

        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: root._thickness
        radius: height / 2
        color: root.trackColor

        Behavior on height { NumberAnimation { duration: Theme.durationShort } }

        Rectangle {
            visible: root.bufferValue > 0
            height: parent.height
            radius: parent.radius
            width: root.snap(Math.max(parent.height, parent.width * Math.min(1, root.bufferValue)))
            color: Qt.rgba(root.fillColor.r, root.fillColor.g, root.fillColor.b, 0.35)
        }

        Rectangle {
            height: parent.height
            radius: parent.radius
            // (on whole half pixels: the position comes many times a second,
            // and a change smaller than that would only redraw the window)
            width: root.snap(Math.max(root.visualValue > 0 ? parent.height : 0, parent.width * Math.max(0, Math.min(1, root.visualValue))))
            color: root.fillColor
        }

        Repeater {
            model: root.marks
            delegate: Rectangle {
                required property var modelData
                x: track.width * root.markPosition(modelData) - width / 2
                anchors.verticalCenter: parent.verticalCenter
                visible: !root.gaps || root.markPosition(modelData) > 0.002
                width: Theme.dp(root.gaps ? 4 : 2)
                height: track.height + (root.gaps ? 1 : Theme.dp(6))
                radius: root.gaps ? 0 : width / 2
                color: root.gaps ? "#2A2434" : root.markColor
            }
        }
    }

    Rectangle {
        id: knob
        visible: root.showKnob && root.enabled && (root.knobAlways || root.hovered || root.pressed || root.visualFocus)
        width: root.knobSize
        height: width
        radius: width * 0.36
        x: root.snap(Math.max(0, Math.min(root.width - width, root.width * root.visualValue - width / 2)))
        anchors.verticalCenter: parent.verticalCenter
        color: root.knobColor
        border.width: root.visualFocus ? Theme.dp(2) : 0
        border.color: root.markColor
        Rectangle {
            z: -1
            visible: root.knobHalo.a > 0
            anchors.centerIn: parent
            width: parent.width + Theme.dp(10)
            height: width
            radius: width * 0.36
            color: root.knobHalo
        }
    }

    MouseArea {
        id: mouseArea

        anchors.fill: parent
        anchors.topMargin: -Theme.dp(4)
        anchors.bottomMargin: -Theme.dp(4)
        enabled: root.enabled

        property real dragValue: 0
        readonly property real hoverValue: Math.max(0, Math.min(1, mouseX / width))

        preventStealing: true
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor

        // a chapter mark within a few pixels of the pointer
        function snapped(x) {
            let best = -1, bestDist = Theme.dp(7)
            for (let i = 0; i < root.marks.length; ++i) {
                const d = Math.abs(root.markPosition(root.marks[i]) * width - x)
                if (d < bestDist) { bestDist = d; best = i }
            }
            return best >= 0 ? root.markPosition(root.marks[best]) : Math.max(0, Math.min(1, x / width))
        }

        function update(mouse) {
            dragValue = snapped(mouse.x)
            root.moved(dragValue)
        }

        onPressed: (mouse) => update(mouse)
        onReleased: root.released(dragValue)
        onPositionChanged: (mouse) => { if (pressed) update(mouse) }

        onWheel: (wheel) => {
            if (!root.wheelAdjusts) {
                wheel.accepted = false
                return
            }
            const delta = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x
            root.moved(Math.max(0, Math.min(1, root.value + (delta > 0 ? 0.02 : -0.02))))
        }
    }

    // time / chapter bubble above the pointer
    Item {
        id: bubble
        readonly property real value: mouseArea.pressed ? mouseArea.dragValue : mouseArea.snapped(mouseArea.mouseX)
        readonly property var chapter: root.markAt(value)
        visible: root.preview && root.enabled && root.duration > 0 && (mouseArea.containsMouse || mouseArea.pressed)
        z: 10
        width: bubbleColumn.implicitWidth + (frameBox.visible ? Theme.dp(8) : Theme.dp(20))
        height: bubbleColumn.implicitHeight + (frameBox.visible ? Theme.dp(10) : Theme.dp(12))
        x: Math.max(-Theme.dp(8), Math.min(root.width - width + Theme.dp(8), root.width * value - width / 2))
        y: -height - Theme.dp(10)
        rotation: frameBox.visible ? Theme.tilt(-1.5) : 0

        Squircle {
            anchors.fill: parent
            // concentric with the frame inside (4 px in)
            cornerRadius: frameBox.visible ? Theme.squircle(Theme.dp(6)) + Theme.dp(4) : Math.min(height / 2, Theme.dp(14))
            smoothness: frameBox.visible ? 4.6 : 3
            fill: "#FFFEFA"
            strokeWidth: 0
            stroke: Qt.rgba(1, 1, 1, 0.14)
        }

        Column {
            id: bubbleColumn
            anchors.centerIn: parent
            spacing: Theme.dp(1)

            SquircleClip {
                id: frameBox
                visible: root.previewImage !== null && frame.source.toString() !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.dp(192)
                height: Theme.dp(108)
                radius: Theme.squircle(Theme.dp(6))
                Rectangle { anchors.fill: parent; color: "black" }
                // keep showing the last frame until the next one is decoded
                Image {
                    id: lastFrame
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectFit
                    cache: false
                }
                Image {
                    id: frame
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                    sourceSize.width: Theme.dp(192) * 2
                    // a frame every 2 s of the timeline is plenty
                    source: (bubble.visible && root.previewImage)
                            ? root.previewImage(Math.round(bubble.value * root.duration / 2) * 2) : ""
                    onStatusChanged: if (status === Image.Ready) lastFrame.source = source
                    visible: status === Image.Ready
                }
            }
            Item { width: 1; height: Theme.dp(3); visible: frameBox.visible }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: bubble.chapter !== null && typeof bubble.chapter === "object"
                text: visible ? bubble.chapter.title : ""
                color: "#241D30"
                font.weight: Font.DemiBold
                font.pixelSize: Theme.dp(12)
                width: Math.min(implicitWidth, Theme.dp(260))
                elide: Text.ElideRight
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Theme.formatTime(bubble.value * root.duration)
                color: "#5A4E62"
                font.weight: Font.DemiBold
                font.pixelSize: Theme.dp(12)
            }
        }
    }
}
