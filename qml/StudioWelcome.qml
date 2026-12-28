// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Studio before any link: what a creator sets up (their add-on, Mux,
// Paddle), the link that brings Studio to this computer, pasted in, and an
// example studio to look around first.
import QtQuick
import QtQuick.Layouts
import VISIV.Core

GridLayout {
    id: root
    property bool wide: true
    readonly property var pal: Theme.sections.studio
    columns: wide ? 2 : 1
    columnSpacing: Theme.dp(28)
    rowSpacing: Theme.dp(22)

    // a step: its number on the stub, what it is, how to get it
    component Step: SoftRect {
        id: step
        property string n
        property string name
        property string line
        default property alias more: extra.data
        Layout.fillWidth: true
        implicitHeight: Math.max(Theme.dp(88), content.implicitHeight + Theme.dp(32))
        radius: Theme.dp(14)
        color: Theme.dark ? "#2A292F" : "#FFFFFF"
        SoftRect {
            id: stub
            width: Theme.dp(78)
            height: parent.height
            radius: Theme.dp(14)
            color: root.pal.candy
            Rectangle { x: parent.width - Theme.dp(14); width: Theme.dp(14); height: parent.height; color: parent.color }
            Label {
                anchors.centerIn: parent
                text: step.n
                font.family: Theme.cineFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(30)
                color: root.pal.onFill
            }
        }
        ColumnLayout {
            id: content
            x: stub.width + Theme.dp(20)
            width: parent.width - x - Theme.dp(20)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.dp(4)
            Label { text: step.name; font.pixelSize: Theme.dp(17); font.weight: Font.ExtraBold; color: Theme.ink }
            Label { Layout.fillWidth: true; text: step.line; wrapMode: Text.Wrap; font.pixelSize: Theme.dp(13.5); lineHeight: 1.2; color: Theme.inkSoft }
            ColumnLayout {
                id: extra
                visible: children.length > 0
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(8)
                spacing: Theme.dp(8)
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        spacing: Theme.dp(14)
        Label {
            Layout.fillWidth: true
            Layout.maximumWidth: Theme.dp(780)
            Layout.bottomMargin: Theme.dp(6)
            text: qsTr("Studio is for filmmakers who sell their films from their own add-on: a small service on their own Cloudflare account that sells through Paddle and streams from Mux. Aris shows the films and plays them; it takes nothing and receives nothing.")
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(15)
            lineHeight: 1.3
            color: Theme.inkSoft
        }
        Step {
            n: "1"
            name: qsTr("Your add-on")
            line: qsTr("The Aris Estrenos template, on your own Cloudflare account (the free plan is enough to start). Until you connect Paddle, its box office is a test checkout without money.")
        }
        Step {
            n: "2"
            name: qsTr("Video · Mux")
            line: qsTr("It stores and streams your films; every link is signed and expires. About $0.34 a month for a two-hour film, and $0.11 a full view.")
        }
        Step {
            n: "3"
            name: qsTr("Payments · Paddle")
            line: qsTr("It sells for you: the checkout, the VAT of every country, receipts, refunds, and your money every month. 5 % + $0.50 a sale.")
        }
        Step {
            n: "4"
            name: qsTr("This computer")
            line: qsTr("On your add-on’s admin page, “Link a device” makes a Studio link. Open it on this computer, or paste it here.")
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(10)
                StudioField {
                    id: linkField
                    Layout.fillWidth: true
                    label: qsTr("Studio link")
                    placeholder: "aris://studio/link?…"
                }
                PillButton {
                    Layout.alignment: Qt.AlignBottom
                    accent: true
                    enabled: linkField.text.trim().length > 0
                    opacity: enabled ? 1 : 0.5
                    text: qsTr("Link this computer")
                    onClicked: {
                        Studio.linkFrom(linkField.text)
                        linkField.text = ""
                    }
                }
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.preferredWidth: root.wide ? Theme.dp(440) : -1
        Layout.maximumWidth: root.wide ? Theme.dp(440) : Number.POSITIVE_INFINITY
        Layout.alignment: Qt.AlignTop
        spacing: Theme.dp(16)
        StudioCard {
            Layout.fillWidth: true
            ink: true
            title: qsTr("Look around first")
            Label {
                Layout.fillWidth: true
                text: qsTr("Studio with an example studio’s figures: what you will see of your films once your add-on sells them. Nothing in it is real.")
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(14)
                lineHeight: 1.2
                color: "#CFCCD6"
            }
            PillButton {
                text: qsTr("See an example")
                onClicked: Studio.startDemo()
                contentItem: Label {
                    text: qsTr("See an example")
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.pixelSize: Theme.dp(14)
                    font.weight: Font.Bold
                    color: "#14304F"
                }
                background: SoftRect { radius: Theme.pill(height); color: "#A9C8F0" }
            }
        }
        StudioCard {
            Layout.fillWidth: true
            title: qsTr("Who does what")
            Repeater {
                model: [{ w: qsTr("You"), t: qsTr("The rights to your films, their prices, your terms of sale"), c: Theme.sections.home.deep },
                        { w: "Paddle", t: qsTr("The checkout, VAT, receipts, refunds and your payouts"), c: Theme.sections.music.deep },
                        { w: "Mux", t: qsTr("Storing and streaming your films"), c: Theme.sections.video.deep },
                        { w: "Aris", t: qsTr("Shows your films and plays them. Takes nothing, receives nothing."), c: root.pal.deep }]
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Theme.dp(12)
                    Label {
                        Layout.preferredWidth: Theme.dp(74)
                        Layout.alignment: Qt.AlignTop
                        text: modelData.w.toUpperCase()
                        font.family: Theme.cineFamily
                        font.weight: Font.DemiBold
                        font.pixelSize: Theme.dp(12)
                        font.letterSpacing: Theme.dp(1.5)
                        color: modelData.c
                    }
                    Label { Layout.fillWidth: true; text: modelData.t; wrapMode: Text.Wrap; font.pixelSize: Theme.dp(14); color: Theme.ink }
                }
            }
        }
        PillButton {
            text: qsTr("Hide Studio")
            onClicked: Studio.shown = false
        }
    }
}
