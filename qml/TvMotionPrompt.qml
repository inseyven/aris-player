// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: smooth motion turned on without RIFE here (Windows): its
// best quality offered, answered with the controller; downloaded from the
// prompt, its progress in it (as the desktop's note, in TV mode's own look)
import QtQuick
import VISIV.Core

Item {
    id: root
    anchors.fill: parent
    property bool opened: false
    z: 60
    visible: shown > 0
    property real shown: opened ? 1 : 0
    Behavior on shown { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    // (the window's own size: a prompt over a small window is still readable)
    readonly property real u: Math.max(0.6, Math.min(1.4, Math.min(width / 1920, height / 1080) * 1.25))
    function px(v) { return Math.round(v * u) }
    // (on a dark night ground, whatever the app shows now)
    readonly property var night: Theme.moods[Theme.sober ? Theme.soberNight : Theme.nightMood]
    readonly property color ink: night.ink
    readonly property color soft: night.inkSoft
    readonly property color face: night.note || night.paper
    readonly property color primary: Theme.sober ? night.ink : Theme.darkSections.video.fill
    readonly property color primaryInk: Theme.sober ? night.ground : Theme.darkSections.video.onFill

    readonly property bool installing: Motion.state === "installing"
    readonly property bool failed: Motion.state === "failed"
    // (there: nothing more to ask)
    Connections {
        target: Motion
        function onChanged() { if (Motion.state === "ready") root.opened = false }
    }

    function open() {
        focusAccept = true
        opened = true
    }
    property bool focusAccept: true
    function download() {
        Settings.motionAiOffered = true
        Settings.motionAi = true
        Motion.install()
    }
    function blendOnly() {
        Settings.motionAi = false
        Settings.motionAiOffered = true
        opened = false
    }
    // ✕ the lit button; ○ the other's way out (blend only, or away while it
    // downloads); △ while it downloads, stopping it
    function handle(action) {
        if (!opened)
            return false
        if (action === "left" || action === "right") {
            focusAccept = !focusAccept
        } else if (action === "accept") {
            if (installing) opened = false
            else if (focusAccept) download()
            else blendOnly()
        } else if (action === "back") {
            if (installing) opened = false
            else blendOnly()
        } else if (action === "options" && installing) {
            Motion.cancel()
            Settings.motionAi = false
            opened = false
        }
        return true
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.055, 0.04, 0.086, 0.66)
        opacity: root.shown
        MouseArea { anchors.fill: parent; onClicked: root.opened = false }
    }
    SoftRect {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - root.shown) * root.px(40)
        opacity: root.shown
        width: root.px(860)
        height: column.implicitHeight + root.px(104)
        radius: root.px(40)
        color: root.face
        MouseArea { anchors.fill: parent }
        Column {
            id: column
            x: root.px(64)
            y: root.px(56)
            width: card.width - root.px(128)
            spacing: root.px(26)
            Row {
                spacing: root.px(20)
                SoftRect {
                    width: root.px(88); height: width
                    radius: root.px(26)
                    color: Theme.sober ? Theme.alpha(root.ink, 0.14) : Theme.darkSections.video.fill
                    IconLabel {
                        anchors.centerIn: parent
                        text: Icons.motion
                        font.pixelSize: root.px(44)
                        color: Theme.sober ? root.ink : Theme.darkSections.video.onFill
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Smooth motion").toUpperCase()
                    color: root.soft
                    font.family: Theme.fontFamily
                    font.pixelSize: root.px(20)
                    font.weight: Font.Bold
                    font.letterSpacing: root.px(2.4)
                }
            }
            Text {
                width: parent.width
                text: qsTr("Best quality, with RIFE?")
                color: root.ink
                font.family: Theme.fontFamily
                font.pixelSize: root.px(60)
                font.weight: Font.ExtraBold
                wrapMode: Text.Wrap
            }
            Text {
                width: parent.width
                text: root.failed ? qsTr("%1. Try again?").arg(Motion.error)
                      : qsTr("RIFE, a neural network, makes frames between each two on your graphics card, up to the screen’s rate, for films and series up to 1440p. It is not part of Aris: about %1 MB, downloaded once from its official sources, each file checked.").arg(Motion.downloadMegabytes)
                color: root.soft
                font.family: Theme.fontFamily
                font.pixelSize: root.px(28)
                lineHeight: 1.3
                wrapMode: Text.Wrap
            }
            // the download, as it goes
            Column {
                visible: root.installing
                width: parent.width
                spacing: root.px(12)
                Rectangle {
                    width: parent.width
                    height: root.px(14)
                    radius: height / 2
                    color: Theme.alpha(root.ink, 0.12)
                    Rectangle {
                        width: Math.max(height, parent.width * Motion.progress)
                        height: parent.height
                        radius: height / 2
                        color: root.primary
                        Behavior on width { NumberAnimation { duration: 200 } }
                    }
                }
                Text {
                    text: qsTr("Downloading… %1 %").arg(Math.round(Motion.progress * 100))
                    color: root.soft
                    font.family: Theme.fontFamily
                    font.pixelSize: root.px(24)
                }
            }
            Row {
                topPadding: root.px(8)
                spacing: root.px(24)
                Repeater {
                    model: root.installing ? [{ t: qsTr("Hide"), a: "accept", yes: true }]
                                           : [{ t: root.failed ? qsTr("Try Again") : qsTr("Download"), a: "accept", yes: true },
                                              { t: qsTr("Blend Only"), a: "back", yes: false }]
                    delegate: SoftRect {
                        required property var modelData
                        readonly property bool focused: root.installing || root.focusAccept === modelData.yes
                        width: (column.width - root.px(24)) / 2
                        height: root.px(96)
                        radius: root.px(28)
                        color: modelData.yes ? root.primary : Theme.alpha(root.ink, 0.12)
                        scale: focused ? 1.04 : 1
                        Behavior on scale { NumberAnimation { duration: 150 } }
                        SoftRect {
                            anchors.fill: parent
                            anchors.margins: -root.px(11)
                            radius: parent.radius + root.px(11)
                            color: "transparent"
                            border.width: root.px(5)
                            border.color: root.ink
                            visible: parent.focused
                        }
                        Row {
                            anchors.centerIn: parent
                            spacing: root.px(18)
                            TvGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                action: modelData.a
                                size: root.px(44)
                                ink: modelData.yes ? root.primaryInk : root.ink
                                inkOn: modelData.yes ? root.primary : root.face
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.t
                                color: modelData.yes ? root.primaryInk : root.ink
                                font.family: Theme.fontFamily
                                font.pixelSize: root.px(32)
                                font.weight: modelData.yes ? Font.ExtraBold : Font.Bold
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.focusAccept = !!modelData.yes
                            onClicked: {
                                root.focusAccept = !!modelData.yes
                                root.handle("accept")
                            }
                        }
                    }
                }
            }
            // (while it downloads: △ stops it; with the mouse too)
            Item {
                visible: root.installing
                implicitWidth: cancelRow.implicitWidth
                implicitHeight: cancelRow.implicitHeight
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -root.px(10)
                    radius: height / 2
                    color: Qt.rgba(1, 1, 1, 0.1)
                    visible: cancelMouse.containsMouse
                }
                Row {
                    id: cancelRow
                    spacing: root.px(14)
                    TvGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        action: "options"
                        filled: false
                        ink: cancelMouse.containsMouse ? root.ink : root.soft
                        size: root.px(36)
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Cancel the download")
                        color: cancelMouse.containsMouse ? root.ink : root.soft
                        font.family: Theme.fontFamily
                        font.pixelSize: root.px(24)
                    }
                }
                MouseArea {
                    id: cancelMouse
                    anchors.fill: parent
                    anchors.margins: -root.px(10)
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.handle("options")
                }
            }
        }
    }
}
