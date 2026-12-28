// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Studio: the creator's add-on and its parts — the add-on, its payment
// platform, its video host, the devices linked to it — who does what, and
// what it costs them. Everything of theirs stays with them.
import QtQuick
import QtQuick.Layouts
import VISIV.Core

Flickable {
    id: root
    signal navigateTo(string page)
    property real bottomInset: 0
    readonly property var pal: Theme.sections.studio

    property var data: null
    property var devices: []
    property string error: ""
    property int request: -1
    property int devicesRequest: -1
    readonly property bool active: Studio.linked || Studio.demo
    function load() {
        error = ""
        if (!active) {
            data = null
            request = devicesRequest = -1
            return
        }
        request = Studio.get("/studio/overview?days=30")
        devicesRequest = Studio.get("/studio/devices")
    }
    Component.onCompleted: load()
    onVisibleChanged: if (visible) load()
    Connections {
        target: Studio
        function onAnswered(r, d, e) {
            if (r === root.request) {
                root.error = e
                if (!e) root.data = d
            } else if (r === root.devicesRequest) {
                if (!e) root.devices = d.devices || []
            }
        }
        function onLinkedChanged() { root.load() }
    }
    function toTop() { contentY = 0 }

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + Theme.dp(80) + bottomInset
    flickDeceleration: Theme.dp(2400)
    maximumFlickVelocity: Theme.dp(5200)
    readonly property bool wide: width >= Theme.dp(1100)
    readonly property var parts: data ? data.parts : null

    // a step: its number on the stub, what it is, where, how it is
    component Step: SoftRect {
        id: step
        property string n
        property string name
        property string line
        property string detail
        property string state
        property bool ok: true
        Layout.fillWidth: true
        implicitHeight: Theme.dp(88)
        radius: Theme.dp(14)
        color: Theme.dark ? "#2A292F" : "#FFFFFF"
        SoftRect {
            id: stub
            width: Theme.dp(78)
            height: parent.height
            radius: Theme.dp(14)
            color: step.ok ? (Theme.dark ? "#B8DFCF" : "#BFE6D6") : Theme.sections.home.candy
            Rectangle { x: parent.width - Theme.dp(14); width: Theme.dp(14); height: parent.height; color: parent.color }
            Label {
                anchors.centerIn: parent
                text: step.n
                font.family: Theme.cineFamily
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(30)
                color: step.ok ? "#184C3A" : "#3D2606"
            }
        }
        RowLayout {
            x: stub.width + Theme.dp(20)
            width: parent.width - x - Theme.dp(20)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.dp(16)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Label { text: step.name; font.pixelSize: Theme.dp(17); font.weight: Font.ExtraBold; color: Theme.ink }
                Label { Layout.fillWidth: true; text: step.line; wrapMode: Text.Wrap; font.pixelSize: Theme.dp(13); color: Theme.inkSoft }
            }
            Label { visible: text.length > 0; text: step.detail; font.pixelSize: Theme.dp(13); color: Theme.inkSoft }
            SoftRect {
                implicitWidth: stateLabel.implicitWidth + Theme.dp(20)
                implicitHeight: Theme.dp(26)
                radius: Theme.dp(13)
                color: step.ok ? (Theme.dark ? "#1E2A22" : "#E2F1EA") : (Theme.dark ? "#3D2E14" : "#FBEFD8")
                Label {
                    id: stateLabel
                    anchors.centerIn: parent
                    text: step.state
                    font.pixelSize: Theme.dp(12)
                    font.weight: Font.Bold
                    color: step.ok ? (Theme.dark ? "#B8DFCF" : "#1E6B4F") : (Theme.dark ? "#F2B65A" : "#8A5A12")
                }
            }
        }
    }

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        y: Theme.dp(36)
        width: root.width - 2 * Theme.pageMargin
        spacing: Theme.dp(22)

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(4)
            Label {
                text: (root.active ? qsTr("Studio") + " · " + (Studio.current.name || "") : qsTr("Studio")).toUpperCase()
                font.family: Theme.cineFamily
                font.weight: Font.DemiBold
                font.pixelSize: Theme.dp(12)
                font.letterSpacing: Theme.dp(2)
                color: root.pal.deep
            }
            Label {
                Layout.fillWidth: true
                text: root.active ? qsTr("Your add-on") : qsTr("Sell your films from your own add-on")
                wrapMode: Text.Wrap
                font.family: Theme.displayFamily
                font.weight: Font.ExtraBold
                font.pixelSize: Theme.dp(40)
                font.letterSpacing: -0.03 * Theme.dp(40)
                color: Theme.ink
                Accessible.role: Accessible.Heading
            }
            Label {
                visible: root.active
                Layout.fillWidth: true
                Layout.maximumWidth: Theme.dp(780)
                text: qsTr("Your add-on serves your films and talks to your payment platform; Aris only shows them. Your Paddle and Mux keys stay on your server and never reach this app.")
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(15)
                lineHeight: 1.3
                color: Theme.inkSoft
            }
            Flow {
                visible: Studio.studios.length > 1
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(8)
                spacing: Theme.dp(6)
                Repeater {
                    model: Studio.studios
                    delegate: PillButton {
                        required property var modelData
                        implicitHeight: Theme.dp(32)
                        text: modelData.name
                        accent: modelData.addonId === Studio.current.addonId
                        onClicked: Studio.select(modelData.addonId)
                    }
                }
            }
        }

        StudioWelcome {
            visible: !root.active
            Layout.fillWidth: true
            wide: root.wide
        }

        LoadingDots { visible: root.active && !root.data && !root.error; running: visible; color: root.pal.deep }
        Label { visible: root.error.length > 0; Layout.fillWidth: true; text: root.error; wrapMode: Text.Wrap; color: root.pal.deep }

        GridLayout {
            visible: !!root.parts
            Layout.fillWidth: true
            columns: root.wide ? 2 : 1
            columnSpacing: Theme.dp(28)
            rowSpacing: Theme.dp(22)

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Theme.dp(14)
                Step {
                    n: "1"
                    name: qsTr("Your add-on")
                    line: qsTr("The open-source Aris Estrenos template, on a server of yours")
                    detail: root.parts ? root.parts.addon.host : ""
                    state: qsTr("Online")
                }
                Step {
                    readonly property string s: root.parts ? root.parts.video.state : ""
                    n: "2"
                    name: qsTr("Video")
                    line: s === "connected" ? qsTr("Mux stores and streams your films; every link is signed and expires")
                                            : qsTr("Not connected yet: your films play from plain links. Add your Mux keys to protect them.")
                    detail: "Mux"
                    state: s === "connected" ? qsTr("Connected") : qsTr("Not yet")
                    ok: s === "connected"
                }
                Step {
                    readonly property string s: root.parts ? root.parts.payments.state : ""
                    n: "3"
                    name: qsTr("Payments")
                    line: s === "missing" ? qsTr("Not connected yet: your box office is a test checkout without money.")
                                          : qsTr("Paddle sells for you: checkout, VAT, receipts, refunds and payouts")
                    detail: "Paddle"
                    state: s === "connected" ? qsTr("Live") : s === "sandbox" ? qsTr("Sandbox") : qsTr("Test")
                    ok: s === "connected"
                }
                Step {
                    n: "4"
                    name: qsTr("This device")
                    line: Studio.demo ? qsTr("Not linked to any add-on: these are an example studio’s figures.")
                                      : qsTr("Linked to Studio. Its key is in this system’s credential store.")
                    detail: ""
                    state: Studio.demo ? qsTr("Example") : qsTr("Linked")
                    ok: !Studio.demo
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(4)
                    spacing: Theme.dp(10)
                    PillButton { visible: !Studio.demo; accent: true; text: qsTr("Open the admin page"); iconText: Icons.forward; iconRight: true; onClicked: Studio.openAdmin() }
                    PillButton {
                        text: Studio.demo ? qsTr("Leave the example") : qsTr("Unlink this device")
                        onClicked: Studio.unlink()
                    }
                }
                StudioCard {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(8)
                    title: qsTr("Devices linked to Studio")
                    Repeater {
                        model: root.devices
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.dp(10)
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Label { text: modelData.name + (modelData.current ? " · " + qsTr("this one") : ""); font.pixelSize: Theme.dp(14); font.weight: Font.Bold; color: Theme.ink }
                                Label {
                                    text: qsTr("Linked %1").arg(new Date(modelData.created).toLocaleDateString(Qt.locale(Language.current), "d MMM yyyy"))
                                    font.pixelSize: Theme.dp(12)
                                    color: Theme.inkSoft
                                }
                            }
                            Item { Layout.fillWidth: true }
                            PillButton {
                                visible: !modelData.current
                                implicitHeight: Theme.dp(30)
                                text: qsTr("Take away")
                                onClicked: root.devicesRequest = Studio.send("DELETE", "/studio/devices/" + encodeURIComponent(modelData.id))
                            }
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("A new computer, or Aris installed again? On your admin page, “Link a device” makes a new link. Nothing of yours is lost: your films are in Mux, your sales in Paddle, the rest in your add-on.")
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(13)
                        color: Theme.inkSoft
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
                StudioCard {
                    Layout.fillWidth: true
                    ink: true
                    title: qsTr("What it costs you")
                    Label { Layout.fillWidth: true; text: qsTr("A two-hour film. Mux and Paddle bill you directly; Aris takes nothing."); wrapMode: Text.Wrap; font.pixelSize: Theme.dp(13); color: "#B9B5C2" }
                    Repeater {
                        model: [{ t: qsTr("Keeping it on Mux"), v: qsTr("about $0.34 a month") },
                                { t: qsTr("Each full view"), v: qsTr("about $0.11") },
                                { t: qsTr("The first ~890 views each month"), v: qsTr("free") },
                                { t: qsTr("Each sale on Paddle"), v: "5 % + $0.50" }]
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; text: modelData.t; font.pixelSize: Theme.dp(14); color: "#CFCCD6" }
                            Label { text: modelData.v; font.pixelSize: Theme.dp(14); font.weight: Font.Bold; color: "#F2F0F5" }
                        }
                    }
                    Label { Layout.fillWidth: true; text: qsTr("Their prices as of December 2026: check theirs."); wrapMode: Text.Wrap; font.pixelSize: Theme.dp(12); color: "#A9A6B2" }
                }
                StudioCard {
                    Layout.fillWidth: true
                    title: qsTr("Before you sell")
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Buy a ticket from your own box office with Paddle’s sandbox, watch it, refund it. Put the address of your terms of sale in each film, and its age rating.")
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.dp(14)
                        color: Theme.ink
                    }
                    PillButton {
                        visible: !Studio.demo && !!root.data && root.data.films.length > 0
                        text: qsTr("Your films as viewers see them")
                        onClicked: root.navigateTo("addon|movie|" + root.data.films[0].external + "|" + Studio.current.addonUrl)
                    }
                }
            }
        }
    }
}
