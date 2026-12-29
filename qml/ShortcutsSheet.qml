// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// every keyboard shortcut, grouped (? or F1, and from the More menu)
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root
    onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))

    parent: T.Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(Theme.dp(920), (parent ? parent.width : 900) - Theme.dp(48))
    height: Math.min(Theme.dp(640), (parent ? parent.height : 700) - Theme.dp(48))
    padding: 0
    modal: true
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside

    // [title, [[keys…], what]…]; keys joined by "/" are alternatives
    readonly property var groups: [
        { title: qsTr("Playback"), rows: [
            [["Space", "/", "K"], qsTr("Play or pause")],
            [["N"], qsTr("Next")],
            [["P"], qsTr("Previous")],
            [["]", "/", "["], qsTr("Faster, slower")],
            [["Backspace"], qsTr("Normal speed")],
            [["L"], qsTr("A-B loop")],
            [["B"], qsTr("Listen only (picture off)")],
        ] },
        { title: qsTr("Moving Around"), rows: [
            [["←", "/", "→"], qsTr("Back, forward 10 seconds")],
            [["Shift", "+", "←", "/", "→"], qsTr("Back, forward 1 min")],
            [["0", "…", "9"], qsTr("Start, 10 % … 90 %")],
            [["PgUp", "/", "PgDn"], qsTr("Previous, next chapter")],
            [[",", "/", "."], qsTr("Frame back, forward")],
            [["Ctrl", "+", "T"], qsTr("Jump to a time")],
        ] },
        { title: qsTr("Sound and Subtitles"), rows: [
            [["↑", "/", "↓"], qsTr("Volume")],
            [["M"], qsTr("Mute")],
            [["D"], qsTr("Night mode")],
            [["V"], qsTr("Show or hide subtitles")],
            [["G", "/", "H"], qsTr("Subtitle delay")],
            [["J", "/", "Shift", "+", "J"], qsTr("Audio delay")],
        ] },
        { title: qsTr("Picture"), rows: [
            [["F"], qsTr("Full screen")],
            [["A"], qsTr("Aspect ratio")],
            [["Z"], qsTr("Fill or fit the window")],
            [["C"], qsTr("Crop black bars")],
            [["R"], qsTr("Rotate")],
            [["S"], qsTr("Screenshot")],
            [["Shift", "+", "S"], qsTr("Screenshot, no subtitles")],
            [["Ctrl", "+", "Shift", "+", "P"], qsTr("Picture in picture")],
        ] },
        { title: qsTr("Everywhere"), rows: [
            [["Ctrl", "+", "K"], qsTr("Search everything")],
            [["Ctrl", "+", "O"], qsTr("Open files")],
            [["Ctrl", "+", "U"], qsTr("Open a link")],
            [["Ctrl", "+", "Shift", "+", "O"], qsTr("Play a folder")],
            [["Ctrl", "+", "I"], qsTr("Media information")],
            [["Ctrl", "+", "Shift", "+", "I"], qsTr("Get Info")],
            [["Ctrl", "+", ","], qsTr("Settings")],
            [["?"], qsTr("This list")],
            [["Esc"], qsTr("Back, leave full screen")],
        ] },
    ]

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200; easing.type: Easing.OutQuad }
        NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 320; easing.type: Easing.OutBack; easing.overshoot: 1.05 }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 140; easing.type: Easing.InQuad }
        NumberAnimation { property: "scale"; from: 1; to: 0.98; duration: 140; easing.type: Easing.InQuad }
    }
    T.Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.45) }

    background: Item {
        PaperNote {
            anchors.fill: parent
            cornerRadius: Theme.dp(30)
            printColor: Theme.sections.settings.deep
        }
        // a strip of tape in its section's color
        Rectangle {
            x: parent.width / 2 - width / 2
            y: -Theme.dp(12)
            width: Theme.dp(84)
            height: Theme.dp(24)
            radius: Theme.dp(3)
            rotation: -2
            antialiasing: true
            color: Theme.alpha(Theme.sections.settings.fill, 0.92)
        }
    }

    component Keycap: SoftRect {
        property alias text: capLabel.text
        readonly property bool joiner: text === "+" || text === "…" || text === "/"
        implicitWidth: joiner ? capLabel.implicitWidth : Math.max(Theme.dp(26), capLabel.implicitWidth + Theme.dp(14))
        implicitHeight: Theme.dp(26)
        radius: Theme.dp(7)
        color: joiner ? "transparent" : Theme.field
        border.width: joiner ? 0 : 1
        border.color: Theme.edge
        // a key's lower edge, like a key
        Rectangle {
            visible: !parent.joiner
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
            height: Theme.dp(2)
            radius: Theme.dp(1)
            color: Theme.alpha(Theme.text, 0.08)
        }
        Label {
            id: capLabel
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -Theme.dp(0.5)
            font.pixelSize: Theme.dp(12)
            font.weight: Font.DemiBold
            color: parent.joiner ? Theme.inkSoft : Theme.text
        }
    }

    contentItem: Item {
        Label {
            id: heading
            x: Theme.dp(40)
            y: Theme.dp(32)
            text: qsTr("Keyboard Shortcuts")
            font.family: Theme.displayFamily
            font.pixelSize: Theme.fontTitle2 + Theme.dp(2)
            font.weight: Font.Bold
            font.letterSpacing: -0.02 * Theme.fontTitle2
        }
        ToolButton {
            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(24)
            anchors.verticalCenter: heading.verticalCenter
            radius: size / 2
            iconText: Icons.close
            description: qsTr("Close")
            onClicked: root.close()
        }

        Flickable {
            id: flick
            anchors { left: parent.left; right: parent.right; top: heading.bottom; bottom: parent.bottom }
            anchors.topMargin: Theme.dp(20)
            anchors.leftMargin: Theme.dp(40)
            anchors.rightMargin: Theme.dp(28)
            clip: true
            contentHeight: columns.implicitHeight + Theme.dp(32)
            boundsBehavior: Flickable.StopAtBounds

            // as many columns as fit (one on a narrow window)
            readonly property int cols: Math.max(1, Math.min(3, Math.floor((width + Theme.dp(32)) / Theme.dp(270))))
            readonly property real colWidth: (width - Theme.dp(12) - (cols - 1) * Theme.dp(32)) / cols

            Row {
                id: columns
                spacing: Theme.dp(32)
                Repeater {
                    // the groups dealt to the columns in turn, by height
                    model: flick.cols
                    delegate: Column {
                        id: col
                        required property int index
                        width: flick.colWidth
                        spacing: Theme.dp(26)
                        Repeater {
                            model: {
                                const n = flick.cols, out = []
                                const load = new Array(n).fill(0)
                                const owner = root.groups.map(g => {
                                    let best = 0
                                    for (let i = 1; i < n; ++i)
                                        if (load[i] < load[best]) best = i
                                    load[best] += g.rows.length + 2
                                    return best
                                })
                                root.groups.forEach((g, i) => { if (owner[i] === col.index) out.push(g) })
                                return out
                            }
                            delegate: Column {
                                required property var modelData
                                width: col.width
                                spacing: Theme.dp(6)
                                Label {
                                    text: modelData.title.toUpperCase()
                                    font.pixelSize: Theme.dp(11)
                                    font.weight: Font.Bold
                                    font.letterSpacing: Theme.dp(0.6)
                                    color: Theme.inkSoft
                                    bottomPadding: Theme.dp(4)
                                }
                                Repeater {
                                    model: modelData.rows
                                    delegate: RowLayout {
                                        required property var modelData
                                        width: col.width
                                        spacing: Theme.dp(12)
                                        Label {
                                            Layout.fillWidth: true
                                            text: modelData[1]
                                            elide: Text.ElideRight
                                        }
                                        Row {
                                            spacing: Theme.dp(4)
                                            Repeater {
                                                // (a Mac: ⇧⌘O, no pluses)
                                                model: !Platform.mac ? modelData[0]
                                                       : modelData[0].filter(k => k !== "+").map(k => k === "Ctrl" ? "⌘" : k === "Shift" ? "⇧" : k)
                                                delegate: Keycap {
                                                    required property string modelData
                                                    text: modelData
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
