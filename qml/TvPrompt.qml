// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a controller was plugged in; to TV mode? (answered with it)
import QtQuick
import VISIV.Core

Item {
    id: root
    anchors.fill: parent
    property bool opened: false
    property string padName: ""
    property string padModel: ""
    signal accepted()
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
    readonly property color primary: Theme.sober ? night.ink : Theme.darkSections.home.fill
    readonly property color primaryInk: Theme.sober ? night.ground : Theme.darkSections.home.onFill

    function open(name, model) {
        padName = name
        padModel = model
        focusAccept = true
        opened = true
    }
    property bool focusAccept: true
    function handle(action) {
        if (!opened)
            return false
        if (action === "left" || action === "right") focusAccept = !focusAccept
        else if (action === "accept") { opened = false; if (focusAccept) root.accepted() }
        else if (action === "back") opened = false
        else if (action === "options") {
            // (never again for this model of controller)
            const l = Settings.tvNeverAsk.filter(m => m !== padModel)
            l.push(padModel)
            Settings.tvNeverAsk = l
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
        width: root.px(800)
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
                    color: Theme.sober ? Theme.alpha(root.ink, 0.14) : Theme.darkSections.music.fill
                    IconLabel {
                        anchors.centerIn: parent
                        text: Icons.tv
                        font.pixelSize: root.px(44)
                        color: Theme.sober ? root.ink : Theme.darkSections.music.onFill
                    }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: root.px(4)
                    Text {
                        text: qsTr("Controller connected").toUpperCase()
                        color: root.soft
                        font.family: Theme.fontFamily
                        font.pixelSize: root.px(20)
                        font.weight: Font.Bold
                        font.letterSpacing: root.px(2.4)
                    }
                    Text {
                        text: root.padName
                        color: root.soft
                        font.family: Theme.fontFamily
                        font.pixelSize: root.px(24)
                        font.weight: Font.Medium
                    }
                }
            }
            Text {
                width: parent.width
                text: qsTr("Switch to TV mode?")
                color: root.ink
                font.family: Theme.fontFamily
                font.pixelSize: root.px(60)
                font.weight: Font.ExtraBold
                wrapMode: Text.Wrap
            }
            Text {
                width: parent.width
                text: qsTr("Aris goes full screen, with everything bigger, and works entirely with the controller.")
                color: root.soft
                font.family: Theme.fontFamily
                font.pixelSize: root.px(28)
                lineHeight: 1.3
                wrapMode: Text.Wrap
            }
            Row {
                topPadding: root.px(8)
                spacing: root.px(24)
                Repeater {
                    model: [{ t: qsTr("TV mode"), a: "accept", yes: true }, { t: qsTr("Not now"), a: "back", yes: false }]
                    delegate: SoftRect {
                        required property var modelData
                        readonly property bool focused: root.focusAccept === modelData.yes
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
                            onClicked: { root.opened = false; if (modelData.yes) root.accepted() }
                        }
                    }
                }
            }
            // (with the mouse too: clicked, it does what Y does)
            Item {
                implicitWidth: neverRow.implicitWidth
                implicitHeight: neverRow.implicitHeight
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -root.px(10)
                    radius: height / 2
                    color: Qt.rgba(1, 1, 1, 0.1)
                    visible: neverMouse.containsMouse
                }
                Row {
                    id: neverRow
                    spacing: root.px(14)
                    TvGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        action: "options"
                        filled: false
                        ink: neverMouse.containsMouse ? root.ink : root.soft
                        size: root.px(36)
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Don’t ask again for this controller · Settings › TV mode")
                        color: neverMouse.containsMouse ? root.ink : root.soft
                        font.family: Theme.fontFamily
                        font.pixelSize: root.px(24)
                    }
                }
                MouseArea {
                    id: neverMouse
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
