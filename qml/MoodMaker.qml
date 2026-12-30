// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Settings › Appearance: a mood of one's own — its name, day or night, its
// landscape, and one color all of its papers come from (Theme.madeMood). It is
// kept as it is changed, and the window behind wears it.
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root
    property string moodKey: ""
    signal done()
    property string said: ""
    onSaidChanged: if (said) saidOff.restart()
    Timer { id: saidOff; interval: 6000; onTriggered: root.said = "" }
    readonly property real dpr: Screen.devicePixelRatio
    implicitHeight: rows.implicitHeight + Theme.dp(30)

    // as it is kept, and as it is while a slider is held
    readonly property var kept: Theme.ownMoods.find(o => o.key === moodKey) || ({ key: moodKey, name: "", hue: 0.08, vivid: 0.6, dark: false, sober: Theme.sober, land: "house" })
    property var trying: null
    readonly property var now: trying || kept
    readonly property var m: Theme.madeMood(now)
    function change(what) {
        trying = null
        Theme.keepOwnMood(Object.assign({}, kept, what))
    }
    function hex(c) { return String(c).slice(-6) }
    function scene(land, r) {
        const a = m.land
        return "image://valley/" + (a ? "mood-" + land + "-" + (m.dark ? 1 : 0) + "-" + a.slice(1).map(hex).join("-")
                                      : "sober-" + hex(m.paper) + "-" + m.relief.map(hex).join("-")) + "-" + Math.round(r * dpr)
    }

    ColumnLayout {
        id: rows
        x: Theme.dp(20)
        width: parent.width - Theme.dp(40)
        spacing: Theme.dp(14)

        // (a sober one has no landscapes to show it)
        Image {
            visible: root.kept.sober === true
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.dp(130)
            source: width > 0 ? root.scene(root.now.land, Theme.dp(26)) : ""
            sourceSize: Qt.size(Math.round(width * root.dpr), Math.round(height * root.dpr))
            asynchronous: true
            retainWhileLoading: true
            Accessible.ignored: true
        }
        T.TextField {
            id: nameField
            Layout.fillWidth: true
            implicitHeight: Theme.dp(42)
            leftPadding: Theme.dp(14)
            rightPadding: Theme.dp(14)
            verticalAlignment: TextInput.AlignVCenter
            maximumLength: 24
            text: root.kept.name
            color: Theme.ink
            selectionColor: Theme.alpha(Theme.ink, 0.25)
            selectedTextColor: Theme.ink
            font.family: Theme.displayFamily
            font.pixelSize: Theme.dp(19)
            font.weight: Font.ExtraBold
            selectByMouse: true
            Accessible.name: qsTr("Its name")
            background: SoftRect {
                radius: Theme.dp(13)
                color: Theme.alpha(Theme.ink, 0.06)
                border.width: nameField.activeFocus ? Theme.dp(2) : 0
                border.color: Theme.alpha(Theme.ink, 0.5)
            }
            onEditingFinished: if (text.trim() && text.trim() !== root.kept.name) root.change({ name: text.trim() })
            Keys.onReturnPressed: { editingFinished(); focus = false }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(8)
            Pick { Layout.fillWidth: true; text: qsTr("By Day"); on: !root.kept.dark; onClicked: root.turn(false) }
            Pick { Layout.fillWidth: true; text: qsTr("By Night"); on: root.kept.dark; onClicked: root.turn(true) }
        }
        // its landscape
        Grid {
            visible: !root.kept.sober
            Layout.fillWidth: true
            columns: 4
            columnSpacing: Theme.dp(8)
            rowSpacing: Theme.dp(8)
            Repeater {
                model: root.kept.sober ? [] : ["house", "tree", "flowers", "balloon", "firs", "lighthouse", "snow", "pumpkins"]
                delegate: T.AbstractButton {
                    id: place
                    required property string modelData
                    readonly property bool on: root.now.land === modelData
                    width: Math.floor((rows.width - 3 * Theme.dp(8)) / 4)
                    height: Math.round(width * 0.66)
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: on
                    Accessible.name: ({ house: qsTr("A house"), tree: qsTr("A tree"), flowers: qsTr("Flowers"), balloon: qsTr("A balloon"), firs: qsTr("Firs"),
                                        lighthouse: qsTr("A lighthouse"), snow: qsTr("Snow"), pumpkins: qsTr("Pumpkins") })[modelData]
                    onClicked: root.change({ land: modelData })
                    background: Item {}
                    contentItem: Item {
                        Image {
                            anchors.fill: parent
                            source: root.scene(place.modelData, Theme.dp(14))
                            sourceSize: Qt.size(Math.round(width * root.dpr), Math.round(height * root.dpr))
                            asynchronous: true
                            retainWhileLoading: true
                        }
                        SoftRect {
                            anchors.fill: parent
                            anchors.margins: -Theme.dp(3)
                            visible: place.on || place.hovered || place.visualFocus
                            radius: Theme.dp(16)
                            color: "transparent"
                            border.width: Theme.dp(2.5)
                            border.color: Theme.alpha(Theme.ink, place.on ? 1 : 0.3)
                        }
                    }
                }
            }
        }
        Label { text: qsTr("Color"); font.pixelSize: Theme.dp(13.5); font.weight: Font.Bold }
        Wheel {
            Layout.fillWidth: true
            Layout.topMargin: -Theme.dp(8)
            Accessible.name: qsTr("Color")
            value: root.now.hue
            tones: [0, 1 / 6, 2 / 6, 3 / 6, 4 / 6, 5 / 6, 1].map(h => Qt.hsla(h, 0.62, 0.68, 1))
            onMoved: root.trying = Object.assign({}, root.kept, { hue: value })
            onPressedChanged: if (!pressed && root.trying) root.change({ hue: root.trying.hue })
        }
        Label { text: qsTr("How much of it"); font.pixelSize: Theme.dp(13.5); font.weight: Font.Bold }
        Wheel {
            Layout.fillWidth: true
            Layout.topMargin: -Theme.dp(8)
            Accessible.name: qsTr("How much of it")
            value: root.now.vivid
            tones: [0, 0.17, 0.33, 0.5, 0.67, 0.83, 1].map(v => Qt.hsla(root.now.hue, 0.06 + v * 0.7, 0.7, 1))
            onMoved: root.trying = Object.assign({}, root.kept, { vivid: value })
            onPressedChanged: if (!pressed && root.trying) root.change({ vivid: root.trying.vivid })
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(2)
            Pick { text: qsTr("Delete Mood"); onClicked: { Theme.dropOwnMood(root.moodKey); root.done() } }
            Item { Layout.fillWidth: true }
            // (as a file, for others)
            Pick {
                text: qsTr("Share…")
                onClicked: {
                    const r = Platform.saveMood(root.kept)
                    // (said here: the window's own words would be under this note)
                    root.said = r.error || (r.path ? qsTr("Saved: whoever opens that file has your mood") : "")
                }
            }
            Pick { text: qsTr("Done"); on: true; onClicked: root.done() }
        }
        Label {
            visible: text.length > 0
            Layout.fillWidth: true
            text: root.said
            wrapMode: Text.Wrap
            elide: Text.ElideNone
            font.pixelSize: Theme.dp(13)
            color: Theme.inkSoft
        }
    }
    // to the other half of the day: it stays the one worn
    function turn(dark) {
        if (kept.dark === dark)
            return
        change({ dark: dark })
        Theme.wear(moodKey)
    }

    component Pick: T.AbstractButton {
        id: pick
        property bool on: false
        implicitHeight: Theme.dp(38)
        implicitWidth: pickText.implicitWidth + Theme.dp(32)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: text
        background: SoftRect {
            radius: Theme.dp(13)
            color: pick.on ? Theme.ink : Theme.alpha(Theme.ink, pick.hovered ? 0.12 : 0.07)
            border.width: pick.visualFocus ? Theme.dp(2) : 0
            border.color: Theme.alpha(Theme.ink, 0.5)
        }
        contentItem: Label {
            id: pickText
            text: pick.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: Theme.dp(14)
            font.weight: Font.Bold
            color: pick.on ? Theme.paper : Theme.ink
        }
    }
    component Wheel: T.Slider {
        id: wheel
        property var tones: []
        implicitHeight: Theme.dp(30)
        focusPolicy: Qt.TabFocus
        from: 0
        to: 1
        stepSize: 0.01
        background: Rectangle {
            y: (wheel.height - height) / 2
            width: wheel.width
            height: Theme.dp(14)
            radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: wheel.tones[0] || "gray" }
                GradientStop { position: 1 / 6; color: wheel.tones[1] || "gray" }
                GradientStop { position: 2 / 6; color: wheel.tones[2] || "gray" }
                GradientStop { position: 3 / 6; color: wheel.tones[3] || "gray" }
                GradientStop { position: 4 / 6; color: wheel.tones[4] || "gray" }
                GradientStop { position: 5 / 6; color: wheel.tones[5] || "gray" }
                GradientStop { position: 1; color: wheel.tones[6] || "gray" }
            }
        }
        handle: SoftRect {
            x: wheel.visualPosition * (wheel.width - width)
            y: (wheel.height - height) / 2
            width: Theme.dp(24)
            height: width
            radius: Theme.dp(9)
            color: Theme.notePaper
            border.width: Theme.dp(wheel.visualFocus ? 3.5 : 2.5)
            border.color: Theme.ink
        }
        // (with the keys: kept as they go)
        Keys.onReleased: (e) => { if ((e.key === Qt.Key_Left || e.key === Qt.Key_Right) && root.trying) root.change({ hue: root.trying.hue, vivid: root.trying.vivid }) }
    }
}
