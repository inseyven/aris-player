// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: adding an add-on, all of it in a note: its address pasted, its file
// (.arise) chosen or let go here, the ones ready to use; and, before one that
// runs inside Aris is added, what it may do
import QtQuick
import QtQuick.Layouts
import VISIV.Core

AddonPaper {
    id: root
    property var market              // AddonsPage
    readonly property var asked: market.pendingNative
    width: Math.min(Theme.dp(560), (parent ? parent.width : 600) - Theme.dp(40))
    onClosed: { market.callOff(); address.text = "" }
    onOpened: if (!asked) address.forceActiveFocus()

    Label {
        Layout.fillWidth: true
        Layout.rightMargin: Theme.dp(40)
        text: root.asked ? qsTr("Add “%1”?").arg(root.asked.name) : qsTr("Add an add-on")
        font.family: Theme.displayFamily
        font.pixelSize: Theme.dp(26)
        font.weight: Font.Bold
        color: Theme.ink
        elide: Text.ElideRight
        Accessible.role: Accessible.Heading
    }

    // ---- what one may do, before it is added ----
    ColumnLayout {
        visible: !!root.asked
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(14)
        spacing: Theme.dp(9)
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(14)
            AddonTile { size: Theme.dp(54); addon: root.asked }
            Label {
                Layout.fillWidth: true
                text: root.asked ? root.asked.description || "" : ""
                wrapMode: Text.Wrap
                maximumLineCount: 4
                elide: Text.ElideRight
                font.pixelSize: Theme.dp(14)
                color: Theme.ink
            }
        }
        Label {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(6)
            text: qsTr("It runs inside Aris, closed off from your files and programs. It can only:")
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(13.5)
            color: Theme.inkSoft
        }
        Repeater {
            model: root.asked ? root.asked.permissions || [] : []
            delegate: Label {
                required property string modelData
                Layout.fillWidth: true
                text: "•  " + modelData
                font.pixelSize: Theme.dp(13.5)
                font.weight: Font.DemiBold
                color: Theme.ink
                wrapMode: Text.Wrap
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(8)
            spacing: Theme.dp(8)
            Item { Layout.fillWidth: true }
            PillButton { onPaper: true; text: qsTr("Cancel"); onClicked: root.market.callOff() }
            PillButton { onPaper: true;
                accent: true
                text: qsTr("Add It")
                enabled: !Addons.installing
                onClicked: root.market.addNative(root.asked)
            }
        }
    }

    // ---- the ways in ----
    ColumnLayout {
        visible: !root.asked
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(16)
        spacing: Theme.dp(12)
        SoftRect {
            Layout.fillWidth: true
            implicitHeight: Theme.dp(50)
            radius: Theme.dp(16)
            color: Theme.alpha(Theme.ink, Theme.fileOver ? 0.13 : 0.06)
            border.width: address.activeFocus || Theme.fileOver ? Theme.dp(2) : 0
            border.color: Theme.alpha(Theme.ink, 0.45)
            TextInput {
                id: address
                anchors.fill: parent
                anchors.leftMargin: Theme.dp(18)
                anchors.rightMargin: go.visible ? go.width + Theme.dp(18) : Theme.dp(18)
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                font.family: Theme.fontFamily
                font.pixelSize: Theme.dp(15)
                color: Theme.ink
                selectByMouse: true
                Accessible.role: Accessible.EditableText
                Accessible.name: qsTr("An add-on's address")
                onAccepted: root.market.add(text)
                Label {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: address.text.length === 0
                    text: Theme.fileOver ? qsTr("Let it go: it is read here") : qsTr("Paste its address, or drop its .arise file here")
                    color: Theme.inkSoft
                    font.pixelSize: Theme.dp(15)
                    elide: Text.ElideRight
                }
            }
            PillButton { onPaper: true;
                id: go
                visible: address.text.trim().length > 0
                anchors.right: parent.right
                anchors.rightMargin: Theme.dp(7)
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: Theme.dp(36)
                accent: true
                enabled: !Addons.installing
                text: qsTr("Add")
                onClicked: root.market.add(address.text)
            }
        }
        Label {
            visible: root.market.message.length > 0
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: root.market.message
            font.pixelSize: Theme.dp(13.5)
            font.weight: root.market.failed ? Font.DemiBold : Font.Normal
            color: root.market.failed ? Theme.sections.video.deep : Theme.inkSoft
        }
        PillButton { onPaper: true;
            visible: root.market.configureUrl.length > 0
            text: qsTr("Open its setup page")
            onClicked: Qt.openUrlExternally(root.market.configureUrl)
        }
        // the one copied
        SoftRect {
            visible: root.market.clipAddress.length > 0 && address.text.length === 0
            Layout.fillWidth: true
            implicitHeight: Theme.dp(58)
            radius: Theme.dp(16)
            color: Theme.alpha(Theme.sections.read.fill, Theme.dark ? 0.2 : 0.55)
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Theme.dp(18)
                anchors.rightMargin: Theme.dp(11)
                spacing: Theme.dp(12)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Label { text: qsTr("You have copied one"); font.pixelSize: Theme.dp(14.5); font.weight: Font.Bold; color: Theme.ink }
                    // (its site alone: the rest of an address may hold keys)
                    Label {
                        Layout.fillWidth: true
                        text: root.market.clipAddress.replace(/^[a-z][a-z0-9+.-]*:\/\//i, "").replace(/[\/?].*$/, "")
                        font.pixelSize: Theme.dp(13)
                        color: Theme.inkSoft
                        elide: Text.ElideRight
                    }
                }
                PillButton { onPaper: true; accent: true; text: qsTr("Add"); enabled: !Addons.installing; onClicked: root.market.add(root.market.clipAddress) }
            }
        }
        Label {
            Layout.topMargin: Theme.dp(4)
            text: qsTr("Ready to use")
            font.pixelSize: Theme.dp(15)
            font.weight: Font.Bold
            color: Theme.ink
        }
        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(list.implicitHeight, Theme.dp(262), Math.max(Theme.dp(120), root.room - Theme.dp(290)))
            contentHeight: list.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Column {
                id: list
                width: flick.width
                spacing: Theme.dp(12)
                Repeater {
                    model: root.market.offered
                    delegate: AddonOffer {
                        required property var modelData
                        width: list.width
                        offer: modelData
                        market: root.market
                    }
                }
            }
        }
        Flow {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(6)
            spacing: Theme.dp(8)
            PillButton { onPaper: true; text: qsTr(".arise file…"); onClicked: root.market.fromFile("") }
            PillButton { onPaper: true; text: qsTr("From a folder…"); onClicked: root.market.fromFolder() }
            PillButton { onPaper: true; text: qsTr("A list of mine…"); onClicked: root.market.importList() }
        }
    }
}
