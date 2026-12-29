// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a stall of the Add-ons market: its awning, its name, and its slips
// (in sober, a plain column). An empty one says what it is for and takes one.
import QtQuick
import QtQuick.Layouts
import VISIV.Core

Item {
    id: root
    property var market
    property var stall: ({})        // { id, title, words, color, own, urls }
    property int spot: 0
    property bool last: false
    readonly property color tone: Theme.sober ? Theme.inkSoft : stall.color || "#E2705A"
    readonly property color titleInk: Theme.sober ? Theme.ink : Theme.mix(tone, Theme.dark ? "#FFFFFF" : "#1F120A", Theme.dark ? 0.55 : 0.6)
    readonly property bool empty: (stall.urls || []).length === 0
    readonly property bool aimed: market.aimStall === stall.id && market.taken.length > 0
    // (a file of an add-on held over it)
    readonly property bool fileHere: {
        const p = Theme.fileOver
        if (!p)
            return false
        const q = root.mapFromItem(null, p.x, p.y)
        return q.x >= 0 && q.y >= 0 && q.x < width && q.y < height
    }
    readonly property alias shelf: shelf
    readonly property real top_: Theme.sober ? 0 : Theme.dp(30)
    implicitHeight: column.y + column.implicitHeight + Theme.dp(last ? 72 : 18)

    SoftRect {
        x: Theme.sober ? 0 : Theme.dp(8)
        y: root.top_
        width: parent.width - 2 * x
        height: parent.height - y
        radius: Theme.dp(22)
        color: Theme.sober ? Theme.alpha(Theme.ink, root.aimed || root.fileHere ? 0.08 : 0.045)
                           : Theme.alpha(Theme.mix(root.tone, Theme.dark ? Theme.paper : "#FFFFFF", Theme.dark ? 0.55 : 0.72), root.aimed || root.fileHere ? 0.97 : 0.86)
        Behavior on color { ColorAnimation { duration: 140 } }
    }
    AddonAwning {
        visible: !Theme.sober
        width: parent.width
        ink: Theme.dark ? Theme.mix(root.tone, "#17131F", 0.12) : root.tone
    }
    ColumnLayout {
        id: column
        x: Theme.dp(Theme.sober ? 16 : 20)
        y: Theme.dp(Theme.sober ? 16 : 58)
        width: parent.width - 2 * x
        spacing: 0
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.dp(4)
            Label {
                Layout.fillWidth: true
                text: root.stall.title || ""
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(21)
                font.weight: Font.Bold
                color: root.titleInk
                elide: Text.ElideRight
                Accessible.role: Accessible.Heading
            }
            ToolButton {
                id: more
                size: Theme.dp(30)
                radius: Theme.disc(size)
                iconText: Icons.ellipsis
                iconSize: Theme.dp(14)
                iconColor: root.titleInk
                description: qsTr("Options of “%1”").arg(root.stall.title || "")
                onClicked: root.market.openStallMenu(more, root.stall, root.spot)
            }
        }
        Label {
            visible: root.empty && text.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: Theme.dp(4)
            Layout.topMargin: Theme.dp(4)
            text: root.stall.words || ""
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(14)
            color: root.titleInk
        }
        AddonShelf {
            id: shelf
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(12)
            market: root.market
            stall: root.stall.id || ""
            told: root.stall.urls || []
            ink: root.tone
        }
        // the first day: the ones ready, each on its stall
        Repeater {
            model: root.market.firstDay ? root.market.offered.filter(o => o.stall === root.stall.id) : []
            delegate: SoftRect {
                required property var modelData
                Layout.fillWidth: true
                Layout.bottomMargin: Theme.dp(8)
                implicitHeight: Theme.dp(62)
                radius: Theme.dp(17)
                color: Theme.notePaper
                AddonOffer {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.dp(10)
                    anchors.rightMargin: Theme.dp(10)
                    offer: parent.modelData
                    market: root.market
                }
            }
        }
        Slot {
            visible: root.empty && !root.aimed
            Layout.fillWidth: true
        }
    }
    PillButton {
        visible: root.last
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.dp(18)
        iconText: Icons.add
        text: Theme.sober ? qsTr("New group") : qsTr("Put up another stall")
        onClicked: root.market.newStall()
    }

    component Slot: MouseArea {
        implicitHeight: Theme.dp(62)
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Accessible.role: Accessible.Button
        Accessible.name: slotWords.text
        onClicked: root.market.openAdd(root.stall.id)
        SoftRect {
            anchors.fill: parent
            radius: Theme.dp(17)
            color: Theme.alpha(Theme.notePaper, parent.containsMouse || root.fileHere ? 0.75 : 0.4)
            border.width: Math.max(1, Theme.dp(1.5))
            border.color: Theme.alpha(root.titleInk, root.fileHere ? 0.7 : 0.3)
        }
        Label {
            id: slotWords
            anchors.fill: parent
            anchors.margins: Theme.dp(8)
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.Wrap
            text: root.fileHere ? qsTr("Let it go here") : qsTr("Paste an address or drop an .arise")
            font.pixelSize: Theme.dp(14)
            font.weight: Font.DemiBold
            color: root.titleInk
        }
    }
}
