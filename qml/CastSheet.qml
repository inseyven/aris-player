// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Play on a TV: the TVs and Chromecasts of the network, and once one plays
// what was playing here, its controls (and the way back here)
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root
    onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))

    anchors.centerIn: parent
    // (whole pixels; the popup places its content by its padding: content
    // anchored to it, its height following the content, went round and round
    // on Windows at 125 %, 150 %: wrapped text, a new height, wrapped again)
    width: Math.round(Math.min(Theme.dp(460), (parent ? parent.width : 500) - Theme.dp(32)))
    padding: Theme.dp(28)
    implicitHeight: Math.ceil(implicitContentHeight + topPadding + bottomPadding)
    modal: true
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
    onAboutToShow: if (Cast.device === "") Cast.discover()

    readonly property bool casting: Cast.device !== ""
    property bool addingHost: false
    property string hostNote: ""
    onClosed: { addingHost = false; hostNote = "" }
    Connections {
        target: Cast
        function onHostChecked(host, answered, text) { root.hostNote = text }
    }

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 180; easing.type: Easing.OutQuad }
        NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.05 }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 130; easing.type: Easing.InQuad }
    }
    T.Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.4) }

    background: Item {
        PaperNote {
            anchors.fill: parent
            cornerRadius: Theme.dp(26)
            printColor: Theme.sections.video.deep
        }
        // a strip of tape in its section's color
        Rectangle {
            visible: !Theme.sober
            x: parent.width / 2 - width / 2
            y: -Theme.dp(12)
            width: Theme.dp(84)
            height: Theme.dp(24)
            radius: Theme.dp(3)
            rotation: -2
            antialiasing: true
            color: Theme.alpha(Theme.sections.video.fill, 0.92)
        }
    }

    function stateText() {
        switch (Cast.state) {
        case "connecting": return qsTr("Connecting…")
        case "loading": return qsTr("Starting…")
        case "buffering": return qsTr("Loading…")
        case "playing": return qsTr("Playing")
        case "paused": return qsTr("Paused")
        case "ended": return qsTr("Finished")
        case "error": return Cast.error
        }
        return ""
    }

    contentItem: ColumnLayout {
        id: content
        spacing: Theme.dp(14)

        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                text: root.casting ? qsTr("Playing on a TV") : qsTr("Play on a TV")
                font.family: Theme.displayFamily
                font.pixelSize: Theme.fontTitle2 + Theme.dp(2)
                font.weight: Font.Bold
                font.letterSpacing: -0.02 * Theme.fontTitle2
            }
            ToolButton {
                radius: size / 2
                iconText: Icons.close
                description: qsTr("Close")
                onClicked: root.close()
            }
        }

        // ---- the devices ----
        ColumnLayout {
            visible: !root.casting
            Layout.fillWidth: true
            spacing: Theme.dp(4)
            Repeater {
                model: Cast.devices
                delegate: T.AbstractButton {
                    id: dev
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: Theme.dp(58)
                    hoverEnabled: true
                    enabled: Cast.canCast
                    opacity: enabled ? 1 : 0.5
                    Accessible.name: modelData.name
                    onClicked: Cast.castTo(modelData.id)
                    background: SoftRect {
                        radius: Theme.dp(14)
                        color: dev.hovered ? Theme.hover : Theme.field
                    }
                    contentItem: RowLayout {
                        spacing: Theme.dp(12)
                        Rectangle {
                            Layout.leftMargin: Theme.dp(12)
                            implicitWidth: Theme.dp(36)
                            implicitHeight: Theme.dp(36)
                            radius: width / 2
                            color: Theme.alpha(Theme.accent, 0.16)
                            IconLabel {
                                anchors.centerIn: parent
                                text: dev.modelData.kind === "chromecast" ? Icons.renderer : Icons.tv
                                font.pixelSize: Theme.dp(17)
                                color: Theme.accent
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(1)
                            Label { Layout.fillWidth: true; text: dev.modelData.name; font.weight: Font.DemiBold; elide: Text.ElideRight }
                            Label {
                                Layout.fillWidth: true
                                text: [dev.modelData.kind === "chromecast" ? "Chromecast" : "DLNA", dev.modelData.model].filter(x => x).join(" · ")
                                color: Theme.inkSoft
                                font.pixelSize: Theme.dp(12)
                                elide: Text.ElideRight
                            }
                        }
                        IconLabel {
                            Layout.rightMargin: Theme.dp(14)
                            text: Icons.play_filled
                            font.pixelSize: Theme.dp(14)
                            color: Theme.inkSoft
                            visible: dev.hovered
                        }
                    }
                }
            }
            RowLayout {
                visible: Cast.searching
                Layout.topMargin: Theme.dp(6)
                spacing: Theme.dp(10)
                LoadingDots { running: Cast.searching; color: Theme.accent }
                Label { text: qsTr("Looking for TVs on your network…"); color: Theme.inkSoft }
            }
            Label {
                visible: !Cast.searching && Cast.devices.length === 0
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Theme.inkSoft
                text: qsTr("No TVs found. The TV and this computer have to be on the same network, with the TV on (and, on some TVs, its DLNA or screen sharing turned on).")
            }
            Label {
                visible: !Cast.canCast
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(4)
                wrapMode: Text.Wrap
                color: Theme.inkSoft
                text: qsTr("Play a video first: what plays is sent to the TV.")
            }
            PillButton {
                visible: !Cast.searching
                Layout.topMargin: Theme.dp(6)
                iconText: Icons.ic_fluent_arrow_sync_24_regular
                text: qsTr("Search Again")
                onClicked: Cast.discover()
            }
            // a TV that does not answer a search: by its address (the TV's
            // network settings show it)
            Label {
                visible: !root.addingHost
                Layout.topMargin: Theme.dp(2)
                text: qsTr("TV not showing? Add it by its IP address")
                color: Theme.accent
                font.pixelSize: Theme.dp(12.5)
                font.underline: hostLink.containsMouse
                MouseArea {
                    id: hostLink
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { root.addingHost = true; hostInput.forceActiveFocus() }
                }
            }
            RowLayout {
                visible: root.addingHost
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(2)
                spacing: Theme.dp(8)
                SoftRect {
                    Layout.fillWidth: true
                    implicitHeight: Theme.dp(36)
                    radius: Theme.dp(11)
                    color: Theme.field
                    TextInput {
                        id: hostInput
                        anchors.fill: parent
                        anchors.leftMargin: Theme.dp(12)
                        anchors.rightMargin: Theme.dp(12)
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.dp(14)
                        color: Theme.ink
                        selectByMouse: true
                        inputMethodHints: Qt.ImhPreferNumbers
                        Accessible.role: Accessible.EditableText
                        Accessible.name: qsTr("The TV's IP address")
                        onAccepted: addHostButton.clicked()
                        Label {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            visible: hostInput.text.length === 0
                            text: qsTr("The TV's IP, like 192.168.1.20")
                            color: Theme.inkSoft
                            font.pixelSize: Theme.dp(14)
                        }
                    }
                }
                PillButton {
                    id: addHostButton
                    text: qsTr("Add")
                    enabled: hostInput.text.trim().length > 0
                    onClicked: { root.hostNote = qsTr("Asking %1…").arg(hostInput.text.trim()); Cast.addHost(hostInput.text) }
                }
            }
            Label {
                visible: root.hostNote.length > 0
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(12)
                color: Theme.inkSoft
                text: root.hostNote
            }
            // the ones added, to take away
            Repeater {
                model: Cast.hosts
                delegate: RowLayout {
                    required property string modelData
                    Layout.fillWidth: true
                    spacing: Theme.dp(8)
                    Label { Layout.fillWidth: true; text: qsTr("Also asked: %1").arg(modelData); color: Theme.inkSoft; font.pixelSize: Theme.dp(12) }
                    Label {
                        text: qsTr("Remove")
                        color: Theme.accent
                        font.pixelSize: Theme.dp(12)
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Cast.removeHost(modelData) }
                    }
                }
            }
        }

        // ---- playing there ----
        ColumnLayout {
            visible: root.casting
            Layout.fillWidth: true
            spacing: Theme.dp(12)
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(14)
                SoftRect {
                    implicitWidth: Theme.dp(52)
                    implicitHeight: Theme.dp(52)
                    radius: Theme.dp(14)
                    color: Theme.alpha(Theme.accent, 0.16)
                    IconLabel {
                        anchors.centerIn: parent
                        text: Cast.deviceKind === "chromecast" ? Icons.renderer : Icons.tv
                        font.pixelSize: Theme.dp(24)
                        color: Theme.accent
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(2)
                    Label { Layout.fillWidth: true; text: Cast.deviceName; font.weight: Font.DemiBold; elide: Text.ElideRight }
                    Label { Layout.fillWidth: true; text: Cast.title; color: Theme.inkSoft; elide: Text.ElideRight }
                    Label {
                        Layout.fillWidth: true
                        text: root.stateText()
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(12)
                        color: Cast.state === "error" ? "#E5484D" : Theme.accent
                    }
                }
            }
            // where it is
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(4)
                Slider {
                    id: castSlider
                    Layout.fillWidth: true
                    implicitHeight: Theme.dp(20)
                    duration: Cast.duration
                    value: Cast.duration > 0 ? Cast.time / Cast.duration : 0
                    enabled: Cast.duration > 0
                    onReleased: (v) => Cast.seek(v * Cast.duration)
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: Theme.formatTime(castSlider.visualValue * Cast.duration); color: Theme.inkSoft; font.pixelSize: Theme.dp(11.5) }
                    Item { Layout.fillWidth: true }
                    Label { text: Cast.duration > 0 ? Theme.formatTime(Cast.duration) : ""; color: Theme.inkSoft; font.pixelSize: Theme.dp(11.5) }
                }
            }
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: Theme.dp(14)
                ToolButton {
                    radius: size / 2
                    size: Theme.dp(44)
                    iconText: Icons.skip_back
                    iconSize: Theme.dp(22)
                    description: qsTr("Back 10 seconds")
                    onClicked: Cast.seekRelative(-10)
                }
                ToolButton {
                    radius: size / 2
                    size: Theme.dp(56)
                    baseColor: Theme.field
                    iconText: Cast.state === "paused" ? Icons.play_filled : Icons.pause_filled
                    iconSize: Theme.dp(24)
                    description: Cast.state === "paused" ? qsTr("Play") : qsTr("Pause")
                    onClicked: Cast.togglePause()
                }
                ToolButton {
                    radius: size / 2
                    size: Theme.dp(44)
                    iconText: Icons.skip_for
                    iconSize: Theme.dp(22)
                    description: qsTr("Forward 10 seconds")
                    onClicked: Cast.seekRelative(10)
                }
            }
            PillButton {
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("Play Here Instead")
                onClicked: { Cast.stop(); root.close() }
            }
        }

        Label {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(4)
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(11)
            color: Theme.inkSoft
            text: qsTr("The TV plays the video as it is: one in a format it does not know may not play there. Files and torrents are sent from this computer while it plays.")
        }
    }
}
