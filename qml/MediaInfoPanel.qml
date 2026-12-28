// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// codec, format, color and output details of what is playing
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root

    property var rows: []
    onAboutToShow: rows = Player.mediaInfo()

    width: Math.min(Theme.dp(520), parent ? parent.width - Theme.dp(48) : Theme.dp(520))
    height: Math.min(implicitHeight, parent ? parent.height - Theme.dp(120) : 600)
    x: parent ? (parent.width - width) / 2 : 0
    y: parent ? (parent.height - height) / 2 : 0
    padding: Theme.dp(20)
    modal: false
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
    onAboutToHide: Theme.popupClosedAt = Date.now()
    implicitHeight: column.implicitHeight + topPadding + bottomPadding

    Shortcut {
        sequence: "Esc"
        context: Qt.ApplicationShortcut
        enabled: root.opened
        onActivated: root.close()
    }

    // refresh while open (bit rates, decoder changes)
    Timer {
        interval: 1000
        repeat: true
        running: root.opened
        onTriggered: root.rows = Player.mediaInfo()
    }

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 180; easing.type: Easing.OutQuad }
        NumberAnimation { property: "scale"; from: 0.95; to: 1; duration: 320; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 130; easing.type: Easing.InQuad }
        NumberAnimation { property: "scale"; from: 1; to: 0.97; duration: 130; easing.type: Easing.InQuad }
    }

    background: Squircle {
        cornerRadius: Theme.dp(28)
        fill: Qt.rgba(32/255, 32/255, 36/255, Settings.reduceTransparency ? 0.98 : 0.94)
        strokeWidth: 1
        stroke: Qt.rgba(1, 1, 1, 0.14)
    }

    contentItem: Flickable {
        // takes the keyboard focus so Escape closes the panel
        focus: true
        Keys.onEscapePressed: root.close()
        clip: true
        contentHeight: column.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: column
            width: parent.width
            spacing: Theme.dp(4)

            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true
                    text: qsTr("Media Information")
                    color: "#F5F5F7"
                    font.pixelSize: Theme.dp(17)
                    font.weight: Font.Bold
                }
                ToolButton {
                    size: Theme.dp(28); radius: size / 2
                    iconText: Icons.close
                    iconColor: Qt.rgba(1, 1, 1, 0.8)
                    description: qsTr("Close")
                    onClicked: root.close()
                }
            }

            Repeater {
                model: root.rows
                delegate: ColumnLayout {
                    required property var modelData
                    required property int index
                    readonly property bool firstOfSection: index === 0 || root.rows[index - 1].section !== modelData.section
                    Layout.fillWidth: true
                    spacing: Theme.dp(2)

                    Label {
                        visible: parent.firstOfSection
                        Layout.topMargin: Theme.dp(10)
                        text: modelData.section
                        color: Qt.rgba(1, 1, 1, 0.55)
                        font.pixelSize: Theme.dp(11)
                        font.weight: Font.DemiBold
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(12)
                        Label {
                            Layout.preferredWidth: Theme.dp(110)
                            text: modelData.label
                            color: Qt.rgba(1, 1, 1, 0.65)
                        }
                        TextEdit {
                            // selectable, for copying codec details
                            Layout.fillWidth: true
                            text: modelData.value
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            color: "#F5F5F7"
                            selectionColor: Theme.accentFill
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                        }
                    }
                }
            }
        }
    }
}
