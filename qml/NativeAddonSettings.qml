// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: one of ARIS's own add-ons, set up here — the fields its manifest
// asks for (an address, a word, a choice, on or off, a file), kept as they
// are typed; what it may reach, said again; for one read from a folder, its
// folder read again and what its script wrote
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

NoteDialog {
    id: root
    eyebrow: qsTr("Add-on settings")
    title: pkg ? pkg.name : ""

    property string addonId: ""
    readonly property var pkg: NativeAddons.packages.find(p => p.id === addonId) || null
    // words its page filled in (a guide's address, say): kept only with Done
    property var fill: ({})
    property string fileError: ""
    function openFor(id, fill) {
        addonId = id
        root.fill = fill || ({})
        fileError = ""
        fields.fileError = ""
        open()
    }
    onClosed: fill = ({})

    Label {
        visible: !!root.pkg && root.pkg.description.length > 0
        Layout.fillWidth: true
        Layout.topMargin: -Theme.dp(6)
        wrapMode: Text.Wrap
        lineHeight: 1.2
        font.pixelSize: Theme.dp(14)
        color: Theme.inkSoft
        text: root.pkg ? root.pkg.description : ""
    }

    NativeAddonFields {
        id: fields
        Layout.fillWidth: true
        addonId: root.addonId
        sec: root.sec
        fill: root.fill
        onFileErrorChanged: root.fileError = fileError
    }

    // what it may reach
    Label {
        Layout.topMargin: Theme.dp(10)
        text: qsTr("What it can do")
        font.family: Theme.displayFamily
        font.pixelSize: Theme.dp(17)
        font.weight: Font.Bold
        color: Theme.ink
    }
    Repeater {
        model: root.pkg ? root.pkg.permissions : []
        delegate: Label {
            required property string modelData
            Layout.fillWidth: true
            text: "•  " + modelData
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(13.5)
            color: Theme.inkSoft
        }
    }
    Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(12.5)
        color: Theme.inkSoft
        text: qsTr("It runs inside Aris, closed off: it cannot open your files, run programs or reach anything else of your computer.")
    }

    // a developer's: its folder and what its script says
    ColumnLayout {
        visible: !!root.pkg && root.pkg.folder.length > 0
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(8)
        spacing: Theme.dp(6)
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(10)
            Label {
                Layout.fillWidth: true
                text: root.pkg ? root.pkg.folder : ""
                elide: Text.ElideMiddle
                font.pixelSize: Theme.dp(12.5)
                color: Theme.inkSoft
            }
            NoteChip {
                text: qsTr("Read Again")
                onClicked: NativeAddons.reload(root.addonId)
            }
        }
        SoftRect {
            Layout.fillWidth: true
            implicitHeight: Math.min(Theme.dp(180), logColumn.implicitHeight + Theme.dp(20))
            radius: Theme.dp(14)
            color: Theme.alpha(Theme.ink, 0.06)
            clip: true
            Flickable {
                anchors.fill: parent
                anchors.margins: Theme.dp(10)
                contentHeight: logColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: logColumn
                    width: parent.width
                    spacing: Theme.dp(3)
                    Repeater {
                        model: NativeAddons.logLines.filter(l => l.id === root.addonId).slice(-40)
                        delegate: Label {
                            required property var modelData
                            width: logColumn.width
                            text: Qt.formatTime(modelData.time, "HH:mm:ss") + "  " + modelData.line
                            wrapMode: Text.Wrap
                            font.family: "monospace"
                            font.pixelSize: Theme.dp(11.5)
                            color: modelData.error ? Theme.sections.video.deep : Theme.inkSoft
                        }
                    }
                    Label {
                        visible: NativeAddons.logLines.every(l => l.id !== root.addonId)
                        text: qsTr("What its script writes (aris.log, console) shows here.")
                        font.pixelSize: Theme.dp(12)
                        color: Theme.inkSoft
                    }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(12)
        Item { Layout.fillWidth: true }
        T.AbstractButton {
            id: done
            text: qsTr("Done")
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            implicitHeight: Theme.dp(38)
            implicitWidth: doneLabel.implicitWidth + Theme.dp(34)
            // (the field being typed in, and what the add-on filled in: kept first)
            onClicked: {
                root.forceActiveFocus()
                fields.keepAll()
                root.close()
            }
            background: SoftRect {
                radius: Theme.pill(height)
                color: done.hovered ? Qt.tint(Theme.ink, Theme.alpha(Theme.paper, 0.12)) : Theme.ink
                border.width: done.visualFocus ? Theme.dp(2) : 0
                border.color: root.sec.deep
            }
            contentItem: Label {
                id: doneLabel
                text: done.text
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.pixelSize: Theme.dp(14)
                font.weight: Font.Bold
                color: Theme.paper
            }
        }
    }
}
