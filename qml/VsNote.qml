// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// VS mode's note, over its button: the two monitors side by side with what
// the system knows of each, the picture as it is in the file, and test pictures
// to look at on both (they are drawn by tools/patterns.py)
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

GlassMenu {
    id: root
    property Item host
    night: true
    width: Theme.dp(480)
    padding: Theme.dp(18)

    property var monitors: []
    property int others: 0
    function look() { monitors = Mirror.monitors(host.window); others = Mirror.others() }
    onAboutToShow: look()
    Timer { interval: 1000; repeat: true; running: root.opened; onTriggered: root.look() }
    Connections { target: Mirror; function onActiveChanged() { root.look() } }

    readonly property string pattern: {
        const m = String(Player.url).match(/\/aris-patterns\/(\w+)\.mkv$/)
        return m ? m[1] : ""
    }
    readonly property var patterns: [
        { k: "blacks", t: qsTr("Blacks"), d: qsTr("Ten steps from 0.005 to 5 cd/m². The first one you can tell from black is how deep that monitor goes in this room.") },
        { k: "peaks", t: qsTr("Highlights"), d: qsTr("Each patch holds a slightly darker square. Where the square disappears, the monitor has reached its brightest.") },
        { k: "ramps", t: qsTr("Gradients"), d: qsTr("They should rise without steps, and the gray one without a tint of color.") },
        { k: "motion", t: qsTr("Motion"), d: qsTr("Three speeds: 480, 960 and 1920 pixels a second. Follow the bars with your eyes: the fewer trails, the better.") },
        { k: "sdr", t: "SDR", d: qsTr("The darkest ten steps over black and the brightest ten under white. All twenty should be told apart.") }
    ]
    function nits(v) { return v >= 10 ? Math.round(v) : +Number(v).toFixed(v < 0.1 ? 4 : 2) }

    component Fact: RowLayout {
        property string name
        property string value
        Layout.fillWidth: true
        visible: value !== ""
        spacing: Theme.dp(8)
        Label { text: parent.name; font.pixelSize: Theme.dp(12); color: root.ink2 }
        Item { Layout.fillWidth: true }
        Label { text: parent.value; font.pixelSize: Theme.dp(12.5); font.weight: Font.DemiBold; font.features: ({ "tnum": 1 }); color: root.ink }
    }

    Label {
        text: qsTr("VS mode")
        font.family: Theme.displayFamily
        font.pixelSize: Theme.dp(21)
        font.weight: Font.Bold
        color: root.ink
        Accessible.role: Accessible.Heading
    }
    Label {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(2)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(12.5)
        color: root.ink2
        text: root.monitors.length < 2 ? qsTr("Connect another monitor to see the same video on both.")
              : Mirror.active ? qsTr("On both, %1 ms apart. Each one gets the picture made for it.").arg(Math.abs(Mirror.drift))
              : qsTr("The same video on both monitors, in sync, each with the picture made for it.")
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(14)
        spacing: Theme.dp(10)
        Repeater {
            model: root.monitors
            delegate: SoftRect {
                id: monitor
                required property var modelData
                required property int index
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                implicitHeight: facts.implicitHeight + Theme.dp(24)
                radius: Theme.dp(16)
                color: Theme.alpha(Theme.cream, index === 0 || Mirror.active ? 0.13 : 0.07)
                ColumnLayout {
                    id: facts
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.dp(12) }
                    spacing: Theme.dp(4)
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Theme.dp(18)
                        spacing: Theme.dp(4)
                        Label { Layout.fillWidth: true; text: monitor.index === 0 ? qsTr("This one") : qsTr("The other one"); font.pixelSize: Theme.dp(11.5); font.weight: Font.Bold; color: root.ink2 }
                        // (three monitors or more: which one)
                        ToolButton {
                            visible: monitor.index === 1 && root.others > 1
                            Layout.topMargin: -Theme.dp(6)
                            Layout.bottomMargin: -Theme.dp(6)
                            Layout.rightMargin: -Theme.dp(6)
                            size: Theme.dp(30)
                            radius: Theme.dp(10)
                            iconText: Icons.ic_fluent_chevron_right_24
                            iconSize: Theme.dp(13)
                            iconColor: root.ink
                            hoverColor: Theme.alpha(Theme.cream, 0.16)
                            description: qsTr("Another monitor")
                            onClicked: { Mirror.chooseNext(root.host.window); root.look() }
                        }
                    }
                    Label { Layout.fillWidth: true; Layout.bottomMargin: Theme.dp(4); text: monitor.modelData.name; elide: Text.ElideRight; font.pixelSize: Theme.dp(14.5); font.weight: Font.Bold; color: root.ink }
                    Fact { name: qsTr("Size"); value: monitor.modelData.width + " × " + monitor.modelData.height }
                    Fact { name: qsTr("Rate"); value: qsTr("%1 Hz").arg(+Number(monitor.modelData.rate).toFixed(2)) }
                    Fact { name: qsTr("Range"); value: (monitor.modelData.hdr ? "HDR" : "SDR") + (monitor.modelData.bits > 0 ? " · " + qsTr("%1 bits").arg(monitor.modelData.bits) : "") }
                    // (what the monitor says of itself: not measured)
                    Fact { name: qsTr("Declared peak"); value: monitor.modelData.peak > 0 ? root.nits(monitor.modelData.peak) + " cd/m²" : "" }
                    Fact { name: qsTr("Declared black"); value: monitor.modelData.black > 0 ? root.nits(monitor.modelData.black) + " cd/m²" : "" }
                    Fact { name: qsTr("SDR white"); value: monitor.modelData.white > 0 ? Math.round(monitor.modelData.white) + " cd/m²" : "" }
                    // (macOS: how far above white it shows HDR, at its brightest)
                    Fact { name: qsTr("Above white"); value: monitor.modelData.boost > 1.05 ? qsTr("up to %1×").arg(+Number(monitor.modelData.boost).toFixed(1)) : "" }
                }
            }
        }
    }

    T.AbstractButton {
        id: go
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(12)
        implicitHeight: Theme.dp(44)
        visible: root.monitors.length > 1 || Mirror.available || Mirror.active
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        text: Mirror.active ? qsTr("End VS Mode") : qsTr("Show on Both")
        Accessible.name: text
        readonly property color fill: Theme.sober ? "#C4D6E8" : "#FCDD8C"
        background: SoftRect {
            radius: Theme.dp(15)
            color: Mirror.active ? Theme.alpha(Theme.cream, go.hovered ? 0.24 : 0.14) : go.hovered ? Qt.lighter(go.fill, 1.06) : go.fill
            border.width: go.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.cream
        }
        contentItem: Label { text: go.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; font.pixelSize: Theme.dp(14); font.weight: Font.Bold; color: Mirror.active ? root.ink : Theme.sober ? "#1B2733" : "#4A3405" }
        onClicked: Mirror.toggle(root.host.window)
    }
    GlassMenu.Toggle {
        Layout.topMargin: Theme.dp(6)
        text: qsTr("Untouched picture")
        detail: Platform.mac ? qsTr("No upscaling, frames or color changes. Ends with VS mode.")
                             : qsTr("No upscaling, frames, RTX HDR or color changes: HDR as it was mastered. Ends with VS mode.")
        checkable: true
        checked: Player.untouched
        enabled: Mirror.active || Player.untouched
        onClicked: { Player.untouched = !Player.untouched; checked = Qt.binding(() => Player.untouched) }
    }

    Label { Layout.topMargin: Theme.dp(12); text: qsTr("Test pictures"); font.pixelSize: Theme.dp(12.5); font.weight: Font.Bold; color: root.ink }
    Flow {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(8)
        spacing: Theme.dp(6)
        Repeater {
            model: root.patterns
            delegate: T.AbstractButton {
                id: chip
                required property var modelData
                readonly property bool on: root.pattern === modelData.k
                implicitWidth: chipText.implicitWidth + Theme.dp(26)
                implicitHeight: Theme.dp(34)
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                text: modelData.t
                Accessible.name: text
                background: SoftRect { radius: Theme.dp(12); color: chip.on ? go.fill : Theme.alpha(Theme.cream, chip.hovered ? 0.22 : 0.12); border.width: chip.visualFocus ? Theme.dp(2) : 0; border.color: Theme.cream }
                contentItem: Label { id: chipText; text: chip.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; font.pixelSize: Theme.dp(12.5); font.weight: Font.Bold; color: chip.on ? (Theme.sober ? "#1B2733" : "#4A3405") : root.ink }
                onClicked: {
                    const file = Mirror.pattern(modelData.k)
                    if (String(file) !== "")
                        Player.open([file])
                }
            }
        }
    }
    Label {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(8)
        Layout.minimumHeight: Theme.dp(50)
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(12.5)
        lineHeight: 1.1
        color: root.ink2
        text: (root.patterns.find(p => p.k === root.pattern) || { d: qsTr("They take the place of the video. To compare by eye: they do not measure or calibrate.") }).d
    }
}
