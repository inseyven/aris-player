// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Free Classics, the sample add-on inside the app: added with a click, to
// see what add-ons do without looking for one (films in the public domain,
// Blender Studio's open movies). A slip of the Explore section's color.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

SoftRect {
    id: root
    readonly property var sec: Theme.sections.explore
    implicitHeight: row.implicitHeight + Theme.dp(22)
    radius: Theme.dp(20)
    color: Theme.alpha(sec.fill, Theme.dark ? 0.18 : 0.42)

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: Theme.dp(12)
        anchors.rightMargin: Theme.dp(10)
        spacing: Theme.dp(12)
        Image {
            Layout.preferredWidth: Theme.dp(42)
            Layout.preferredHeight: Theme.dp(42)
            source: "qrc:/sample/logo.png"
            sourceSize: Qt.size(96, 96)
            smooth: true
            mipmap: true
            rotation: -4
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(1)
            Label {
                text: qsTr("Try one").toUpperCase()
                font.pixelSize: Theme.dp(11)
                font.weight: Font.ExtraBold
                font.letterSpacing: Theme.dp(11) * 0.08
                color: root.sec.deep
            }
            Label {
                text: qsTr("Free Classics")
                font.pixelSize: Theme.dp(15)
                font.weight: Font.Bold
                color: Theme.ink
            }
            Label {
                Layout.fillWidth: true
                text: qsTr("Public-domain films and Blender Studio’s open movies, free to watch.")
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(12.5)
                color: Theme.inkSoft
            }
        }
        T.AbstractButton {
            id: add
            readonly property bool done: Addons.sampleInstalled
            // ("Adding…" only for this one: another add-on on its way, slow
            // to answer, does not hold it)
            property bool asked: false
            Connections { target: Addons; function onInstallingChanged() { if (!Addons.installing) add.asked = false } }
            enabled: !done && !asked
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            implicitHeight: Theme.dp(38)
            implicitWidth: addLabel.implicitWidth + Theme.dp(34)
            Accessible.name: addLabel.text
            scale: pressed ? 0.96 : 1
            Behavior on scale { NumberAnimation { duration: 120 } }
            onClicked: { asked = true; Addons.install(Addons.sampleUrl) }
            background: SoftRect {
                radius: Theme.pill(height)
                color: add.done ? Theme.alpha(Theme.ink, 0.07)
                                : (add.hovered ? Qt.tint(Theme.ink, Theme.alpha(Theme.paper, 0.12)) : Theme.ink)
                border.width: add.visualFocus ? Theme.dp(2) : 0
                border.color: root.sec.deep
            }
            contentItem: Label {
                id: addLabel
                text: add.done ? qsTr("Added ✓") : (add.asked ? qsTr("Adding…") : qsTr("Add"))
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.pixelSize: Theme.dp(14)
                font.weight: Font.Bold
                color: add.done ? Theme.ink : Theme.paper
            }
        }
    }
}
