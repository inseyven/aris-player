// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the scroll bar of a long page, down the sheet's right edge: a small
// pastel tab in the section's color. Held, a note beside it says where it is
// (a month, a letter, a group: the page's `scrollLabel(y)`), and the page's
// `scrollMarks` ([{ y, text }]) show along it. It follows the page as it
// grows (a catalog's next page, a folder's new videos): everything is
// worked out from the view's size as it is now.
import QtQuick
import VISIV.Core

Item {
    id: rail

    // the page's view (a Flickable; anything else: no bar)
    property var view: null
    property var sec: Theme.section("home")

    width: Theme.dp(22)

    readonly property bool flickable: !!view && view.contentHeight !== undefined && view.contentY !== undefined
    // (a bar only for a page of a few screens and more)
    readonly property bool lengthy: flickable && view.height > 0 && view.contentHeight > view.height * 1.6
    readonly property real span: flickable ? Math.max(1, view.contentHeight - view.height) : 1
    readonly property real at: flickable ? Math.max(0, Math.min(1, (view.contentY - view.originY) / span)) : 0
    // the sheet's round corner: the track keeps to the straight edge below
    // and above it, clear of the curve
    property real corner: Theme.dp(28)
    readonly property real trackTop: corner + Theme.dp(6)
    readonly property real trackHeight: Math.max(1, height - 2 * trackTop)
    readonly property real thumbHeight: lengthy ? Math.max(Theme.dp(46), Math.min(trackHeight * 0.4, trackHeight * view.height / view.contentHeight)) : 0
    readonly property real travel: Math.max(1, trackHeight - thumbHeight)
    readonly property real thumbY: trackTop + at * travel

    visible: lengthy
    // shown while the page moves, and while the pointer is on it; resting
    // otherwise, faint
    property bool awake: false
    Timer { id: rest; interval: 1400; onTriggered: rail.awake = false }
    Connections {
        target: rail.flickable ? rail.view : null
        ignoreUnknownSignals: true
        function onContentYChanged() {
            if (rail.lengthy) {
                rail.awake = true
                rest.restart()
            }
        }
    }
    readonly property bool engaged: area.containsMouse || area.pressed
    readonly property bool holding: area.pressed

    // where it is, in words
    readonly property string label: {
        if (!lengthy || !view.scrollLabel)
            return ""
        view.contentY; view.contentHeight
        return view.scrollLabel(Math.max(0, view.contentY + Theme.dp(40)))
    }
    // the page's marks on the track, none too close to the one before
    readonly property var marks: {
        if (!lengthy || !view.scrollMarks)
            return []
        const out = []
        let lastY = -1e9
        for (const m of view.scrollMarks) {
            const f = Math.max(0, Math.min(1, (m.y - view.originY) / span))
            const y = trackTop + f * travel + thumbHeight / 2
            if (y - lastY < Theme.dp(24))
                continue
            out.push({ y: y, text: m.text })
            lastY = y
            if (out.length >= 16)
                break
        }
        return out
    }

    function scrollTo(f) {
        if (!flickable)
            return
        if (view.cancelFlick)
            view.cancelFlick()
        view.contentY = view.originY + Math.max(0, Math.min(1, f)) * span
    }

    // the marks (when the pointer is on the bar)
    Repeater {
        model: rail.engaged ? rail.marks : []
        delegate: Item {
            required property var modelData
            x: rail.width / 2
            y: modelData.y
            Rectangle {
                x: -width / 2
                y: -height / 2
                width: Theme.dp(4)
                height: width
                radius: width / 2
                color: Theme.alpha(rail.sec.deep, 0.55)
            }
            Rectangle {
                id: markPill
                x: -width - Theme.dp(12)
                y: -height / 2
                width: markText.implicitWidth + Theme.dp(12)
                height: markText.implicitHeight + Theme.dp(4)
                radius: height / 2
                color: Theme.alpha(Theme.notePaper, 0.86)
                Label {
                    id: markText
                    anchors.centerIn: parent
                    text: modelData.text
                    font.pixelSize: Theme.dp(11.5)
                    font.weight: Font.Bold
                    color: Theme.inkSoft
                }
            }
        }
    }

    // the tab
    Rectangle {
        id: thumb
        width: rail.engaged ? Theme.dp(10) : Theme.dp(7)
        Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        x: rail.width - width - Theme.dp(5)
        y: rail.thumbY
        height: rail.thumbHeight
        radius: width / 2
        color: rail.holding ? rail.sec.deep : rail.sec.fill
        border.width: 1
        border.color: Theme.alpha(rail.sec.deep, rail.engaged ? 0.6 : 0.35)
        opacity: rail.engaged || rail.awake ? 1 : 0.45
        Behavior on opacity { NumberAnimation { duration: 260 } }
        Behavior on color { ColorAnimation { duration: 140 } }
    }

    // held: a note saying where it is
    Item {
        id: noteAnchor
        visible: opacity > 0
        opacity: rail.holding && rail.label.length > 0 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        x: thumb.x - Theme.dp(10)
        y: thumb.y + thumb.height / 2
        Shade {
            target: note
            cornerRadius: note.radius
            color: rail.sec.deep
            strength: 0.22
            spread: Theme.dp(12)
            offsetY: Theme.dp(6)
        }
        Rectangle {
            id: note
            x: -width
            y: -height / 2
            width: noteText.implicitWidth + Theme.dp(24)
            height: noteText.implicitHeight + Theme.dp(14)
            radius: Theme.dp(12)
            rotation: Theme.tilt(-2)
            color: rail.sec.card
            border.width: 1
            border.color: Theme.alpha(rail.sec.deep, 0.3)
            Label {
                id: noteText
                anchors.centerIn: parent
                text: rail.label
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(16)
                font.weight: Font.ExtraBold
                color: Theme.dark ? Theme.ink : Theme.mix(rail.sec.deep, "#000000", 0.35)
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        property real grab: 0
        onPressed: (mouse) => {
            // on the tab: it moves from where it was taken; on the track: it
            // comes to the pointer
            const onThumb = mouse.y >= rail.thumbY && mouse.y <= rail.thumbY + rail.thumbHeight
            grab = onThumb ? mouse.y - rail.thumbY : rail.thumbHeight / 2
            rail.scrollTo((mouse.y - grab - rail.trackTop) / rail.travel)
        }
        onPositionChanged: (mouse) => {
            if (pressed)
                rail.scrollTo((mouse.y - grab - rail.trackTop) / rail.travel)
        }
        // (the wheel scrolls the page, as anywhere on it)
        onWheel: (wheel) => wheel.accepted = false
    }
}
