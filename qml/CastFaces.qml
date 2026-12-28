// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a film's cast as faces (their photo from the web, or their initials
// on a color of their own), their part under the name. Each opens the
// person: all of theirs, in the library and in the add-ons. Lingered on, a
// note says how much there is of theirs, with a way to all of it or to only
// your files.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flow {
    id: root
    // [{name, role, picture}]
    property var people: []
    // (the name; "<name>|local": only what is in the library)
    signal person(string name)
    spacing: Theme.dp(10)

    // a color of their own, from their name
    readonly property var tints: ["video", "music", "lists", "explore", "home", "discover", "read", "calendar"]
    function tintOf(name) {
        let h = 0
        for (let i = 0; i < name.length; ++i)
            h = (h * 31 + name.charCodeAt(i)) % 997
        return Theme.section(tints[h % tints.length])
    }
    function initials(name) {
        const w = String(name || "").trim().split(/\s+/)
        return ((w[0] || "").charAt(0) + (w.length > 1 ? w[w.length - 1].charAt(0) : "")).toUpperCase()
    }

    Repeater {
        model: root.people.slice(0, 12)
        delegate: T.AbstractButton {
            id: face
            required property var modelData
            readonly property var tint: root.tintOf(modelData.name || "")
            width: Theme.dp(112)
            implicitHeight: column.implicitHeight + Theme.dp(8)
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: modelData.name + (modelData.role ? ", " + modelData.role : "")
            onClicked: root.person(modelData.name)
            // the note: after a moment over the face; it stays while the
            // pointer is on it
            property bool noteOpen: false
            readonly property var count: noteOpen ? Details.personCount(modelData.name) : ({})
            z: noteOpen ? 10 : 0
            Timer { id: openLater; interval: 420; onTriggered: face.noteOpen = true }
            Timer { id: closeLater; interval: 240; onTriggered: if (!face.hovered && !noteHover.hovered) face.noteOpen = false }
            onHoveredChanged: {
                if (hovered) {
                    closeLater.stop()
                    openLater.restart()
                } else {
                    openLater.stop()
                    closeLater.restart()
                }
            }
            Column {
                id: column
                width: parent.width
                spacing: Theme.dp(8)
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Theme.dp(84)
                    height: width
                    // (hovered: a ring, and it comes up a little)
                    SoftRect {
                        anchors.centerIn: parent
                        width: parent.width + Theme.dp(8)
                        height: width
                        radius: Theme.dp(27)
                        color: "transparent"
                        border.width: Theme.dp(3)
                        border.color: Theme.ink
                        opacity: face.hovered || face.visualFocus ? 0.9 : 0
                        Behavior on opacity { NumberAnimation { duration: 140 } }
                    }
                    SoftRect {
                        anchors.fill: parent
                        radius: Theme.dp(24)
                        color: face.tint.fill
                        Label {
                            anchors.centerIn: parent
                            visible: photo.status !== Image.Ready
                            text: root.initials(face.modelData.name)
                            font.family: Theme.cineFamily
                            font.pixelSize: Theme.dp(28)
                            font.weight: Font.Bold
                            color: face.tint.onFill
                        }
                    }
                    RoundedImage {
                        id: photo
                        anchors.fill: parent
                        radius: Theme.dp(24)
                        source: face.modelData.picture || ""
                        fillMode: Image.PreserveAspectCrop
                        decodeSize: Qt.size(200, 200)
                        visible: status === Image.Ready
                    }
                    transform: Translate { y: face.hovered ? -Theme.dp(3) : 0; Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } } }
                }
                Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: face.modelData.name
                    font.pixelSize: Theme.dp(13.5)
                    font.weight: Font.Bold
                    font.underline: face.hovered
                    color: Theme.ink
                    elide: Text.ElideRight
                }
                Label {
                    width: parent.width
                    visible: text.length > 0
                    horizontalAlignment: Text.AlignHCenter
                    text: face.modelData.role || ""
                    font.pixelSize: Theme.dp(12)
                    color: Theme.inkSoft
                    elide: Text.ElideRight
                }
            }
            Item {
                id: note
                visible: opacity > 0.01
                opacity: face.noteOpen ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 140 } }
                // (under the face, kept within the row)
                x: Math.round(Math.max(-face.x, Math.min((face.width - width) / 2, root.width - face.x - width)))
                y: Theme.dp(84) + Theme.dp(34)
                width: Theme.dp(300)
                height: noteBody.implicitHeight + Theme.dp(34)
                HoverHandler { id: noteHover; onHoveredChanged: if (!hovered) closeLater.restart() }
                // (its point, to the face)
                Rectangle {
                    x: face.width / 2 - note.x - width / 2
                    y: -Theme.dp(6)
                    width: Theme.dp(14)
                    height: width
                    rotation: 45
                    color: Theme.notePaper
                }
                SoftRect {
                    anchors.fill: parent
                    radius: Theme.dp(18)
                    color: Theme.notePaper
                    rotation: Theme.tilt(-1)
                    antialiasing: true
                    Rectangle {
                        x: parent.width / 2 - Theme.dp(24)
                        y: -Theme.dp(8)
                        width: Theme.dp(52)
                        height: Theme.dp(16)
                        radius: Theme.dp(3)
                        rotation: 2
                        antialiasing: true
                        color: Theme.alpha(face.tint.fill, 0.9)
                    }
                    ColumnLayout {
                        id: noteBody
                        x: Theme.dp(16)
                        y: Theme.dp(16)
                        width: parent.width - Theme.dp(32)
                        spacing: Theme.dp(8)
                        Label {
                            Layout.fillWidth: true
                            text: (face.modelData.name + (face.modelData.role ? " · " + face.modelData.role : "")).toUpperCase()
                            font.family: Theme.cineFamily
                            font.pixelSize: Theme.dp(11.5)
                            font.weight: Font.DemiBold
                            font.letterSpacing: Theme.dp(1.2)
                            color: face.tint.deep
                            elide: Text.ElideRight
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.dp(16)
                            visible: (face.count.local || 0) + (face.count.online || 0) > 0
                            Repeater {
                                model: [{ n: face.count.local || 0, t: qsTr("in your library") }, { n: face.count.online || 0, t: qsTr("in your add-ons") }].filter(c => c.n > 0)
                                delegate: ColumnLayout {
                                    required property var modelData
                                    spacing: 0
                                    Label {
                                        text: modelData.n
                                        font.family: Theme.cineFamily
                                        font.pixelSize: Theme.dp(30)
                                        font.weight: Font.Bold
                                        color: Theme.ink
                                    }
                                    Label {
                                        text: modelData.t
                                        font.pixelSize: Theme.dp(12)
                                        color: Theme.inkSoft
                                    }
                                }
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: (face.count.local || 0) + (face.count.online || 0) === 0
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.dp(13)
                            color: Theme.inkSoft
                            text: qsTr("Nothing else of theirs yet in your library or your add-ons.")
                        }
                        Flow {
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.dp(4)
                            spacing: Theme.dp(8)
                            PillButton {
                                accent: true
                                text: qsTr("See All of Theirs")
                                onClicked: { face.noteOpen = false; root.person(face.modelData.name) }
                            }
                            PillButton {
                                visible: (face.count.local || 0) > 0
                                text: qsTr("Only Your Files")
                                onClicked: { face.noteOpen = false; root.person(face.modelData.name + "|local") }
                            }
                        }
                    }
                }
            }
        }
    }
}
